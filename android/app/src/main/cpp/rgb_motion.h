#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>

enum class RGBMode : uint32_t {
  Classic,
  Glitch,
  Radial,
  Vertical,
  Shake,
  Pulse,
  Cinema,
  Orbit,
};

struct RGBMotion {
  float x;
  float y;
  float radial;
};

struct RGBMotionControls {
  int preset_version = 1;
  float randomness = 0.5f;
  float burst_probability = 0.3f;
  float burst_frequency = 8.0f;
  float attack_seconds = 0.01f;
  float hold_seconds = 0.03f;
  float recovery_seconds = 0.08f;
  float shake_horizontal = 0.7f;
  float shake_vertical = 0.6f;
  float pulse_minimum = 0.2f;
  float pulse_frequency = 1.2f;
  float phase_degrees = 0.0f;
  float orbit_direction = 0.0f;
};

struct GlitchAnimationControls {
  int animation_mode = 1;  // 0 continuous, 1 burst, 2 impact
  float frequency_hz = 4.0f;
  float probability = 0.45f;
  float attack_seconds = 0.015f;
  float hold_seconds = 0.060f;
  float recovery_seconds = 0.100f;
  float randomness = 0.65f;
};

struct GlitchAnimationState {
  float envelope;
  float direction_x;
  float direction_y;
  float event_seed;
  float event_index;
};

inline uint32_t hash32(uint32_t value) {
  value ^= value >> 16;
  value *= 0x7feb352dU;
  value ^= value >> 15;
  value *= 0x846ca68bU;
  value ^= value >> 16;
  return value;
}

inline float random01(uint32_t value) {
  return static_cast<float>(hash32(value) >> 8) / 16777216.0f;
}

inline float smoothCurve(float value) {
  const float x = std::clamp(value, 0.0f, 1.0f);
  return x * x * (3.0f - 2.0f * x);
}

inline float glitchEnvelope(
    float age,
    float attackSeconds,
    float holdSeconds,
    float recoverySeconds) {
  if (!std::isfinite(age) || age < 0.0f) return 0.0f;
  if (attackSeconds > 0.0f && age < attackSeconds) {
    return smoothCurve(age / attackSeconds);
  }
  age -= attackSeconds;
  if (age < holdSeconds) return 1.0f;
  age -= holdSeconds;
  if (recoverySeconds > 0.0f && age < recoverySeconds) {
    return 1.0f - smoothCurve(age / recoverySeconds);
  }
  return 0.0f;
}

