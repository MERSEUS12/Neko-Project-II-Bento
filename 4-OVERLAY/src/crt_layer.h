#ifndef GAMING_OVERLAY_CRT_LAYER_H
#define GAMING_OVERLAY_CRT_LAYER_H

#include <windows.h>
#include <d3d11.h>
#include <dxgi1_2.h>
#include <dcomp.h>
#include <wrl.h>

#include <cstdint>
#include <string>

// Parámetros CRT que publica el overlay. Los porcentajes conservan el mismo
// significado que en la maqueta (28 = 28 % de intensidad, 100 = neutro).
//
// `mode` decide qué cadena se ejecuta y es excluyente:
//   0 = CRT de la pestaña principal (solo usa los campos de arriba)
//   1 = Best Dithering (Shader Plus)
//   2 = Retro TV Filter (Shader Plus)
// Los dos shaders de Shader Plus tienen su propio juego de parámetros; el CRT
// principal conserva los suyos y nunca se suman.
struct CrtSettings {
    bool enabled = true;
    bool scanEnabled = true;
    int scan = 28;
    bool maskEnabled = true;
    int mask = 12;
    bool vignetteEnabled = true;
    int vignette = 18;
    bool glowEnabled = true;
    int glow = 10;
    bool curvatureEnabled = false;
    int curvature = 0;
    int brightness = 100;
    int contrast = 100;

    int mode = 0;

    // Best Dithering. La máscara fina, las scanlines suaves y el glow son
    // fijos dentro del shader: aquí solo viajan señal, suavizado, arcoíris,
    // región y temperatura.
    int bdSignal = 3;     // 0 RGB, 1 S-Video, 2 Composite, 3 Composite+arcoíris, 4 RF
    int bdDither = 55;    // suavizado de dithering 0..100
    int bdRainbow = 60;   // intensidad de arcoíris 0..100
    int bdRegion = 1;     // 0 NTSC-U, 1 NTSC-J, 2 PAL
    int bdTemp = 0;       // 0 normal, 1 cálido, 2 frío

    // Retro TV Filter.
    int rtMaskType = 2;   // 0 sin máscara, 1 aperture grille, 2 shadow mask, 3 slot mask
    int rtMask = 45;      // intensidad de máscara 0..100
    bool rtCurved = true;
    int rtCurvature = 35;
    int rtSignal = 3;     // 0 RGB, 1 S-Video, 2 Composite, 3 Composite+arcoíris, 4 RF,
                          // 5 MD Rainbows I, 6 MD Rainbows II
    int rtRegion = 1;
    int rtTemp = 0;
    int rtScan = 35;
    int rtGlow = 35;
    int rtVignette = 16;
    int rtTextAuto = 80;  // protección automática del detalle fino 0..100
    bool rtTextZone = false;
    bool rtTextShow = false;
    int rtZoneX = 22;     // zona de texto manual, en % del área del emulador
    int rtZoneY = 58;
    int rtZoneW = 56;
    int rtZoneH = 32;

    // Herramientas de vista (no forman parte del shader).
    int compare = 0;      // 0 = solo filtrado, 100 = solo original; parte la imagen
    bool pixelExact = false;

