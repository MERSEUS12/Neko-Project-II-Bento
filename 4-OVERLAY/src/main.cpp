// Gaming Overlay Host MVP
// Win32 + WebView2. Solo ventana y navegador: no crea servidores, IPC ni backend.
//
// Carga http://127.0.0.1:8098/overlay/ y mantiene la ventana topmost sin activarse,
// para no robar el foco a la aplicacion que queda debajo.
//
// Visibilidad: Ctrl+F1 muestra u oculta el panel solo cuando NP2kai esta en fullscreen.

#include <windows.h>
#include <dwmapi.h>
#include <uxtheme.h>

// WIN32_LEAN_AND_MEAN excluye combaseapi.h de windows.h. WebView2.h necesita
// el macro "interface" que define combaseapi.h.
#include <objbase.h>
#include <combaseapi.h>

#include <WebView2.h>
#include <dcomp.h>
#include <shellapi.h>
#include <psapi.h>
#include <timeapi.h>
#include <shlwapi.h>
#include <winhttp.h>
#include "np2_overlay_state.h"
#include "crt_layer.h"
#include <wrl.h>

#include <algorithm>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iterator>
#include <map>
#include <memory>
#include <string>
#include <vector>

using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;

namespace {

constexpr wchar_t kWindowClass[] = L"GamingOverlayHostWindow";
constexpr wchar_t kViewportClass[] = L"GamingOverlayHostViewport";
constexpr wchar_t kWindowTitle[] = L"Gaming Overlay Container";
constexpr wchar_t kEmulatorExe[] = L"NP21kai_windows.exe";
constexpr wchar_t kOverlayHostName[] = L"gamingoverlay.local";
constexpr wchar_t kTargetUrl[] = L"https://gamingoverlay.local/index.html";
constexpr int kToggleHotkeyId = 0x4756;  // Ctrl+F1
constexpr int kFullscreenHotkeyId = 0x4757;  // Ctrl+F11 (sustituye al menu "Pantalla")
constexpr UINT_PTR kStatePollTimerId = 0x4E32;
constexpr UINT_PTR kCrtTimerId = 0x4E33;

// Controles temporales de prueba; retirar al terminar la validación de Alternativa B.
constexpr UINT kMenuWindowed = 0x5102;
constexpr UINT kMenuFullscreen = 0x5103;
constexpr UINT kMenuScreenOptions = 0x5104;
constexpr UINT kMenuLoadHdi = 0x5105;
constexpr UINT kMenuResetGame = 0x5106;
constexpr UINT kNp2CommandLoadScsi0 = 40421;     // IDM_SCSI0OPEN
constexpr UINT kNp2CommandReset = 40101;         // IDM_RESET
constexpr UINT kNp2CommandWindowed = 40501;       // IDM_WINDOW
constexpr UINT kNp2CommandFullscreen = 40502;     // IDM_FULLSCREEN
constexpr UINT kNp2CommandScreenOptions = 40514; // IDM_SCREENOPT
constexpr UINT kNp2CommandStateSave0 = 40201;     // IDM_FLAGSAVE0 (ranura 0)
constexpr UINT kNp2CommandStateLoad0 = 40251;     // IDM_FLAGLOAD0 (ranura 0)
constexpr int kSaveStateSlots = 10;               // SUPPORT_STATSAVE

struct AppState {
    HWND hwnd = nullptr;
    HWND viewport = nullptr;
    PROCESS_INFORMATION emulatorProcess{};
    ComPtr<ICoreWebView2Controller> controller;
    ComPtr<ICoreWebView2CompositionController> compositionController;
    ComPtr<IDCompositionDevice> dcompDevice;
    ComPtr<IDCompositionTarget> dcompTarget;
    ComPtr<IDCompositionVisual> dcompRootVisual;
    ComPtr<IDCompositionVisual> dcompWebViewVisual;
    ComPtr<ICoreWebView2> webview;
    ComPtr<ICoreWebView2Environment> environment;
    bool mouseTracking = false;
    bool mouseCapturing = false;
    bool containerShown = false;
    RECT overlayHitRect{};
    bool overlayHitRectValid = false;
    bool closing = false;
    HANDLE stateMapping = nullptr;
    const NP2OverlaySharedState* sharedState = nullptr;
    DWORD emulatorPid = 0;
    HWND emulatorHwnd = nullptr;
    bool emulatorSeen = false;
    bool overlayUserVisible = false;  // En modo ventana arranca oculto.
    bool stateEligible = false;
    int pendingChildWidth = 0;
    int pendingChildHeight = 0;
    unsigned int stableChildSizePolls = 0;
    int fittedChildWidth = 0;
    int fittedChildHeight = 0;
    bool fullscreen = false;
    DWORD fullscreenEnteredTick = 0;
    // Ventana de gracia tras entrar/salir de pantalla completa: NP2kai aún está
    // restaurando su tamaño/marco y no hay que tocar su geometría todavía.
    DWORD resizeGraceTick = 0;
    WINDOWPLACEMENT windowedPlacement{ sizeof(WINDOWPLACEMENT) };
    LONG_PTR windowedStyle = 0;
    LONG_PTR windowedExStyle = 0;
    HMENU windowedMenu = nullptr;
    std::unique_ptr<CrtLayer> crtLayer;
    CrtSettings crtSettings{};
    int volume = 100;
    bool muted = false;
    std::filesystem::path controlFile;
    std::filesystem::path emulatorExe;
    std::filesystem::path emulatorIni;
    // crt_control.json que publica el frontend (brillo, contraste, scanlines,
    // mascara, glow...). Dentro del contenedor NP2kai no aplica su propio
    // shader, asi que el contenedor lee ese archivo y lo aplica a su capa CRT.
    std::filesystem::path frontendCrtFile;
    bool frontendCrtLoaded = false;
    bool frontendCrtEnabled = false;
    ULONGLONG frontendCrtStamp = 0;
    ULONGLONG frontendCrtLogTick = 0;
    int frontendCrtVolume = -1;
    bool frontendCrtMuted = false;
    std::wstring saveStateSignature;
    ULONGLONG saveStatePollTick = 0;
    ULONGLONG telemetryTick = 0;
    ULONGLONG cpuSampleTick = 0;
    ULONGLONG cpuKernelTicks = 0;
    ULONGLONG cpuUserTicks = 0;
};

struct LaunchOptions {
    std::filesystem::path emulator;
    std::vector<std::filesystem::path> disks;
    std::filesystem::path ini;
    std::filesystem::path crt;
};

std::shared_ptr<AppState> g_state;

std::filesystem::path LocalAppDataDir() {
    wchar_t buffer[MAX_PATH] = {};
    const DWORD length = GetEnvironmentVariableW(L"LOCALAPPDATA", buffer, MAX_PATH);
    if (length > 0 && length < MAX_PATH) {
        return std::filesystem::path(buffer);
    }

    std::error_code ec;
    auto fallback = std::filesystem::temp_directory_path(ec);
    if (!ec) {
        return fallback;
    }
    return std::filesystem::path(L".");
}

void Log(const std::wstring& message) {
    std::error_code ec;
    const auto directory = LocalAppDataDir() / L"GamingOverlayHost";
    std::filesystem::create_directories(directory, ec);

    std::ofstream file(directory / L"host.log", std::ios::app | std::ios::binary);
    if (!file) {
        return;
    }

    SYSTEMTIME now{};
    GetLocalTime(&now);
    wchar_t stamp[64] = {};
    swprintf_s(stamp, L"%04u-%02u-%02u %02u:%02u:%02u ",
               now.wYear, now.wMonth, now.wDay,
               now.wHour, now.wMinute, now.wSecond);

    const int utf8Length = WideCharToMultiByte(
        CP_UTF8, 0, message.c_str(), -1, nullptr, 0, nullptr, nullptr);
    std::string utf8;
    if (utf8Length > 0) {
        utf8.resize(static_cast<size_t>(utf8Length));
        WideCharToMultiByte(CP_UTF8, 0, message.c_str(), -1,
                            utf8.data(), utf8Length, nullptr, nullptr);
        utf8.pop_back(); // No escribir el terminador NUL en el archivo.
    }

    const int stampLength = WideCharToMultiByte(
        CP_UTF8, 0, stamp, -1, nullptr, 0, nullptr, nullptr);
    std::string stampUtf8;
    if (stampLength > 0) {
        stampUtf8.resize(static_cast<size_t>(stampLength));
        WideCharToMultiByte(CP_UTF8, 0, stamp, -1,
                            stampUtf8.data(), stampLength, nullptr, nullptr);
        stampUtf8.pop_back();
    }

    file << stampUtf8 << utf8 << "\r\n";
}

void ShowError(const std::wstring& message) {
    // No mostrar cuadros de error sobre el juego: registrar y dejar el overlay oculto.
    Log(L"ERROR: " + message);
}


bool ReadOverlayState(AppState* state, NP2OverlaySharedState& snapshot) {
    if (!state) return false;

    if (!state->sharedState) {
        state->stateMapping = OpenFileMappingW(FILE_MAP_READ, FALSE,
                                               NP2_OVERLAY_STATE_MAPPING_NAME);
        if (!state->stateMapping) return false;
        state->sharedState = static_cast<const NP2OverlaySharedState*>(
            MapViewOfFile(state->stateMapping, FILE_MAP_READ, 0, 0,
                          sizeof(NP2OverlaySharedState)));
        if (!state->sharedState) {
            CloseHandle(state->stateMapping);
            state->stateMapping = nullptr;
            return false;
        }
    }

    for (int attempt = 0; attempt < 4; ++attempt) {
        const LONG before = state->sharedState->sequence;
        MemoryBarrier();
        if (before & 1) continue;

        std::memcpy(&snapshot, state->sharedState, sizeof(snapshot));
        MemoryBarrier();

        const LONG after = state->sharedState->sequence;
        if (before == after && !(after & 1) &&
            snapshot.magic == NP2_OVERLAY_STATE_MAGIC &&
            snapshot.version == NP2_OVERLAY_STATE_VERSION &&
            snapshot.struct_size == sizeof(NP2OverlaySharedState)) {
            return true;
        }
    }
    return false;
}

bool IsProcessRunning(DWORD processId) {
    if (!processId) return false;
    HANDLE process = OpenProcess(SYNCHRONIZE, FALSE, processId);
    if (!process) return false;
    const DWORD wait = WaitForSingleObject(process, 0);
    CloseHandle(process);
    return wait == WAIT_TIMEOUT;
}

// ---------------------------------------------------------------------------
// Puente overlay <-> contenedor.
//
// El WebView2 no tiene backend HTTP en este despliegue. El overlay envía
// mensajes de texto por chrome.webview.postMessage y el host responde con
// PostWebMessageAsJson. Los perfiles CRT viven en el host; el volumen viaja a
// NP2kai por el archivo de control que ya lee su capa D3D9.
// ---------------------------------------------------------------------------

void PostToOverlay(AppState* state, const std::wstring& json) {
    if (!state || !state->webview) return;
    state->webview->PostWebMessageAsJson(json.c_str());
}

std::wstring BoolJson(bool value) {
    return value ? L"true" : L"false";
}

void PushCrtState(AppState* state) {
    if (!state) return;
    const CrtSettings& s = state->crtSettings;
    wchar_t json[768] = {};
    swprintf_s(json,
        L"{\"type\":\"crt\",\"profile\":{\"enabled\":%s,\"scanEnabled\":%s,\"scan\":%d,"
        L"\"maskEnabled\":%s,\"mask\":%d,\"vignetteEnabled\":%s,\"vignette\":%d,"
        L"\"glowEnabled\":%s,\"glow\":%d,\"curvatureEnabled\":%s,\"curvature\":%d,"
        L"\"brightness\":%d,\"contrast\":%d}}",
        BoolJson(s.enabled).c_str(), BoolJson(s.scanEnabled).c_str(), s.scan,
        BoolJson(s.maskEnabled).c_str(), s.mask,
        BoolJson(s.vignetteEnabled).c_str(), s.vignette,
        BoolJson(s.glowEnabled).c_str(), s.glow,
        BoolJson(s.curvatureEnabled).c_str(), s.curvature,
        s.brightness, s.contrast);
    PostToOverlay(state, json);
}

void PushAudioState(AppState* state) {
    if (!state) return;
    wchar_t json[160] = {};
    swprintf_s(json, L"{\"type\":\"audio\",\"volume\":%d,\"muted\":%s}",
               state->volume, BoolJson(state->muted).c_str());
    PostToOverlay(state, json);
}

void PushTelemetry(AppState* state) {
    if (!state || !state->webview) return;

    const ULONGLONG now = GetTickCount64();
    if (state->telemetryTick && now - state->telemetryTick < 1000) return;
    state->telemetryTick = now;

    bool running = false;
    double cpu = 0.0;
    double ramMB = 0.0;
    if (state->emulatorProcess.hProcess &&
        WaitForSingleObject(state->emulatorProcess.hProcess, 0) == WAIT_TIMEOUT) {
        running = true;

        FILETIME creation{}, exit{}, kernel{}, user{};
        if (GetProcessTimes(state->emulatorProcess.hProcess, &creation, &exit, &kernel, &user)) {
            const ULONGLONG kernelTicks =
                (static_cast<ULONGLONG>(kernel.dwHighDateTime) << 32) | kernel.dwLowDateTime;
            const ULONGLONG userTicks =
                (static_cast<ULONGLONG>(user.dwHighDateTime) << 32) | user.dwLowDateTime;
            if (state->cpuSampleTick && now > state->cpuSampleTick) {
                const ULONGLONG used = (kernelTicks - state->cpuKernelTicks) +
                                       (userTicks - state->cpuUserTicks);
                const ULONGLONG elapsed = now - state->cpuSampleTick;
                // Los tiempos de proceso vienen en unidades de 100 ns.
                cpu = 100.0 * static_cast<double>(used) /
                      (static_cast<double>(elapsed) * 10000.0);
            }
            state->cpuSampleTick = now;
            state->cpuKernelTicks = kernelTicks;
            state->cpuUserTicks = userTicks;
        }

        PROCESS_MEMORY_COUNTERS_EX memory{};
        memory.cb = sizeof(memory);
        if (GetProcessMemoryInfo(state->emulatorProcess.hProcess,
                                 reinterpret_cast<PROCESS_MEMORY_COUNTERS*>(&memory),
                                 sizeof(memory))) {
            ramMB = static_cast<double>(memory.WorkingSetSize) / (1024.0 * 1024.0);
        }
    }

    double fps = 0.0;
    if (state->crtLayer) fps = state->crtLayer->fps();

    // Diagnóstico: cada 2 s se registra si la capa CRT sigue pintando.
    static ULONGLONG lastFpsLog = 0;
    const ULONGLONG fpsNow = GetTickCount();
    if (fpsNow - lastFpsLog >= 2000) {
        lastFpsLog = fpsNow;
        Log(L"CRT diagnostico: fps=" +
            std::to_wstring(static_cast<int>(fps + 0.5)) +
            L" listo=" + std::wstring(state->crtLayer && state->crtLayer->ready() ? L"1" : L"0") +
            L" frame=" + std::wstring(state->crtLayer && state->crtLayer->hasFrame() ? L"1" : L"0") +
            L" attached=" + std::wstring(state->crtLayer && state->crtLayer->attached() ? L"1" : L"0") +
            L" salida=" + std::to_wstring(state->crtLayer ? state->crtLayer->outputWidth() : 0) +
            L"x" + std::to_wstring(state->crtLayer ? state->crtLayer->outputHeight() : 0) +
            L" brilloNP2=" + std::to_wstring(state->crtLayer ? state->crtLayer->sourceBrightness() : -1) +
            L" brilloSalida=" + std::to_wstring(state->crtLayer ? state->crtLayer->outputBrightness() : -1) +
            L" fullscreen=" + std::wstring(state->fullscreen ? L"1" : L"0"));
    }

    wchar_t json[256] = {};
    swprintf_s(json,
        L"{\"type\":\"telemetry\",\"running\":%s,\"fps\":%.1f,\"cpu\":%.1f,\"ram\":%.1f}",
        BoolJson(running).c_str(), fps, cpu, ramMB);
    PostToOverlay(state, json);
}

// ---------------------------------------------------------------------------
// Save State · NP2kai
// NP2kai mantiene 10 ranuras nativas (.S00–.S09) junto al INI (o al exe) y las
// escribe/lee con WM_COMMAND IDM_FLAGSAVE / IDM_FLAGLOAD. El host y el frontend
// leen exactamente los mismos archivos, así que las dos interfaces muestran lo
// mismo: un guardado hecho desde el menú de NP2kai, desde el frontend o desde
// el overlay aparece en las tres partes.
// ---------------------------------------------------------------------------

struct SaveStateSlot {
    bool occupied = false;
    unsigned long long bytes = 0;
    unsigned long long modified = 0;  // segundos UNIX
};

bool EmulatorRunning(AppState* state) {
    return state && state->emulatorProcess.hProcess &&
           WaitForSingleObject(state->emulatorProcess.hProcess, 0) == WAIT_TIMEOUT;
}

// Con /parenthwnd la ventana principal de NP2kai es el hijo del viewport.
HWND FindEmulatorMainWindow(AppState* state) {
    if (!state || !state->viewport || !state->emulatorProcess.dwProcessId) return nullptr;
    HWND fallback = nullptr;
    for (HWND child = GetWindow(state->viewport, GW_CHILD);
         child; child = GetWindow(child, GW_HWNDNEXT)) {
        DWORD ownerPid = 0;
        if (!IsWindow(child) || !GetWindowThreadProcessId(child, &ownerPid) ||
            ownerPid != state->emulatorProcess.dwProcessId) continue;
        wchar_t className[64] = {};
        GetClassNameW(child, className, 64);
        if (wcscmp(className, L"NP2-MainWindow") == 0) return child;
        if (!fallback) fallback = child;
    }
    return fallback;
}

// NP2kai arma el nombre con getstatfilename(): el INI si se lanzó con -i, si no
// el propio ejecutable; en ambos casos se sustituye la extensión por .S%02d.
std::filesystem::path SaveStateBase(AppState* state) {
    if (!state) return {};
    std::filesystem::path base;
    if (!state->emulatorIni.empty()) {
        base = state->emulatorIni;
    } else {
        wchar_t buffer[MAX_PATH] = {};
        DWORD size = MAX_PATH;
        if (state->emulatorProcess.hProcess &&
            QueryFullProcessImageNameW(state->emulatorProcess.hProcess, 0, buffer, &size) &&
            size > 0 && size < MAX_PATH) {
            base = buffer;
        } else if (!state->emulatorExe.empty()) {
            base = state->emulatorExe;
        } else {
            return {};
        }
    }
    base.replace_extension();
    return base;
}

std::filesystem::path SaveStateSlotFile(const std::filesystem::path& base, int slot) {
    wchar_t suffix[16] = {};
    swprintf_s(suffix, L".S%02d", slot);
    std::filesystem::path file = base;
    file += suffix;
    return file;
}

bool ReadSaveStateSlot(const std::filesystem::path& file, SaveStateSlot* slot) {
    if (!slot) return false;
    WIN32_FILE_ATTRIBUTE_DATA data{};
    if (!GetFileAttributesExW(file.c_str(), GetFileExInfoStandard, &data)) return false;
    slot->occupied = true;
    slot->bytes = (static_cast<unsigned long long>(data.nFileSizeHigh) << 32) |
                  data.nFileSizeLow;
    const unsigned long long stamp =
        (static_cast<unsigned long long>(data.ftLastWriteTime.dwHighDateTime) << 32) |
        data.ftLastWriteTime.dwLowDateTime;
    constexpr unsigned long long kUnixEpoch = 116444736000000000ULL;
    slot->modified = stamp > kUnixEpoch ? (stamp - kUnixEpoch) / 10000000ULL : 0;
    return true;
}

// Firma de los 10 archivos: cambia cuando NP2kai guarda y permite re-publicar
// el estado solo cuando algo cambió, sin inundar al WebView2.
std::wstring SaveStateSignature(AppState* state) {
    const std::filesystem::path base = SaveStateBase(state);
    std::wstring signature = base.wstring();
    for (int i = 0; i < kSaveStateSlots; ++i) {
        SaveStateSlot slot;
        if (!base.empty()) ReadSaveStateSlot(SaveStateSlotFile(base, i), &slot);
        signature += L"|" + std::to_wstring(slot.occupied ? 1 : 0) + L":" +
                     std::to_wstring(slot.modified) + L":" + std::to_wstring(slot.bytes);
    }
    return signature;
}

void PushSaveState(AppState* state) {
    if (!state || !state->webview) return;
    const std::filesystem::path base = SaveStateBase(state);
    std::wstring json = L"{\"type\":\"savestate\",\"running\":" +
                        BoolJson(EmulatorRunning(state)) + L",\"slots\":[";
    for (int i = 0; i < kSaveStateSlots; ++i) {
        SaveStateSlot slot;
        if (!base.empty()) ReadSaveStateSlot(SaveStateSlotFile(base, i), &slot);
        if (i) json += L",";
        json += L"{\"slot\":" + std::to_wstring(i) +
                L",\"exists\":" + BoolJson(slot.occupied) +
                L",\"modified\":" + std::to_wstring(slot.modified) +
                L",\"bytes\":" + std::to_wstring(slot.bytes) + L"}";
    }
    json += L"]}";
    state->saveStateSignature = SaveStateSignature(state);
    PostToOverlay(state, json);
}

void PollSaveState(AppState* state) {
    if (!state || !state->webview) return;
    if (SaveStateSignature(state) == state->saveStateSignature) return;
    PushSaveState(state);
    Log(L"Ranuras de Save State actualizadas desde NP2kai.");
}

void ApplySaveStateMessage(AppState* state, const std::wstring& body) {
    if (!state) return;

    std::wstring action;
    int slot = -1;
    size_t position = 0;
    while (position < body.size()) {
        const size_t end = body.find(L'|', position);
        const std::wstring token = body.substr(
            position, end == std::wstring::npos ? std::wstring::npos : end - position);
        const size_t equals = token.find(L'=');
        if (equals != std::wstring::npos) {
            const std::wstring key = token.substr(0, equals);
            const std::wstring value = token.substr(equals + 1);
            if (key == L"action") action = value;
            else if (key == L"slot") slot = _wtoi(value.c_str());
        }
        if (end == std::wstring::npos) break;
        position = end + 1;
    }

    auto reply = [state](bool ok, const std::wstring& message) {
        wchar_t json[512] = {};
        swprintf_s(json, L"{\"type\":\"savestate-result\",\"ok\":%s,\"message\":\"%s\"}",
                   BoolJson(ok).c_str(), message.c_str());
        PostToOverlay(state, json);
    };

    if (action != L"save" && action != L"load") {
        reply(false, L"Acción no válida.");
        return;
    }
    if (slot < 0 || slot >= kSaveStateSlots) {
        reply(false, L"La ranura debe estar entre 0 y 9.");
        return;
    }
    const std::filesystem::path base = SaveStateBase(state);
    if (base.empty()) {
        reply(false, L"Configura primero la ruta de NP2kai.");
        return;
    }
    SaveStateSlot info;
    if (action == L"load" && !ReadSaveStateSlot(SaveStateSlotFile(base, slot), &info)) {
        reply(false, L"La ranura " + std::to_wstring(slot) + L" está vacía.");
        return;
    }
    const HWND main = FindEmulatorMainWindow(state);
    if (!main) {
        reply(false, L"NP2kai no está en ejecución.");
        return;
    }
    const UINT command =
        (action == L"save" ? kNp2CommandStateSave0 : kNp2CommandStateLoad0) +
        static_cast<UINT>(slot);
    if (!PostMessageW(main, WM_COMMAND, MAKEWPARAM(command, 0), 0)) {
        reply(false, L"No se pudo enviar el comando a NP2kai.");
        return;
    }
    Log(L"Save State " + action + L" ranura " + std::to_wstring(slot) +
        L" enviado a NP2kai (comando " + std::to_wstring(command) + L").");
    reply(true, action == L"save"
        ? L"Guardando en la ranura " + std::to_wstring(slot) + L"…"
        : L"Cargando la ranura " + std::to_wstring(slot) + L"…");
    // NP2kai escribe el archivo al procesar el mensaje: el sondeo de un segundo
    // publica la ranura ya ocupada sin bloquear el hilo del contenedor.
    PollSaveState(state);
}

// El perfil que lee NP2kai solo transporta volumen: los filtros CRT viven en
// el contenedor. `enabled:false` evita que el emulador aplique su propio shader
// y el contenedor reciba una imagen ya filtrada.
void WriteEmulatorControlFile(AppState* state) {
    if (!state || state->controlFile.empty()) return;

    char json[256] = {};
    sprintf_s(json, "{\"enabled\":false,\"volume\":%d,\"muted\":%s}",
              state->muted ? 0 : state->volume,
              state->muted ? "true" : "false");

    std::filesystem::path temporary = state->controlFile;
    temporary += L".tmp";
    {
        std::ofstream file(temporary, std::ios::binary | std::ios::trunc);
        if (!file) {
            Log(L"No se pudo escribir el archivo de control de NP2kai.");
            return;
        }
        file.write(json, static_cast<std::streamsize>(strlen(json)));
        if (!file.good()) {
            Log(L"No se pudo escribir el archivo de control de NP2kai.");
            return;
        }
    }
    if (!MoveFileExW(temporary.c_str(), state->controlFile.c_str(),
                     MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
        Log(L"No se pudo reemplazar el archivo de control de NP2kai. GetLastError=" +
            std::to_wstring(GetLastError()));
    }
}

void PrepareEmulatorControlFile(AppState* state) {
    if (!state) return;
    std::error_code ec;
    const auto directory = LocalAppDataDir() / L"GamingOverlayHost";
    std::filesystem::create_directories(directory, ec);
    if (ec) {
        Log(L"No se pudo crear la carpeta de control de NP2kai.");
        return;
    }
    state->controlFile = directory / L"np2-control.json";
    SetEnvironmentVariableW(L"NP2KAI_CRT_CONTROL_FILE", state->controlFile.c_str());
    WriteEmulatorControlFile(state);
}

void ApplyCrtMessage(AppState* state, const std::wstring& body) {
    if (!state) return;

    CrtSettings settings = state->crtSettings;
    size_t position = 0;
    while (position < body.size()) {
        const size_t end = body.find(L'|', position);
        const std::wstring token = body.substr(
            position, end == std::wstring::npos ? std::wstring::npos : end - position);
        const size_t equals = token.find(L'=');
        if (equals != std::wstring::npos) {
            const std::wstring key = token.substr(0, equals);
            const std::wstring value = token.substr(equals + 1);
            const bool flag = value == L"1" || value == L"true";
            const int number = _wtoi(value.c_str());
            if (key == L"enabled") settings.enabled = flag;
            else if (key == L"scanEnabled") settings.scanEnabled = flag;
            else if (key == L"scan") settings.scan = number;
            else if (key == L"maskEnabled") settings.maskEnabled = flag;
            else if (key == L"mask") settings.mask = number;
            else if (key == L"vignetteEnabled") settings.vignetteEnabled = flag;
            else if (key == L"vignette") settings.vignette = number;
            else if (key == L"glowEnabled") settings.glowEnabled = flag;
            else if (key == L"glow") settings.glow = number;
            else if (key == L"curvatureEnabled") settings.curvatureEnabled = flag;
            else if (key == L"curvature") settings.curvature = number;
            else if (key == L"brightness") settings.brightness = number;
            else if (key == L"contrast") settings.contrast = number;
        }
        if (end == std::wstring::npos) break;
        position = end + 1;
    }

    // Exclusión mutua también en el host: activar el CRT principal apaga
    // cualquier shader de Shader Plus, aunque el panel no lo hubiera enviado.
    if (settings.enabled) settings.mode = 0;
    state->crtSettings = settings;
    if (state->crtLayer) state->crtLayer->SetSettings(settings);
    Log(L"Ajustes CRT recibidos del overlay: scan=" + std::to_wstring(settings.scan) +
        L" mask=" + std::to_wstring(settings.mask) +
        L" glow=" + std::to_wstring(settings.glow) +
        L" brightness=" + std::to_wstring(settings.brightness) +
        L" contrast=" + std::to_wstring(settings.contrast) +
        L" modo=" + std::to_wstring(settings.mode) + L".");
}

// --- CRT publicado por el frontend (crt_control.json) ----------------------
// El frontend no habla con el overlay: escribe un JSON plano con brillo,
// contraste, scanlines, mascara, vinneta, glow y curvatura. Antes lo leia
// NP2kai; dentro del contenedor NP2kai ya no aplica shader, asi que lo lee el
// contenedor y lo vuelca en su propia capa CRT (mismas escalas 0..100).

bool JsonFlatValue(const std::string& text, const char* key, std::string& value) {
    const std::string needle = "\"" + std::string(key) + "\"";
    size_t position = text.find(needle);
    while (position != std::string::npos) {
        size_t cursor = position + needle.size();
        while (cursor < text.size() && std::isspace(static_cast<unsigned char>(text[cursor]))) ++cursor;
        if (cursor < text.size() && text[cursor] == ':') {
            ++cursor;
            while (cursor < text.size() && std::isspace(static_cast<unsigned char>(text[cursor]))) ++cursor;
            size_t end = cursor;
            while (end < text.size() && text[end] != ',' && text[end] != '}' &&
                   text[end] != '\n' && text[end] != '\r') {
                ++end;
            }
            value = text.substr(cursor, end - cursor);
            while (!value.empty() && std::isspace(static_cast<unsigned char>(value.back()))) {
                value.pop_back();
            }
            return !value.empty();
        }
        position = text.find(needle, position + needle.size());
    }
    return false;
}

bool JsonFlatBool(const std::string& text, const char* key, bool& out) {
    std::string value;
    if (!JsonFlatValue(text, key, value)) return false;
    out = value == "true" || value == "1";
    return true;
}

bool JsonFlatInt(const std::string& text, const char* key, int& out) {
    std::string value;
    if (!JsonFlatValue(text, key, value)) return false;
    const std::wstring wide(value.begin(), value.end());
    wchar_t* end = nullptr;
    const long parsed = std::wcstol(wide.c_str(), &end, 10);
    if (!end || *end != L'\0') return false;
    out = static_cast<int>(parsed);
    return true;
}

bool FrontendCrtStamp(const std::filesystem::path& path, ULONGLONG& stamp) {
    std::error_code ec;
    const auto size = std::filesystem::file_size(path, ec);
    if (ec) return false;
    const auto writeTime = std::filesystem::last_write_time(path, ec);
    if (ec) return false;
    stamp = static_cast<ULONGLONG>(writeTime.time_since_epoch().count()) ^
        (static_cast<ULONGLONG>(size) * 0x9E3779B1ULL);
    return true;
}

std::string ReadTextFile(const std::filesystem::path& path) {
    std::ifstream file(path, std::ios::binary);
    if (!file) return {};
    return std::string(std::istreambuf_iterator<char>(file),
                       std::istreambuf_iterator<char>());
}

bool ApplyFrontendCrtFile(AppState* state, bool initial) {
    if (!state || state->frontendCrtFile.empty()) return false;
    const std::string text = ReadTextFile(state->frontendCrtFile);
    if (text.empty()) return false;

    CrtSettings settings = state->crtSettings;
    bool flag = false;
    int number = 0;

    if (JsonFlatBool(text, "enabled", flag)) {
        // Exclusión mutua: si el frontend vuelve a encender el CRT principal,
        // Shader Plus se apaga (mismo criterio que en el panel del overlay).
        if (!initial && flag && !state->frontendCrtEnabled && settings.mode != 0) {
            settings.mode = 0;
        }
        settings.enabled = flag;
        state->frontendCrtEnabled = flag;
    }
    if (JsonFlatBool(text, "scanEnabled", flag)) settings.scanEnabled = flag;
    if (JsonFlatInt(text, "scan", number)) settings.scan = std::clamp(number, 0, 100);
    if (JsonFlatBool(text, "maskEnabled", flag)) settings.maskEnabled = flag;
    if (JsonFlatInt(text, "mask", number)) settings.mask = std::clamp(number, 0, 100);
    if (JsonFlatBool(text, "vignetteEnabled", flag)) settings.vignetteEnabled = flag;
    if (JsonFlatInt(text, "vignette", number)) settings.vignette = std::clamp(number, 0, 100);
    if (JsonFlatBool(text, "glowEnabled", flag)) settings.glowEnabled = flag;
    if (JsonFlatInt(text, "glow", number)) settings.glow = std::clamp(number, 0, 100);
    if (JsonFlatBool(text, "curvatureEnabled", flag)) settings.curvatureEnabled = flag;
    if (JsonFlatInt(text, "curvature", number)) settings.curvature = std::clamp(number, 0, 100);
    if (JsonFlatInt(text, "brightness", number)) settings.brightness = std::clamp(number, 0, 200);
    if (JsonFlatInt(text, "contrast", number)) settings.contrast = std::clamp(number, 0, 200);

    state->crtSettings = settings;
    if (state->crtLayer) state->crtLayer->SetSettings(settings);

    bool audioChanged = false;
    if (JsonFlatInt(text, "volume", number)) {
        number = std::clamp(number, 0, 100);
        if (number != state->frontendCrtVolume) {
            state->frontendCrtVolume = number;
            state->volume = number;
            audioChanged = true;
        }
    }
    if (JsonFlatBool(text, "muted", flag) && flag != state->frontendCrtMuted) {
        state->frontendCrtMuted = flag;
        state->muted = flag;
        audioChanged = true;
    }
    if (audioChanged) {
        WriteEmulatorControlFile(state);
        PushAudioState(state);
    }

    // Un deslizador genera muchos avisos por segundo: no inundar el registro.
    const ULONGLONG now = GetTickCount64();
    if (initial || now - state->frontendCrtLogTick >= 500) {
        state->frontendCrtLogTick = now;
        Log(std::wstring(initial ? L"CRT del frontend aplicado: CRT=" : L"CRT del frontend actualizado: CRT=") +
            (settings.enabled ? L"on" : L"off") +
            L" brillo=" + std::to_wstring(settings.brightness) +
            L" contraste=" + std::to_wstring(settings.contrast) +
            L" scan=" + std::to_wstring(settings.scan) +
            L" m\u00e1scara=" + std::to_wstring(settings.mask) +
            L" vi\u00f1eta=" + std::to_wstring(settings.vignette) +
            L" glow=" + std::to_wstring(settings.glow) +
            L" curvatura=" + std::to_wstring(settings.curvature) + L".");
        // El panel también muestra estos valores (sin reenviarlos: no hay eco).
        PushCrtState(state);
    }
    return true;
}

void PollFrontendCrt(AppState* state) {
    if (!state || state->frontendCrtFile.empty()) return;
    ULONGLONG stamp = 0;
    if (!FrontendCrtStamp(state->frontendCrtFile, stamp)) return;
    if (state->frontendCrtLoaded && stamp == state->frontendCrtStamp) return;
    state->frontendCrtStamp = stamp;
    const bool initial = !state->frontendCrtLoaded;
    state->frontendCrtLoaded = true;
    ApplyFrontendCrtFile(state, initial);
}


void PushShaderPlusState(AppState* state) {
    if (!state) return;
    const CrtSettings& s = state->crtSettings;
    wchar_t json[1024] = {};
    swprintf_s(json,
        L"{\"type\":\"shaderplus\",\"profile\":{\"mode\":%d,"
        L"\"bdSignal\":%d,\"bdDither\":%d,\"bdRainbow\":%d,\"bdRegion\":%d,\"bdTemp\":%d,"
        L"\"rtMaskType\":%d,\"rtMask\":%d,\"rtCurved\":%s,\"rtCurvature\":%d,"
        L"\"rtSignal\":%d,\"rtRegion\":%d,\"rtTemp\":%d,\"rtScan\":%d,\"rtGlow\":%d,"
        L"\"rtVignette\":%d,\"rtTextAuto\":%d,\"rtTextZone\":%s,\"rtTextShow\":%s,"
        L"\"rtZoneX\":%d,\"rtZoneY\":%d,\"rtZoneW\":%d,\"rtZoneH\":%d,"
        L"\"compare\":%d,\"pixelExact\":%s}}",
        s.mode,
        s.bdSignal, s.bdDither, s.bdRainbow, s.bdRegion, s.bdTemp,
        s.rtMaskType, s.rtMask, BoolJson(s.rtCurved).c_str(), s.rtCurvature,
        s.rtSignal, s.rtRegion, s.rtTemp, s.rtScan, s.rtGlow,
        s.rtVignette, s.rtTextAuto, BoolJson(s.rtTextZone).c_str(),
        BoolJson(s.rtTextShow).c_str(),
        s.rtZoneX, s.rtZoneY, s.rtZoneW, s.rtZoneH,
        s.compare, BoolJson(s.pixelExact).c_str());
    PostToOverlay(state, json);
}

void ApplyShaderPlusMessage(AppState* state, const std::wstring& body) {
    if (!state) return;

    CrtSettings settings = state->crtSettings;
    size_t position = 0;
    while (position < body.size()) {
        const size_t end = body.find(L'|', position);
        const std::wstring token = body.substr(
            position, end == std::wstring::npos ? std::wstring::npos : end - position);
        const size_t equals = token.find(L'=');
        if (equals != std::wstring::npos) {
            const std::wstring key = token.substr(0, equals);
            const std::wstring value = token.substr(equals + 1);
            const bool flag = value == L"1" || value == L"true";
            const int number = _wtoi(value.c_str());
            if (key == L"mode") settings.mode = std::clamp(number, 0, 2);
            else if (key == L"bdSignal") settings.bdSignal = number;
            else if (key == L"bdDither") settings.bdDither = number;
            else if (key == L"bdRainbow") settings.bdRainbow = number;
            else if (key == L"bdRegion") settings.bdRegion = number;
            else if (key == L"bdTemp") settings.bdTemp = number;
            else if (key == L"rtMaskType") settings.rtMaskType = number;
            else if (key == L"rtMask") settings.rtMask = number;
            else if (key == L"rtCurved") settings.rtCurved = flag;
            else if (key == L"rtCurvature") settings.rtCurvature = number;
            else if (key == L"rtSignal") settings.rtSignal = number;
            else if (key == L"rtRegion") settings.rtRegion = number;
            else if (key == L"rtTemp") settings.rtTemp = number;
            else if (key == L"rtScan") settings.rtScan = number;
            else if (key == L"rtGlow") settings.rtGlow = number;
            else if (key == L"rtVignette") settings.rtVignette = number;
            else if (key == L"rtTextAuto") settings.rtTextAuto = number;
            else if (key == L"rtTextZone") settings.rtTextZone = flag;
            else if (key == L"rtTextShow") settings.rtTextShow = flag;
            else if (key == L"rtZoneX") settings.rtZoneX = number;
            else if (key == L"rtZoneY") settings.rtZoneY = number;
            else if (key == L"rtZoneW") settings.rtZoneW = number;
            else if (key == L"rtZoneH") settings.rtZoneH = number;
            else if (key == L"compare") settings.compare = number;
            else if (key == L"pixelExact") settings.pixelExact = flag;
        }
        if (end == std::wstring::npos) break;
        position = end + 1;
    }

    // Exclusión mutua también en el host: un shader de Shader Plus apaga el
    // CRT principal. Al volver a mode=0 el CRT recupera su interruptor.
    if (settings.mode != 0) settings.enabled = false;
    state->crtSettings = settings;
    if (state->crtLayer) state->crtLayer->SetSettings(settings);
    Log(L"Shader Plus recibido del overlay: mode=" + std::to_wstring(settings.mode) +
        L" señal=" + std::to_wstring(settings.mode == 1 ? settings.bdSignal : settings.rtSignal) +
        L" dither=" + std::to_wstring(settings.bdDither) +
        L" arcoíris=" + std::to_wstring(settings.bdRainbow) +
        L" máscara=" + std::to_wstring(settings.rtMask) +
        L" textoAuto=" + std::to_wstring(settings.rtTextAuto) + L".");
}

void ApplyAudioMessage(AppState* state, const std::wstring& body) {
    if (!state) return;

    size_t position = 0;
    while (position < body.size()) {
        const size_t end = body.find(L'|', position);
        const std::wstring token = body.substr(
            position, end == std::wstring::npos ? std::wstring::npos : end - position);
        const size_t equals = token.find(L'=');
        if (equals != std::wstring::npos) {
            const std::wstring key = token.substr(0, equals);
            const std::wstring value = token.substr(equals + 1);
            if (key == L"volume") {
                state->volume = std::clamp(_wtoi(value.c_str()), 0, 100);
            } else if (key == L"muted") {
                state->muted = value == L"1" || value == L"true";
            }
        }
        if (end == std::wstring::npos) break;
        position = end + 1;
    }

    WriteEmulatorControlFile(state);
    PushAudioState(state);
}

void SetOverlayVisible(AppState* state, bool visible) {
    if (state && state->controller) state->controller->put_IsVisible(visible ? TRUE : FALSE);
}

bool InitializeComposition(AppState* state) {
    if (!state || !state->hwnd) return false;

    HRESULT hr = DCompositionCreateDevice2(nullptr, IID_PPV_ARGS(&state->dcompDevice));
    if (FAILED(hr)) {
        Log(L"DCompositionCreateDevice2 falló. HRESULT=" +
            std::to_wstring(static_cast<long>(hr)));
        return false;
    }

    hr = state->dcompDevice->CreateTargetForHwnd(
        state->hwnd, TRUE, &state->dcompTarget);
    if (SUCCEEDED(hr)) {
        hr = state->dcompDevice->CreateVisual(&state->dcompRootVisual);
    }
    if (SUCCEEDED(hr)) {
        hr = state->dcompDevice->CreateVisual(&state->dcompWebViewVisual);
    }
    if (SUCCEEDED(hr)) {
        hr = state->dcompRootVisual->AddVisual(
            state->dcompWebViewVisual.Get(), TRUE, nullptr);
    }
    if (SUCCEEDED(hr)) {
        hr = state->dcompTarget->SetRoot(state->dcompRootVisual.Get());
    }
    if (SUCCEEDED(hr)) {
        hr = state->dcompDevice->Commit();
    }

    if (FAILED(hr)) {
        Log(L"No se pudo crear el árbol DirectComposition. HRESULT=" +
            std::to_wstring(static_cast<long>(hr)));
        state->dcompWebViewVisual.Reset();
        state->dcompRootVisual.Reset();
        state->dcompTarget.Reset();
        state->dcompDevice.Reset();
        return false;
    }

    Log(L"Árbol DirectComposition creado sobre la ventana contenedora.");
    return true;
}

bool InitializeCrtLayer(AppState* state) {
    if (!state || !state->hwnd || !state->dcompDevice || !state->dcompRootVisual) {
        return false;
    }

    auto layer = std::make_unique<CrtLayer>();
    if (!layer->Initialize(state->hwnd,
                           state->dcompDevice.Get(),
                           state->dcompRootVisual.Get(),
                           state->dcompWebViewVisual.Get(),
                           &Log)) {
        Log(L"La capa CRT no estará disponible; se muestra el fotograma del emulador sin filtrar.");
        return false;
    }

    // Conserva lo que ya se importó de crt_control.json (frontend) o del panel.
    layer->SetSettings(state->crtSettings);
    state->crtLayer = std::move(layer);
    return true;
}

void HideOverlay(AppState* state) {
    SetOverlayVisible(state, false);
}

void ShowContainer(AppState* state) {
    if (!state || state->containerShown || !IsWindow(state->hwnd)) return;
    state->containerShown = true;
    ShowWindow(state->hwnd, SW_SHOW);
    UpdateWindow(state->hwnd);
}

void PollEmulatorState(AppState* state) {
    if (!state || state->closing || !state->hwnd) return;
    state->stateEligible = false;

    NP2OverlaySharedState snapshot{};
    if (!ReadOverlayState(state, snapshot)) return;

    if (snapshot.process_id) {
        state->emulatorPid = snapshot.process_id;
        state->emulatorSeen = true;
    }

    if (state->emulatorSeen && !IsProcessRunning(state->emulatorPid)) {
        Log(L"El proceso del emulador ha terminado; cerrando el overlay.");
        PostMessageW(state->hwnd, WM_CLOSE, 0, 0);
        return;
    }

    if (snapshot.presentation_mode == NP2_OVERLAY_MODE_STOPPED) {
        Log(L"NP2kai ha publicado STOPPED; cerrando el overlay.");
        PostMessageW(state->hwnd, WM_CLOSE, 0, 0);
        return;
    }

    if (snapshot.renderer != NP2_OVERLAY_RENDERER_D3D9 ||
        snapshot.process_id == 0 || snapshot.window_handle == 0) {
        HideOverlay(state);
        return;
    }

    HWND emulator = reinterpret_cast<HWND>(
        static_cast<uintptr_t>(snapshot.window_handle));
    DWORD ownerPid = 0;
    if (!IsWindow(emulator) || !GetWindowThreadProcessId(emulator, &ownerPid) ||
        ownerPid != snapshot.process_id) {
        HideOverlay(state);
        return;
    }

    state->emulatorHwnd = emulator;
    const bool eligible =
        snapshot.presentation_mode == NP2_OVERLAY_MODE_BORDERLESS ||
        snapshot.presentation_mode == NP2_OVERLAY_MODE_EXCLUSIVE;
    if (!eligible || IsIconic(emulator)) {
        HideOverlay(state);
        return;
    }

    // Al hacer Alt+Tab, el overlay desaparece junto con el juego y no queda
    // flotando sobre el escritorio. Se reactiva al volver al emulador.
    const HWND foreground = GetForegroundWindow();
    if (foreground != emulator && foreground != state->hwnd) {
        HideOverlay(state);
        return;
    }

    state->stateEligible = true;
    if (!state->overlayUserVisible) {
        HideOverlay(state);
        return;
    }

    if (!IsWindowVisible(state->hwnd)) {
        ShowWindow(state->hwnd, SW_SHOWNOACTIVATE);
    }
    if (state->fullscreen) {
        // En fullscreen el contenedor conserva el monitor completo. No seguir
        // el tamaño temporal del HWND hijo: NP2kai puede cambiarlo durante
        // cambios de foco/modo y eso no debe encoger el contenedor.
        SetWindowPos(state->hwnd, HWND_TOPMOST, 0, 0, 0, 0,
                     SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW);
    } else if (GetParent(emulator) != state->viewport) {
        // Ventana externa (overlay clasico): el contenedor se coloca encima del
        // emulador. En modo contenedor el emulador ya es hijo del viewport y su
        // rectangulo viene en coordenadas de pantalla dentro de este host:
        // aplicarlo encogeria el contenedor en cada sondeo hasta dejarlo en una
        // barra y haria fallar el centrado con GetLastError=0.
        RECT bounds{};
        GetWindowRect(emulator, &bounds);
        SetWindowPos(state->hwnd, HWND_TOPMOST,
                     bounds.left, bounds.top,
                     bounds.right - bounds.left, bounds.bottom - bounds.top,
                     SWP_NOACTIVATE | SWP_SHOWWINDOW);
    }
}

void EnableDpiAwareness() {
    // SetProcessDpiAwarenessContext existe desde Windows 10 1703. Se carga de forma
    // dinamica para que el binario siga arrancando en sistemas anteriores.
    using SetProcessDpiAwarenessContextFn = BOOL(WINAPI*)(DPI_AWARENESS_CONTEXT);
    if (HMODULE user32 = GetModuleHandleW(L"user32.dll")) {
        auto setContext = reinterpret_cast<SetProcessDpiAwarenessContextFn>(
            GetProcAddress(user32, "SetProcessDpiAwarenessContext"));
        if (setContext) {
            if (setContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2)) {
                return;
            }
        }
    }
    SetProcessDPIAware();
}

// Justo después de entrar/salir de pantalla completa NP2kai está restaurando
// su propio tamaño y marco. Tocar su geometría en ese instante lo deja a un
// tamaño que no es el nativo (626x363 en vez de 642x402) y su cadena D3D9 se
// queda en negro. Se espera a que asiente antes de re-imponer el contrato.
bool WithinChildResizeGrace(AppState* state) {
    return state != nullptr && state->resizeGraceTick != 0 &&
           GetTickCount() - state->resizeGraceTick < 1000;
}

void LockEmulatorChildResize(HWND emulator, bool preserveClientArea, AppState* state) {
    if (!IsWindow(emulator)) return;
    if (WithinChildResizeGrace(state)) return;

    // The embedded emulator owns its native content dimensions but not its
    // frame: inside the container it must be a bare rendering surface. NP2kai
    // re-applies WS_CAPTION from np2class_windowtype() and WS_SYSMENU from the
    // D3D9 mode switch, so the host re-imposes the contract on every poll.
    // Otherwise the child paints a title bar and its minimize/close buttons
    // shrink or minimize the emulator from inside the game area.
    LONG_PTR style = GetWindowLongPtrW(emulator, GWL_STYLE);
    const LONG_PTR frameBits = static_cast<LONG_PTR>(WS_CAPTION) |
                               static_cast<LONG_PTR>(WS_THICKFRAME) |
                               static_cast<LONG_PTR>(WS_SYSMENU) |
                               static_cast<LONG_PTR>(WS_MINIMIZEBOX) |
                               static_cast<LONG_PTR>(WS_MAXIMIZEBOX) |
                               static_cast<LONG_PTR>(WS_POPUP);
    const LONG_PTR lockedStyle = (style & ~frameBits) |
                                 static_cast<LONG_PTR>(WS_CHILD) |
                                 static_cast<LONG_PTR>(WS_VISIBLE) |
                                 static_cast<LONG_PTR>(WS_CLIPSIBLINGS);
    if (lockedStyle != style) {
        RECT windowRect{};
        RECT clientRect{};
        const bool measured = GetWindowRect(emulator, &windowRect) != FALSE &&
                              GetClientRect(emulator, &clientRect) != FALSE;
        const int clientWidth = clientRect.right - clientRect.left;
        const int clientHeight = clientRect.bottom - clientRect.top;
        const bool hadFrame =
            (style & static_cast<LONG_PTR>(WS_CAPTION | WS_THICKFRAME)) != 0;

        SetLastError(ERROR_SUCCESS);
        const LONG_PTR previous = SetWindowLongPtrW(emulator, GWL_STYLE, lockedStyle);
        if (previous == 0 && GetLastError() != ERROR_SUCCESS) {
            Log(L"No se pudo retirar el marco de NP2kai. GetLastError=" +
                std::to_wstring(GetLastError()));
            return;
        }

        // Un solo SetWindowPos con FRAMECHANGED y el tamaño definitivo: el HWND
        // recibe como mucho un WM_SIZE con el cliente ya correcto. Antes eran
        // dos (el cliente crecía al retirar el marco y luego se corregía el
        // tamaño), y esa doble redimensión es la que descuadra a NP2kai al
        // volver de pantalla completa.
        UINT flags = SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED;
        int targetWidth = 0;
        int targetHeight = 0;
        if (preserveClientArea && measured && hadFrame &&
            clientWidth > 0 && clientHeight > 0) {
            const int outerWidth = windowRect.right - windowRect.left;
            const int outerHeight = windowRect.bottom - windowRect.top;
            const bool outerIsNative =
                state != nullptr && state->fittedChildWidth > 0 &&
                outerWidth == state->fittedChildWidth &&
                outerHeight == state->fittedChildHeight;
            if (outerIsNative) {
                // NP2 reaplicó el marco sobre la ventana ya del tamaño nativo
                // (caso típico al volver de pantalla completa): con retirar el
                // marco el cliente vuelve solo al nativo. Redimensionar aquí al
                // cliente medido (626x363) encogería el emulador y apagaría su
                // D3D9.
                Log(L"Marco de NP2kai retirado; se conserva el tamaño nativo de la ventana: " +
                    std::to_wstring(outerWidth) + L"x" + std::to_wstring(outerHeight) + L".");
            } else {
                targetWidth = clientWidth;
                targetHeight = clientHeight;
            }
        }
        if (targetWidth <= 0) flags |= SWP_NOSIZE;
        if (!SetWindowPos(emulator, nullptr, 0, 0, targetWidth, targetHeight, flags)) {
            Log(L"No se pudo ajustar la ventana de NP2kai. GetLastError=" +
                std::to_wstring(GetLastError()));
            return;
        }
        if (targetWidth > 0) {
            Log(L"\303\201rea cliente nativa de NP2kai conservada: " +
                std::to_wstring(targetWidth) + L"x" + std::to_wstring(targetHeight) + L".");
        }
    }
}

bool CenterChildInViewport(HWND viewport, HWND child) {
    if (!IsWindow(viewport) || !IsWindow(child)) return false;

    RECT client{};
    RECT window{};
    if (!GetClientRect(viewport, &client) || !GetWindowRect(child, &window)) {
        Log(L"Centro: no se pudieron leer los rectángulos. GetLastError=" +
            std::to_wstring(GetLastError()));
        return false;
    }

    POINT corners[2] = {
        { window.left, window.top },
        { window.right, window.bottom }
    };
    SetLastError(ERROR_SUCCESS);
    if (!MapWindowPoints(HWND_DESKTOP, viewport, corners, 2) &&
        GetLastError() != ERROR_SUCCESS) {
        Log(L"Centro: MapWindowPoints falló. GetLastError=" +
            std::to_wstring(GetLastError()));
        return false;
    }

    const int childWidth = corners[1].x - corners[0].x;
    const int childHeight = corners[1].y - corners[0].y;
    const int viewportWidth = client.right - client.left;
    const int viewportHeight = client.bottom - client.top;
    if (childWidth <= 0 || childHeight <= 0 || viewportWidth <= 0 || viewportHeight <= 0) {
        Log(L"Centro: dimensiones no válidas. hijo=" + std::to_wstring(childWidth) + L"x" +
            std::to_wstring(childHeight) + L" viewport=" + std::to_wstring(viewportWidth) +
            L"x" + std::to_wstring(viewportHeight) + L" esquina=" +
            std::to_wstring(corners[0].x) + L"," + std::to_wstring(corners[0].y) + L".");
        return false;
    }

    const int x = (viewportWidth - childWidth) / 2;
    const int y = (viewportHeight - childHeight) / 2;
    if (corners[0].x != x || corners[0].y != y) {
        if (!SetWindowPos(child, nullptr, x, y, 0, 0,
                SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE)) {
            Log(L"Centro: SetWindowPos falló. GetLastError=" +
                std::to_wstring(GetLastError()) + L" destino=" +
                std::to_wstring(x) + L"," + std::to_wstring(y) + L" hijo=" +
                std::to_wstring(childWidth) + L"x" + std::to_wstring(childHeight) +
                L" viewport=" + std::to_wstring(viewportWidth) + L"x" +
                std::to_wstring(viewportHeight) + L".");
            return false;
        }

        // Moving the child exposes part of the viewport. Explicitly invalidate
        // that parent area so the old frame cannot remain as a visual trail.
        InvalidateRect(viewport, nullptr, TRUE);
    }
    return true;
}

bool ForwardMouseToWebView(AppState* state, UINT message, WPARAM wParam, LPARAM lParam);

LRESULT CALLBACK ViewportWndProc(HWND hwnd, UINT message, WPARAM wParam, LPARAM lParam) {
    if (g_state && g_state->viewport == hwnd && g_state->hwnd) {
        switch (message) {
            case WM_MOUSEMOVE:
            case WM_LBUTTONDOWN:
            case WM_LBUTTONDBLCLK:
            case WM_LBUTTONUP:
            case WM_RBUTTONDOWN:
            case WM_RBUTTONDBLCLK:
            case WM_RBUTTONUP:
            case WM_MBUTTONDOWN:
            case WM_MBUTTONDBLCLK:
            case WM_MBUTTONUP:
            case WM_XBUTTONDOWN:
            case WM_XBUTTONDBLCLK:
            case WM_XBUTTONUP:
            case WM_MOUSEWHEEL:
            case WM_MOUSEHWHEEL: {
                LPARAM hostLParam = lParam;
                if (message != WM_MOUSEWHEEL && message != WM_MOUSEHWHEEL) {
                    POINT point{
                        static_cast<short>(LOWORD(lParam)),
                        static_cast<short>(HIWORD(lParam))
                    };
                    MapWindowPoints(hwnd, g_state->hwnd, &point, 1);
                    hostLParam = MAKELPARAM(point.x, point.y);
                }
                if (ForwardMouseToWebView(g_state.get(), message, wParam, hostLParam)) {
                    return 0;
                }
                break;
            }
        }
    }
    if (message == WM_SIZE) {
        // Durante la gracia NP2kai está restaurándose: no re-imponer geometría.
        if (!WithinChildResizeGrace(g_state.get())) {
            for (HWND child = GetWindow(hwnd, GW_CHILD); child;
                 child = GetWindow(child, GW_HWNDNEXT)) {
                LockEmulatorChildResize(child, true, g_state.get());
                CenterChildInViewport(hwnd, child);
            }
        }
        return 0;
    }
    if (message == WM_ERASEBKGND) {
        RECT bounds{};
        if (!GetClientRect(hwnd, &bounds)) return 0;
        FillRect(reinterpret_cast<HDC>(wParam), &bounds,
            static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH)));
        return 1;
    }
    return DefWindowProcW(hwnd, message, wParam, lParam);
}

