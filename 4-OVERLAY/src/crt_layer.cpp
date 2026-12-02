#include "crt_layer.h"

#include <d3dcompiler.h>
#include <dxgi1_2.h>

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <string>

#pragma comment(lib, "d3d11.lib")
#pragma comment(lib, "dxgi.lib")
#pragma comment(lib, "d3dcompiler.lib")

namespace {

// Debe coincidir byte a byte con NP2FRAMESHARESTATE de
// np2kai-altb\windows\scrnmng_d3d.cpp.
#pragma pack(push, 8)
struct NP2FrameSharedState {
    uint32_t magic;
    uint32_t version;
    uint32_t struct_size;
    volatile LONG sequence;      // impar mientras se publican metadatos
    volatile LONG generation;    // cambia cuando cambian asas o tamaño
    uint32_t width;
    uint32_t height;
    uint32_t format;
    uint32_t write_index;
    uint64_t handles[2];
    volatile LONG64 frame_counter;
    uint64_t updated_tick_ms;
    uint32_t reserved[8];
};
#pragma pack(pop)

constexpr uint32_t kFrameMagic = 0x4E503246UL;  // 'NP2F'
constexpr uint32_t kFrameVersion = 1;
constexpr uint32_t kFrameFormatBgra = 87;       // DXGI_FORMAT_B8G8R8A8_UNORM
constexpr wchar_t kFrameMappingName[] = L"Local\\NP2kaiShaderFrame";

std::wstring Hex(long value) {
    wchar_t buffer[16] = {};
    swprintf_s(buffer, L"0x%08lX", static_cast<unsigned long>(value));
    return buffer;
}

const char kShaderSource[] = R"HLSL(
Texture2D sourceTex : register(t0);
Texture2D glowTex   : register(t1);
Texture2D originalTex : register(t2);
SamplerState linearSampler : register(s0);

cbuffer SignalConstants : register(b0) {
    float brightness;   // aditivo, -1..1 (solo CRT)
    float contrast;     // alrededor de 0.5, 1 = neutro (solo CRT)
    float mode;         // 0 CRT, 1 Best Dithering, 2 Retro TV
    float signalType;   // 0 RGB, 1 S-Video, 2 Composite, 3 Composite+arcoiris,
                        // 4 RF, 5 MD Rainbows I, 6 MD Rainbows II
    float dither;       // suavizado de dithering 0..1
    float rainbow;      // intensidad de arcoiris 0..1
    float region;       // 0 NTSC-U, 1 NTSC-J, 2 PAL
    float temperature;  // 0 normal, 1 calido, 2 frio
    float sourceWidth;
    float sourceHeight;
    float2 signalPad;
};

cbuffer BlurConstants : register(b0) {
    float4 texelDir;    // xy = tamaño de texel, zw = dirección
    float4 blurParams;  // x = umbral, y = dispersión
};

cbuffer ScreenConstants : register(b0) {
    float4 quad;        // left, top, width, height en píxeles de salida
    float4 sourceSize;  // ancho, alto del fotograma
    float4 outputSize;  // ancho, alto del swapchain
    float4 effects;     // scan, mask, vignette, curvature
    float4 extra;       // glow, tipo de mascara, proteccion auto, zona manual
    float4 zone;        // zona de texto manual: x, y, ancho, alto (0..1)
    float4 flags;       // modo, ver recuadro, comparacion (0..100), reservado
};

struct VSOut {
    float4 pos : SV_POSITION;
    float2 uv : TEXCOORD0;
};

VSOut VSMain(uint id : SV_VertexID) {
    VSOut o;
    float2 uv = float2((id << 1) & 2, id & 2);
    o.uv = uv;
    o.pos = float4(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 0.0, 1.0);
    return o;
}

float3 RGBToYIQ(float3 c) {
    return float3(
        dot(c, float3(0.299, 0.587, 0.114)),
        dot(c, float3(0.595716, -0.274453, -0.321263)),
        dot(c, float3(0.211456, -0.522591, 0.311135)));
}

float3 YIQToRGB(float3 c) {
    return float3(
        c.x + 0.9563 * c.y + 0.6210 * c.z,
        c.x - 0.2721 * c.y - 0.6474 * c.z,
        c.x - 1.1070 * c.y + 1.7046 * c.z);
}

float3 SignalColor(float3 color) {
    color = (color - 0.5) * contrast + 0.5 + brightness;
    return saturate(color);
}

// Paso 1: señal a resolución nativa. El CRT aplica brillo/contraste; los dos
// shaders de Shader Plus simulan una señal analógica: menos ancho de banda en
// la croma, tramas de dithering fundidas y arcoíris sobre el detalle fino.
float4 SignalPS(VSOut input) : SV_Target {
    float3 color = sourceTex.SampleLevel(linearSampler, input.uv, 0).rgb;

    if (mode < 0.5) {
        return float4(SignalColor(color), 1.0);
    }

    float2 texel = 1.0 / max(float2(sourceWidth, sourceHeight), float2(1.0, 1.0));
    float signal = signalType;

    // Separación brillo/croma. El brillo conserva el detalle (texto); la croma
    // viaja más estrecha y es la que funde las tramas de color.
    float3 yiq = RGBToYIQ(color);

    float radius = 0.0;
    if (signal > 0.5 && signal < 1.5) radius = 0.7;        // S-Video
    else if (signal > 1.5 && signal < 4.5) radius = 1.4;   // Composite / RF
    else if (signal >= 4.5) radius = 1.7;                  // MD Rainbows I/II
    if (region > 1.5) radius *= 1.15;                      // PAL: más suave

    if (radius > 0.0) {
        float3 left = RGBToYIQ(sourceTex.SampleLevel(linearSampler,
            input.uv - float2(texel.x * radius, 0.0), 0).rgb);
        float3 right = RGBToYIQ(sourceTex.SampleLevel(linearSampler,
            input.uv + float2(texel.x * radius, 0.0), 0).rgb);
        yiq.yz = (yiq.yz * 2.0 + left.yz + right.yz) * 0.25;
    }

    // Suavizado de dithering: media horizontal del brillo. Donde había un
    // patrón de tramas RGB queda un degradado continuo.
    float ditherMix = saturate(dither);
    if (ditherMix > 0.001) {
        float3 l1 = RGBToYIQ(sourceTex.SampleLevel(linearSampler,
            input.uv - float2(texel.x, 0.0), 0).rgb);
        float3 r1 = RGBToYIQ(sourceTex.SampleLevel(linearSampler,
            input.uv + float2(texel.x, 0.0), 0).rgb);
        float3 l2 = RGBToYIQ(sourceTex.SampleLevel(linearSampler,
            input.uv - float2(texel.x * 2.0, 0.0), 0).rgb);
        float3 r2 = RGBToYIQ(sourceTex.SampleLevel(linearSampler,
            input.uv + float2(texel.x * 2.0, 0.0), 0).rgb);
        float blurredLuma = (yiq.x * 2.0 + l1.x + r1.x + l2.x + r2.x) / 6.0;
        yiq.x = lerp(yiq.x, blurredLuma, ditherMix * 0.55);
    }

    // Arcoíris: el detalle horizontal de brillo se cuela en la croma con la
    // fase de la portadora. Sale sobre todo en las zonas con tramas.
    float edge = abs(RGBToYIQ(sourceTex.SampleLevel(linearSampler,
        input.uv + float2(texel.x, 0.0), 0).rgb).x -
        RGBToYIQ(sourceTex.SampleLevel(linearSampler,
        input.uv - float2(texel.x, 0.0), 0).rgb).x);
    float period = region > 1.5 ? 4.0 : 3.0;
    float phase = 6.2831853 * (input.uv.x * sourceWidth / period);
    float strength = saturate(rainbow);
    if (signal >= 4.5) strength = saturate(rainbow * 1.35 + 0.1);
    float2 fringe = float2(cos(phase), sin(phase)) *
                    min(edge * 2.4, 1.0) * strength * 0.22;
    yiq.y += fringe.x;
    yiq.z += fringe.y;

    // RF: ruido leve y algo menos de saturación.
    if (signal > 3.5 && signal < 4.5) {
        float noise = frac(sin(dot(input.uv * float2(sourceWidth, sourceHeight),
            float2(12.9898, 78.233))) * 43758.5453) - 0.5;
        yiq.x += noise * 0.035;
        yiq.yz *= 0.85;
    }

    // Región: NTSC-J algo más saturada; PAL más apagada.
    if (region < 0.5) yiq.yz *= 1.02;
    else if (region > 1.5) { yiq.yz *= 0.92; yiq.x *= 1.03; }

    float3 rgb = YIQToRGB(yiq);

    // Temperatura de color.
    if (temperature > 1.5) rgb *= float3(0.93, 0.99, 1.07);      // frío
    else if (temperature > 0.5) rgb *= float3(1.07, 1.0, 0.93);  // cálido

    return float4(saturate(rgb), 1.0);
}

// Paso 2: umbral + desenfoque separable a un cuarto de resolución. Al trabajar
// en baja frecuencia, el brillo no puede reproducir el detalle de 1-2 px del
// texto de PC-98: solo rodea las zonas claras.
float4 BlurPS(VSOut input) : SV_Target {
    float2 step = texelDir.xy * texelDir.zw * blurParams.y;
    float3 sum = 0.0;
    sum += sourceTex.SampleLevel(linearSampler, input.uv, 0).rgb * 0.227027;
    sum += sourceTex.SampleLevel(linearSampler, input.uv + step * 1.384615, 0).rgb * 0.316216;
    sum += sourceTex.SampleLevel(linearSampler, input.uv - step * 1.384615, 0).rgb * 0.316216;
    sum += sourceTex.SampleLevel(linearSampler, input.uv + step * 3.230769, 0).rgb * 0.070270;
    sum += sourceTex.SampleLevel(linearSampler, input.uv - step * 3.230769, 0).rgb * 0.070270;
    float3 thresholded = max(sum - blurParams.x, 0.0) / max(1.0 - blurParams.x, 0.001);
    return float4(thresholded, 1.0);
}

float3 MaskColor(float2 pixel, float type) {
    if (type < 0.5) return float3(1.0, 1.0, 1.0);

    if (type < 1.5) {
        // Aperture grille: triadas verticales RGB.
        float p = frac(pixel.x / 3.0);
        if (p < 0.33333) return float3(1.0, 0.74, 0.74);
        if (p < 0.66667) return float3(0.74, 1.0, 0.74);
        return float3(0.74, 0.74, 1.0);
    }

    if (type < 2.5) {
        // Shadow mask: puntos escalonados.
        float row = fmod(floor(pixel.y), 2.0);
        float p = frac((pixel.x + row * 1.5) / 3.0);
        float v = frac(pixel.y / 2.0);
        float3 m;
        if (p < 0.33333) m = float3(1.0, 0.62, 0.62);
        else if (p < 0.66667) m = float3(0.62, 1.0, 0.62);
        else m = float3(0.62, 0.62, 1.0);
        float gap = smoothstep(0.0, 0.22, min(v, 1.0 - v));
        return lerp(float3(1.0, 1.0, 1.0), m, gap);
    }

    // Slot mask: franjas con corte horizontal.
    float row = fmod(floor(pixel.y / 2.0), 2.0);
    float p = frac((pixel.x + row * 1.5) / 3.0);
    float3 m;
    if (p < 0.33333) m = float3(1.0, 0.70, 0.70);
    else if (p < 0.66667) m = float3(0.70, 1.0, 0.70);
    else m = float3(0.70, 0.70, 1.0);
    float slot = smoothstep(0.0, 0.30, abs(frac(pixel.y / 4.0) - 0.5) * 2.0);
    return lerp(float3(1.0, 1.0, 1.0), m, 0.55 + 0.45 * slot);
}

// Paso 3: pantalla a resolución de salida. Curvatura, máscara, scanlines,
// viñeta y resplandor con protección de detalle fino.
float4 ScreenPS(VSOut input) : SV_Target {
    float2 pixel = input.uv * outputSize.xy;
    float2 q = (pixel - quad.xy) / max(quad.zw, float2(1.0, 1.0));
    if (q.x < 0.0 || q.x > 1.0 || q.y < 0.0 || q.y > 1.0) {
        return float4(0.0, 0.0, 0.0, 1.0);
    }

    float2 centered = q * 2.0 - 1.0;
    float radius2 = dot(centered, centered);
    float2 warped = centered * (1.0 + effects.w * radius2 * 0.10);
    float2 uv = warped * 0.5 + 0.5;
    if (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0) {
        return float4(0.0, 0.0, 0.0, 1.0);
    }

    // Herramienta de vista: la parte izquierda del área del emulador muestra
    // el fotograma original sin pasar por el shader.
    if (flags.z > 0.5 && q.x < flags.z * 0.01) {
        float3 raw = originalTex.SampleLevel(linearSampler, uv, 0).rgb;
        return float4(saturate(raw), 1.0);
    }

    float3 color = sourceTex.SampleLevel(linearSampler, uv, 0).rgb;

    // Protección de detalle: mide energía de borde en el entorno inmediato del
    // texel. Donde hay trazos finos (texto, líneas de 1 px) el resplandor se
    // reduce en vez de emborronarlos.
    float2 texel = 1.0 / max(sourceSize.xy, float2(1.0, 1.0));
    float luma = dot(color, float3(0.299, 0.587, 0.114));
    float lumaRight = dot(sourceTex.SampleLevel(linearSampler, uv + float2(texel.x, 0.0), 0).rgb, float3(0.299, 0.587, 0.114));
    float lumaLeft = dot(sourceTex.SampleLevel(linearSampler, uv - float2(texel.x, 0.0), 0).rgb, float3(0.299, 0.587, 0.114));
    float lumaDown = dot(sourceTex.SampleLevel(linearSampler, uv + float2(0.0, texel.y), 0).rgb, float3(0.299, 0.587, 0.114));
    float lumaUp = dot(sourceTex.SampleLevel(linearSampler, uv - float2(0.0, texel.y), 0).rgb, float3(0.299, 0.587, 0.114));
    float edge = max(max(abs(luma - lumaRight), abs(luma - lumaLeft)),
                     max(abs(luma - lumaDown), abs(luma - lumaUp)));
    float autoProtection = saturate(edge * 8.0) * saturate(extra.z);

    // Zona de texto manual: apaga el glow dentro del rectángulo marcado.
    float zoneMask = 0.0;
    if (extra.w > 0.5) {
        float2 zp = (uv - zone.xy) / max(zone.zw, float2(0.0001, 0.0001));
        if (zp.x >= 0.0 && zp.x <= 1.0 && zp.y >= 0.0 && zp.y <= 1.0) zoneMask = 1.0;
    }
    float protection = saturate(max(autoProtection, zoneMask));

    if (extra.x > 0.0) {
        float3 bloom = glowTex.SampleLevel(linearSampler, uv, 0).rgb;
        color += min(bloom * extra.x * (1.0 - protection), 0.22);
    }

    // Scanlines: un ciclo cada dos filas del fotograma original.
    float scanPhase = cos(uv.y * sourceSize.y * 3.14159265);
    float scan = 1.0 - effects.x * (0.5 + 0.5 * scanPhase);
    color *= saturate(scan);

    float3 mask = MaskColor(pixel, extra.y);
    color = lerp(color, color * mask, saturate(effects.y));

    float vignette = 1.0 - effects.z * pow(saturate(length(centered) * 0.72), 2.4);
    color *= saturate(vignette);

    // Recuadro verde de la zona manual: guía de ajuste, no parte del shader.
    if (flags.y > 0.5 && extra.w > 0.5) {
        float2 zc = zone.xy + zone.zw * 0.5;
        float2 halfSize = zone.zw * 0.5;
        float2 d = abs(uv - zc) - halfSize;
        float sdf = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
        float border = 1.0 - smoothstep(0.0, 0.0022, abs(sdf));
        color = lerp(color, float3(0.15, 1.0, 0.35), border * 0.9);
    }

    return float4(saturate(color), 1.0);
}
)HLSL";