    bool operator==(const CrtSettings& other) const {
        return enabled == other.enabled &&
               scanEnabled == other.scanEnabled && scan == other.scan &&
               maskEnabled == other.maskEnabled && mask == other.mask &&
               vignetteEnabled == other.vignetteEnabled &&
               vignette == other.vignette &&
               glowEnabled == other.glowEnabled && glow == other.glow &&
               curvatureEnabled == other.curvatureEnabled &&
               curvature == other.curvature &&
               brightness == other.brightness && contrast == other.contrast &&
               mode == other.mode &&
               bdSignal == other.bdSignal && bdDither == other.bdDither &&
               bdRainbow == other.bdRainbow && bdRegion == other.bdRegion &&
               bdTemp == other.bdTemp &&
               rtMaskType == other.rtMaskType && rtMask == other.rtMask &&
               rtCurved == other.rtCurved && rtCurvature == other.rtCurvature &&
               rtSignal == other.rtSignal && rtRegion == other.rtRegion &&
               rtTemp == other.rtTemp && rtScan == other.rtScan &&
               rtGlow == other.rtGlow && rtVignette == other.rtVignette &&
               rtTextAuto == other.rtTextAuto && rtTextZone == other.rtTextZone &&
               rtTextShow == other.rtTextShow && rtZoneX == other.rtZoneX &&
               rtZoneY == other.rtZoneY && rtZoneW == other.rtZoneW &&
               rtZoneH == other.rtZoneH &&
               compare == other.compare && pixelExact == other.pixelExact;
    }
    bool operator!=(const CrtSettings& other) const { return !(*this == other); }
};

// Capa de postprocesado entre NP2kai y el overlay.
//
// NP2kai publica su fotograma final como textura compartida D3D9Ex. Esta clase
// la abre en D3D11, ejecuta la cadena CRT (señal + resplandor + pantalla) y
// presenta el resultado en un swapchain de composición colocado justo debajo
// del WebView2. El emulador no contiene ningún filtro: solo exporta su imagen.
class CrtLayer {
public:
    using Logger = void (*)(const std::wstring& message);

    CrtLayer();
    ~CrtLayer();

    CrtLayer(const CrtLayer&) = delete;
    CrtLayer& operator=(const CrtLayer&) = delete;

    bool Initialize(HWND hostWindow,
                    IDCompositionDevice* dcomp,
                    IDCompositionVisual* rootVisual,
                    IDCompositionVisual* webViewVisual,
                    Logger logger);

    void Shutdown();

    // Se llama a ritmo de refresco con el HWND del emulador ya incrustado.
    void Update(HWND emulatorWindow, HANDLE emulatorProcess);

    // Reajusta el swapchain al tamaño cliente del contenedor.
    void Resize(UINT width, UINT height);

    // Devuelve true si los ajustes cambiaron y hay que repintar.
    bool SetSettings(const CrtSettings& settings);
    const CrtSettings& settings() const { return settings_; }

    bool ready() const { return ready_; }
    bool hasFrame() const { return hasFrame_; }
    double fps() const { return fps_; }
    bool attached() const { return attached_; }
    UINT outputWidth() const { return outputWidth_; }
    UINT outputHeight() const { return outputHeight_; }
    int sourceBrightness() const { return sourceBrightness_; }
    int outputBrightness() const { return outputBrightness_; }

private:
    struct FrameSnapshot {
        uint32_t width = 0;
        uint32_t height = 0;
        uint32_t format = 0;
        uint64_t handles[2] = {0, 0};
        uint32_t writeIndex = 0;
        int64_t frameCounter = -1;
        LONG generation = 0;
    };

    bool CreateDevice();
    bool CreatePipeline();
    bool CreateOutput();
    bool EnsureOutput();
    bool EnsureFrameTextures(UINT width, UINT height);
    bool PollSharedState(FrameSnapshot& snapshot);
    bool OpenSharedTextures(HANDLE emulatorProcess, const FrameSnapshot& snapshot);
    bool RenderFrame(HWND emulatorWindow, const FrameSnapshot& snapshot);
    void AttachVisual();
    void ReleaseSharedTextures();
    void ReleaseOutput();
    void ReleaseFrameTextures();
    void SampleOutputBrightness();
    bool SampleSourceBrightness(const FrameSnapshot& snapshot);

    HWND hostWindow_ = nullptr;
    HWND lastEmulator_ = nullptr;