inline GlitchAnimationState evaluateGlitchAnimation(
    double timeSeconds,
    float speed,
    uint32_t seed,
    const GlitchAnimationControls& input) {
  constexpr double kPi = 3.14159265358979323846;
  constexpr double kUint32Range = 4294967296.0;
  if (!std::isfinite(timeSeconds)) timeSeconds = 0.0;
  timeSeconds = std::max(0.0, timeSeconds);
  speed = std::clamp(std::isfinite(speed) ? speed : 0.0f, 0.0f, 1.0f);
  GlitchAnimationControls controls = input;
  controls.animation_mode = std::clamp(controls.animation_mode, 0, 2);
  controls.frequency_hz = std::clamp(
      std::isfinite(controls.frequency_hz) ? controls.frequency_hz : 4.0f,
      0.25f, 30.0f);
  controls.probability = std::clamp(
      std::isfinite(controls.probability) ? controls.probability : 0.45f,
      0.0f, 1.0f);
  controls.attack_seconds = std::clamp(
      std::isfinite(controls.attack_seconds) ? controls.attack_seconds : 0.015f,
      0.0f, 0.5f);
  controls.hold_seconds = std::clamp(
      std::isfinite(controls.hold_seconds) ? controls.hold_seconds : 0.060f,
      0.0f, 0.5f);
  controls.recovery_seconds = std::clamp(
      std::isfinite(controls.recovery_seconds) ? controls.recovery_seconds : 0.100f,
      0.001f, 1.0f);
  controls.randomness = std::clamp(
      std::isfinite(controls.randomness) ? controls.randomness : 0.65f,
      0.0f, 1.0f);

  // Speed zero freezes the first event at a stable mid-hold frame. Otherwise
  // speed changes only the temporal rate; it never amplifies spatial strength.
  const double rate = controls.frequency_hz * (speed <= 0.0001f ? 1.0 : speed);
  const double period = 1.0 / rate;
  const double position = speed <= 0.0001f ? 0.0 : timeSeconds / period;
  const double wrapped = std::fmod(std::floor(position), kUint32Range);
  const uint32_t eventIndex = static_cast<uint32_t>(wrapped);
  const double phase = speed <= 0.0001f
      ? 0.0
      : std::fmod(position, 1.0);
  const uint32_t eventKey = seed ^ (eventIndex * 0x9e3779b9U);
  const float probabilitySample = random01(eventKey ^ 0x68bc21ebU);
  const float directionSample = random01(eventKey ^ 0x02e5be93U);
  const float seedSample = random01(eventKey ^ 0x967a889bU);
  float envelope = 1.0f;

  if (controls.animation_mode != 0) {
    const bool active = probabilitySample < controls.probability;
    if (!active) {
      envelope = 0.0f;
    } else if (speed <= 0.0001f) {
      const float stableAge = controls.attack_seconds + controls.hold_seconds * 0.5f;
      envelope = glitchEnvelope(
          stableAge, controls.attack_seconds, controls.hold_seconds,
          controls.recovery_seconds);
    } else {
      float attack = controls.attack_seconds;
      float hold = controls.hold_seconds;
      float recovery = controls.recovery_seconds;
      const float duration = attack + hold + recovery;
      const float eventPeriod = static_cast<float>(period);
      if (duration > eventPeriod && duration > 0.0f) {
        const float scale = eventPeriod / duration;
        attack *= scale;
        hold *= scale;
        recovery *= scale;
      }
      envelope = glitchEnvelope(
          static_cast<float>(phase * period), attack, hold, recovery);
    }
    if (controls.animation_mode == 2) {
      envelope = smoothCurve(envelope);
    }
  } else {
    // A continuous style blends deterministic event targets smoothly. This
    // keeps motion evolving without turning the preset into a single sine wave.
    const float from = random01(eventKey ^ 0x1b873593U);
    const float to = random01((eventKey + 0x9e3779b9U) ^ 0x1b873593U);
    const float t = smoothCurve(static_cast<float>(phase));
    envelope = 0.25f + 0.75f * (from + (to - from) * t);
  }

  const float directionalJitter =
      (directionSample * 2.0f - 1.0f) * controls.randomness * 0.75f;
  const double angle = directionalJitter * kPi;
  return {
      std::clamp(envelope, 0.0f, 1.0f),
      static_cast<float>(std::cos(angle)),
      static_cast<float>(std::sin(angle)),
      seedSample * 65535.0f,
      static_cast<float>(eventIndex & 0x00ffffffU),
  };
}