struct SignalConstants {
    float brightness;
    float contrast;
    float mode;
    float signalType;
    float dither;
    float rainbow;
    float region;
    float temperature;
    float sourceWidth;
    float sourceHeight;
    float pad[2];
};

struct BlurConstants {
    float texelX;
    float texelY;
    float dirX;
    float dirY;
    float threshold;
    float spread;
    float pad[2];
};

struct ScreenConstants {
    float quad[4];
    float source[4];
    float output[4];
    float effects[4];
    float extra[4];
    float zone[4];
    float flags[4];
};

bool CompileShader(const char* entry,
                   const char* profile,
                   const std::string& name,
                   ID3DBlob** blob,
                   CrtLayer::Logger logger) {
    ID3DBlob* errors = nullptr;
    const UINT flags = D3DCOMPILE_ENABLE_STRICTNESS | D3DCOMPILE_OPTIMIZATION_LEVEL3;
    const HRESULT hr = D3DCompile(kShaderSource, sizeof(kShaderSource) - 1,
                                  name.c_str(), nullptr, nullptr, entry, profile,
                                  flags, 0, blob, &errors);
    if (errors) {
        if (FAILED(hr) && logger) {
            logger(L"CRT shader " + std::wstring(name.begin(), name.end()) + L": " +
                   std::wstring(static_cast<const char*>(errors->GetBufferPointer()),
                                static_cast<const char*>(errors->GetBufferPointer()) +
                                    errors->GetBufferSize()));
        }
        errors->Release();
    }
    if (FAILED(hr) && logger) {
        logger(L"No se pudo compilar el shader CRT '" +
               std::wstring(name.begin(), name.end()) + L"'. HRESULT=" + Hex(hr));
    }
    return SUCCEEDED(hr) && *blob;
}

}  // namespace

