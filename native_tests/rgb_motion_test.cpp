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

  controls.burst_probability = 0.0f;
  controls.preset_version = 2;
  controls.attack_seconds = 0.0f;
  controls.hold_seconds = 0.25f;
  controls.recovery_seconds = 0.0f;
  const auto staticGlitchA = evaluateRGBMotionV2(
      RGBMode::Glitch, 0.0, 0.8f, 0.0f, 0.0f, 9U, controls);
  const auto staticGlitchB = evaluateRGBMotionV2(
      RGBMode::Glitch, 5.0, 0.8f, 0.0f, 0.0f, 9U, controls);
  assert(staticGlitchA.x == staticGlitchB.x && staticGlitchA.y == staticGlitchB.y);
  assert(std::hypot(staticGlitchA.x, staticGlitchA.y) > 0.0f);

  controls.burst_probability = 1.0f;
  controls.pulse_minimum = 0.2f;
  controls.phase_degrees = 0.0f;
  const auto stoppedPulse = evaluateRGBMotionV2(
      RGBMode::Pulse, 42.0, 0.65f, 0.0f, 0.0f, 1U, controls);
  assert(std::abs(stoppedPulse.x - 0.13f) < 0.0001f);

  controls.preset_version = 2;
  const auto vertical = evaluateRGBMotionV2(
      RGBMode::Vertical, 0.0, 1.0f, 0.0f, 90.0f, 1U, controls);
  assert(std::abs(vertical.x) < 0.00001f && std::abs(vertical.y - 1.0f) < 0.00001f);

  const auto shake = evaluateRGBMotionV2(
      RGBMode::Shake, 0.137, 0.45f, 0.65f, 0.0f, 17U, controls);
  const auto rotatedShake = evaluateRGBMotionV2(
      RGBMode::Shake, 0.137, 0.45f, 0.65f, 90.0f, 17U, controls);
  assert(std::hypot(shake.x, shake.y) <= 0.450001f);
  assert(std::abs(rotatedShake.x + shake.y) < 0.00001f);
  assert(std::abs(rotatedShake.y - shake.x) < 0.00001f);
  const auto stoppedShakeA = evaluateRGBMotionV2(
      RGBMode::Shake, 0.0, 0.45f, 0.0f, 0.0f, 17U, controls);
  const auto stoppedShakeB = evaluateRGBMotionV2(
      RGBMode::Shake, 8.0, 0.45f, 0.0f, 0.0f, 17U, controls);
  assert(std::hypot(stoppedShakeA.x, stoppedShakeA.y) > 0.1f);
  assert(stoppedShakeA.x == stoppedShakeB.x && stoppedShakeA.y == stoppedShakeB.y);

  RGBMotionControls legacyControls = controls;
  legacyControls.preset_version = 1;
  const auto legacyStoppedShake = evaluateRGBMotionV2(
      RGBMode::Shake, 0.0, 0.45f, 0.0f, 0.0f, 17U, legacyControls);
  assert(std::abs(legacyStoppedShake.x) < 0.00001f);
  assert(std::abs(legacyStoppedShake.y -
                  0.45f * 0.6f * 0.6f * std::sin(0.37)) < 0.00001f);
  legacyControls.burst_probability = 0.0f;
  const auto legacyStoppedGlitch = evaluateRGBMotionV2(
      RGBMode::Glitch, 0.0, 0.8f, 0.0f, 0.0f, 9U, legacyControls);
  assert(legacyStoppedGlitch.x == 0.0f && legacyStoppedGlitch.y == 0.0f);

  const auto safeNonFinite = evaluateRGBMotionV2(
      RGBMode::Orbit, std::nan(""), std::nanf(""), std::nanf(""),
      std::nanf(""), 1U, controls);
  assert(std::isfinite(safeNonFinite.x) && std::isfinite(safeNonFinite.y));

  GlitchAnimationControls glitchControls;
  glitchControls.animation_mode = 1;
  glitchControls.frequency_hz = 4.0f;
  glitchControls.probability = 1.0f;
  const auto eventA = evaluateGlitchAnimation(1.234, 0.7f, 123U, glitchControls);
  const auto eventB = evaluateGlitchAnimation(1.234, 0.7f, 123U, glitchControls);
  assert(eventA.envelope == eventB.envelope);
  assert(eventA.event_seed == eventB.event_seed);
  assert(eventA.event_index == eventB.event_index);
  assert(eventA.direction_x == eventB.direction_x &&
         eventA.direction_y == eventB.direction_y);
  assert(eventA.envelope >= 0.0f && eventA.envelope <= 1.0f);

  glitchControls.animation_mode = 0;
  const auto stoppedA = evaluateGlitchAnimation(0.0, 0.0f, 99U, glitchControls);
  const auto stoppedB = evaluateGlitchAnimation(20.0, 0.0f, 99U, glitchControls);
  assert(stoppedA.envelope == stoppedB.envelope);
  assert(stoppedA.event_seed == stoppedB.event_seed);
  glitchControls.animation_mode = 1;
  glitchControls.probability = 0.0f;
  const auto noEvent = evaluateGlitchAnimation(0.5, 1.0f, 99U, glitchControls);
  assert(noEvent.envelope == 0.0f);

  assert(glitchEnvelope(-0.01f, 0.02f, 0.04f, 0.08f) == 0.0f);
  assert(glitchEnvelope(0.02f, 0.02f, 0.04f, 0.08f) == 1.0f);
  assert(glitchEnvelope(0.14f, 0.02f, 0.04f, 0.08f) == 0.0f);
}