    Microsoft::WRL::ComPtr<ID3D11Device> device_;
    Microsoft::WRL::ComPtr<ID3D11DeviceContext> context_;
    Microsoft::WRL::ComPtr<IDXGIFactory2> factory_;
    Microsoft::WRL::ComPtr<IDCompositionDevice> dcomp_;
    Microsoft::WRL::ComPtr<IDCompositionVisual> rootVisual_;
    Microsoft::WRL::ComPtr<IDCompositionVisual> webViewVisual_;
    Microsoft::WRL::ComPtr<IDCompositionVisual> visual_;

    Microsoft::WRL::ComPtr<IDXGISwapChain1> swapChain_;
    Microsoft::WRL::ComPtr<ID3D11RenderTargetView> backBufferRtv_;
    UINT outputWidth_ = 0;
    UINT outputHeight_ = 0;

    Microsoft::WRL::ComPtr<ID3D11VertexShader> vertexShader_;
    Microsoft::WRL::ComPtr<ID3D11PixelShader> signalShader_;
    Microsoft::WRL::ComPtr<ID3D11PixelShader> blurShader_;
    Microsoft::WRL::ComPtr<ID3D11PixelShader> screenShader_;
    Microsoft::WRL::ComPtr<ID3D11SamplerState> sampler_;
    Microsoft::WRL::ComPtr<ID3D11SamplerState> pointSampler_;
    Microsoft::WRL::ComPtr<ID3D11Buffer> signalConstants_;
    Microsoft::WRL::ComPtr<ID3D11Buffer> blurConstants_;
    Microsoft::WRL::ComPtr<ID3D11Buffer> screenConstants_;

    UINT sceneWidth_ = 0;
    UINT sceneHeight_ = 0;

    Microsoft::WRL::ComPtr<ID3D11Texture2D> sceneTexture_;
    Microsoft::WRL::ComPtr<ID3D11ShaderResourceView> sceneSrv_;
    Microsoft::WRL::ComPtr<ID3D11RenderTargetView> sceneRtv_;

    Microsoft::WRL::ComPtr<ID3D11Texture2D> glowTextureA_;
    Microsoft::WRL::ComPtr<ID3D11ShaderResourceView> glowSrvA_;
    Microsoft::WRL::ComPtr<ID3D11RenderTargetView> glowRtvA_;
    Microsoft::WRL::ComPtr<ID3D11Texture2D> glowTextureB_;
    Microsoft::WRL::ComPtr<ID3D11ShaderResourceView> glowSrvB_;
    Microsoft::WRL::ComPtr<ID3D11RenderTargetView> glowRtvB_;

    HANDLE sharedMapping_ = nullptr;
    const void* sharedView_ = nullptr;
    Microsoft::WRL::ComPtr<ID3D11Texture2D> sharedTextures_[2];
    Microsoft::WRL::ComPtr<ID3D11Texture2D> stagingTex_;
    Microsoft::WRL::ComPtr<ID3D11Texture2D> stagingOut_;
    int sourceBrightness_ = -1;
    int outputBrightness_ = -1;
    bool pendingOutputSample_ = false;
    ULONGLONG lastSampleTick_ = 0;
    ULONGLONG lastOutSampleTick_ = 0;
    Microsoft::WRL::ComPtr<ID3D11ShaderResourceView> sharedSrv_[2];
    uint64_t sharedHandleValues_[2] = {0, 0};
    UINT sharedWidth_ = 0;
    UINT sharedHeight_ = 0;
    LONG sharedGeneration_ = 0;
    bool sharedOpenFailed_ = false;
    ULONGLONG lastOpenAttempt_ = 0;
    int64_t lastFrameCounter_ = -1;

    CrtSettings settings_{};
    bool ready_ = false;
    bool attached_ = false;
    bool hasFrame_ = false;
    bool dirty_ = true;
    bool presentedOnce_ = false;
    double fps_ = 0.0;
    int fpsFrames_ = 0;
    ULONGLONG fpsWindowStart_ = 0;
    UINT loggedQuad_[6] = {};
    Logger logger_ = nullptr;
};

#endif  // GAMING_OVERLAY_CRT_LAYER_H