inline RGBMotion evaluateRGBMotionV2(
    RGBMode mode,
    double timeSeconds,
    float intensity,
    float speed,
    float directionDegrees,
    uint32_t seed,
    const RGBMotionControls& inputControls) {
  constexpr double kPi = 3.14159265358979323846;
  constexpr double kUint32Range = 4294967296.0;
  const auto safe = [](float value, float fallback) {
    return std::isfinite(value) ? value : fallback;
  };
  if (!std::isfinite(timeSeconds)) timeSeconds = 0.0;
  timeSeconds = std::max(0.0, timeSeconds);
  intensity = std::clamp(safe(intensity, 0.0f), 0.0f, 1.0f);
  speed = std::clamp(safe(speed, 0.0f), 0.0f, 1.0f);
  directionDegrees = safe(directionDegrees, 0.0f);
  RGBMotionControls controls = inputControls;
  controls.randomness = std::clamp(safe(controls.randomness, 0.5f), 0.0f, 1.0f);
  controls.burst_probability = std::clamp(safe(controls.burst_probability, 0.3f), 0.0f, 1.0f);
  controls.burst_frequency = std::clamp(safe(controls.burst_frequency, 8.0f), 1.0f, 30.0f);
  controls.attack_seconds = std::clamp(safe(controls.attack_seconds, 0.01f), 0.0f, 0.1f);
  controls.hold_seconds = std::clamp(safe(controls.hold_seconds, 0.03f), 0.0f, 0.25f);
  controls.recovery_seconds = std::clamp(safe(controls.recovery_seconds, 0.08f), 0.001f, 0.5f);
  controls.shake_horizontal = std::clamp(safe(controls.shake_horizontal, 0.7f), 0.0f, 1.0f);
  controls.shake_vertical = std::clamp(safe(controls.shake_vertical, 0.6f), 0.0f, 1.0f);
  controls.pulse_minimum = std::clamp(safe(controls.pulse_minimum, 0.2f), 0.0f, 1.0f);
  controls.pulse_frequency = std::clamp(safe(controls.pulse_frequency, 1.2f), 0.1f, 8.0f);
  controls.phase_degrees = safe(controls.phase_degrees, 0.0f);
  controls.orbit_direction = std::clamp(safe(controls.orbit_direction, 0.0f), 0.0f, 1.0f);
  controls.preset_version = std::max(1, controls.preset_version);
  directionDegrees = std::fmod(directionDegrees, 360.0f);

  const double phaseOffset = controls.phase_degrees * kPi / 180.0;
  const double baseAngle = directionDegrees * kPi / 180.0;
  float amplitude = intensity;
  float radial = 0.0f;
  double angle = baseAngle;

  switch (mode) {
    case RGBMode::Glitch: {
      const double frequency = controls.burst_frequency * speed;
      const double period = frequency > 0.0001 ? 1.0 / frequency : 1.0;
      const double position = timeSeconds * frequency;
      const double stepValue = speed > 0.0001 ? std::floor(position) : 0.0;
      const uint32_t step = static_cast<uint32_t>(
          std::fmod(stepValue, kUint32Range));
      const float trigger = random01(seed ^ step);
      if ((speed > 0.0001f || controls.preset_version < 2) &&
          trigger >= controls.burst_probability) {
        return {0.0f, 0.0f, 0.0f};
      }

      double age = speed > 0.0001 ? std::fmod(position, 1.0) / frequency :
          controls.attack_seconds + controls.hold_seconds * 0.5;
      double attack = controls.attack_seconds;
      double hold = controls.hold_seconds;
      double recovery = controls.recovery_seconds;
      const double total = attack + hold + recovery;
      if (total > period && total > 0.0) {
        const double scale = period / total;
        attack *= scale;
        hold *= scale;
        recovery *= scale;
      }
      float envelope = 0.0f;
      if (age < attack && attack > 0.000001) {
        const float t = static_cast<float>(age / attack);
        envelope = t * t * (3.0f - 2.0f * t);
      } else if (age < attack + hold) {
        envelope = 1.0f;
      } else if (age < attack + hold + recovery) {
        const float t = static_cast<float>((age - attack - hold) / recovery);
        envelope = 1.0f - t * t * (3.0f - 2.0f * t);
      }
      const float randomMagnitude = random01(seed ^ step ^ 9187U);
      // Keep the animated displacement bounded by the selected intensity.
      // Randomness can reduce a burst, but must never amplify beyond 100%.
      const float magnitude = envelope *
          (1.0f - randomMagnitude * controls.randomness * 0.35f);
      const float randomAngle = random01(seed ^ step ^ 127U);
      angle += phaseOffset + (randomAngle * 2.0f - 1.0f) *
          controls.randomness * static_cast<float>(kPi);
      amplitude *= magnitude;
      break;
    }
    case RGBMode::Radial:
      radial = intensity;
      amplitude = 0.0f;
      break;
    case RGBMode::Vertical:
      angle = (controls.preset_version >= 2 ? baseAngle : kPi / 2.0) + phaseOffset;
      break;
    case RGBMode::Shake: {
      // Keep the highest harmonic below the Nyquist limit at 24 fps.
      const double frequency = speed * 5.0;
      // At zero speed, hold a deterministic non-zero pose instead of
      // collapsing the dynamic preset into an invisible identity effect.
      if (controls.preset_version < 2) {
        const double legacyPhase = phaseOffset + timeSeconds * frequency * 2.0 * kPi;
        return {
            intensity * controls.shake_horizontal * static_cast<float>(
                0.7 * std::sin(legacyPhase) + 0.3 * std::sin(legacyPhase * 2.13)),
            intensity * controls.shake_vertical * static_cast<float>(
                0.6 * std::sin(legacyPhase * 1.37 + 0.37)),
            0.0f,
        };
      }
      const double phase = phaseOffset +
          (speed <= 0.0001f ? kPi / 2.0 : timeSeconds * frequency * 2.0 * kPi);
      float x = intensity * controls.shake_horizontal * static_cast<float>(
          0.7 * std::sin(phase) + 0.3 * std::sin(phase * 2.13));
      float y = intensity * controls.shake_vertical * static_cast<float>(
          0.6 * std::sin(phase * 1.37) + 0.4 * std::sin(phase * 0.73));
      const float magnitude = std::hypot(x, y);
      if (magnitude > intensity && magnitude > 0.000001f) {
        const float bound = intensity / magnitude;
        x *= bound;
        y *= bound;
      }
      const double direction = directionDegrees * kPi / 180.0;
      const float cosine = static_cast<float>(std::cos(direction));
      const float sine = static_cast<float>(std::sin(direction));
      return {
          x * cosine - y * sine,
          x * sine + y * cosine,
          0.0f,
      };
    }
    case RGBMode::Pulse: {
      const double phase = phaseOffset + timeSeconds *
          controls.pulse_frequency * speed * 2.0 * kPi;
      const float pulse = static_cast<float>(0.5 - 0.5 * std::cos(phase));
      amplitude *= controls.pulse_minimum + (1.0f - controls.pulse_minimum) * pulse;
      break;
    }
    case RGBMode::Cinema:
      radial = controls.preset_version >= 2 ? intensity : intensity * 0.15f;
      amplitude = 0.0f;
      break;
    case RGBMode::Orbit: {
      const double sign = controls.orbit_direction < 0.5f ? 1.0 : -1.0;
      angle += phaseOffset + sign * timeSeconds * speed * 2.0 * kPi;
      break;
    }
    case RGBMode::Classic:
    default:
      angle += phaseOffset;
      break;
  }

  return {
      amplitude * static_cast<float>(std::cos(angle)),
      amplitude * static_cast<float>(std::sin(angle)),
      radial,
  };
}