std::wstring QuoteWindowsArgument(const std::wstring& value) {
    std::wstring quoted = L"\"";
    size_t slashes = 0;
    for (wchar_t ch : value) {
        if (ch == L'\\') {
            ++slashes;
        } else if (ch == L'"') {
            quoted.append(slashes * 2 + 1, L'\\');
            quoted.push_back(L'"');
            slashes = 0;
        } else {
            quoted.append(slashes, L'\\');
            slashes = 0;
            quoted.push_back(ch);
        }
    }
    quoted.append(slashes * 2, L'\\');
    quoted.push_back(L'"');
    return quoted;
}
LaunchOptions ParseLaunchOptions() {
    LaunchOptions options;
    int argc = 0;
    LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    wchar_t modulePath[MAX_PATH]{};
    const DWORD length = GetModuleFileNameW(nullptr, modulePath, MAX_PATH);
    const auto base = length && length < MAX_PATH
        ? std::filesystem::path(modulePath).parent_path()
        : std::filesystem::current_path();
    options.emulator = base / kEmulatorExe;
    if (argv) {
        for (int i = 1; i < argc; ++i) {
            const std::wstring arg = argv[i];
            if ((arg == L"--emulator" || arg == L"--disk" || arg == L"--ini" ||
                 arg == L"--crt") && i + 1 < argc) {
                const std::filesystem::path value = argv[++i];
                if (arg == L"--emulator") options.emulator = value.is_absolute() ? value : base / value;
                else if (arg == L"--disk" && options.disks.size() < 4) options.disks.push_back(value.is_absolute() ? value : std::filesystem::absolute(value));
                else if (arg == L"--ini") options.ini = value.is_absolute() ? value : std::filesystem::absolute(value);
                else if (arg == L"--crt") options.crt = value.is_absolute() ? value : std::filesystem::absolute(value);
            }
        }
        LocalFree(argv);
    }
    return options;
}

