#include "CineRokRgbMotionBridge.h"
#include "../../android/app/src/main/cpp/rgb_motion.h"

extern "C" void cinerokEvaluateRgbMotion(
    int mode,
    double timeSeconds,
    float intensity,
    float speed,
    float directionDegrees,
    int seed,
    int algorithmVersion,
    float randomness,
    float burstProbability,
    float burstFrequency,
    float attackSeconds,
    float holdSeconds,
    float recoverySeconds,
    float shakeHorizontal,
    float shakeVertical,
    float pulseMinimum,
    float pulseFrequency,
    float phaseDegrees,
    float orbitDirection,
    int presetVersion,
    CineRokRgbMotion* output) {
  if (output == nullptr) return;
  const RGBMode safeMode = static_cast<RGBMode>(std::clamp(mode, 0, 7));
  RGBMotion motion{};
  if (algorithmVersion < 2) {
    motion = evaluateRGBMotion(
        safeMode, timeSeconds, intensity, speed, directionDegrees,
        static_cast<uint32_t>(seed));
  } else {
    RGBMotionControls controls;
    controls.preset_version = presetVersion;
    controls.randomness = randomness;
    controls.burst_probability = burstProbability;
    controls.burst_frequency = burstFrequency;
    controls.attack_seconds = attackSeconds;
    controls.hold_seconds = holdSeconds;
    controls.recovery_seconds = recoverySeconds;
    controls.shake_horizontal = shakeHorizontal;
    controls.shake_vertical = shakeVertical;
    controls.pulse_minimum = pulseMinimum;
    controls.pulse_frequency = pulseFrequency;
    controls.phase_degrees = phaseDegrees;
    controls.orbit_direction = orbitDirection;
    motion = evaluateRGBMotionV2(
        safeMode, timeSeconds, intensity, speed, directionDegrees,
        static_cast<uint32_t>(seed), controls);
  }
  output->x = motion.x;
  output->y = motion.y;
  output->radial = motion.radial;
}
