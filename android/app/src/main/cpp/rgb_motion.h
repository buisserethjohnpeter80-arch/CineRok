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