HWND FindEmulatorChildWindow(AppState* state);
bool CenterEmulatorChildInViewport(AppState* state);
void LockEmulatorChildResize(HWND emulator, bool preserveClientArea, AppState* state);

bool LaunchEmulator(AppState* state, const LaunchOptions& options) {
    if (!state || !state->viewport) return false;
    const std::filesystem::path emulator = options.emulator;
    if (!std::filesystem::exists(emulator)) {
        Log(L"No se encontró el emulador: " + emulator.wstring());
        return false;
    }
    for (const auto& disk : options.disks) {
        if (!std::filesystem::exists(disk)) {
            Log(L"No se encontró el disco solicitado: " + disk.wstring());
            return false;
        }
    }
    if (!options.ini.empty() && !std::filesystem::exists(options.ini)) {
        Log(L"No se encontró el INI solicitado: " + options.ini.wstring());
        return false;
    }

    // El overlay controla el volumen del emulador a través de este archivo.
    PrepareEmulatorControlFile(state);

    std::wstring command = QuoteWindowsArgument(emulator.wstring()) + L" /parenthwnd:" +
        std::to_wstring(reinterpret_cast<uintptr_t>(state->viewport));
    for (const auto& disk : options.disks) command += L" " + QuoteWindowsArgument(disk.wstring());
    if (!options.ini.empty()) command += L" " + QuoteWindowsArgument(L"-i" + options.ini.wstring());
    STARTUPINFOW startup{};
    startup.cb = sizeof(startup);
    PROCESS_INFORMATION process{};
    const BOOL created = CreateProcessW(emulator.c_str(), command.data(), nullptr, nullptr,
        FALSE, CREATE_UNICODE_ENVIRONMENT, nullptr, emulator.parent_path().c_str(),
        &startup, &process);
    if (!created) {
        Log(L"CreateProcess NP2kai falló. GetLastError=" + std::to_wstring(GetLastError()));
        return false;
    }
    state->emulatorProcess = process;
    state->emulatorPid = process.dwProcessId;
    state->emulatorSeen = true;
    state->emulatorExe = emulator;
    state->emulatorIni = options.ini;
    Log(L"NP2kai iniciado como proceso hijo. PID=" + std::to_wstring(process.dwProcessId) +
        L" viewport HWND=" + std::to_wstring(reinterpret_cast<uintptr_t>(state->viewport)));

    // Wait until NP2kai has completed window and graphics initialization,
    // then lock manual child resizing and center it without changing its size.
    const DWORD idle = WaitForInputIdle(process.hProcess, 10000);
    if (idle == WAIT_OBJECT_0) {
        if (!CenterEmulatorChildInViewport(state)) {
            Log(L"NP2kai está listo, pero no se pudo centrar la ventana hija.");
        }
    } else if (idle == WAIT_TIMEOUT) {
        Log(L"WaitForInputIdle agotó 10 segundos; no se pudo confirmar el fin de la inicialización gráfica.");
    } else {
        Log(L"WaitForInputIdle falló. GetLastError=" + std::to_wstring(GetLastError()));
    }
    return true;
}