CrtLayer::CrtLayer() = default;
CrtLayer::~CrtLayer() { Shutdown(); }

bool CrtLayer::Initialize(HWND hostWindow,
                          IDCompositionDevice* dcomp,
                          IDCompositionVisual* rootVisual,
                          IDCompositionVisual* webViewVisual,
                          Logger logger) {
    hostWindow_ = hostWindow;
    dcomp_ = dcomp;
    rootVisual_ = rootVisual;
    webViewVisual_ = webViewVisual;
    logger_ = logger;

    if (!CreateDevice() || !CreatePipeline()) {
        Shutdown();
        return false;
    }

    RECT client{};
    if (!GetClientRect(hostWindow_, &client)) {
        return false;
    }
    outputWidth_ = static_cast<UINT>(std::max<LONG>(1, client.right - client.left));
    outputHeight_ = static_cast<UINT>(std::max<LONG>(1, client.bottom - client.top));

    HRESULT hr = dcomp_->CreateVisual(&visual_);
    if (FAILED(hr) || !visual_) {
        if (logger_) logger_(L"No se pudo crear el visual CRT. HRESULT=" + Hex(hr));
        Shutdown();
        return false;
    }

    if (!CreateOutput()) {
        Shutdown();
        return false;
    }

    ready_ = true;
    if (logger_) {
        logger_(L"Capa CRT lista (D3D11): swapchain " +
                std::to_wstring(outputWidth_) + L"x" + std::to_wstring(outputHeight_) + L".");
    }
    return true;
}

void CrtLayer::Shutdown() {
    ready_ = false;
    attached_ = false;
    hasFrame_ = false;
    if (visual_ && dcomp_) {
        visual_->SetContent(nullptr);
        dcomp_->Commit();
    }
    ReleaseSharedTextures();
    ReleaseFrameTextures();
    ReleaseOutput();
    sceneSrv_.Reset();
    sceneRtv_.Reset();
    sceneTexture_.Reset();
    glowSrvA_.Reset();
    glowRtvA_.Reset();
    glowTextureA_.Reset();
    glowSrvB_.Reset();
    glowRtvB_.Reset();
    glowTextureB_.Reset();
    signalConstants_.Reset();
    blurConstants_.Reset();
    screenConstants_.Reset();
    sampler_.Reset();
    pointSampler_.Reset();
    signalShader_.Reset();
    blurShader_.Reset();
    screenShader_.Reset();
    vertexShader_.Reset();
    visual_.Reset();
    swapChain_.Reset();
    factory_.Reset();
    context_.Reset();
    device_.Reset();

    if (sharedView_) {
        UnmapViewOfFile(sharedView_);
        sharedView_ = nullptr;
    }
    if (sharedMapping_) {
        CloseHandle(sharedMapping_);
        sharedMapping_ = nullptr;
    }
}

bool CrtLayer::CreateDevice() {
    UINT flags = D3D11_CREATE_DEVICE_BGRA_SUPPORT;
    const D3D_FEATURE_LEVEL levels[] = {
        D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0,
        D3D_FEATURE_LEVEL_10_1, D3D_FEATURE_LEVEL_10_0
    };
    D3D_FEATURE_LEVEL obtained = D3D_FEATURE_LEVEL_10_0;
    HRESULT hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr,
                                   flags, levels, _countof(levels), D3D11_SDK_VERSION,
                                   &device_, &obtained, &context_);
    if (hr == E_INVALIDARG) {
        // Windows 7 sin la actualización de plataforma no conoce 11_1.
        hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr,
                               flags, levels + 1, _countof(levels) - 1,
                               D3D11_SDK_VERSION, &device_, &obtained, &context_);
    }
    if (FAILED(hr) || !device_ || !context_) {
        if (logger_) logger_(L"No se pudo crear el dispositivo D3D11 del contenedor. HRESULT=" + Hex(hr));
        return false;
    }

    Microsoft::WRL::ComPtr<IDXGIDevice> dxgiDevice;
    Microsoft::WRL::ComPtr<IDXGIAdapter> adapter;
    if (FAILED(device_.As(&dxgiDevice)) || FAILED(dxgiDevice->GetAdapter(&adapter)) ||
        FAILED(adapter->GetParent(IID_PPV_ARGS(&factory_))) || !factory_) {
        if (logger_) logger_(L"No se pudo obtener IDXGIFactory2 para el swapchain CRT.");
        return false;
    }
    return true;
}

