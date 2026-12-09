#include <cassert>
#include <cmath>
#include <cstdint>
#include "../android/app/src/main/cpp/camera_shake.h"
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
  assert(eventA.event_strength == 1.0f);
  assert(eventA.secondary_envelope == 0.0f);

  glitchControls.algorithm_version = 3;
  const auto tunedEventA = evaluateGlitchAnimation(1.234, 0.7f, 123U, glitchControls);
  const auto tunedEventB = evaluateGlitchAnimation(1.234, 0.7f, 123U, glitchControls);
  assert(tunedEventA.envelope == tunedEventB.envelope);
  assert(tunedEventA.event_strength == tunedEventB.event_strength);
  assert(tunedEventA.secondary_envelope == tunedEventB.secondary_envelope);
  assert(tunedEventA.event_strength >= 0.72f && tunedEventA.event_strength <= 1.40f);
  assert(tunedEventA.secondary_envelope >= 0.0f && tunedEventA.secondary_envelope <= 0.48f);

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

  GlitchAnimationControls proceduralControls;
  proceduralControls.algorithm_version = 5;
  proceduralControls.animation_mode = 1;
  proceduralControls.frequency_hz = 8.0f;
  proceduralControls.probability = 1.0f;
  proceduralControls.attack_seconds = 0.02f;
  proceduralControls.hold_seconds = 0.05f;
  proceduralControls.recovery_seconds = 0.08f;
  bool sawActiveProceduralEvent = false;
  for (int frame = 0; frame < 600; ++frame) {
    const double time = frame / 120.0;
    const auto first = evaluateGlitchAnimation(
        time, 0.8f, 812U, proceduralControls);
    const auto seeked = evaluateGlitchAnimation(
        time, 0.8f, 812U, proceduralControls);
    for (int module = 0; module < 3; ++module) {
      assert(first.procedural_envelopes[module] ==
             seeked.procedural_envelopes[module]);
      assert(first.procedural_envelopes[module] >= 0.0f &&
             first.procedural_envelopes[module] <= 1.0f);
      sawActiveProceduralEvent = sawActiveProceduralEvent ||
          first.procedural_envelopes[module] > 0.0f;
      assert(first.procedural_seeds[module] == seeked.procedural_seeds[module]);
      assert(first.procedural_seeds[module] >= 0.0f &&
             first.procedural_seeds[module] < 65535.0f);
    }
  }
  assert(sawActiveProceduralEvent);

  const auto frozenA = evaluateProceduralGlitchEvent(
      0.0, 812U, 0U, 0.0f, 8.0f, 1.0f, 0.02f, 0.05f, 0.08f, 1);
  const auto frozenB = evaluateProceduralGlitchEvent(
      12.0, 812U, 0U, 0.0f, 8.0f, 1.0f, 0.02f, 0.05f, 0.08f, 1);
  const auto frozenOtherModule = evaluateProceduralGlitchEvent(
      0.0, 812U, 1U, 0.0f, 8.0f, 1.0f, 0.02f, 0.05f, 0.08f, 1);
  assert(frozenA.envelope == 1.0f && frozenA.seed == frozenB.seed);
  assert(frozenA.position_x == frozenB.position_x &&
         frozenA.position_y == frozenB.position_y);
  assert(frozenA.seed != frozenOtherModule.seed);
  assert(frozenA.position_x != frozenOtherModule.position_x ||
         frozenA.position_y != frozenOtherModule.position_y);

  proceduralControls.probability = 0.0f;
  const auto noProceduralEvents = evaluateGlitchAnimation(
      1.25, 0.8f, 812U, proceduralControls);
  for (float envelope : noProceduralEvents.procedural_envelopes) {
    assert(envelope == 0.0f);
  }
  const auto frozenDisabled = evaluateProceduralGlitchEvent(
      0.0, 812U, 0U, 0.0f, 8.0f, 0.0f, 0.02f, 0.05f, 0.08f, 1);
  assert(frozenDisabled.envelope == 0.0f);

  proceduralControls.probability = 1.0f;
  for (int sample = 0; sample < 1200; ++sample) {
    const auto event = evaluateProceduralGlitchEvent(
        sample / 120.0, 812U, 2U, 0.8f, 8.0f, 1.0f,
        0.02f, 0.05f, 0.08f, 1);
    if (event.envelope <= 0.0f) continue;
    assert(event.duration >= 0.03f && event.duration <= 1.20f);
    assert(event.attack >= 0.0f && event.recovery > 0.0f);
    assert(event.attack + event.hold + event.recovery <= event.duration + 0.0001f);
  }

  proceduralControls.algorithm_version = 4;
  proceduralControls.probability = 1.0f;
  const auto legacyProceduralState = evaluateGlitchAnimation(
      1.25, 0.8f, 812U, proceduralControls);
  for (float envelope : legacyProceduralState.procedural_envelopes) {
    assert(envelope == 0.0f);
  }

  cinerok::CameraShakeControls cameraShake;
  cameraShake.preset = static_cast<int>(cinerok::CameraShakePreset::Handheld);
  cameraShake.animation_mode = static_cast<int>(cinerok::CameraAnimationMode::Continuous);
  cameraShake.intensity = 0.8f;
  cameraShake.horizontal = 0.05f;
  cameraShake.vertical = 0.04f;
  cameraShake.rotation_degrees = 8.0f;
  cameraShake.zoom = 0.2f;
  cameraShake.frequency_hz = 4.0f;
  cameraShake.seed = 867U;
  cameraShake.auto_zoom_mode = static_cast<int>(cinerok::CameraAutoZoomMode::Dynamic);
  const auto shakeFrame = cinerok::evaluateCameraShake(1.234, cameraShake, 1080, 1920);
  const auto shakeRepeat = cinerok::evaluateCameraShake(1.234, cameraShake, 1080, 1920);
  assert(shakeFrame.translation_x == shakeRepeat.translation_x);
  assert(shakeFrame.translation_y == shakeRepeat.translation_y);
  assert(shakeFrame.rotation_radians == shakeRepeat.rotation_radians);
  assert(shakeFrame.scale == shakeRepeat.scale);
  assert(std::isfinite(shakeFrame.translation_x));
  assert(std::isfinite(shakeFrame.translation_y));
  assert(std::isfinite(shakeFrame.rotation_radians));
  assert(std::isfinite(shakeFrame.scale) && shakeFrame.scale > 0.0f);
  assert(std::abs(shakeFrame.rotation_radians) <=
         20.0f * 0.01745329251994329577f + 0.000001f);
  assert(std::abs(shakeFrame.translation_x) <= 0.15f);
  assert(std::abs(shakeFrame.translation_y) <= 0.15f);
  for (int preset = 0; preset < 10; ++preset) {
    auto profile = cameraShake;
    profile.preset = preset;
    profile.intensity = 1.0f;
    profile.rotation_degrees = 20.0f;
    const auto frame = cinerok::evaluateCameraShake(
        2.718, profile, 1920, 1080);
    assert(std::isfinite(frame.translation_x) &&
           std::isfinite(frame.translation_y) &&
           std::isfinite(frame.rotation_radians) &&
           std::isfinite(frame.scale));
    assert(std::abs(frame.translation_x) <= 0.15f);
    assert(std::abs(frame.translation_y) <= 0.15f);
    assert(std::abs(frame.rotation_radians) <=
           20.0f * 0.01745329251994329577f + 0.000001f);
  }
  auto changedShake = cameraShake;
  changedShake.seed += 1U;
  const auto changedSeedFrame = cinerok::evaluateCameraShake(
      1.234, changedShake, 1080, 1920);
  assert(changedSeedFrame.translation_x != shakeFrame.translation_x ||
         changedSeedFrame.translation_y != shakeFrame.translation_y ||
         changedSeedFrame.rotation_radians != shakeFrame.rotation_radians);
  const auto laterShakeFrame = cinerok::evaluateCameraShake(
      1.734, cameraShake, 1080, 1920);
  assert(laterShakeFrame.translation_x != shakeFrame.translation_x ||
         laterShakeFrame.translation_y != shakeFrame.translation_y ||
         laterShakeFrame.rotation_radians != shakeFrame.rotation_radians);

  cameraShake.speed = 0.0f;
  const auto frozenShakeA = cinerok::evaluateCameraShake(0.0, cameraShake, 1080, 1920);
  const auto frozenShakeB = cinerok::evaluateCameraShake(900.0, cameraShake, 1080, 1920);
  assert(frozenShakeA.translation_x == frozenShakeB.translation_x);
  assert(frozenShakeA.translation_y == frozenShakeB.translation_y);
  assert(frozenShakeA.rotation_radians == frozenShakeB.rotation_radians);
  cameraShake.speed = 1.0f;

  cameraShake.intensity = 0.0f;
  const auto noIntensity = cinerok::evaluateCameraShake(1.0, cameraShake, 1080, 1920);
  assert(noIntensity.translation_x == 0.0f && noIntensity.translation_y == 0.0f);
  assert(noIntensity.rotation_radians == 0.0f && noIntensity.scale == 1.0f);
  cameraShake.intensity = 0.8f;
  cameraShake.mix = 0.0f;
  const auto noMix = cinerok::evaluateCameraShake(1.0, cameraShake, 1080, 1920);
  assert(noMix.translation_x == 0.0f && noMix.translation_y == 0.0f);
  assert(noMix.rotation_radians == 0.0f && noMix.scale == 1.0f);
  cameraShake.mix = 1.0f;

  cameraShake.animation_mode = static_cast<int>(cinerok::CameraAnimationMode::Burst);
  cameraShake.burst_probability = 0.0f;
  cameraShake.zoom = 0.4f;
  cameraShake.auto_zoom_mode = static_cast<int>(cinerok::CameraAutoZoomMode::Dynamic);
  const auto disabledBursts = cinerok::evaluateCameraShake(0.127, cameraShake, 1920, 1080);
  assert(disabledBursts.translation_x == 0.0f &&
         disabledBursts.translation_y == 0.0f &&
         disabledBursts.rotation_radians == 0.0f &&
         disabledBursts.scale == 1.0f);
  cameraShake.animation_mode = static_cast<int>(cinerok::CameraAnimationMode::Continuous);
  cameraShake.burst_probability = 0.72f;
  cameraShake.zoom = 0.0f;

  cameraShake.horizontal = 0.10f;
  cameraShake.vertical = 0.0f;
  cameraShake.rotation_degrees = 0.0f;
  cameraShake.zoom = 0.0f;
  const auto horizontalShake = cinerok::evaluateCameraShake(0.733, cameraShake, 1920, 1080);
  assert(horizontalShake.translation_y == 0.0f);
  assert(horizontalShake.rotation_radians == 0.0f);
  cameraShake.horizontal = 0.0f;
  cameraShake.vertical = 0.10f;
  const auto verticalShake = cinerok::evaluateCameraShake(0.733, cameraShake, 1920, 1080);
  assert(verticalShake.translation_x == 0.0f);

  cameraShake.horizontal = 0.0f;
  cameraShake.vertical = 0.0f;
  cameraShake.rotation_degrees = 12.0f;
  const auto rotationalShake = cinerok::evaluateCameraShake(0.733, cameraShake, 1920, 1080);
  assert(rotationalShake.translation_x == 0.0f && rotationalShake.translation_y == 0.0f);
  assert(rotationalShake.rotation_radians != 0.0f);

  cameraShake.horizontal = 0.08f;
  cameraShake.vertical = 0.06f;
  cameraShake.rotation_degrees = 14.0f;
  cameraShake.zoom = 0.32f;
  cameraShake.auto_zoom_mode = static_cast<int>(cinerok::CameraAutoZoomMode::Off);
  const float required = cinerok::cameraCoverageScale(
      1920.0f, 1080.0f, 0.08f * 1920.0f, -0.06f * 1080.0f,
      14.0f * 0.01745329251994329577f, 0.75f);
  assert(std::isfinite(required) && required >= 1.0f);
  const float stableRequired = cinerok::cameraStableCoverageScale(
      1920.0f, 1080.0f, 0.08f, 0.06f,
      14.0f * 0.01745329251994329577f, 0.75f);
  assert(std::isfinite(stableRequired) && stableRequired >= 1.0f);
  cameraShake.auto_zoom_mode = static_cast<int>(cinerok::CameraAutoZoomMode::Dynamic);

  const auto assertCornersCovered = [](int frameWidth, int frameHeight,
                                       float txFraction, float tyFraction,
                                       float rotation, float scale) {
    const float halfWidth = frameWidth * 0.5f;
    const float halfHeight = frameHeight * 0.5f;
    const float tx = txFraction * frameWidth;
    const float ty = tyFraction * frameHeight;
    const float c = std::cos(rotation);
    const float s = std::sin(rotation);
    for (int xSign : {-1, 1}) {
      for (int ySign : {-1, 1}) {
        const float x = xSign * halfWidth - tx;
        const float y = ySign * halfHeight - ty;
        const float sourceX = (c * x + s * y) / scale;
        const float sourceY = (-s * x + c * y) / scale;
        assert(std::abs(sourceX) <= halfWidth + 0.1f);
        assert(std::abs(sourceY) <= halfHeight + 0.1f);
      }
    }
  };
  const int frameSizes[][2] = {{1920, 1080}, {1080, 1920}};
  for (const auto& size : frameSizes) {
    const auto covered = cinerok::evaluateCameraShake(
        1.234, cameraShake, size[0], size[1]);
    assertCornersCovered(size[0], size[1], covered.translation_x,
                         covered.translation_y, covered.rotation_radians,
                         covered.scale);
  }
  const float stableForCoverage = cinerok::cameraStableCoverageScale(
      1920.0f, 1080.0f, 0.08f, 0.06f,
      14.0f * 1.15f * 0.01745329251994329577f, 0.75f);
  for (int i = -20; i <= 20; ++i) {
    const float angle = (i / 20.0f) * 14.0f * 1.15f *
        0.01745329251994329577f;
    for (int xSign : {-1, 1}) {
      for (int ySign : {-1, 1}) {
        assertCornersCovered(1920, 1080, xSign * 0.08f, ySign * 0.06f,
                             angle, stableForCoverage);
      }
    }
  }

  cameraShake.animation_mode = static_cast<int>(cinerok::CameraAnimationMode::Impact);
  cameraShake.frequency_hz = 2.0f;
  cameraShake.attack_seconds = 0.02f;
  cameraShake.hold_seconds = 0.04f;
  cameraShake.decay_seconds = 0.25f;
  const auto impactAtEvent = cinerok::evaluateCameraShake(0.0, cameraShake, 1080, 1920);
  const auto impactDuringHold = cinerok::evaluateCameraShake(0.04, cameraShake, 1080, 1920);
  const auto impactAfterRecovery = cinerok::evaluateCameraShake(1.9, cameraShake, 1080, 1920);
  assert(std::isfinite(impactAtEvent.translation_x));
  assert(std::isfinite(impactAtEvent.scale) && impactAtEvent.scale > 0.0f);
  assert(impactDuringHold.translation_x != 0.0f ||
         impactDuringHold.translation_y != 0.0f ||
         impactDuringHold.rotation_radians != 0.0f);
  assert(impactAfterRecovery.translation_x == 0.0f);
  assert(impactAfterRecovery.translation_y == 0.0f);
  assert(impactAfterRecovery.rotation_radians == 0.0f);

  // The V1 route remains byte-for-byte the original evaluator. Saved V1
  // projects continue through that path even when V2 is the new default.
  cameraShake.animation_mode = static_cast<int>(cinerok::CameraAnimationMode::Continuous);
  cameraShake.algorithm_version = 1;
  for (double sampleTime : {0.0, 0.137, 1.234567, 30.25}) {
    const auto directV1 = cinerok::evaluateCameraShakeV1(
        sampleTime, cameraShake, 1080, 1920);
    const auto dispatchedV1 = cinerok::evaluateCameraShake(
        sampleTime, cameraShake, 1080, 1920);
    assert(directV1.translation_x == dispatchedV1.translation_x);
    assert(directV1.translation_y == dispatchedV1.translation_y);
    assert(directV1.rotation_radians == dispatchedV1.rotation_radians);
    assert(directV1.scale == dispatchedV1.scale);
    assert(directV1.edge_mode == dispatchedV1.edge_mode);
  }

  cinerok::CameraShakeControls shakeV2 = cameraShake;
  shakeV2.algorithm_version = 2;
  shakeV2.intensity = 1.0f;
  shakeV2.horizontal = 0.08f;
  shakeV2.vertical = 0.06f;
  shakeV2.rotation_degrees = 12.0f;
  shakeV2.zoom = 0.15f;
  shakeV2.frequency_hz = 4.0f;
  shakeV2.randomness = 0.45f;
  shakeV2.smoothness = 0.60f;
  shakeV2.frequency_variation = 0.7f;
  shakeV2.amplitude_variation = 0.8f;
  shakeV2.direction_variation = 0.7f;
  shakeV2.channel_variation = 0.6f;
  shakeV2.motion_path = static_cast<int>(cinerok::CameraMotionPath::Organic);
  shakeV2.auto_zoom_mode = static_cast<int>(cinerok::CameraAutoZoomMode::Off);
  const cinerok::MotionEvaluationContext contextA{
      1920, 1080, 1234567, 30.0};
  const cinerok::MotionEvaluationContext contextB{
      1080, 1920, 1234567, 60.0};
  const auto v2First = cinerok::evaluateCameraMotion(shakeV2, contextA);
  const auto v2Repeat = cinerok::evaluateCameraMotion(shakeV2, contextA);
  const auto v2Portrait = cinerok::evaluateCameraMotion(shakeV2, contextB);
  assert(v2First.translation_x == v2Repeat.translation_x);
  assert(v2First.translation_y == v2Repeat.translation_y);
  assert(v2First.rotation_radians == v2Repeat.rotation_radians);
  assert(v2First.final_scale == v2Repeat.final_scale);
  assert(v2First.effect_local_time_us == contextA.effect_local_time_us);
  assert(v2Portrait.effect_local_time_us == contextB.effect_local_time_us);
  assert(std::isfinite(v2Portrait.final_scale));
  assert(v2First.transform_matrix[8] == 1.0);
  assert(std::abs(v2First.translation_x) <= 0.35);
  assert(std::abs(v2First.translation_y) <= 0.35);
  assert(std::abs(v2First.rotation_radians) <= 20.0 * 0.01745329251994329577 + 1e-9);

  // Querying out of order must not change a timestamp's result.
  const auto v2Later = cinerok::evaluateCameraMotion(
      shakeV2, {contextA.width, contextA.height, 9876543, 30.0});
  const auto v2Earlier = cinerok::evaluateCameraMotion(
      shakeV2, {contextA.width, contextA.height, 234567, 30.0});
  const auto v2EarlierAgain = cinerok::evaluateCameraMotion(
      shakeV2, {contextA.width, contextA.height, 234567, 30.0});
  assert(v2Earlier.translation_x == v2EarlierAgain.translation_x);
  assert(v2Earlier.translation_y == v2EarlierAgain.translation_y);
  assert(v2Earlier.rotation_radians == v2EarlierAgain.rotation_radians);
  assert(std::isfinite(v2Later.final_scale));
  assert(std::isfinite(cinerok::cameraModulatedPhase(
      1.0, 4.0, 0.3, 0.8, 0.1)));
  const double phaseBefore = cinerok::cameraModulatedPhase(
      2.0 - 0.0001, 4.0, 0.3, 0.8, 0.1);
  const double phaseAfter = cinerok::cameraModulatedPhase(
      2.0 + 0.0001, 4.0, 0.3, 0.8, 0.1);
  assert(std::abs(std::remainder(phaseAfter - phaseBefore, 6.283185307179586)) < 0.02);

  // The axis presets constrain motion even when both amount controls are set.
  shakeV2.preset = static_cast<int>(cinerok::CameraShakePreset::Horizontal);
  shakeV2.motion_path = static_cast<int>(cinerok::CameraMotionPath::Circular);
  shakeV2.animation_mode = static_cast<int>(cinerok::CameraAnimationMode::Continuous);
  const auto horizontalV2 = cinerok::evaluateCameraShake(0.733, shakeV2, 1920, 1080);
  assert(horizontalV2.translation_y == 0.0f);
  shakeV2.preset = static_cast<int>(cinerok::CameraShakePreset::Vertical);
  const auto verticalV2 = cinerok::evaluateCameraShake(0.733, shakeV2, 1920, 1080);
  assert(verticalV2.translation_x == 0.0f);

  // A circular path is defined in physical pixels for portrait and landscape.
  shakeV2.preset = static_cast<int>(cinerok::CameraShakePreset::Handheld);
  shakeV2.motion_path = static_cast<int>(cinerok::CameraMotionPath::Circular);
  shakeV2.channel_variation = 0.0f;
  const auto circular = cinerok::evaluateCameraShake(0.733, shakeV2, 1920, 1080);
  const double circularRadius = std::hypot(
      circular.translation_x * 1920.0, circular.translation_y * 1080.0);
  assert(std::isfinite(circularRadius) && circularRadius > 0.0);

  for (int preset = 0; preset < 10; ++preset) {
    auto profile = shakeV2;
    profile.preset = preset;
    profile.motion_path = static_cast<int>(cinerok::CameraMotionPath::Preset);
    const auto frame = cinerok::evaluateCameraShake(1.725, profile, 1080, 1920);
    assert(std::isfinite(frame.translation_x) && std::isfinite(frame.translation_y));
    assert(std::isfinite(frame.rotation_radians) && std::isfinite(frame.scale));
    assert(std::abs(frame.translation_x) <= 0.35f);
    assert(std::abs(frame.translation_y) <= 0.35f);
  }

  // Adaptive and stable coverage use an analytic angular maximum, including
  // aspect ratios where the maximum occurs between the end rotations.
  const float stableWide = cinerok::cameraStableCoverageScaleV2(
      3840.0f, 1080.0f, 0.12f, 0.08f, 20.0f * 0.01745329251994329577f, 0.72f);
  const auto assertV2CornersCovered = [](float width, float height,
                                         float txFraction, float tyFraction,
                                         float rotation, float scale) {
    const float halfWidth = width * 0.5f;
    const float halfHeight = height * 0.5f;
    const float tx = txFraction * width;
    const float ty = tyFraction * height;
    const float c = std::cos(rotation);
    const float s = std::sin(rotation);
    for (int xSign : {-1, 1}) {
      for (int ySign : {-1, 1}) {
        const float x = xSign * halfWidth - tx;
        const float y = ySign * halfHeight - ty;
        assert(std::abs(c * x + s * y) <= halfWidth * scale + 0.1f);
        assert(std::abs(-s * x + c * y) <= halfHeight * scale + 0.1f);
      }
    }
  };
  for (int angleIndex = -20; angleIndex <= 20; ++angleIndex) {
    const float angle = static_cast<float>(angleIndex) *
        20.0f * 0.01745329251994329577f / 20.0f;
    assertV2CornersCovered(3840.0f, 1080.0f, 0.12f, 0.08f,
                           angle, stableWide * 0.72f);
  }

  // Stable Crop bounds the selected circular path in physical pixels. This
  // catches under-zoom on portrait clips with strong rebound and edge motion.
  auto stableCircle = shakeV2;
  stableCircle.algorithm_version = 2;
  stableCircle.preset = static_cast<int>(cinerok::CameraShakePreset::Handheld);
  stableCircle.animation_mode =
      static_cast<int>(cinerok::CameraAnimationMode::Impact);
  stableCircle.motion_path = static_cast<int>(cinerok::CameraMotionPath::Circular);
  stableCircle.strength_profile =
      static_cast<int>(cinerok::CameraStrengthProfile::Extreme);
  stableCircle.intensity = 1.0f;
  stableCircle.mix = 1.0f;
  stableCircle.horizontal = 0.15f;
  stableCircle.vertical = 0.15f;
  stableCircle.rotation_degrees = 20.0f;
  stableCircle.zoom = 0.40f;
  stableCircle.frequency_hz = 6.0f;
  stableCircle.amplitude_variation = 1.0f;
  stableCircle.channel_variation = 1.0f;
  stableCircle.impact_rebound = 1.0f;
  for (int frame = 0; frame <= 600; ++frame) {
    const double time = frame / 60.0;
    stableCircle.auto_zoom_mode =
        static_cast<int>(cinerok::CameraAutoZoomMode::Dynamic);
    const auto dynamicCoverage =
        cinerok::evaluateCameraShake(time, stableCircle, 1080, 1920);
    stableCircle.auto_zoom_mode =
        static_cast<int>(cinerok::CameraAutoZoomMode::StableCrop);
    const auto stableCoverage =
        cinerok::evaluateCameraShake(time, stableCircle, 1080, 1920);
    assert(stableCoverage.scale + 1e-5f >= dynamicCoverage.scale);
  }

  shakeV2.animation_mode = static_cast<int>(cinerok::CameraAnimationMode::Impact);
  shakeV2.frequency_hz = 0.1f;
  shakeV2.attack_seconds = 0.02f;
  shakeV2.hold_seconds = 0.04f;
  shakeV2.decay_seconds = 0.25f;
  shakeV2.auto_zoom_mode = static_cast<int>(cinerok::CameraAutoZoomMode::Dynamic);
  const auto impactStart = cinerok::evaluateCameraShake(0.0, shakeV2, 1080, 1920);
  const auto impactMid = cinerok::evaluateCameraShake(0.1, shakeV2, 1080, 1920);
  const auto impactRecovered = cinerok::evaluateCameraShake(1.0, shakeV2, 1080, 1920);
  assert(std::isfinite(impactStart.scale) && std::isfinite(impactMid.scale));
  assert(impactMid.translation_x != 0.0f || impactMid.translation_y != 0.0f ||
         impactMid.rotation_radians != 0.0f);
  assert(impactRecovered.translation_x == 0.0f &&
         impactRecovered.translation_y == 0.0f &&
         impactRecovered.rotation_radians == 0.0f && impactRecovered.scale == 1.0f);

  shakeV2.animation_mode = static_cast<int>(cinerok::CameraAnimationMode::Continuous);
  shakeV2.speed = 0.0f;
  const auto frozenV2A = cinerok::evaluateCameraShake(0.0, shakeV2, 1080, 1920);
  const auto frozenV2B = cinerok::evaluateCameraShake(20.0, shakeV2, 1080, 1920);
  assert(frozenV2A.translation_x == frozenV2B.translation_x);
  assert(frozenV2A.translation_y == frozenV2B.translation_y);
  assert(frozenV2A.rotation_radians == frozenV2B.rotation_radians);
  shakeV2.speed = 1.0f;
  shakeV2.intensity = 0.0f;
  const auto identityV2 = cinerok::evaluateCameraShake(1.0, shakeV2, 1080, 1920);
  assert(identityV2.translation_x == 0.0f && identityV2.translation_y == 0.0f);
  assert(identityV2.rotation_radians == 0.0f && identityV2.scale == 1.0f);
}