inline RGBMotion evaluateRGBMotion(
    RGBMode mode,
    double timeSeconds,
    float intensity,
    float speed,
    float directionDegrees,
    uint32_t seed) {
  constexpr double kPi = 3.14159265358979323846;
  constexpr double kUint32Range = 4294967296.0;

  if (!std::isfinite(timeSeconds)) timeSeconds = 0.0;
  if (!std::isfinite(intensity)) intensity = 0.0f;
  if (!std::isfinite(speed)) speed = 0.0f;
  if (!std::isfinite(directionDegrees)) directionDegrees = 0.0f;

  intensity = std::clamp(intensity, 0.0f, 1.0f);
  speed = std::clamp(speed, 0.0f, 1.0f);
  timeSeconds = std::max(0.0, timeSeconds);

  const double frequency = static_cast<double>(speed) * 12.0;
  const double phase = timeSeconds * frequency * 2.0 * kPi;
  double angle = static_cast<double>(directionDegrees) * kPi / 180.0;
  float amplitude = intensity;
  float radial = 0.0f;

  switch (mode) {
    case RGBMode::Classic:
      break;
    case RGBMode::Vertical:
      angle = kPi / 2.0;
      break;
    case RGBMode::Pulse:
      amplitude *= static_cast<float>(0.5 - 0.5 * std::cos(phase));
      break;
    case RGBMode::Shake:
      return {
          intensity * static_cast<float>(
              0.7 * std::sin(phase) + 0.3 * std::sin(phase * 2.13)),
          intensity * static_cast<float>(0.6 * std::sin(phase * 1.37)),
          0.0f,
      };
    case RGBMode::Glitch: {
      const double position = timeSeconds * frequency;
      const double wrappedStep = std::fmod(std::floor(position), kUint32Range);
      const uint32_t step = static_cast<uint32_t>(wrappedStep);
      const float trigger = random01(seed ^ step);
      if (trigger > 0.65f) {
        const float displacement = random01(seed ^ step ^ 9187U);
        amplitude *= 0.4f + displacement * 0.6f;
        angle += random01(seed ^ step ^ 127U) * static_cast<float>(kPi);
      } else {
        amplitude *= 0.05f;
      }
      break;
    }
    case RGBMode::Radial:
      radial = intensity;
      amplitude = 0.0f;
      break;
    case RGBMode::Cinema:
      radial = intensity * 0.15f;
      amplitude = 0.0f;
      break;
    case RGBMode::Orbit:
      angle += phase;
      break;
  }

  return {
      amplitude * static_cast<float>(std::cos(angle)),
      amplitude * static_cast<float>(std::sin(angle)),
      radial,
  };
}