bool CrtLayer::CreatePipeline() {
    Microsoft::WRL::ComPtr<ID3DBlob> vsBlob;
    Microsoft::WRL::ComPtr<ID3DBlob> signalBlob;
    Microsoft::WRL::ComPtr<ID3DBlob> blurBlob;
    Microsoft::WRL::ComPtr<ID3DBlob> screenBlob;

    if (!CompileShader("VSMain", "vs_5_0", "VSMain", &vsBlob, logger_) ||
        !CompileShader("SignalPS", "ps_5_0", "SignalPS", &signalBlob, logger_) ||
        !CompileShader("BlurPS", "ps_5_0", "BlurPS", &blurBlob, logger_) ||
        !CompileShader("ScreenPS", "ps_5_0", "ScreenPS", &screenBlob, logger_)) {
        return false;
    }

    if (FAILED(device_->CreateVertexShader(vsBlob->GetBufferPointer(),
                                           vsBlob->GetBufferSize(), nullptr, &vertexShader_)) ||
        FAILED(device_->CreatePixelShader(signalBlob->GetBufferPointer(),
                                          signalBlob->GetBufferSize(), nullptr, &signalShader_)) ||
        FAILED(device_->CreatePixelShader(blurBlob->GetBufferPointer(),
                                          blurBlob->GetBufferSize(), nullptr, &blurShader_)) ||
        FAILED(device_->CreatePixelShader(screenBlob->GetBufferPointer(),
                                          screenBlob->GetBufferSize(), nullptr, &screenShader_))) {
        if (logger_) logger_(L"No se pudieron crear los shaders CRT.");
        return false;
    }

    D3D11_SAMPLER_DESC samplerDesc{};
    samplerDesc.Filter = D3D11_FILTER_MIN_MAG_MIP_LINEAR;
    samplerDesc.AddressU = D3D11_TEXTURE_ADDRESS_CLAMP;
    samplerDesc.AddressV = D3D11_TEXTURE_ADDRESS_CLAMP;
    samplerDesc.AddressW = D3D11_TEXTURE_ADDRESS_CLAMP;
    samplerDesc.ComparisonFunc = D3D11_COMPARISON_NEVER;
    samplerDesc.MinLOD = 0.0f;
    samplerDesc.MaxLOD = D3D11_FLOAT32_MAX;
    if (FAILED(device_->CreateSamplerState(&samplerDesc, &sampler_))) {
        return false;
    }

    // Muestreo exacto para la herramienta "píxeles 1:1": cada píxel del
    // fotograma ocupa un bloque nítido en pantalla.
    samplerDesc.Filter = D3D11_FILTER_MIN_MAG_MIP_POINT;
    if (FAILED(device_->CreateSamplerState(&samplerDesc, &pointSampler_))) {
        return false;
    }

    D3D11_BUFFER_DESC buffer{};
    buffer.Usage = D3D11_USAGE_DEFAULT;
    buffer.BindFlags = D3D11_BIND_CONSTANT_BUFFER;
    buffer.CPUAccessFlags = 0;
    buffer.ByteWidth = sizeof(SignalConstants);
    if (FAILED(device_->CreateBuffer(&buffer, nullptr, &signalConstants_))) return false;
    buffer.ByteWidth = sizeof(BlurConstants);
    if (FAILED(device_->CreateBuffer(&buffer, nullptr, &blurConstants_))) return false;
    buffer.ByteWidth = sizeof(ScreenConstants);
    if (FAILED(device_->CreateBuffer(&buffer, nullptr, &screenConstants_))) return false;
    return true;
}

bool CrtLayer::CreateOutput() {
    if (!factory_ || !device_ || !visual_) return false;
    if (outputWidth_ == 0 || outputHeight_ == 0) return false;

    ReleaseOutput();

    DXGI_SWAP_CHAIN_DESC1 desc{};
    desc.Width = outputWidth_;
    desc.Height = outputHeight_;
    desc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    desc.Stereo = FALSE;
    desc.SampleDesc.Count = 1;
    desc.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    desc.BufferCount = 2;
    desc.Scaling = DXGI_SCALING_STRETCH;
    desc.SwapEffect = DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL;
    desc.AlphaMode = DXGI_ALPHA_MODE_PREMULTIPLIED;

    HRESULT hr = factory_->CreateSwapChainForComposition(
        device_.Get(), &desc, nullptr, &swapChain_);
    if (FAILED(hr) || !swapChain_) {
        if (logger_) logger_(L"No se pudo crear el swapchain de composición CRT. HRESULT=" + Hex(hr));
        swapChain_.Reset();
        return false;
    }

    Microsoft::WRL::ComPtr<ID3D11Texture2D> backBuffer;
    hr = swapChain_->GetBuffer(0, IID_PPV_ARGS(&backBuffer));
    if (SUCCEEDED(hr) && backBuffer) {
        hr = device_->CreateRenderTargetView(backBuffer.Get(), nullptr, &backBufferRtv_);
    }
    if (FAILED(hr) || !backBufferRtv_) {
        if (logger_) logger_(L"No se pudo crear el render target del swapchain CRT. HRESULT=" + Hex(hr));
        ReleaseOutput();
        return false;
    }

    hr = visual_->SetContent(swapChain_.Get());
    if (FAILED(hr)) {
        if (logger_) logger_(L"No se pudo asignar el swapchain al visual CRT. HRESULT=" + Hex(hr));
        ReleaseOutput();
        return false;
    }
    return true;
}

bool CrtLayer::EnsureOutput() {
    if (swapChain_ && backBufferRtv_) return true;
    return CreateOutput();
}

void CrtLayer::Resize(UINT width, UINT height) {
    if (!ready_) return;
    width = std::max<UINT>(1, width);
    height = std::max<UINT>(1, height);
    if (width == outputWidth_ && height == outputHeight_) return;

    outputWidth_ = width;
    outputHeight_ = height;
    if (!swapChain_) {
        CreateOutput();
        return;
    }

    backBufferRtv_.Reset();
    const HRESULT hr = swapChain_->ResizeBuffers(0, width, height, DXGI_FORMAT_UNKNOWN, 0);
    if (FAILED(hr)) {
        if (logger_) logger_(L"ResizeBuffers CRT falló. Se recrea el swapchain. HRESULT=" + Hex(hr));
        swapChain_.Reset();
        backBufferRtv_.Reset();
        CreateOutput();
        return;
    }

    Microsoft::WRL::ComPtr<ID3D11Texture2D> backBuffer;
    if (SUCCEEDED(swapChain_->GetBuffer(0, IID_PPV_ARGS(&backBuffer))) && backBuffer) {
        device_->CreateRenderTargetView(backBuffer.Get(), nullptr, &backBufferRtv_);
    }
    // Deja negro el nuevo tamaño hasta el siguiente fotograma.
    if (backBufferRtv_ && context_) {
        const float black[4] = {0.0f, 0.0f, 0.0f, 1.0f};
        context_->ClearRenderTargetView(backBufferRtv_.Get(), black);
        swapChain_->Present(0, 0);
    }
}

bool CrtLayer::SetSettings(const CrtSettings& settings) {
    if (settings_ == settings) return false;
    settings_ = settings;
    dirty_ = true;
    return true;
}

bool CrtLayer::PollSharedState(FrameSnapshot& snapshot) {
    if (!sharedView_) {
        if (sharedMapping_) {
            CloseHandle(sharedMapping_);
            sharedMapping_ = nullptr;
        }
        sharedMapping_ = OpenFileMappingW(FILE_MAP_READ, FALSE, kFrameMappingName);
        if (!sharedMapping_) return false;
        sharedView_ = MapViewOfFile(sharedMapping_, FILE_MAP_READ, 0, 0, sizeof(NP2FrameSharedState));
        if (!sharedView_) {
            CloseHandle(sharedMapping_);
            sharedMapping_ = nullptr;
            return false;
        }
    }

    const auto* shared = static_cast<const NP2FrameSharedState*>(sharedView_);
    for (int attempt = 0; attempt < 4; ++attempt) {
        const LONG before = shared->sequence;
        MemoryBarrier();
        if (before & 1) continue;

        NP2FrameSharedState copy{};
        std::memcpy(&copy, shared, sizeof(copy));
        MemoryBarrier();

        const LONG after = shared->sequence;
        if (before != after || (after & 1) ||
            copy.magic != kFrameMagic || copy.version != kFrameVersion ||
            copy.struct_size != sizeof(NP2FrameSharedState)) {
            continue;
        }

        snapshot.width = copy.width;
        snapshot.height = copy.height;
        snapshot.format = copy.format;
        snapshot.handles[0] = copy.handles[0];
        snapshot.handles[1] = copy.handles[1];
        snapshot.writeIndex = copy.write_index & 1u;
        // El mapping se abre en solo lectura: nada de interlocked aquí. El
        // contador ya viene en la copia coherente que protege `sequence`.
        snapshot.frameCounter = static_cast<int64_t>(copy.frame_counter);
        snapshot.generation = copy.generation;
        return snapshot.width >= 16 && snapshot.height >= 16;
    }
    return false;
}

