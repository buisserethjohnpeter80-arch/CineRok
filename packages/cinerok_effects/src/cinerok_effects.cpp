#include "cinerok_effects.h"

#include <algorithm>
#include <cmath>

namespace {
uint8_t blend_channel(uint8_t source, float target, float amount) {
  const float value = static_cast<float>(source) * (1.0f - amount) + target * amount;
  return static_cast<uint8_t>(std::clamp(std::lround(value), 0L, 255L));
}
}  // namespace

extern "C" FFI_PLUGIN_EXPORT int32_t cinerok_apply_warm_tint(
    uint8_t* rgba, uintptr_t pixel_count, float amount) {
  if (rgba == nullptr || !std::isfinite(amount) || amount < 0.0f || amount > 1.0f) {
    return 1;
  }

  for (uintptr_t pixel = 0; pixel < pixel_count; ++pixel) {
    const uintptr_t offset = pixel * 4;
    rgba[offset] = blend_channel(rgba[offset], 255.0f, amount * 0.22f);
    rgba[offset + 1] = blend_channel(rgba[offset + 1], 174.0f, amount * 0.12f);
    rgba[offset + 2] = blend_channel(rgba[offset + 2], 72.0f, amount * 0.18f);
  }
  return 0;
}
