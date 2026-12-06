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

extern "C" void cinerokEvaluateGlitchAnimation(
    double timeSeconds,
    float speed,
    int seed,
    int animationMode,
    float frequencyHz,
    float probability,
    float attackSeconds,
    float holdSeconds,
    float recoverySeconds,
    float randomness,
    int algorithmVersion,
    CineRokGlitchAnimationState* output) {
  if (output == nullptr) return;
  GlitchAnimationControls controls;
  controls.algorithm_version = algorithmVersion;
  controls.animation_mode = animationMode;
  controls.frequency_hz = frequencyHz;
  controls.probability = probability;
  controls.attack_seconds = attackSeconds;
  controls.hold_seconds = holdSeconds;
  controls.recovery_seconds = recoverySeconds;
  controls.randomness = randomness;
  const auto state = evaluateGlitchAnimation(
      timeSeconds, speed, static_cast<uint32_t>(std::max(seed, 0)), controls);
  output->envelope = state.envelope;
  output->directionX = state.direction_x;
  output->directionY = state.direction_y;
  output->eventSeed = state.event_seed;
  output->eventIndex = state.event_index;
  output->eventStrength = state.event_strength;
  output->secondaryEnvelope = state.secondary_envelope;
  output->proceduralEnvelope0 = state.procedural_envelopes[0];
  output->proceduralEnvelope1 = state.procedural_envelopes[1];
  output->proceduralEnvelope2 = state.procedural_envelopes[2];
  output->proceduralSeed0 = state.procedural_seeds[0];
  output->proceduralSeed1 = state.procedural_seeds[1];
  output->proceduralSeed2 = state.procedural_seeds[2];
}