bool CrtLayer::OpenSharedTextures(HANDLE emulatorProcess, const FrameSnapshot& snapshot) {
    ReleaseSharedTextures();
    lastOpenAttempt_ = GetTickCount64();
    if (!snapshot.handles[0] || !snapshot.handles[1]) return false;

    // Los handles que devuelve D3D9Ex (pSharedHandle) son "shared handles"
    // globales: OpenSharedResource los acepta tal cual desde otro proceso y
    // DuplicateHandle los rechaza con ERROR_INVALID_HANDLE. Solo si el driver
    // entregara un handle normal se intenta duplicar como alternativa.
    (void)emulatorProcess;

    for (int i = 0; i < 2; ++i) {
        const HANDLE shared =
            reinterpret_cast<HANDLE>(static_cast<uintptr_t>(snapshot.handles[i]));
        HRESULT hr = device_->OpenSharedResource(shared, IID_PPV_ARGS(&sharedTextures_[i]));
        if (FAILED(hr) || !sharedTextures_[i]) {
            HANDLE duplicated = nullptr;
            if (emulatorProcess &&
                DuplicateHandle(emulatorProcess, shared, GetCurrentProcess(), &duplicated,
                                0, FALSE, DUPLICATE_SAME_ACCESS) &&
                duplicated) {
                hr = device_->OpenSharedResource(duplicated, IID_PPV_ARGS(&sharedTextures_[i]));
                CloseHandle(duplicated);
            }
        }
        if (SUCCEEDED(hr) && sharedTextures_[i]) {
            hr = device_->CreateShaderResourceView(sharedTextures_[i].Get(), nullptr, &sharedSrv_[i]);
        }
        if (FAILED(hr) || !sharedTextures_[i] || !sharedSrv_[i]) {
            if (!sharedOpenFailed_ && logger_) {
                logger_(L"OpenSharedResource falló para la textura CRT #" +
                        std::to_wstring(i) + L". Handle=0x" +
                        std::to_wstring(snapshot.handles[i]) + L" HRESULT=" + Hex(hr));
            }
            sharedOpenFailed_ = true;
            ReleaseSharedTextures();
            return false;
        }
        sharedHandleValues_[i] = snapshot.handles[i];
    }

    sharedWidth_ = snapshot.width;
    sharedHeight_ = snapshot.height;
    sharedGeneration_ = snapshot.generation;
    sharedOpenFailed_ = false;
    if (logger_) {
        logger_(L"Textura compartida de NP2kai abierta: " +
                std::to_wstring(sharedWidth_) + L"x" + std::to_wstring(sharedHeight_) + L".");
    }
    return true;
}

void CrtLayer::ReleaseSharedTextures() {
    for (auto& srv : sharedSrv_) srv.Reset();
    for (auto& texture : sharedTextures_) texture.Reset();
    stagingTex_.Reset();
    sharedHandleValues_[0] = 0;
    sharedHandleValues_[1] = 0;
    sharedWidth_ = 0;
    sharedHeight_ = 0;
    sharedGeneration_ = 0;
}

// Diagnóstico: brillo medio (0-255) del fotograma que NP2kai publica. Permite
// distinguir "NP2kai pinta negro" de "la capa CRT no pinta". Devuelve true si
// se muestreó en esta llamada (para muestrear la salida en el mismo fotograma).
bool CrtLayer::SampleSourceBrightness(const FrameSnapshot& snapshot) {
    const ULONGLONG now = GetTickCount64();
    if (now - lastSampleTick_ < 1500) return false;
    lastSampleTick_ = now;
    sourceBrightness_ = -1;
    if (!device_ || !context_ || snapshot.writeIndex > 1 ||
        !sharedTextures_[snapshot.writeIndex] ||
        snapshot.width == 0 || snapshot.height == 0) {
        return false;
    }
    ID3D11Texture2D* source = sharedTextures_[snapshot.writeIndex].Get();
    D3D11_TEXTURE2D_DESC desc{};
    source->GetDesc(&desc);
    if (desc.Format != DXGI_FORMAT_B8G8R8A8_UNORM &&
        desc.Format != DXGI_FORMAT_R8G8B8A8_UNORM &&
        desc.Format != DXGI_FORMAT_B8G8R8X8_UNORM) {
        if (logger_) {
            logger_(L"CRT muestreo: formato no soportado " +
                    std::to_wstring(static_cast<int>(desc.Format)));
        }
        return false;
    }
    if (stagingTex_) {
        D3D11_TEXTURE2D_DESC stagingDesc{};
        stagingTex_->GetDesc(&stagingDesc);
        if (stagingDesc.Width != desc.Width || stagingDesc.Height != desc.Height ||
            stagingDesc.Format != desc.Format) {
            stagingTex_.Reset();
        }
    }
    if (!stagingTex_) {
        D3D11_TEXTURE2D_DESC staging = desc;
        staging.Usage = D3D11_USAGE_STAGING;
        staging.BindFlags = 0;
        staging.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
        staging.MiscFlags = 0;
        staging.MipLevels = 1;
        staging.ArraySize = 1;
        staging.SampleDesc.Count = 1;
        staging.SampleDesc.Quality = 0;
        const HRESULT hrCreate = device_->CreateTexture2D(&staging, nullptr, &stagingTex_);
        if (FAILED(hrCreate)) {
            if (logger_) {
                logger_(L"CRT muestreo: CreateTexture2D falló HRESULT=" +
                        std::to_wstring(static_cast<unsigned long>(hrCreate)));
            }
            return false;
            return false;
        }
    }
    context_->CopySubresourceRegion(stagingTex_.Get(), 0, 0, 0, 0, source, 0, nullptr);
    D3D11_MAPPED_SUBRESOURCE mapped{};
    const HRESULT hrMap = context_->Map(stagingTex_.Get(), 0, D3D11_MAP_READ, 0, &mapped);
    if (FAILED(hrMap)) {
        if (logger_) {
            logger_(L"CRT muestreo: Map falló HRESULT=" +
                    std::to_wstring(static_cast<unsigned long>(hrMap)));
        }
        return false;
    }
    const auto* bytes = static_cast<const unsigned char*>(mapped.pData);
    unsigned long long total = 0;
    unsigned long long count = 0;
    for (UINT y = 0; y < desc.Height; ++y) {
        const unsigned char* row = bytes + static_cast<size_t>(y) * mapped.RowPitch;
        for (UINT x = 0; x < desc.Width; ++x) {
            const unsigned char* px = row + x * 4;
            total += (static_cast<unsigned long long>(px[0]) + px[1] + px[2]) / 3;
            ++count;
        }
    }
    context_->Unmap(stagingTex_.Get(), 0);
    sourceBrightness_ = count ? static_cast<int>(total / count) : -1;
    return true;
}

