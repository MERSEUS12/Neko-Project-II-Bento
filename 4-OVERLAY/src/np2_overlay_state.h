#ifndef NP2_OVERLAY_STATE_H
#define NP2_OVERLAY_STATE_H

#include <stdint.h>

#define NP2_OVERLAY_STATE_MAPPING_NAME L"Local\\NP2kaiOverlayState"
#define NP2_OVERLAY_STATE_MAGIC 0x4E50324FUL
#define NP2_OVERLAY_STATE_VERSION 1u

enum NP2OverlayRenderer {
    NP2_OVERLAY_RENDERER_UNKNOWN = 0,
    NP2_OVERLAY_RENDERER_D3D9 = 1
};

enum NP2OverlayPresentationMode {
    NP2_OVERLAY_MODE_STOPPED = 0,
    NP2_OVERLAY_MODE_TRANSITION = 1,
    NP2_OVERLAY_MODE_WINDOWED = 2,
    NP2_OVERLAY_MODE_BORDERLESS = 3,
    NP2_OVERLAY_MODE_EXCLUSIVE = 4
};

#pragma pack(push, 8)
typedef struct NP2OverlaySharedState {
    uint32_t magic;
    uint32_t version;
    uint32_t struct_size;
    volatile int32_t sequence;
    uint32_t process_id;
    uint32_t renderer;
    uint32_t presentation_mode;
    uint32_t flags;
    uint64_t window_handle;
    uint64_t updated_tick_ms;
    uint64_t reserved;
} NP2OverlaySharedState;
#pragma pack(pop)

static_assert(sizeof(NP2OverlaySharedState) == 56, "NP2 overlay shared-state ABI mismatch");

#endif