void StopEmulator(AppState* state) {
    if (!state || !state->emulatorProcess.hProcess) return;

    // No more state polling while the emulator shuts down: it would keep
    // centering/relocking a child that is already being destroyed.
    if (IsWindow(state->hwnd)) KillTimer(state->hwnd, kStatePollTimerId);

    // NP2kai may spend seconds inside its own WM_CLOSE handler, so the container
    // must leave the screen first: otherwise Windows paints it as a frozen
    // window (and a dialog/ghost can stay visible) while this thread waits.
    if (IsWindow(state->hwnd)) ShowWindow(state->hwnd, SW_HIDE);

    if (state->viewport && IsWindow(state->viewport)) {
        HWND child = GetWindow(state->viewport, GW_CHILD);
        if (child) PostMessageW(child, WM_CLOSE, 0, 0);
    }

    // Wait without blocking the UI thread, so queued messages (including the
    // emulator's own shutdown notifications) are still dispatched.
    const ULONGLONG deadline = GetTickCount64() + 1200;
    while (GetTickCount64() < deadline) {
        const DWORD wait = MsgWaitForMultipleObjects(
            1, &state->emulatorProcess.hProcess, FALSE, 50, QS_ALLINPUT);
        if (wait == WAIT_OBJECT_0) break;
        if (wait == WAIT_FAILED) break;
        MSG message{};
        while (PeekMessageW(&message, nullptr, 0, 0, PM_REMOVE)) {
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
    }

    if (WaitForSingleObject(state->emulatorProcess.hProcess, 0) == WAIT_TIMEOUT) {
        Log(L"NP2kai no cerró en 1,2 segundos; se solicita su terminación.");
        TerminateProcess(state->emulatorProcess.hProcess, 0);
        WaitForSingleObject(state->emulatorProcess.hProcess, 2000);
    }
    CloseHandle(state->emulatorProcess.hThread);
    CloseHandle(state->emulatorProcess.hProcess);
    ZeroMemory(&state->emulatorProcess, sizeof(state->emulatorProcess));
}

// ---------------------------------------------------------------------------
// Puente con el backend del frontend (127.0.0.1:8098)
//
// El overlay se sirve desde https://gamingoverlay.local, asi que no puede
// llamar directamente a http://127.0.0.1:8098 (origen distinto y contenido
// mixto). WebView2 intercepta https://np2local/* y el host hace la peticion
// con WinHTTP, devolviendo la respuesta con CORS permitido. El JS del overlay
// usa la misma ruta en los dos modos: con contenedor -> https://np2local/...,
// servido por el frontend -> /...
//
// La carga de juegos la decide el host: si NP2kai ya corre, cambia el disco en
// caliente (WM_COPYDATA 'PC98' -> NP2kai monta y reinicia); si no corre, lanza
// el emulador hijo con el disco como argumento. En ambos casos avisa a
// /api/played para que los recientes del frontend queden iguales.
// ---------------------------------------------------------------------------

constexpr wchar_t kLocalApiHost[] = L"np2local";
constexpr wchar_t kLocalApiBase[] = L"https://np2local";
constexpr wchar_t kOverlayOrigin[] = L"https://gamingoverlay.local";
constexpr wchar_t kFrontendServer[] = L"127.0.0.1";
constexpr INTERNET_PORT kFrontendPort = 8098;
constexpr ULONG_PTR kPlayCopyDataId = 0x50433938;  // "PC98"

std::string WideToUtf8(const std::wstring& text) {
    if (text.empty()) return {};
    const int length = WideCharToMultiByte(CP_UTF8, 0, text.c_str(),
        static_cast<int>(text.size()), nullptr, 0, nullptr, nullptr);
    if (length <= 0) return {};
    std::string out(static_cast<size_t>(length), '\0');
    WideCharToMultiByte(CP_UTF8, 0, text.c_str(), static_cast<int>(text.size()),
        out.data(), length, nullptr, nullptr);
    return out;
}

std::wstring Utf8ToWide(const std::string& text) {
    if (text.empty()) return {};
    const int length = MultiByteToWideChar(CP_UTF8, 0, text.c_str(),
        static_cast<int>(text.size()), nullptr, 0);
    if (length <= 0) return {};
    std::wstring out(static_cast<size_t>(length), L'\0');
    MultiByteToWideChar(CP_UTF8, 0, text.c_str(), static_cast<int>(text.size()),
        out.data(), length);
    return out;
}

std::filesystem::path DefaultEmulatorPath() {
    wchar_t modulePath[MAX_PATH] = {};
    const DWORD length = GetModuleFileNameW(nullptr, modulePath, MAX_PATH);
    return length && length < MAX_PATH
        ? std::filesystem::path(modulePath).parent_path() / kEmulatorExe
        : std::filesystem::path(kEmulatorExe);
}

struct LocalApiReply {
    DWORD status = 502;
    std::string body;
    std::wstring contentType = L"application/json; charset=utf-8";
};

std::string ReadRequestStream(IStream* stream) {
    std::string body;
    if (!stream) return body;
    char buffer[4096];
    for (;;) {
        ULONG read = 0;
        if (FAILED(stream->Read(buffer, sizeof(buffer), &read)) || read == 0) break;
        body.append(buffer, read);
        if (body.size() > (32u << 20)) break;
    }
    return body;
}

// Peticion sincrona al backend local. Es localhost y el volumen es bajo: unas
// decenas de milisegundos, con tiempos de espera cortos si el backend no esta.
bool FrontendRequest(const std::wstring& method, const std::wstring& target,
                     const std::string& body, LocalApiReply* reply) {
    if (!reply) return false;
    HINTERNET session = WinHttpOpen(L"GamingOverlayHost/1.0",
        WINHTTP_ACCESS_TYPE_NO_PROXY, WINHTTP_NO_PROXY_NAME,
        WINHTTP_NO_PROXY_BYPASS, 0);
    if (!session) return false;
    WinHttpSetTimeouts(session, 1500, 1500, 3000, 5000);
    HINTERNET connection = WinHttpConnect(session, kFrontendServer, kFrontendPort, 0);
    HINTERNET request = connection
        ? WinHttpOpenRequest(connection, method.c_str(), target.c_str(), nullptr,
              WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, 0)
        : nullptr;
    bool ok = false;
    if (request) {
        std::wstring headers = L"Host: 127.0.0.1:8098\r\nAccept: */*\r\n";
        if (!body.empty()) headers += L"Content-Type: application/json\r\n";
        const BOOL sent = WinHttpSendRequest(request, headers.c_str(),
            static_cast<DWORD>(-1),
            body.empty() ? WINHTTP_NO_REQUEST_DATA : const_cast<char*>(body.data()),
            static_cast<DWORD>(body.size()), static_cast<DWORD>(body.size()), 0);
        if (sent && WinHttpReceiveResponse(request, nullptr)) {
            DWORD status = 0;
            DWORD size = sizeof(status);
            if (WinHttpQueryHeaders(request,
                    WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                    WINHTTP_HEADER_NAME_BY_INDEX, &status, &size,
                    WINHTTP_NO_HEADER_INDEX)) {
                reply->status = status;
            }
            wchar_t type[256] = {};
            DWORD typeSize = sizeof(type);
            if (WinHttpQueryHeaders(request, WINHTTP_QUERY_CONTENT_TYPE,
                    WINHTTP_HEADER_NAME_BY_INDEX, type, &typeSize,
                    WINHTTP_NO_HEADER_INDEX) && type[0]) {
                reply->contentType = type;
            }
            for (;;) {
                DWORD available = 0;
                if (!WinHttpQueryDataAvailable(request, &available) || available == 0) break;
                std::string chunk(available, '\0');
                DWORD read = 0;
                if (!WinHttpReadData(request, chunk.data(), available, &read) || read == 0) break;
                chunk.resize(read);
                reply->body += chunk;
                if (reply->body.size() > (32u << 20)) break;
            }
            ok = true;
        }
    }
    if (request) WinHttpCloseHandle(request);
    if (connection) WinHttpCloseHandle(connection);
    WinHttpCloseHandle(session);
    return ok;
}

// Campo de texto de un JSON plano ("id":"..."), suficiente para lo que envia
// el overlay (ids hexadecimales).
std::string JsonStringField(const std::string& json, const std::string& key) {
    const std::string needle = "\"" + key + "\"";
    size_t pos = json.find(needle);
    if (pos == std::string::npos) return {};
    pos = json.find(':', pos + needle.size());
    if (pos == std::string::npos) return {};
    pos = json.find('"', pos);
    if (pos == std::string::npos) return {};
    std::string out;
    for (++pos; pos < json.size(); ++pos) {
        const char ch = json[pos];
        if (ch == '"') break;
        if (ch == '\\' && pos + 1 < json.size()) {
            ++pos;
            out.push_back(json[pos]);
            continue;
        }
        out.push_back(ch);
    }
    return out;
}

bool PlayImageInRunningEmulator(AppState* state, const std::filesystem::path& image,
                                std::wstring* error) {
    HWND target = FindEmulatorMainWindow(state);
    if (!target || !IsWindow(target)) {
        if (error) *error = L"NP2kai no tiene ventana activa.";
        return false;
    }
    std::wstring path = image.wstring();
    path.push_back(L'\0');
    COPYDATASTRUCT cds{};
    cds.dwData = kPlayCopyDataId;
    cds.cbData = static_cast<DWORD>(path.size() * sizeof(wchar_t));
    cds.lpData = const_cast<wchar_t*>(path.c_str());
    DWORD_PTR result = 0;
    const LRESULT sent = SendMessageTimeoutW(target, WM_COPYDATA,
        reinterpret_cast<WPARAM>(state->hwnd), reinterpret_cast<LPARAM>(&cds),
        SMTO_ABORTIFHUNG | SMTO_BLOCK, 5000, &result);
    if (!sent || !result) {
        if (error) *error = L"NP2kai no pudo montar la imagen en caliente.";
        return false;
    }
    return true;
}

void HandleOverlayPlay(AppState* state, const std::string& body, LocalApiReply* reply) {
    if (!state || !reply) return;
    const std::string id = JsonStringField(body, "id");
    if (id.empty()) {
        reply->status = 400;
        reply->body = "{\"ok\":false,\"error\":\"Falta el juego.\"}";
        return;
    }

    // La ruta real la resuelve el backend, que es quien escanea la carpeta.
    LocalApiReply pathReply;
    if (!FrontendRequest(L"GET", L"/api/gamepath?id=" + Utf8ToWide(id), {}, &pathReply) ||
        pathReply.status != 200 || pathReply.body.empty()) {
        reply->status = 502;
        reply->body = "{\"ok\":false,\"error\":\"No se pudo resolver la ruta del juego.\"}";
        return;
    }
    std::wstring pathText = Utf8ToWide(pathReply.body);
    while (!pathText.empty() && (pathText.back() == L'\r' || pathText.back() == L'\n' ||
           pathText.back() == L' ')) {
        pathText.pop_back();
    }
    const std::filesystem::path image(pathText);
    if (image.empty() || !std::filesystem::exists(image)) {
        reply->status = 404;
        reply->body = "{\"ok\":false,\"error\":\"La imagen del juego ya no existe.\"}";
        return;
    }

    const bool hot = EmulatorRunning(state);
    if (hot) {
        std::wstring error;
        if (!PlayImageInRunningEmulator(state, image, &error)) {
            reply->status = 409;
            reply->body = "{\"ok\":false,\"error\":\"" + WideToUtf8(error) + "\"}";
            return;
        }
        Log(L"Juego cambiado en caliente desde el overlay: " + image.wstring());
    } else {
        LaunchOptions options;
        options.emulator = state->emulatorExe.empty()
            ? DefaultEmulatorPath() : state->emulatorExe;
        options.ini = state->emulatorIni;
        options.disks.push_back(image);
        if (!LaunchEmulator(state, options)) {
            reply->status = 500;
            reply->body = "{\"ok\":false,\"error\":\"No se pudo iniciar NP2kai con el juego.\"}";
            return;
        }
        if (IsWindow(state->hwnd)) {
            SetTimer(state->hwnd, kStatePollTimerId, 100, nullptr);
        }
        Log(L"NP2kai iniciado desde el overlay con: " + image.wstring());
    }

    // Los recientes los mueve el backend; el host no pasa por /api/play.
    LocalApiReply played;
    FrontendRequest(L"POST", L"/api/played", "{\"id\":\"" + id + "\"}", &played);

    reply->status = 200;
    reply->body = hot ? "{\"ok\":true,\"hot\":true}" : "{\"ok\":true,\"hot\":false}";
    reply->contentType = L"application/json; charset=utf-8";
}

void RespondLocalApi(AppState* state, ICoreWebView2WebResourceRequestedEventArgs* args,
                     DWORD status, const std::string& body, const std::wstring& contentType) {
    if (!state || !state->environment || !args) return;
    std::wstring headers = L"Content-Type: " + contentType + L"\r\n";
    headers += L"Access-Control-Allow-Origin: " + std::wstring(kOverlayOrigin) + L"\r\n";
    headers += L"Access-Control-Allow-Methods: GET, POST, OPTIONS\r\n";
    headers += L"Access-Control-Allow-Headers: Content-Type\r\n";
    headers += L"Access-Control-Max-Age: 600\r\n";
    headers += L"Cache-Control: no-store\r\n";
    headers += L"Content-Length: " + std::to_wstring(body.size()) + L"\r\n";
    ComPtr<IStream> stream;
    stream.Attach(SHCreateMemStream(reinterpret_cast<const BYTE*>(body.data()),
        static_cast<UINT>(body.size())));
    ComPtr<ICoreWebView2WebResourceResponse> response;
    const HRESULT created = state->environment->CreateWebResourceResponse(stream.Get(),
        static_cast<int>(status), status == 200 ? L"OK" : L"Error", headers.c_str(),
        &response);
    if (FAILED(created) || !response) {
        Log(L"No se pudo crear la respuesta del puente local. HRESULT=" +
            std::to_wstring(static_cast<long>(created)));
        return;
    }
    args->put_Response(response.Get());
}

void HandleLocalApiRequest(AppState* state, ICoreWebView2WebResourceRequestedEventArgs* args) {
    if (!state || !args) return;
    ComPtr<ICoreWebView2WebResourceRequest> request;
    if (FAILED(args->get_Request(&request)) || !request) return;

    LPWSTR rawUri = nullptr;
    LPWSTR rawMethod = nullptr;
    if (FAILED(request->get_Uri(&rawUri)) || !rawUri) return;
    request->get_Method(&rawMethod);

    std::wstring target(rawUri);
    CoTaskMemFree(rawUri);
    const std::wstring base(kLocalApiBase);
    if (target.rfind(base, 0) == 0) target = target.substr(base.size());
    if (target.empty()) target = L"/";

    std::wstring verb = rawMethod ? rawMethod : L"GET";
    if (rawMethod) CoTaskMemFree(rawMethod);

    ComPtr<IStream> content;
    std::string body;
    if (SUCCEEDED(request->get_Content(&content)) && content) {
        body = ReadRequestStream(content.Get());
    }

    if (verb == L"OPTIONS") {
        RespondLocalApi(state, args, 204, {}, L"text/plain; charset=utf-8");
        return;
    }

    // Carga de juegos: el host decide entre cambio en caliente y arranque.
    if (verb == L"POST" && target.rfind(L"/api/play", 0) == 0) {
        LocalApiReply reply;
        HandleOverlayPlay(state, body, &reply);
        RespondLocalApi(state, args, reply.status, reply.body, reply.contentType);
        return;
    }

    LocalApiReply reply;
    if (!FrontendRequest(verb, target, body, &reply)) {
        reply.status = 502;
        reply.body = "{\"ok\":false,\"error\":\"El frontend (127.0.0.1:8098) no responde.\"}";
        reply.contentType = L"application/json; charset=utf-8";
    }
    RespondLocalApi(state, args, reply.status, reply.body, reply.contentType);
}

HWND FindEmulatorChildWindow(AppState* state) {
    if (!state || !state->viewport || !state->emulatorProcess.dwProcessId) return nullptr;
    for (HWND child = GetWindow(state->viewport, GW_CHILD);
         child; child = GetWindow(child, GW_HWNDNEXT)) {
        DWORD ownerPid = 0;
        if (IsWindow(child) && GetWindowThreadProcessId(child, &ownerPid) != 0 &&
            ownerPid == state->emulatorProcess.dwProcessId) return child;
    }
    Log(L"No se encontró el HWND hijo de NP2kai para el control temporal.");
    return nullptr;
}

void UpdateCrtLayer(AppState* state) {
    if (!state) return;

    if (state->crtLayer) {
        HWND emulator = state->emulatorHwnd;
        if (!emulator || !IsWindow(emulator)) {
            emulator = state->viewport ? GetWindow(state->viewport, GW_CHILD) : nullptr;
            if (emulator && state->emulatorProcess.dwProcessId) {
                DWORD ownerPid = 0;
                if (!GetWindowThreadProcessId(emulator, &ownerPid) ||
                    ownerPid != state->emulatorProcess.dwProcessId) {
                    emulator = nullptr;
                }
            }
            state->emulatorHwnd = emulator;
        }
        if (emulator && state->emulatorProcess.hProcess) {
            state->crtLayer->Update(emulator, state->emulatorProcess.hProcess);
        }
    }

    PushTelemetry(state);
}

bool FitContainerToEmulatorChild(AppState* state, HWND emulator) {
    if (!state || !IsWindow(state->hwnd) || !IsWindow(emulator)) return false;

    RECT childBounds{};
    if (!GetWindowRect(emulator, &childBounds)) return false;
    const int childWidth = childBounds.right - childBounds.left;
    const int childHeight = childBounds.bottom - childBounds.top;
    if (childWidth <= 0 || childHeight <= 0) return false;

    // Wait for two consecutive identical native sizes. NP2kai can pass through
    // transient startup/BIOS dimensions before the game mode is established.
    if (childWidth != state->pendingChildWidth ||
        childHeight != state->pendingChildHeight) {
        state->pendingChildWidth = childWidth;
        state->pendingChildHeight = childHeight;
        state->stableChildSizePolls = 1;
        return true;
    }
    if (state->stableChildSizePolls < 2) {
        ++state->stableChildSizePolls;
        if (state->stableChildSizePolls < 2) return true;
    }
    if (childWidth == state->fittedChildWidth &&
        childHeight == state->fittedChildHeight) {
        return true;
    }

    RECT outerBounds{0, 0, childWidth, childHeight};
    const DWORD style = static_cast<DWORD>(GetWindowLongPtrW(state->hwnd, GWL_STYLE));
    const DWORD exStyle = static_cast<DWORD>(GetWindowLongPtrW(state->hwnd, GWL_EXSTYLE));
    if (!AdjustWindowRectEx(&outerBounds, style, GetMenu(state->hwnd) != nullptr, exStyle)) {
        Log(L"No se pudo calcular el marco del contenedor. GetLastError=" +
            std::to_wstring(GetLastError()));
        return false;
    }

    const int outerWidth = outerBounds.right - outerBounds.left;
    const int outerHeight = outerBounds.bottom - outerBounds.top;
    RECT currentBounds{};
    if (!GetWindowRect(state->hwnd, &currentBounds)) return false;
    const int centerX = currentBounds.left + (currentBounds.right - currentBounds.left) / 2;
    const int centerY = currentBounds.top + (currentBounds.bottom - currentBounds.top) / 2;

    if (!SetWindowPos(state->hwnd, nullptr,
            centerX - outerWidth / 2, centerY - outerHeight / 2,
            outerWidth, outerHeight,
            SWP_NOZORDER | SWP_NOACTIVATE | SWP_NOOWNERZORDER)) {
        Log(L"No se pudo adaptar el contenedor al tamaño nativo de NP2kai. GetLastError=" +
            std::to_wstring(GetLastError()));
        return false;
    }

    state->fittedChildWidth = childWidth;
    state->fittedChildHeight = childHeight;
    Log(L"Contenedor adaptado al tamaño nativo de NP2kai: " +
        std::to_wstring(childWidth) + L"x" + std::to_wstring(childHeight) + L".");
    return true;
}

bool CenterEmulatorChildInViewport(AppState* state) {
    if (WithinChildResizeGrace(state)) return true;
    const HWND emulator = FindEmulatorChildWindow(state);
    if (!emulator) return false;

    LockEmulatorChildResize(emulator, true, state);
    if (!state->fullscreen && !FitContainerToEmulatorChild(state, emulator)) {
        Log(L"No se pudo adaptar el contenedor al tamaño nativo de NP2kai.");
        return false;
    }
    if (!CenterChildInViewport(state->viewport, emulator)) {
        Log(L"No se pudo centrar NP2kai en el viewport. GetLastError=" +
            std::to_wstring(GetLastError()));
        return false;
    }
    return true;
}

bool PostEmulatorCommand(AppState* state, UINT commandId) {
    const HWND emulator = FindEmulatorChildWindow(state);
    if (!emulator) return false;
    if (!PostMessageW(emulator, WM_COMMAND, MAKEWPARAM(commandId, 0), 0)) {
        Log(L"No se pudo enviar WM_COMMAND a NP2kai. GetLastError=" +
            std::to_wstring(GetLastError()));
        return false;
    }
    return true;
}

// NP2kai recrea su dispositivo D3D al recibir IDM_WINDOW y lee el tamaño del
// cliente en pleno parpadeo del marco recién aplicado (626x363 en vez de
// 642x402); cuando el cliente vuelve al nativo su cadena queda en negro. Se
// coloca NP2kai con marco y cliente nativo —el mismo estado del arranque,
// donde el dispositivo se crea correcto— antes de enviar el comando, para que
// lo recree en 642x402. La barra de título queda fuera del viewport recortado.
bool PrepareEmulatorForWindowedCommand(AppState* state) {
    if (!state) return false;
    const HWND emulator = FindEmulatorChildWindow(state);
    if (!emulator) return false;
    const int nativeWidth = state->fittedChildWidth;
    const int nativeHeight = state->fittedChildHeight;
    if (nativeWidth <= 0 || nativeHeight <= 0) return false;

    LONG_PTR style = GetWindowLongPtrW(emulator, GWL_STYLE);
    if ((style & static_cast<LONG_PTR>(WS_CAPTION)) != 0) {
        return true; // Ya tiene marco: estado válido para IDM_WINDOW.
    }
    style |= static_cast<LONG_PTR>(WS_CAPTION) | static_cast<LONG_PTR>(WS_SYSMENU);
    SetLastError(ERROR_SUCCESS);
    SetWindowLongPtrW(emulator, GWL_STYLE, style);
    SetWindowPos(emulator, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);

    RECT windowRect{};
    RECT clientRect{};
    if (!GetWindowRect(emulator, &windowRect) || !GetClientRect(emulator, &clientRect)) {
        return false;
    }
    const int frameWidth = (windowRect.right - windowRect.left) -
                           (clientRect.right - clientRect.left);
    const int frameHeight = (windowRect.bottom - windowRect.top) -
                            (clientRect.bottom - clientRect.top);
    // El cliente queda exactamente en el origen del viewport: el marco sobrante
    // queda fuera del área recortada y no se ve ningún parpadeo.
    const int x = -clientRect.left;
    const int y = -clientRect.top;
    if (!SetWindowPos(emulator, nullptr, x, y,
                      nativeWidth + frameWidth, nativeHeight + frameHeight,
                      SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED)) {
        Log(L"No se pudo preparar la ventana de NP2kai para IDM_WINDOW. GetLastError=" +
            std::to_wstring(GetLastError()));
        return false;
    }
    Log(L"NP2kai preparado para IDM_WINDOW: marco aplicado y cliente nativo " +
        std::to_wstring(nativeWidth) + L"x" + std::to_wstring(nativeHeight) + L".");
    return true;
}

bool EnterContainerFullscreen(AppState* state) {
    if (!state || !IsWindow(state->hwnd)) return false;
    if (state->fullscreen) return true;

    MONITORINFO monitor{ sizeof(MONITORINFO) };
    const HMONITOR target = MonitorFromWindow(state->hwnd, MONITOR_DEFAULTTONEAREST);
    if (!target || !GetMonitorInfoW(target, &monitor)) {
        Log(L"No se pudo identificar el monitor para pantalla completa. GetLastError=" +
            std::to_wstring(GetLastError()));
        return false;
    }

    state->windowedPlacement.length = sizeof(WINDOWPLACEMENT);
    if (!GetWindowPlacement(state->hwnd, &state->windowedPlacement)) return false;
    state->windowedStyle = GetWindowLongPtrW(state->hwnd, GWL_STYLE);
    state->windowedExStyle = GetWindowLongPtrW(state->hwnd, GWL_EXSTYLE);
    state->windowedMenu = GetMenu(state->hwnd);
    // NP2kai va a recibir el comando de pantalla completa: no tocar su
    // geometría mientras transiciona.
    state->resizeGraceTick = GetTickCount();

    const LONG_PTR fullscreenStyle =
        (state->windowedStyle & ~static_cast<LONG_PTR>(WS_OVERLAPPEDWINDOW)) |
        static_cast<LONG_PTR>(WS_POPUP | WS_CLIPCHILDREN);
    SetWindowLongPtrW(state->hwnd, GWL_STYLE, fullscreenStyle);
    if (state->windowedMenu) SetMenu(state->hwnd, nullptr);

    const RECT& bounds = monitor.rcMonitor;
    if (!SetWindowPos(state->hwnd, HWND_TOPMOST,
            bounds.left, bounds.top,
            bounds.right - bounds.left, bounds.bottom - bounds.top,
            SWP_FRAMECHANGED | SWP_NOACTIVATE | SWP_SHOWWINDOW)) {
        SetWindowLongPtrW(state->hwnd, GWL_STYLE, state->windowedStyle);
        SetWindowLongPtrW(state->hwnd, GWL_EXSTYLE, state->windowedExStyle);
        if (state->windowedMenu) SetMenu(state->hwnd, state->windowedMenu);
        SetWindowPos(state->hwnd, HWND_NOTOPMOST, 0, 0, 0, 0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED | SWP_NOACTIVATE);
        return false;
    }

    state->fullscreen = true;
    state->fullscreenEnteredTick = GetTickCount();
    // En pantalla completa el overlay se muestra por defecto y Ctrl+F1 lo alterna.
    state->overlayUserVisible = true;
    SetOverlayVisible(state, true);
    Log(L"Contenedor en pantalla completa: monitor " +
        std::to_wstring(bounds.right - bounds.left) + L"x" +
        std::to_wstring(bounds.bottom - bounds.top) + L".");
    return true;
}

void ExitContainerFullscreen(AppState* state) {
    if (!state || !state->fullscreen || !IsWindow(state->hwnd)) return;
    // NP2kai restaura su tamaño y reaplica su marco al recibir el comando de
    // ventana: empezar la gracia ANTES de redimensionar el contenedor, porque
    // los WM_SIZE se disparan dentro de estas llamadas.
    state->resizeGraceTick = GetTickCount();

    SetWindowLongPtrW(state->hwnd, GWL_STYLE, state->windowedStyle);
    SetWindowLongPtrW(state->hwnd, GWL_EXSTYLE, state->windowedExStyle);
    if (state->windowedMenu) SetMenu(state->hwnd, state->windowedMenu);
    SetWindowPos(state->hwnd, HWND_NOTOPMOST, 0, 0, 0, 0,
        SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED | SWP_NOACTIVATE);
    SetWindowPlacement(state->hwnd, &state->windowedPlacement);

    state->fullscreen = false;
    state->fullscreenEnteredTick = 0;
    // En modo ventana el overlay arranca oculto (Ctrl+F1 deshabilitado).
    state->overlayUserVisible = false;
    SetOverlayVisible(state, false);
    Log(L"Contenedor restaurado a su posición y tamaño anteriores.");
}

void ApplyDarkTitleBar(HWND hwnd) {
    if (!hwnd) return;
    // DWMWA_USE_IMMERSIVE_DARK_MODE: 20 en Win10 2004+/Win11, 19 en 1903-2004.
    const BOOL dark = TRUE;
    if (FAILED(DwmSetWindowAttribute(hwnd, 20, &dark, sizeof(dark)))) {
        DwmSetWindowAttribute(hwnd, 19, &dark, sizeof(dark));
    }
    // Borde/no-cliente también oscuro (el cliente lo pinta DirectComposition).
    SetWindowTheme(hwnd, L"DarkMode_Explorer", nullptr);
}

bool ForwardMouseToWebView(AppState* state, UINT message, WPARAM wParam, LPARAM lParam) {
    if (!state || !state->compositionController || !state->hwnd) return false;

    BOOL webViewVisible = FALSE;
    if (!state->overlayUserVisible || !state->overlayHitRectValid ||
        !state->controller || FAILED(state->controller->get_IsVisible(&webViewVisible)) ||
        !webViewVisible) {
        if (message == WM_MOUSEMOVE && state->mouseTracking) {
            state->mouseTracking = false;
            TRACKMOUSEEVENT cancel{};
            cancel.cbSize = sizeof(cancel);
            cancel.dwFlags = TME_LEAVE | TME_CANCEL;
            cancel.hwndTrack = state->hwnd;
            TrackMouseEvent(&cancel);
            state->compositionController->SendMouseInput(
                COREWEBVIEW2_MOUSE_EVENT_KIND_LEAVE,
                COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS_NONE, 0, POINT{});
        }
        return false;
    }

    COREWEBVIEW2_MOUSE_EVENT_KIND eventKind{};
    switch (message) {
        case WM_MOUSEMOVE:
            eventKind = COREWEBVIEW2_MOUSE_EVENT_KIND_MOVE;
            break;
        case WM_MOUSELEAVE:
            eventKind = COREWEBVIEW2_MOUSE_EVENT_KIND_LEAVE;
            break;
        case WM_LBUTTONDOWN:
            eventKind = COREWEBVIEW2_MOUSE_EVENT_KIND_LEFT_BUTTON_DOWN;
            break;
        case WM_LBUTTONDBLCLK:
            eventKind = COREWEBVIEW2_MOUSE_EVENT_KIND_LEFT_BUTTON_DOUBLE_CLICK;
            break;
        case WM_LBUTTONUP:
            eventKind = COREWEBVIEW2_MOUSE_EVENT_KIND_LEFT_BUTTON_UP;
            break;
        case WM_RBUTTONDOWN:
            eventKind = COREWEBVIEW2_MOUSE_EVENT_KIND_RIGHT_BUTTON_DOWN;
            break;
        case WM_RBUTTONDBLCLK:
            eventKind = COREWEBVIEW2_MOUSE_EVENT_KIND_RIGHT_BUTTON_DOUBLE_CLICK;
            break;
        case WM_RBUTTONUP:
            eventKind = COREWEBVIEW2_MOUSE_EVENT_KIND_RIGHT_BUTTON_UP;
            break;
        case WM_MBUTTONDOWN:
            eventKind = COREWEBVIEW2_MOUSE_EVENT_KIND_MIDDLE_BUTTON_DOWN;
            break;
        case WM_MBUTTONDBLCLK:
            eventKind = COREWEBVIEW2_MOUSE_EVENT_KIND_MIDDLE_BUTTON_DOUBLE_CLICK;
            break;
        case WM_MBUTTONUP:
            eventKind = COREWEBVIEW2_MOUSE_EVENT_KIND_MIDDLE_BUTTON_UP;
            break;
        case WM_XBUTTONDOWN:
            eventKind = COREWEBVIEW2_MOUSE_EVENT_KIND_X_BUTTON_DOWN;
            break;
        case WM_XBUTTONDBLCLK:
            eventKind = COREWEBVIEW2_MOUSE_EVENT_KIND_X_BUTTON_DOUBLE_CLICK;
            break;
        case WM_XBUTTONUP:
            eventKind = COREWEBVIEW2_MOUSE_EVENT_KIND_X_BUTTON_UP;
            break;
        case WM_MOUSEWHEEL:
            eventKind = COREWEBVIEW2_MOUSE_EVENT_KIND_WHEEL;
            break;
        case WM_MOUSEHWHEEL:
            eventKind = COREWEBVIEW2_MOUSE_EVENT_KIND_HORIZONTAL_WHEEL;
            break;
        default:
            return false;
    }

    POINT point{};
    if (message != WM_MOUSELEAVE) {
        point.x = static_cast<short>(LOWORD(lParam));
        point.y = static_cast<short>(HIWORD(lParam));
        if (message == WM_MOUSEWHEEL || message == WM_MOUSEHWHEEL) {
            ScreenToClient(state->hwnd, &point);
        }
    }

    RECT bounds{};
    GetClientRect(state->hwnd, &bounds);
    const bool inside = message != WM_MOUSELEAVE && PtInRect(&bounds, point) &&
        PtInRect(&state->overlayHitRect, point);
    if (!inside && message != WM_MOUSELEAVE && !state->mouseCapturing) {
        if (message == WM_MOUSEMOVE && state->mouseTracking) {
            state->mouseTracking = false;
            TRACKMOUSEEVENT cancel{};
            cancel.cbSize = sizeof(cancel);
            cancel.dwFlags = TME_LEAVE | TME_CANCEL;
            cancel.hwndTrack = state->hwnd;
            TrackMouseEvent(&cancel);
            state->compositionController->SendMouseInput(
                COREWEBVIEW2_MOUSE_EVENT_KIND_LEAVE,
                COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS_NONE, 0, POINT{});
        }
        return false;
    }

    if (message == WM_MOUSEMOVE && !state->mouseTracking) {
        TRACKMOUSEEVENT tracking{};
        tracking.cbSize = sizeof(tracking);
        tracking.dwFlags = TME_LEAVE;
        tracking.hwndTrack = state->hwnd;
        TrackMouseEvent(&tracking);
        state->mouseTracking = true;
    } else if (message == WM_MOUSELEAVE) {
        state->mouseTracking = false;
    }

    const bool buttonDown =
        message == WM_LBUTTONDOWN || message == WM_RBUTTONDOWN ||
        message == WM_MBUTTONDOWN || message == WM_XBUTTONDOWN ||
        message == WM_LBUTTONDBLCLK || message == WM_RBUTTONDBLCLK ||
        message == WM_MBUTTONDBLCLK || message == WM_XBUTTONDBLCLK;
    const bool buttonUp =
        message == WM_LBUTTONUP || message == WM_RBUTTONUP ||
        message == WM_MBUTTONUP || message == WM_XBUTTONUP;

    if (buttonDown && inside) {
        if (GetCapture() != state->hwnd) {
            SetCapture(state->hwnd);
            state->mouseCapturing = true;
        }
        // SendMouseInput alimenta WebView2 sin activar la ventana host.
        // No robar el foco a NP2kai: algunos modos fullscreen abandonan
        // pantalla completa cuando el emulador pierde el foreground.
    }

    COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS virtualKeys =
        COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS_NONE;
    if (wParam & MK_CONTROL)
        virtualKeys = static_cast<COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS>(
            virtualKeys | COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS_CONTROL);
    if (wParam & MK_SHIFT)
        virtualKeys = static_cast<COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS>(
            virtualKeys | COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS_SHIFT);
    if (wParam & MK_LBUTTON)
        virtualKeys = static_cast<COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS>(
            virtualKeys | COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS_LEFT_BUTTON);
    if (wParam & MK_MBUTTON)
        virtualKeys = static_cast<COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS>(
            virtualKeys | COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS_MIDDLE_BUTTON);
    if (wParam & MK_RBUTTON)
        virtualKeys = static_cast<COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS>(
            virtualKeys | COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS_RIGHT_BUTTON);
    if (wParam & MK_XBUTTON1)
        virtualKeys = static_cast<COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS>(
            virtualKeys | COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS_X_BUTTON1);
    if (wParam & MK_XBUTTON2)
        virtualKeys = static_cast<COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS>(
            virtualKeys | COREWEBVIEW2_MOUSE_EVENT_VIRTUAL_KEYS_X_BUTTON2);

    UINT32 mouseData = 0;
    if (message == WM_MOUSEWHEEL || message == WM_MOUSEHWHEEL) {
        mouseData = static_cast<UINT32>(static_cast<SHORT>(HIWORD(wParam)));
    } else if (message == WM_XBUTTONDOWN || message == WM_XBUTTONUP ||
               message == WM_XBUTTONDBLCLK) {
        mouseData = HIWORD(wParam);
    }

    const HRESULT hr = state->compositionController->SendMouseInput(
        eventKind, virtualKeys, mouseData, point);

    if (buttonUp &&
        (LOWORD(wParam) & (MK_LBUTTON | MK_RBUTTON | MK_MBUTTON |
                           MK_XBUTTON1 | MK_XBUTTON2)) == 0) {
        state->mouseCapturing = false;
        if (GetCapture() == state->hwnd) ReleaseCapture();
    }

    if (FAILED(hr)) {
        Log(L"SendMouseInput falló. message=" + std::to_wstring(message) +
            L" HRESULT=" + std::to_wstring(static_cast<long>(hr)));
    }
    return SUCCEEDED(hr);
}
void ResizeWebView(AppState* state) {
    if (!state || !state->hwnd || !state->controller) {
        return;
    }

    RECT bounds{};
    if (GetClientRect(state->hwnd, &bounds)) {
        state->controller->put_Bounds(bounds);
    }
}

void InitializeWebView(const std::shared_ptr<AppState>& state) {
    if (!InitializeComposition(state.get())) {
        ShowError(L"No se pudo inicializar DirectComposition para alojar WebView2 sobre NP2kai.");
        if (state->hwnd) PostMessageW(state->hwnd, WM_CLOSE, 0, 0);
        return;
    }

    // La capa CRT se coloca entre el child de NP2kai y el visual de WebView2.
    // Nunca bloquea el arranque: si falla, el emulador se ve sin filtrar.
    InitializeCrtLayer(state.get());
    if (state->hwnd) {
        // El temporizador alimenta la capa CRT y la telemetría del panel.
        SetTimer(state->hwnd, kCrtTimerId, 2, nullptr);
    }

    const auto userDataFolder = LocalAppDataDir() / L"GamingOverlayHost" / L"WebView2";
    std::error_code ec;
    std::filesystem::create_directories(userDataFolder, ec);
    if (ec) {
        const auto errorMessage = ec.message();
        Log(L"No se pudo crear la carpeta de datos WebView2: " +
            std::wstring(errorMessage.begin(), errorMessage.end()));
    }

    Log(L"Iniciando WebView2. userDataFolder=" + userDataFolder.wstring());

    const HRESULT createResult = CreateCoreWebView2EnvironmentWithOptions(
        nullptr,
        userDataFolder.c_str(),
        nullptr,
        Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>(
            [state](HRESULT result, ICoreWebView2Environment* environment) -> HRESULT {
                if (FAILED(result) || !environment) {
                    ShowError(
                        L"No se pudo crear el entorno WebView2. "
                        L"Comprueba que WebView2 Runtime este instalado.\r\n\r\nHRESULT: " +
                        std::to_wstring(static_cast<long>(result)));
                    if (state->hwnd) {
                        PostMessageW(state->hwnd, WM_CLOSE, 0, 0);
                    }
                    return S_OK;
                }

                Log(L"Entorno WebView2 creado.");
                state->environment = environment;

                ComPtr<ICoreWebView2Environment3> environment3;
                const HRESULT environment3Result =
                    environment->QueryInterface(IID_PPV_ARGS(&environment3));
                if (FAILED(environment3Result) || !environment3) {
                    ShowError(L"El runtime WebView2 no expone ICoreWebView2Environment3 para composición.");
                    if (state->hwnd) PostMessageW(state->hwnd, WM_CLOSE, 0, 0);
                    return S_OK;
                }

                const HRESULT controllerResult = environment3->CreateCoreWebView2CompositionController(
                    state->hwnd,
                    Callback<ICoreWebView2CreateCoreWebView2CompositionControllerCompletedHandler>(
                        [state](HRESULT controllerHr,
                                ICoreWebView2CompositionController* compositionController) -> HRESULT {
                            if (FAILED(controllerHr) || !compositionController) {
                                ShowError(
                                    L"No se pudo crear el controlador WebView2.\r\n\r\nHRESULT: " +
                                    std::to_wstring(static_cast<long>(controllerHr)));
                                if (state->hwnd) {
                                    PostMessageW(state->hwnd, WM_CLOSE, 0, 0);
                                }
                                return S_OK;
                            }

                            state->compositionController = compositionController;
                            HRESULT queryController = compositionController->QueryInterface(
                                IID_PPV_ARGS(&state->controller));
                            if (FAILED(queryController) || !state->controller) {
                                ShowError(L"No se pudo obtener ICoreWebView2Controller del controlador de composición.");
                                if (state->hwnd) PostMessageW(state->hwnd, WM_CLOSE, 0, 0);
                                return S_OK;
                            }

                            HRESULT visualResult = compositionController->put_RootVisualTarget(
                                state->dcompWebViewVisual.Get());
                            if (SUCCEEDED(visualResult)) {
                                visualResult = state->dcompDevice->Commit();
                            }
                            if (FAILED(visualResult)) {
                                ShowError(L"No se pudo conectar WebView2 al árbol DirectComposition. HRESULT=" +
                                    std::to_wstring(static_cast<long>(visualResult)));
                                if (state->hwnd) PostMessageW(state->hwnd, WM_CLOSE, 0, 0);
                                return S_OK;
                            }

                            state->controller->get_CoreWebView2(&state->webview);
                            if (!state->webview) {
                                ShowError(L"WebView2 no devolvio el objeto ICoreWebView2.");
                                if (state->hwnd) {
                                    PostMessageW(state->hwnd, WM_CLOSE, 0, 0);
                                }
                                return S_OK;
                            }

                            Log(L"Controlador WebView2 creado.");

                            // Publica overlay/ junto al ejecutable bajo un origen HTTPS virtual.
                            // HTML, CSS y JS se cargan sin servidor HTTP externo.
                            wchar_t modulePath[MAX_PATH] = {};
                            const DWORD moduleLength = GetModuleFileNameW(nullptr, modulePath, MAX_PATH);
                            if (!moduleLength || moduleLength >= MAX_PATH) {
                                ShowError(L"No se pudo localizar el directorio del ejecutable.");
                                if (state->hwnd) PostMessageW(state->hwnd, WM_CLOSE, 0, 0);
                                return S_OK;
                            }
                            const auto overlayDirectory =
                                (std::filesystem::path(modulePath).parent_path() / L"overlay").wstring();
                            if (!std::filesystem::exists(std::filesystem::path(overlayDirectory) / L"index.html")) {
                                ShowError(L"No se encontró overlay\\index.html junto al ejecutable.");
                                if (state->hwnd) PostMessageW(state->hwnd, WM_CLOSE, 0, 0);
                                return S_OK;
                            }
                            ComPtr<ICoreWebView2_3> webview3;
                            HRESULT mappingResult = state->webview->QueryInterface(IID_PPV_ARGS(&webview3));
                            if (SUCCEEDED(mappingResult) && webview3) {
                                mappingResult = webview3->SetVirtualHostNameToFolderMapping(
                                    kOverlayHostName, overlayDirectory.c_str(),
                                    COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_ALLOW);
                            }
                            if (FAILED(mappingResult)) {
                                ShowError(L"No se pudo mapear el overlay local en WebView2. HRESULT=" +
                                    std::to_wstring(static_cast<long>(mappingResult)));
                                if (state->hwnd) PostMessageW(state->hwnd, WM_CLOSE, 0, 0);
                                return S_OK;
                            }
                            Log(L"Overlay local mapeado desde: " + overlayDirectory);

                            // Puente con el backend del frontend: el overlay pide
                            // https://np2local/... y el host lo resuelve contra
                            // 127.0.0.1:8098 (biblioteca, portadas y lanzar juego).
                            state->webview->AddWebResourceRequestedFilter(
                                L"https://np2local/*", COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL);
                            EventRegistrationToken resourceToken{};
                            state->webview->add_WebResourceRequested(
                                Callback<ICoreWebView2WebResourceRequestedEventHandler>(
                                    [state](ICoreWebView2*,
                                            ICoreWebView2WebResourceRequestedEventArgs* args)
                                            -> HRESULT {
                                        HandleLocalApiRequest(state.get(), args);
                                        return S_OK;
                                    }).Get(),
                                &resourceToken);
                            Log(L"Puente local habilitado: https://np2local/* -> http://127.0.0.1:8098");

                            ComPtr<ICoreWebView2Settings> settings;
                            if (SUCCEEDED(state->webview->get_Settings(&settings)) &&
                                settings) {
                                settings->put_AreDefaultContextMenusEnabled(FALSE);
                                settings->put_AreDevToolsEnabled(FALSE);
                                settings->put_IsStatusBarEnabled(FALSE);
                                settings->put_IsZoomControlEnabled(FALSE);
                            }

                            // Fondo transparente: DirectComposition deja ver NP2kai bajo las zonas vacías del overlay.
                            ComPtr<ICoreWebView2Controller2> controller2;
                            if (SUCCEEDED(state->controller->QueryInterface(
                                    IID_PPV_ARGS(&controller2))) &&
                                controller2) {
                                COREWEBVIEW2_COLOR background{0, 0, 0, 0};
                                controller2->put_DefaultBackgroundColor(background);
                            }

                            // Estado inicial del overlay: en modo ventana arranca oculto.
                            state->controller->put_IsVisible(
                                state->overlayUserVisible ? TRUE : FALSE);

                            EventRegistrationToken token{};
                            state->webview->add_WebMessageReceived(
                                Callback<ICoreWebView2WebMessageReceivedEventHandler>(
                                    [state](ICoreWebView2*,
                                            ICoreWebView2WebMessageReceivedEventArgs* args)
                                        -> HRESULT {
                                        LPWSTR message = nullptr;
                                        if (SUCCEEDED(args->TryGetWebMessageAsString(&message)) &&
                                            message) {
                                            const std::wstring value(message);
                                            CoTaskMemFree(message);
                                            if (value == L"overlay-close") {
                                                // El botón de cerrar solo oculta el overlay
                                                // en pantalla completa: en modo ventana
                                                // Ctrl+F1 está deshabilitado y el overlay
                                                // debe permanecer siempre visible.
                                                if (state->fullscreen) {
                                                    state->overlayUserVisible = false;
                                                    SetOverlayVisible(state.get(), false);
                                                }
                                            } else if (value == L"crt-request") {
                                                PushCrtState(state.get());
                                                PushShaderPlusState(state.get());
                                            } else if (value == L"shaderplus-request") {
                                                PushShaderPlusState(state.get());
                                            } else if (value == L"audio-request") {
                                                PushAudioState(state.get());
                                            } else if (value == L"savestate-request") {
                                                PushSaveState(state.get());
                                            } else if (value.rfind(L"savestate|", 0) == 0) {
                                                // "savestate|" mide 10 caracteres.
                                                ApplySaveStateMessage(state.get(),
                                                                      value.substr(10));
                                            } else if (value.rfind(L"crt|", 0) == 0) {
                                                ApplyCrtMessage(state.get(), value.substr(4));
                                            } else if (value.rfind(L"shaderplus|", 0) == 0) {
                                                // "shaderplus|" mide 11 caracteres: el prefijo
                                                // anterior de 12 se comía la "m" de "mode".
                                                ApplyShaderPlusMessage(state.get(), value.substr(11));
                                            } else if (value.rfind(L"audio|", 0) == 0) {
                                                ApplyAudioMessage(state.get(), value.substr(6));
                                            } else if (value.rfind(L"overlay-hitbox|", 0) == 0) {
                                                int left = 0, top = 0, right = 0, bottom = 0;
                                                if (swscanf_s(value.c_str(),
                                                        L"overlay-hitbox|%d|%d|%d|%d",
                                                        &left, &top, &right, &bottom) == 4 &&
                                                    right > left && bottom > top) {
                                                    RECT client{};
                                                    if (GetClientRect(state->hwnd, &client) &&
                                                        left >= 0 && top >= 0 &&
                                                        right <= client.right && bottom <= client.bottom) {
                                                        state->overlayHitRect = { left, top, right, bottom };
                                                        state->overlayHitRectValid = true;
                                                    }
                                                }
                                            }
                                        }
                                        return S_OK;
                                    })
                                    .Get(),
                                &token);

                            state->webview->add_NavigationStarting(
                                Callback<ICoreWebView2NavigationStartingEventHandler>(
                                    [](ICoreWebView2*,
                                       ICoreWebView2NavigationStartingEventArgs* args)
                                        -> HRESULT {
                                        LPWSTR uri = nullptr;
                                        if (SUCCEEDED(args->get_Uri(&uri)) && uri) {
                                            Log(std::wstring(L"NavigationStarting: ") + uri);
                                            CoTaskMemFree(uri);
                                        }
                                        return S_OK;
                                    })
                                    .Get(),
                                &token);

                            state->webview->add_NavigationCompleted(
                                Callback<ICoreWebView2NavigationCompletedEventHandler>(
                                    [](ICoreWebView2*,
                                       ICoreWebView2NavigationCompletedEventArgs* args)
                                        -> HRESULT {
                                        BOOL success = FALSE;
                                        args->get_IsSuccess(&success);

                                        COREWEBVIEW2_WEB_ERROR_STATUS status =
                                            COREWEBVIEW2_WEB_ERROR_STATUS_UNKNOWN;
                                        args->get_WebErrorStatus(&status);

                                        wchar_t buffer[256] = {};
                                        swprintf_s(buffer,
                                                   L"NavigationCompleted: success=%d status=%d",
                                                   success ? 1 : 0,
                                                   static_cast<int>(status));
                                        Log(buffer);
                                        if (success && g_state) {
                                            // Estado inicial para los controles del panel.
                                            PushCrtState(g_state.get());
                                            PushShaderPlusState(g_state.get());
                                            PushAudioState(g_state.get());
                                            PushSaveState(g_state.get());
                                        }
                                        return S_OK;
                                    })
                                    .Get(),
                                &token);

                            ResizeWebView(state.get());

                            // ?v= por lanzamiento: WebView2 cachea los archivos
                            // del mapeo virtual y una actualización del overlay
                            // quedaría invisible hasta vaciar la caché del
                            // navegador.
                            const std::wstring targetUrl =
                                std::wstring(kTargetUrl) + L"?v=" +
                                std::to_wstring(static_cast<unsigned long long>(
                                    GetTickCount64()));
                            const HRESULT navigateResult =
                                state->webview->Navigate(targetUrl.c_str());
                            Log(L"Navigate(\"" + targetUrl +
                                L"\") HRESULT=" +
                                std::to_wstring(static_cast<long>(navigateResult)));

                            return S_OK;
                        })
                        .Get());

                if (FAILED(controllerResult)) {
                    ShowError(
                        L"No se pudo iniciar la creacion del controlador WebView2.\r\n\r\nHRESULT: " +
                        std::to_wstring(static_cast<long>(controllerResult)));
                    if (state->hwnd) {
                        PostMessageW(state->hwnd, WM_CLOSE, 0, 0);
                    }
                }

                return S_OK;
            })
            .Get());

    if (FAILED(createResult)) {
        ShowError(
            L"No se pudo iniciar WebView2.\r\n\r\nHRESULT: " +
            std::to_wstring(static_cast<long>(createResult)));
        if (state->hwnd) {
            PostMessageW(state->hwnd, WM_CLOSE, 0, 0);
        }
    }
}

LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wParam, LPARAM lParam) {
    if (g_state && ForwardMouseToWebView(g_state.get(), message, wParam, lParam)) {
        return 1;
    }

    switch (message) {
        case WM_SYSCOMMAND:
            // Do not allow resizing/maximizing through the title-bar system menu
            // or its mouse-driven commands. Moving and minimizing remain available.
            if ((wParam & 0xFFF0) == SC_SIZE || (wParam & 0xFFF0) == SC_MAXIMIZE) {
                return 0;
            }
            break;

        case WM_COMMAND:
            if (g_state) {
                switch (LOWORD(wParam)) {
                    case kMenuWindowed:
                        ExitContainerFullscreen(g_state.get());
                        PrepareEmulatorForWindowedCommand(g_state.get());
                        PostEmulatorCommand(g_state.get(), kNp2CommandWindowed);
                        return 0;
                    case kMenuFullscreen:
                        if (EnterContainerFullscreen(g_state.get())) {
                            if (!PostEmulatorCommand(g_state.get(), kNp2CommandFullscreen)) {
                                ExitContainerFullscreen(g_state.get());
                            }
                        }
                        return 0;
                    case kMenuScreenOptions:
                        PostEmulatorCommand(g_state.get(), kNp2CommandScreenOptions);
                        return 0;
                    case kMenuLoadHdi:
                        if (PostEmulatorCommand(g_state.get(), kNp2CommandLoadScsi0)) {
                            Log(L"Solicitud de carga enviada a NP2kai: SCSI #0 → Open.");
                        } else {
                            Log(L"No se pudo solicitar la carga HDI: NP2kai no está disponible.");
                        }
                        return 0;
                    case kMenuResetGame:
                        if (PostEmulatorCommand(g_state.get(), kNp2CommandReset)) {
                            Log(L"Reset solicitado a NP2kai para iniciar el juego desde el disco montado.");
                        } else {
                            Log(L"No se pudo solicitar Reset: NP2kai no está disponible.");
                        }
                        return 0;
                }
            }
            break;

        case WM_MOUSEACTIVATE:
            // El overlay recibe los clics mediante SendMouseInput. No activar
            // el host: NP2kai debe conservar el foreground y su geometría nativa.
            return MA_NOACTIVATE;

        case WM_SETCURSOR:
            if (g_state && g_state->compositionController &&
                LOWORD(lParam) == HTCLIENT) {
                HCURSOR cursor = nullptr;
                if (SUCCEEDED(g_state->compositionController->get_Cursor(&cursor)) && cursor) {
                    SetCursor(cursor);
                    return TRUE;
                }
            }
            break;

        case WM_ERASEBKGND:
            // El area no ocupada por WebView2 debe dejar ver la ventana del juego.
            return 1;

        case WM_SIZE:
            if (g_state) {
                if (g_state->viewport) {
                    RECT bounds{};
                    GetClientRect(hwnd, &bounds);
                    SetWindowPos(g_state->viewport, nullptr, 0, 0,
                        bounds.right - bounds.left, bounds.bottom - bounds.top,
                        SWP_NOZORDER | SWP_NOACTIVATE);
                }
                ResizeWebView(g_state.get());
                if (g_state->crtLayer) {
                    RECT bounds{};
                    if (GetClientRect(hwnd, &bounds)) {
                        g_state->crtLayer->Resize(
                            static_cast<UINT>(std::max<LONG>(1, bounds.right - bounds.left)),
                            static_cast<UINT>(std::max<LONG>(1, bounds.bottom - bounds.top)));
                    }
                }
            }
            return 0;

        case WM_TIMER:
            if (wParam == kCrtTimerId && g_state) {
                UpdateCrtLayer(g_state.get());
                return 0;
            }
            if (wParam == kStatePollTimerId && g_state && g_state->emulatorProcess.hProcess) {
                // El frontend sigue publicando brillo/contraste/filtros en
                // crt_control.json mientras el juego corre: aplicarlos en vivo.
                PollFrontendCrt(g_state.get());
                // Sincroniza las ranuras .S00–.S09 con las que NP2kai escribe,
                // sea desde el menú del emulador, desde el frontend o desde el
                // propio overlay.
                const ULONGLONG now = GetTickCount64();
                if (g_state->saveStatePollTick == 0 ||
                    now - g_state->saveStatePollTick >= 1000) {
                    g_state->saveStatePollTick = now;
                    PollSaveState(g_state.get());
                }
                if (!g_state->containerShown) {
                    // LaunchEmulator may return before NP2kai creates its child,
                    // and the first poll only records the native size. Show the
                    // container once that size has been confirmed and applied.
                    if (FindEmulatorChildWindow(g_state.get())) {
                        CenterEmulatorChildInViewport(g_state.get());
                        const bool fitted = g_state->fittedChildWidth > 0 &&
                            g_state->fittedChildWidth == g_state->pendingChildWidth &&
                            g_state->fittedChildHeight == g_state->pendingChildHeight;
                        if (fitted) {
                            ShowContainer(g_state.get());
                            SetTimer(hwnd, kStatePollTimerId, 250, nullptr);
                        }
                    }
                }
                if (WaitForSingleObject(g_state->emulatorProcess.hProcess, 0) == WAIT_OBJECT_0) {
                    Log(L"NP2kai terminó; cerrando el contenedor.");
                    PostMessageW(hwnd, WM_CLOSE, 0, 0);
                } else if (g_state->fullscreen) {
                    // El tamaño nativo del HWND hijo puede diferir del viewport
                    // sin que el usuario haya salido de fullscreen. No inferir
                    // un cambio de modo por esa diferencia ni restaurar la ventana.
                    if (!WithinChildResizeGrace(g_state.get())) {
                        const HWND child = FindEmulatorChildWindow(g_state.get());
                        if (child) {
                            LockEmulatorChildResize(child, true, g_state.get());
                            CenterChildInViewport(g_state->viewport, child);
                        }
                    }
                } else {
                    // NP2kai may change its native child size after a mode/resolution
                    // change. Re-lock manual resizing and re-center; never resize it.
                    CenterEmulatorChildInViewport(g_state.get());
                }
                return 0;
            }
            break;

        case WM_HOTKEY:
            if (wParam == kToggleHotkeyId && g_state) {
                // Ctrl+F1 solo alterna el overlay en pantalla completa; en modo
                // ventana el overlay permanece oculto y el atajo está deshabilitado.
                if (!g_state->fullscreen) {
                    Log(L"Ctrl+F1 deshabilitado en modo ventana: el overlay permanece oculto.");
                    return 0;
                }
                g_state->overlayUserVisible = !g_state->overlayUserVisible;
                SetOverlayVisible(g_state.get(), g_state->overlayUserVisible);
                Log(g_state->overlayUserVisible ? L"Overlay mostrado (Ctrl+F1)." :
                    L"Overlay oculto (Ctrl+F1).");
                return 0;
            }
            if (wParam == kFullscreenHotkeyId && g_state) {
                // Sustituto del menu "Pantalla": alterna modo ventana / pantalla completa.
                if (g_state->fullscreen) {
                    ExitContainerFullscreen(g_state.get());
                    PrepareEmulatorForWindowedCommand(g_state.get());
                    PostEmulatorCommand(g_state.get(), kNp2CommandWindowed);
                } else if (EnterContainerFullscreen(g_state.get())) {
                    if (!PostEmulatorCommand(g_state.get(), kNp2CommandFullscreen)) {
                        ExitContainerFullscreen(g_state.get());
                    }
                }
                return 0;
            }
            break;

        case WM_CLOSE:
            if (g_state && g_state->closing) return 0;
            if (g_state) g_state->closing = true;
            Log(L"WM_CLOSE recibido; cerrando NP2kai y el contenedor.");
            if (g_state) StopEmulator(g_state.get());
            DestroyWindow(hwnd);
            return 0;

        case WM_DESTROY:
            if (g_state) {
                g_state->closing = true;
                if (g_state->crtLayer) {
                    g_state->crtLayer->Shutdown();
                    g_state->crtLayer.reset();
                }
                if (g_state->compositionController) {
                    g_state->compositionController->put_RootVisualTarget(nullptr);
                    if (g_state->dcompDevice) g_state->dcompDevice->Commit();
                    g_state->compositionController.Reset();
                }
                if (g_state->controller) {
                    g_state->controller->Close();
                    g_state->controller.Reset();
                }
                g_state->webview.Reset();
                g_state->dcompWebViewVisual.Reset();
                g_state->dcompRootVisual.Reset();
                g_state->dcompTarget.Reset();
                g_state->dcompDevice.Reset();
                g_state->hwnd = nullptr;
            }
            KillTimer(hwnd, kStatePollTimerId);
            KillTimer(hwnd, kCrtTimerId);
            UnregisterHotKey(hwnd, kToggleHotkeyId);
            UnregisterHotKey(hwnd, kFullscreenHotkeyId);
            if (g_state && g_state->sharedState) {
                UnmapViewOfFile(g_state->sharedState);
                g_state->sharedState = nullptr;
            }
            if (g_state && g_state->stateMapping) {
                CloseHandle(g_state->stateMapping);
                g_state->stateMapping = nullptr;
            }
            PostQuitMessage(0);
            return 0;

        default:
            break;
    }

    return DefWindowProcW(hwnd, message, wParam, lParam);
}

}  // namespace