// Diagnóstico: brillo medio del backbuffer que el CRT presenta realmente.
void CrtLayer::SampleOutputBrightness() {
    const ULONGLONG now = GetTickCount64();
    if (now - lastOutSampleTick_ < 1500) return;
    lastOutSampleTick_ = now;
    outputBrightness_ = -1;
    if (!context_ || !backBufferRtv_) return;
    ID3D11Resource* resource = nullptr;
    backBufferRtv_->GetResource(&resource);
    if (!resource) return;
    ID3D11Texture2D* backBuffer = nullptr;
    const HRESULT hrQuery = resource->QueryInterface(
        __uuidof(ID3D11Texture2D), reinterpret_cast<void**>(&backBuffer));
    resource->Release();
    if (FAILED(hrQuery) || !backBuffer) return;
    D3D11_TEXTURE2D_DESC desc{};
    backBuffer->GetDesc(&desc);
    if (desc.Format != DXGI_FORMAT_B8G8R8A8_UNORM &&
        desc.Format != DXGI_FORMAT_R8G8B8A8_UNORM &&
        desc.Format != DXGI_FORMAT_B8G8R8X8_UNORM) {
        backBuffer->Release();
        return;
    }
    if (stagingOut_) {
        D3D11_TEXTURE2D_DESC stagingDesc{};
        stagingOut_->GetDesc(&stagingDesc);
        if (stagingDesc.Width != desc.Width || stagingDesc.Height != desc.Height ||
            stagingDesc.Format != desc.Format) {
            stagingOut_.Reset();
        }
    }
    if (!stagingOut_) {
        D3D11_TEXTURE2D_DESC staging = desc;
        staging.Usage = D3D11_USAGE_STAGING;
        staging.BindFlags = 0;
        staging.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
        staging.MiscFlags = 0;
        staging.MipLevels = 1;
        staging.ArraySize = 1;
        staging.SampleDesc.Count = 1;
        staging.SampleDesc.Quality = 0;
        if (FAILED(device_->CreateTexture2D(&staging, nullptr, &stagingOut_))) {
            backBuffer->Release();
            return;
        }
    }
    context_->CopyResource(stagingOut_.Get(), backBuffer);
    backBuffer->Release();
    D3D11_MAPPED_SUBRESOURCE mapped{};
    if (FAILED(context_->Map(stagingOut_.Get(), 0, D3D11_MAP_READ, 0, &mapped))) return;
    const auto* bytes = static_cast<const unsigned char*>(mapped.pData);
    unsigned long long total = 0;
    unsigned long long count = 0;
    for (UINT y = 0; y < desc.Height; ++y) {
        const unsigned char* row = bytes + static_cast<size_t>(y) * mapped.RowPitch;
        for (UINT x = 0; x < desc.Width; ++x) {
            const unsigned char* px = row + x * 4;
            total += (static_cast<unsigned long long>(px[0]) + px[1] + px[2]) / 3;
            ++count;
        }
    }
    context_->Unmap(stagingOut_.Get(), 0);
    outputBrightness_ = count ? static_cast<int>(total / count) : -1;
}

void CrtLayer::ReleaseFrameTextures() {
    sceneSrv_.Reset();
    sceneRtv_.Reset();
    sceneTexture_.Reset();
    glowSrvA_.Reset();
    glowRtvA_.Reset();
    glowTextureA_.Reset();
    glowSrvB_.Reset();
    glowRtvB_.Reset();
    glowTextureB_.Reset();
}

void CrtLayer::ReleaseOutput() {
    backBufferRtv_.Reset();
    if (swapChain_) swapChain_.Reset();
}

bool CrtLayer::EnsureFrameTextures(UINT width, UINT height) {
    if (sceneTexture_ && glowTextureA_ && glowTextureB_ &&
        sceneWidth_ == width && sceneHeight_ == height) {
        return true;
    }
    ReleaseFrameTextures();

    D3D11_TEXTURE2D_DESC desc{};
    desc.Width = width;
    desc.Height = height;
    desc.MipLevels = 1;
    desc.ArraySize = 1;
    desc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    desc.SampleDesc.Count = 1;
    desc.Usage = D3D11_USAGE_DEFAULT;
    desc.BindFlags = D3D11_BIND_SHADER_RESOURCE | D3D11_BIND_RENDER_TARGET;

    if (FAILED(device_->CreateTexture2D(&desc, nullptr, &sceneTexture_)) ||
        FAILED(device_->CreateShaderResourceView(sceneTexture_.Get(), nullptr, &sceneSrv_)) ||
        FAILED(device_->CreateRenderTargetView(sceneTexture_.Get(), nullptr, &sceneRtv_))) {
        if (logger_) logger_(L"No se pudo crear la textura de escena CRT.");
        return false;
    }

    desc.Width = std::max<UINT>(1, width / 4);
    desc.Height = std::max<UINT>(1, height / 4);
    if (FAILED(device_->CreateTexture2D(&desc, nullptr, &glowTextureA_)) ||
        FAILED(device_->CreateShaderResourceView(glowTextureA_.Get(), nullptr, &glowSrvA_)) ||
        FAILED(device_->CreateRenderTargetView(glowTextureA_.Get(), nullptr, &glowRtvA_)) ||
        FAILED(device_->CreateTexture2D(&desc, nullptr, &glowTextureB_)) ||
        FAILED(device_->CreateShaderResourceView(glowTextureB_.Get(), nullptr, &glowSrvB_)) ||
        FAILED(device_->CreateRenderTargetView(glowTextureB_.Get(), nullptr, &glowRtvB_))) {
        if (logger_) logger_(L"No se pudo crear la textura de resplandor CRT.");
        return false;
    }

    sceneWidth_ = width;
    sceneHeight_ = height;
    return true;
}

void CrtLayer::AttachVisual() {
    if (attached_ || !rootVisual_ || !visual_ || !dcomp_) return;
    HRESULT hr;
    if (webViewVisual_) {
        hr = rootVisual_->AddVisual(visual_.Get(), FALSE, webViewVisual_.Get());
    } else {
        hr = rootVisual_->AddVisual(visual_.Get(), TRUE, nullptr);
    }
    if (FAILED(hr)) {
        if (logger_) logger_(L"No se pudo insertar el visual CRT bajo el overlay. HRESULT=" + Hex(hr));
        return;
    }
    dcomp_->Commit();
    attached_ = true;
    if (logger_) logger_(L"Visual CRT conectado bajo el WebView2.");
}

