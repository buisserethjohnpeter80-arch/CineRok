#include <cassert>
#include <cmath>
#include <cstdint>
#include "../android/app/src/main/cpp/rgb_motion.h"

int main() {
  RGBMotionControls controls;
  for (int mode = 0; mode < 8; ++mode) {
    const auto first = evaluateRGBMotionV2(
        static_cast<RGBMode>(mode), 1.375, 0.65f, 0.5f, 32.0f, 27U, controls);
    const auto repeated = evaluateRGBMotionV2(
        static_cast<RGBMode>(mode), 1.375, 0.65f, 0.5f, 32.0f, 27U, controls);
    assert(std::isfinite(first.x) && std::isfinite(first.y) && std::isfinite(first.radial));
    assert(first.x == repeated.x && first.y == repeated.y && first.radial == repeated.radial);
    assert(std::abs(first.x) <= 1.0f && std::abs(first.y) <= 1.0f && first.radial <= 1.0f);

    const auto zeroIntensity = evaluateRGBMotionV2(
        static_cast<RGBMode>(mode), 1.375, 0.0f, 0.5f, 32.0f, 27U, controls);
    assert(zeroIntensity.x == 0.0f && zeroIntensity.y == 0.0f &&
           zeroIntensity.radial == 0.0f);
  }

  controls.burst_probability = 1.0f;
  for (uint32_t seed = 0; seed < 64; ++seed) {
    for (int frame = 0; frame < 120; ++frame) {
      const auto glitch = evaluateRGBMotionV2(
          RGBMode::Glitch, frame / 30.0, 1.0f, 1.0f, 90.0f, seed, controls);
      assert(std::hypot(glitch.x, glitch.y) <= 1.00001f);
    }
  }

  controls.burst_probability = 0.0f;
  const auto disabledBurst = evaluateRGBMotionV2(
      RGBMode::Glitch, 2.0, 0.8f, 0.7f, 0.0f, 9U, controls);
  assert(disabledBurst.x == 0.0f && disabledBurst.y == 0.0f);

  controls.burst_probability = 1.0f;
  controls.attack_seconds = 0.0f;
  controls.hold_seconds = 0.25f;
  controls.recovery_seconds = 0.0f;
  const auto staticGlitchA = evaluateRGBMotionV2(
      RGBMode::Glitch, 0.0, 0.8f, 0.0f, 0.0f, 9U, controls);
  const auto staticGlitchB = evaluateRGBMotionV2(
      RGBMode::Glitch, 5.0, 0.8f, 0.0f, 0.0f, 9U, controls);
  assert(staticGlitchA.x == staticGlitchB.x && staticGlitchA.y == staticGlitchB.y);
  assert(std::hypot(staticGlitchA.x, staticGlitchA.y) > 0.0f);

  controls.pulse_minimum = 0.2f;
  controls.phase_degrees = 0.0f;
  const auto stoppedPulse = evaluateRGBMotionV2(
      RGBMode::Pulse, 42.0, 0.65f, 0.0f, 0.0f, 1U, controls);
  assert(std::abs(stoppedPulse.x - 0.13f) < 0.0001f);

  const auto safeNonFinite = evaluateRGBMotionV2(
      RGBMode::Orbit, std::nan(""), std::nanf(""), std::nanf(""),
      std::nanf(""), 1U, controls);
  assert(std::isfinite(safeNonFinite.x) && std::isfinite(safeNonFinite.y));
}