int APIENTRY wWinMain(HINSTANCE instance, HINSTANCE, LPWSTR, int) {
    EnableDpiAwareness();
    // Necesario para que el temporizador de la capa CRT (2 ms) mantenga el
    // ritmo del emulador en lugar de degradarse al mínimo de USER (~15 ms).
    timeBeginPeriod(1);

    const HRESULT comResult = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    if (FAILED(comResult)) {
        MessageBoxW(nullptr,
                    L"No se pudo inicializar COM (STA).",
                    kWindowTitle,
                    MB_OK | MB_ICONERROR | MB_TOPMOST);
        return 1;
    }

    WNDCLASSEXW viewportClass{};
    viewportClass.cbSize = sizeof(viewportClass);
    viewportClass.lpfnWndProc = ViewportWndProc;
    viewportClass.hInstance = instance;
    viewportClass.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    viewportClass.hbrBackground = static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
    viewportClass.lpszClassName = kViewportClass;
    if (!RegisterClassExW(&viewportClass)) {
        ShowError(L"No se pudo registrar la clase del viewport.");
        CoUninitialize();
        return 1;
    }

    WNDCLASSEXW windowClass{};
    windowClass.cbSize = sizeof(windowClass);
    windowClass.style = CS_HREDRAW | CS_VREDRAW;
    windowClass.lpfnWndProc = WndProc;
    windowClass.hInstance = instance;
    windowClass.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    windowClass.hbrBackground = nullptr;
    windowClass.lpszClassName = kWindowClass;

    if (!RegisterClassExW(&windowClass)) {
        ShowError(L"No se pudo registrar la clase de ventana.");
        CoUninitialize();
        return 1;
    }

    const int width = 1280;
    const int height = 800;
    const int x = (GetSystemMetrics(SM_CXSCREEN) - width) / 2;
    const int y = (GetSystemMetrics(SM_CYSCREEN) - height) / 2;

    const HWND hwnd = CreateWindowExW(
        0,
        kWindowClass,
        kWindowTitle,
        // Fixed-size host: NP2kai controls the native dimensions; the user may
        // move the container, but cannot resize or maximize it with the mouse.
        WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_MINIMIZEBOX | WS_CLIPCHILDREN,
        x, y, width, height,
        nullptr, nullptr, instance, nullptr);

    if (!hwnd) {
        ShowError(L"No se pudo crear la ventana del overlay.");
        CoUninitialize();
        return 1;
    }

    // Sin barra de menú: Juego/Pantalla se eliminaron a petición. Las acciones
    // siguen disponibles por WM_COMMAND (scripts de prueba) y por hotkeys.
    ApplyDarkTitleBar(hwnd);

    const LaunchOptions launchOptions = ParseLaunchOptions();
    g_state = std::make_shared<AppState>();
    g_state->hwnd = hwnd;

    // El frontend publica brillo/contraste/filtros CRT en crt_control.json y
    // arranca el contenedor con --crt (o hereda NP2KAI_CRT_CONTROL_FILE). Se lee
    // antes de crear la capa CRT para que el primer fotograma ya salga ajustado.
    if (!launchOptions.crt.empty()) {
        g_state->frontendCrtFile = launchOptions.crt;
    } else {
        wchar_t inherited[MAX_PATH * 4] = {};
        const DWORD inheritedLength = GetEnvironmentVariableW(
            L"NP2KAI_CRT_CONTROL_FILE", inherited, MAX_PATH * 4);
        if (inheritedLength > 0 && inheritedLength < MAX_PATH * 4) {
            g_state->frontendCrtFile = inherited;
        }
    }
    if (!g_state->frontendCrtFile.empty()) {
        std::error_code crtEc;
        if (std::filesystem::exists(g_state->frontendCrtFile, crtEc)) {
            Log(L"CRT del frontend: " + g_state->frontendCrtFile.wstring());
            PollFrontendCrt(g_state.get());
        } else {
            Log(L"El frontend aún no publicó su CRT: " + g_state->frontendCrtFile.wstring());
            g_state->frontendCrtFile.clear();
        }
    }

    RECT client{};
    GetClientRect(hwnd, &client);
    g_state->viewport = CreateWindowExW(0, kViewportClass, L"NP2kai viewport",
        WS_CHILD | WS_VISIBLE | WS_CLIPCHILDREN, 0, 0,
        client.right - client.left, client.bottom - client.top,
        hwnd, nullptr, instance, nullptr);
    if (!g_state->viewport) {
        ShowError(L"No se pudo crear el viewport del emulador.");
        DestroyWindow(hwnd);
        CoUninitialize();
        return 1;
    }

    // The container stays hidden until NP2kai has produced its child window:
    // showing the empty host first is what the user perceives as a second
    // window flashing at startup before it snaps to the emulator size.
    if (!LaunchEmulator(g_state.get(), launchOptions)) {
        ShowError(
            L"No se pudo iniciar NP2kai. El contenedor no continuará en blanco.\r\n\r\n"
            L"Comprueba que NP21kai_windows.exe esté junto a GamingOverlayHost.exe "
            L"o especifica su ruta con --emulator.");
        DestroyWindow(hwnd);
        if (g_state) {
            g_state.reset();
        }
        CoUninitialize();
        return 1;
    }

    if (FindEmulatorChildWindow(g_state.get())) {
        // Do not show the container yet: the first polls must confirm the
        // emulator's native size. The WM_TIMER handler shows it already fitted,
        // so the user never sees an empty 1280x800 host.
        Log(L"NP2kai expone su ventana hija; el contenedor se mostrará ya ajustado.");
    }

    SetTimer(hwnd, kStatePollTimerId, 100, nullptr);

    if (!RegisterHotKey(hwnd, kToggleHotkeyId, MOD_CONTROL | MOD_NOREPEAT, VK_F1)) {
        Log(L"No se pudo registrar Ctrl+F1. GetLastError=" +
            std::to_wstring(GetLastError()));
    }
    if (!RegisterHotKey(hwnd, kFullscreenHotkeyId, MOD_CONTROL | MOD_NOREPEAT, VK_F11)) {
        Log(L"No se pudo registrar Ctrl+F11. GetLastError=" +
            std::to_wstring(GetLastError()));
    }
    Log(L"Gaming Overlay Container iniciado. Ventana=" +
        std::to_wstring(reinterpret_cast<uintptr_t>(hwnd)));

    InitializeWebView(g_state);

    MSG message{};
    while (GetMessageW(&message, nullptr, 0, 0) > 0) {
        TranslateMessage(&message);
        DispatchMessageW(&message);
    }

    if (g_state) {
        if (g_state->compositionController) {
            g_state->compositionController->put_RootVisualTarget(nullptr);
            if (g_state->dcompDevice) g_state->dcompDevice->Commit();
            g_state->compositionController.Reset();
        }
        if (g_state->controller) {
            g_state->controller->Close();
            g_state->controller.Reset();
        }
        g_state->webview.Reset();
        g_state->dcompWebViewVisual.Reset();
        g_state->dcompRootVisual.Reset();
        g_state->dcompTarget.Reset();
        g_state->dcompDevice.Reset();
        g_state.reset();
    }

    CoUninitialize();
    timeEndPeriod(1);
    Log(L"Gaming Overlay Host finalizado.");
    return 0;
}