bool CrtLayer::RenderFrame(HWND emulatorWindow, const FrameSnapshot& snapshot) {
    if (!EnsureOutput()) return false;

    const UINT index = snapshot.writeIndex & 1u;
    ID3D11ShaderResourceView* frameSrv = sharedSrv_[index].Get();
    if (!frameSrv) return false;
    if (!EnsureFrameTextures(snapshot.width, snapshot.height)) return false;

    UINT quadLeft = 0;
    UINT quadTop = 0;
    UINT quadWidth = outputWidth_;
    UINT quadHeight = outputHeight_;
    if (emulatorWindow && IsWindow(emulatorWindow)) {
        RECT client{};
        if (GetClientRect(emulatorWindow, &client)) {
            POINT points[2] = {
                {client.left, client.top},
                {client.right, client.bottom}
            };
            MapWindowPoints(emulatorWindow, hostWindow_, points, 2);
            if (points[1].x > points[0].x && points[1].y > points[0].y) {
                quadLeft = static_cast<UINT>(std::max<LONG>(0, points[0].x));
                quadTop = static_cast<UINT>(std::max<LONG>(0, points[0].y));
                quadWidth = static_cast<UINT>(std::min<LONG>(
                    static_cast<LONG>(outputWidth_) - static_cast<LONG>(quadLeft),
                    points[1].x - points[0].x));
                quadHeight = static_cast<UINT>(std::min<LONG>(
                    static_cast<LONG>(outputHeight_) - static_cast<LONG>(quadTop),
                    points[1].y - points[0].y));
            }
        }
    }
    if (quadWidth < 2 || quadHeight < 2) {
        quadLeft = 0;
        quadTop = 0;
        quadWidth = outputWidth_;
        quadHeight = outputHeight_;
    }

    if (logger_ &&
        (loggedQuad_[0] != quadLeft || loggedQuad_[1] != quadTop ||
         loggedQuad_[2] != quadWidth || loggedQuad_[3] != quadHeight ||
         loggedQuad_[4] != snapshot.width || loggedQuad_[5] != snapshot.height)) {
        loggedQuad_[0] = quadLeft;
        loggedQuad_[1] = quadTop;
        loggedQuad_[2] = quadWidth;
        loggedQuad_[3] = quadHeight;
        loggedQuad_[4] = snapshot.width;
        loggedQuad_[5] = snapshot.height;
        logger_(L"CRT quad: " + std::to_wstring(quadLeft) + L"," +
                std::to_wstring(quadTop) + L" " + std::to_wstring(quadWidth) +
                L"x" + std::to_wstring(quadHeight) + L" fuente " +
                std::to_wstring(snapshot.width) + L"x" +
                std::to_wstring(snapshot.height) + L" salida " +
                std::to_wstring(outputWidth_) + L"x" +
                std::to_wstring(outputHeight_));
    }

    // Modo 0 = CRT principal; 1/2 = shaders de Shader Plus. Son excluyentes:
    // los parámetros del CRT no se suman nunca a los de Shader Plus.
    const int mode = (settings_.mode == 1 || settings_.mode == 2) ? settings_.mode : 0;
    const bool shaderPlus = mode != 0;
    const bool effectsOn = shaderPlus || settings_.enabled;

    float scan = 0.0f;
    float mask = 0.0f;
    float vignette = 0.0f;
    float curvature = 0.0f;
    float glow = 0.0f;
    float brightness = 0.0f;
    float contrast = 1.0f;
    float signalType = 0.0f;
    float dither = 0.0f;
    float rainbow = 0.0f;
    float region = 1.0f;
    float temperature = 0.0f;
    float maskType = 0.0f;
    float textAuto = 0.0f;
    float textZone = 0.0f;
    float textShow = 0.0f;
    float zone[4] = {0.0f, 0.0f, 1.0f, 1.0f};
    float compare = 0.0f;
    float glowThreshold = 0.55f;
    float glowSpread = 2.5f;

    if (mode == 0) {
        scan = effectsOn && settings_.scanEnabled
            ? std::clamp(settings_.scan * 0.0075f, 0.0f, 0.75f) : 0.0f;
        mask = effectsOn && settings_.maskEnabled
            ? std::clamp(settings_.mask * 0.01f, 0.0f, 1.0f) : 0.0f;
        vignette = effectsOn && settings_.vignetteEnabled
            ? std::clamp(settings_.vignette * 0.01f, 0.0f, 1.0f) : 0.0f;
        curvature = effectsOn && settings_.curvatureEnabled
            ? std::clamp(settings_.curvature * 0.01f, 0.0f, 1.0f) : 0.0f;
        glow = effectsOn && settings_.glowEnabled
            ? std::clamp(settings_.glow * 0.01f, 0.0f, 1.0f) : 0.0f;
        brightness = effectsOn ? (settings_.brightness - 100) * 0.01f : 0.0f;
        contrast = effectsOn
            ? std::clamp(settings_.contrast * 0.01f, 0.1f, 3.0f) : 1.0f;
        maskType = 1.0f;   // el CRT clásico siempre usó rejilla de apertura
        textAuto = 1.0f;
    } else if (mode == 1) {
        // Best Dithering: máscara fina, scanlines suaves y glow fijos.
        signalType = static_cast<float>(std::clamp(settings_.bdSignal, 0, 4));
        dither = std::clamp(settings_.bdDither * 0.01f, 0.0f, 1.0f);
        rainbow = std::clamp(settings_.bdRainbow * 0.01f, 0.0f, 1.0f);
        region = static_cast<float>(std::clamp(settings_.bdRegion, 0, 2));
        temperature = static_cast<float>(std::clamp(settings_.bdTemp, 0, 2));
        maskType = 2.0f;
        scan = 0.16f;
        mask = 0.30f;
        vignette = 0.10f;
        glow = 0.24f;
        textAuto = 1.0f;
        glowThreshold = 0.42f;
        glowSpread = 2.2f;
    } else {
        // Retro TV Filter: todos los controles vienen del panel.
        signalType = static_cast<float>(std::clamp(settings_.rtSignal, 0, 6));
        dither = 0.5f;
        rainbow = (settings_.rtSignal >= 3) ? 0.62f : 0.30f;
        region = static_cast<float>(std::clamp(settings_.rtRegion, 0, 2));
        temperature = static_cast<float>(std::clamp(settings_.rtTemp, 0, 2));
        maskType = static_cast<float>(std::clamp(settings_.rtMaskType, 0, 3));
        scan = std::clamp(settings_.rtScan * 0.0075f, 0.0f, 0.75f);
        mask = std::clamp(settings_.rtMask * 0.01f, 0.0f, 1.0f);
        vignette = std::clamp(settings_.rtVignette * 0.01f, 0.0f, 1.0f);
        curvature = settings_.rtCurved
            ? std::clamp(settings_.rtCurvature * 0.01f, 0.0f, 1.0f) : 0.0f;
        glow = std::clamp(settings_.rtGlow * 0.01f, 0.0f, 1.0f);
        textAuto = std::clamp(settings_.rtTextAuto * 0.01f, 0.0f, 1.0f);
        textZone = settings_.rtTextZone ? 1.0f : 0.0f;
        textShow = settings_.rtTextShow ? 1.0f : 0.0f;
        zone[0] = std::clamp(settings_.rtZoneX, 0, 99) * 0.01f;
        zone[1] = std::clamp(settings_.rtZoneY, 0, 99) * 0.01f;
        zone[2] = std::clamp(settings_.rtZoneW, 1, 100) * 0.01f;
        zone[3] = std::clamp(settings_.rtZoneH, 1, 100) * 0.01f;
        glowThreshold = 0.45f;
        glowSpread = 2.7f;
    }

    compare = std::clamp(settings_.compare, 0, 100) * 1.0f;

    context_->IASetInputLayout(nullptr);
    context_->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
    context_->VSSetShader(vertexShader_.Get(), nullptr, 0);
    ID3D11SamplerState* activeSampler =
        settings_.pixelExact && pointSampler_ ? pointSampler_.Get() : sampler_.Get();
    context_->PSSetSamplers(0, 1, &activeSampler);

    const float black[4] = {0.0f, 0.0f, 0.0f, 1.0f};
    context_->ClearRenderTargetView(backBufferRtv_.Get(), black);

    // Paso 1: frame -> escena (resolución nativa, brillo/contraste).
    {
        D3D11_VIEWPORT viewport{0.0f, 0.0f,
            static_cast<float>(snapshot.width), static_cast<float>(snapshot.height), 0.0f, 1.0f};
        context_->RSSetViewports(1, &viewport);
        ID3D11RenderTargetView* target = sceneRtv_.Get();
        context_->OMSetRenderTargets(1, &target, nullptr);
        context_->PSSetShader(signalShader_.Get(), nullptr, 0);

        SignalConstants constants{};
        constants.brightness = brightness;
        constants.contrast = contrast;
        constants.mode = static_cast<float>(mode);
        constants.signalType = signalType;
        constants.dither = dither;
        constants.rainbow = rainbow;
        constants.region = region;
        constants.temperature = temperature;
        constants.sourceWidth = static_cast<float>(snapshot.width);
        constants.sourceHeight = static_cast<float>(snapshot.height);
        context_->UpdateSubresource(signalConstants_.Get(), 0, nullptr, &constants, 0, 0);
        ID3D11Buffer* buffer = signalConstants_.Get();
        context_->PSSetConstantBuffers(0, 1, &buffer);
        ID3D11ShaderResourceView* source = frameSrv;
        context_->PSSetShaderResources(0, 1, &source);
        context_->Draw(3, 0);
    }

    // Paso 2: resplandor a 1/4 de resolución (horizontal + vertical).
    if (glow > 0.0f) {
        D3D11_VIEWPORT viewport{0.0f, 0.0f,
            static_cast<float>(std::max<UINT>(1, snapshot.width / 4)),
            static_cast<float>(std::max<UINT>(1, snapshot.height / 4)), 0.0f, 1.0f};
        context_->RSSetViewports(1, &viewport);
        context_->PSSetShader(blurShader_.Get(), nullptr, 0);

        BlurConstants constants{};
        constants.texelX = 1.0f / static_cast<float>(snapshot.width);
        constants.texelY = 1.0f / static_cast<float>(snapshot.height);
        constants.dirX = 1.0f;
        constants.dirY = 0.0f;
        constants.threshold = glowThreshold;
        constants.spread = glowSpread;
        context_->UpdateSubresource(blurConstants_.Get(), 0, nullptr, &constants, 0, 0);
        ID3D11Buffer* buffer = blurConstants_.Get();
        context_->PSSetConstantBuffers(0, 1, &buffer);

        ID3D11RenderTargetView* glowTarget = glowRtvA_.Get();
        context_->OMSetRenderTargets(1, &glowTarget, nullptr);
        ID3D11ShaderResourceView* source = sceneSrv_.Get();
        context_->PSSetShaderResources(0, 1, &source);
        context_->Draw(3, 0);

        constants.texelX = 1.0f / static_cast<float>(std::max<UINT>(1, snapshot.width / 4));
        constants.texelY = 1.0f / static_cast<float>(std::max<UINT>(1, snapshot.height / 4));
        constants.dirX = 0.0f;
        constants.dirY = 1.0f;
        constants.threshold = 0.0f;
        constants.spread = 1.6f;
        context_->UpdateSubresource(blurConstants_.Get(), 0, nullptr, &constants, 0, 0);

        glowTarget = glowRtvB_.Get();
        context_->OMSetRenderTargets(1, &glowTarget, nullptr);
        source = glowSrvA_.Get();
        context_->PSSetShaderResources(0, 1, &source);
        context_->Draw(3, 0);
    }

    // Paso 3: pantalla (scanlines, máscara, viñeta, curvatura, glow).
    {
        D3D11_VIEWPORT viewport{0.0f, 0.0f,
            static_cast<float>(outputWidth_), static_cast<float>(outputHeight_), 0.0f, 1.0f};
        context_->RSSetViewports(1, &viewport);
        ID3D11RenderTargetView* target = backBufferRtv_.Get();
        context_->OMSetRenderTargets(1, &target, nullptr);
        context_->PSSetShader(screenShader_.Get(), nullptr, 0);

        ScreenConstants constants{};
        constants.quad[0] = static_cast<float>(quadLeft);
        constants.quad[1] = static_cast<float>(quadTop);
        constants.quad[2] = static_cast<float>(quadWidth);
        constants.quad[3] = static_cast<float>(quadHeight);
        constants.source[0] = static_cast<float>(snapshot.width);
        constants.source[1] = static_cast<float>(snapshot.height);
        constants.output[0] = static_cast<float>(outputWidth_);
        constants.output[1] = static_cast<float>(outputHeight_);
        constants.effects[0] = scan;
        constants.effects[1] = mask;
        constants.effects[2] = vignette;
        constants.effects[3] = curvature;
        constants.extra[0] = glow > 0.0f ? glow : 0.0f;
        constants.extra[1] = maskType;
        constants.extra[2] = textAuto;
        constants.extra[3] = textZone;
        constants.zone[0] = zone[0];
        constants.zone[1] = zone[1];
        constants.zone[2] = zone[2];
        constants.zone[3] = zone[3];
        constants.flags[0] = static_cast<float>(mode);
        constants.flags[1] = textShow;
        constants.flags[2] = compare;
        constants.flags[3] = 0.0f;

        context_->UpdateSubresource(screenConstants_.Get(), 0, nullptr, &constants, 0, 0);
        ID3D11Buffer* buffer = screenConstants_.Get();
        context_->PSSetConstantBuffers(0, 1, &buffer);

        ID3D11ShaderResourceView* sources[3] = {sceneSrv_.Get(), glowSrvB_.Get(), frameSrv};
        context_->PSSetShaderResources(0, 3, sources);
        context_->Draw(3, 0);
    }

    // Evita que la escena quede enlazada como entrada y salida a la vez.
    ID3D11ShaderResourceView* nulls[3] = {nullptr, nullptr, nullptr};
    context_->PSSetShaderResources(0, 3, nulls);
    context_->OMSetRenderTargets(0, nullptr, nullptr);

    // El backbuffer solo es legible antes de Present (después, su contenido es
    // indefinido): se muestrea justo antes, en el mismo fotograma que el origen.
    if (pendingOutputSample_) {
        pendingOutputSample_ = false;
        SampleOutputBrightness();
    }
    const HRESULT present = swapChain_->Present(0, 0);
    presentedOnce_ = true;
    if (present == DXGI_ERROR_DEVICE_REMOVED || present == DXGI_ERROR_DEVICE_RESET) {
        if (logger_) logger_(L"El dispositivo D3D11 se perdió; se muestra NP2kai sin filtrar.");
        // Quitar el contenido deja visible el child del emulador en vez de
        // congelar el último fotograma filtrado.
        if (visual_) visual_->SetContent(nullptr);
        if (dcomp_) dcomp_->Commit();
        attached_ = false;
        ready_ = false;
        return false;
    }

    return true;
}

