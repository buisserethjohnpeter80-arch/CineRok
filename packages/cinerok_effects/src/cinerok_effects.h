#ifndef CINEROK_EFFECTS_H_
#define CINEROK_EFFECTS_H_

#include <stdint.h>

#if defined(_WIN32)
#define FFI_PLUGIN_EXPORT __declspec(dllexport)
#else
#define FFI_PLUGIN_EXPORT __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

// Applies a warm color grade to an RGBA buffer in place. Returns zero on success.
FFI_PLUGIN_EXPORT int32_t cinerok_apply_warm_tint(uint8_t* rgba,
                                                 uintptr_t pixel_count,
                                                 float amount);

#ifdef __cplusplus
}
#endif

#endif  // CINEROK_EFFECTS_H_