void CrtLayer::Update(HWND emulatorWindow, HANDLE emulatorProcess) {
    if (!ready_) return;

    FrameSnapshot snapshot{};
    if (!PollSharedState(snapshot)) return;
    if (!snapshot.handles[0] || !snapshot.handles[1]) return;

    if (snapshot.generation != sharedGeneration_ ||
        !sharedTextures_[0] || !sharedTextures_[1]) {
        if (sharedOpenFailed_ && GetTickCount64() - lastOpenAttempt_ < 1000) {
            return;
        }
        if (!OpenSharedTextures(emulatorProcess, snapshot)) return;
    }

    pendingOutputSample_ = SampleSourceBrightness(snapshot);

    if (!dirty_ && snapshot.frameCounter >= 0 && snapshot.frameCounter == lastFrameCounter_) {
        // Sin fotograma nuevo no se repinta: DirectComposition conserva el
        // último contenido presentado.
        return;
    }

    lastEmulator_ = emulatorWindow;
    if (!RenderFrame(emulatorWindow, snapshot)) return;

    if (snapshot.frameCounter >= 0) lastFrameCounter_ = snapshot.frameCounter;
    hasFrame_ = true;
    dirty_ = false;

    ++fpsFrames_;
    const ULONGLONG now = GetTickCount64();
    if (fpsWindowStart_ == 0) fpsWindowStart_ = now;
    if (now - fpsWindowStart_ >= 1000) {
        fps_ = static_cast<double>(fpsFrames_) * 1000.0 /
               static_cast<double>(now - fpsWindowStart_);
        fpsFrames_ = 0;
        fpsWindowStart_ = now;
    }

    AttachVisual();
}
