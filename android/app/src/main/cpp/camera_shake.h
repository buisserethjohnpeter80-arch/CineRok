#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>

namespace cinerok {

enum class CameraShakePreset : int {
  Handheld = 0,
  Earthquake = 1,
  Horizontal = 2,
  Vertical = 3,
  Bass = 4,
  Impact = 5,
  Rotational = 6,
  Zoom = 7,
  Cinematic = 8,
  Chaos = 9,
};

enum class CameraAnimationMode : int {
  Continuous = 0,
  Burst = 1,
  Impact = 2,
};

enum class CameraAutoZoomMode : int {
  Off = 0,
  Dynamic = 1,
  StableCrop = 2,
};

enum class CameraEdgeMode : int {
  Clamp = 0,
  Mirror = 1,
  Transparent = 2,
};

struct CameraShakeControls {
  int preset = 0;
  float intensity = 0.65f;       // normalized 0..1
  float speed = 1.0f;            // timeline rate 0..2x
  float horizontal = 0.008f;     // fraction of frame width
  float vertical = 0.006f;       // fraction of frame height
  float rotation_degrees = 0.6f;
  float zoom = 0.0f;             // fractional artistic zoom amplitude
  float frequency_hz = 1.5f;
  float randomness = 0.8f;       // noise vs rhythmic movement
  float smoothness = 0.8f;       // suppresses high-frequency components
  float attack_seconds = 0.015f;
  float hold_seconds = 0.060f;
  float decay_seconds = 0.180f;
  uint32_t seed = 17U;
  int animation_mode = 0;
  float burst_probability = 0.72f;
  int auto_zoom_mode = 1;
  int edge_mode = 1;
  float mix = 1.0f;
};

struct CameraShakeFrame {
  float translation_x;  // fraction of frame width
  float translation_y;  // fraction of frame height
  float rotation_radians;
  float scale;
  int edge_mode;
};

inline uint32_t cameraHash32(uint32_t x) {
  x ^= x >> 16;
  x *= 0x7feb352dU;
  x ^= x >> 15;
  x *= 0x846ca68bU;
  x ^= x >> 16;
  return x;
}

inline float cameraRandom01(uint32_t key) {
  return static_cast<float>(cameraHash32(key) >> 8) / 16777216.0f;
}

inline float cameraRandomSigned(int64_t index, uint32_t seed) {
  const uint32_t bits = static_cast<uint32_t>(index);
  return cameraRandom01(cameraHash32(bits ^ seed)) * 2.0f - 1.0f;
}

inline double cameraSmoothNoise(double position, uint32_t seed) {
  if (!std::isfinite(position)) return 0.0;
  // A bounded coordinate protects floor-to-integer conversion on malformed
  // or extremely long project timestamps without reducing normal precision.
  position = std::clamp(position, -1.0e12, 1.0e12);
  const double floored = std::floor(position);
  const auto index = static_cast<int64_t>(floored);
  const double f = position - floored;
  const double u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
  const double a = cameraRandomSigned(index, seed);
  const double b = cameraRandomSigned(index + 1, seed);
  return a + (b - a) * u;
}

inline double cameraFractalNoise(double time, double frequency,
                                 uint32_t seed) {
  const double t = time * frequency;
  return 0.60 * cameraSmoothNoise(t, seed) +
         0.28 * cameraSmoothNoise(t * 2.0, seed + 17U) +
         0.12 * cameraSmoothNoise(t * 4.0, seed + 43U);
}

inline double cameraMultiOscillation(double time, double frequency,
                                     double phase, double smoothness) {
  constexpr double kTwoPi = 6.28318530717958647692;
  const double highFrequency = 1.0 - smoothness;
  const auto sine = [kTwoPi](double t, double hz, double p) {
    const double angle = std::remainder(kTwoPi * hz * t + p, kTwoPi);
    return std::sin(angle);
  };
  return 0.64 * sine(time, frequency, phase) +
         0.25 * highFrequency *
             sine(time, frequency * 1.73, phase + 1.4) +
         0.11 * highFrequency * highFrequency *
             sine(time, frequency * 2.31, phase + 3.1);
}

inline float cameraSmoothStep(float value) {
  const float x = std::clamp(value, 0.0f, 1.0f);
  return x * x * (3.0f - 2.0f * x);
}

inline float cameraEventEnvelope(float age, float attack, float hold,
                                 float decay) {
  if (!std::isfinite(age) || age < 0.0f) return 0.0f;
  if (attack > 0.0001f && age < attack) {
    return cameraSmoothStep(age / attack);
  }
  age -= attack;
  if (age < hold) return 1.0f;
  age -= hold;
  if (decay > 0.0001f && age < decay) {
    return 1.0f - cameraSmoothStep(age / decay);
  }
  return 0.0f;
}

struct CameraEventSample {
  float envelope = 0.0f;
  float age = 0.0f;
  float strength = 0.0f;
  uint32_t seed = 0U;
};

inline CameraEventSample cameraEventAt(double time, float frequency,
                                       float probability, float attack,
                                       float hold, float decay, uint32_t seed,
                                       bool impact) {
  CameraEventSample best{};
  const double period = 1.0 / std::max(0.1f, frequency);
  const int64_t slotNow = static_cast<int64_t>(std::floor(time / period));
  float bestScore = 0.0f;
  // Events can begin slightly before a slot boundary and last just beyond
  // their nominal period, so inspect a small, fixed deterministic window.
  for (int back = 0; back < 3; ++back) {
    const int64_t slot = slotNow - back;
    const auto key = cameraHash32(seed ^ static_cast<uint32_t>(slot) *
                                           0x9e3779b9U);
    if (!impact && cameraRandom01(key ^ 0x68bc21ebU) >= probability) {
      continue;
    }
    const double offset = impact
        ? 0.0
        : static_cast<double>(cameraRandom01(key ^ 0x3c6ef372U)) * period * 0.12;
    const double start = static_cast<double>(slot) * period + offset;
    const float age = static_cast<float>(time - start);
    const float eventAttack = std::min(
        attack * (0.65f + cameraRandom01(key ^ 0x243f6a88U) * 0.7f),
        static_cast<float>(period) * 0.30f);
    const float eventHold = std::min(
        hold, std::max(0.0f, static_cast<float>(period) * 1.15f - eventAttack));
    const float eventDecay = std::min(
        decay * (0.75f + cameraRandom01(key ^ 0xb7e15162U) * 0.5f),
        static_cast<float>(period) * 0.90f);
    const float envelope = cameraEventEnvelope(
        age, eventAttack, eventHold, eventDecay);
    const float strength = 0.78f + 0.44f * cameraRandom01(key ^ 0x94d049bbU);
    const float score = envelope * strength;
    if (score > bestScore) {
      bestScore = score;
      best = {envelope, age, strength, key};
    }
  }
  return best;
}

inline float cameraCoverageScale(float width, float height, float tx,
                                 float ty, float rotation, float baseScale) {
  if (!std::isfinite(width) || !std::isfinite(height) || width <= 0.0f ||
      height <= 0.0f || !std::isfinite(baseScale) || baseScale <= 0.0f) {
    return 1.0f;
  }
  const float halfW = width * 0.5f;
  const float halfH = height * 0.5f;
  const float c = std::cos(rotation);
  const float s = std::sin(rotation);
  float required = 1.0f;
  for (int ix : {-1, 1}) {
    for (int iy : {-1, 1}) {
      const float x = static_cast<float>(ix) * halfW - tx;
      const float y = static_cast<float>(iy) * halfH - ty;
      const float rx = c * x + s * y;
      const float ry = -s * x + c * y;
      required = std::max(required, std::abs(rx) / halfW);
      required = std::max(required, std::abs(ry) / halfH);
    }
  }
  return std::max(1.0f, required / baseScale);
}

inline float cameraStableCoverageScale(float width, float height,
                                       float maxTx, float maxTy,
                                       float maxRotation,
                                       float minimumArtisticScale) {
  if (!std::isfinite(width) || !std::isfinite(height) || width <= 0.0f ||
      height <= 0.0f) return 1.0f;
  const float halfW = width * 0.5f;
  const float halfH = height * 0.5f;
  const float tx = std::abs(maxTx) * width;
  const float ty = std::abs(maxTy) * height;
  const float angle = std::abs(maxRotation);
  float required = 1.0f;
  // The bounds are symmetric. Testing -angle, 0, +angle covers the extrema
  // for the supported rotation range while keeping this calculation cheap.
  for (float theta : {-angle, 0.0f, angle}) {
    const float c = std::abs(std::cos(theta));
    const float s = std::abs(std::sin(theta));
    for (int ix : {-1, 1}) {
      for (int iy : {-1, 1}) {
        const float x = static_cast<float>(ix) * halfW;
        const float y = static_cast<float>(iy) * halfH;
        const float rx = std::abs(std::cos(theta) * x +
                                  std::sin(theta) * y) + c * tx + s * ty;
        const float ry = std::abs(-std::sin(theta) * x +
                                  std::cos(theta) * y) + s * tx + c * ty;
        required = std::max(required, rx / halfW);
        required = std::max(required, ry / halfH);
      }
    }
  }
  return std::max(1.0f, required / std::max(0.1f, minimumArtisticScale));
}

inline CameraShakeFrame evaluateCameraShake(double timelineSeconds,
                                             const CameraShakeControls& input,
                                             int width, int height) {
  constexpr double kTwoPi = 6.28318530717958647692;
  CameraShakeControls p = input;
  p.preset = std::clamp(p.preset, 0, 9);
  p.intensity = std::clamp(std::isfinite(p.intensity) ? p.intensity : 0.0f,
                           0.0f, 1.0f);
  p.speed = std::clamp(std::isfinite(p.speed) ? p.speed : 1.0f, 0.0f, 2.0f);
  p.horizontal = std::clamp(std::isfinite(p.horizontal) ? p.horizontal : 0.0f,
                            0.0f, 0.15f);
  p.vertical = std::clamp(std::isfinite(p.vertical) ? p.vertical : 0.0f,
                          0.0f, 0.15f);
  p.rotation_degrees = std::clamp(
      std::isfinite(p.rotation_degrees) ? p.rotation_degrees : 0.0f,
      0.0f, 20.0f);
  p.zoom = std::clamp(std::isfinite(p.zoom) ? p.zoom : 0.0f, 0.0f, 0.40f);
  p.frequency_hz = std::clamp(
      std::isfinite(p.frequency_hz) ? p.frequency_hz : 1.5f, 0.1f, 20.0f);
  p.randomness = std::clamp(
      std::isfinite(p.randomness) ? p.randomness : 0.5f, 0.0f, 1.0f);
  p.smoothness = std::clamp(
      std::isfinite(p.smoothness) ? p.smoothness : 0.5f, 0.0f, 1.0f);
  p.attack_seconds = std::clamp(
      std::isfinite(p.attack_seconds) ? p.attack_seconds : 0.015f, 0.0f, 0.5f);
  p.hold_seconds = std::clamp(
      std::isfinite(p.hold_seconds) ? p.hold_seconds : 0.06f, 0.0f, 2.0f);
  p.decay_seconds = std::clamp(
      std::isfinite(p.decay_seconds) ? p.decay_seconds : 0.18f, 0.02f, 2.0f);
  p.burst_probability = std::clamp(
      std::isfinite(p.burst_probability) ? p.burst_probability : 0.7f,
      0.0f, 1.0f);
  p.animation_mode = std::clamp(p.animation_mode, 0, 2);
  p.auto_zoom_mode = std::clamp(p.auto_zoom_mode, 0, 2);
  p.edge_mode = std::clamp(p.edge_mode, 0, 2);
  p.mix = std::clamp(std::isfinite(p.mix) ? p.mix : 1.0f, 0.0f, 1.0f);

  if (!std::isfinite(timelineSeconds) || width <= 0 || height <= 0 ||
      p.intensity <= 0.0f || p.mix <= 0.0f) {
    return {0.0f, 0.0f, 0.0f, 1.0f, p.edge_mode};
  }
  timelineSeconds = std::clamp(timelineSeconds, 0.0, 1.0e9);
  const bool frozen = p.speed <= 0.00001f;
  const double time = frozen ? 0.371234567 : timelineSeconds * p.speed;
  const double frequency = p.frequency_hz;
  const uint32_t seed = p.seed;

  // The presets share the same engine but vary their channel character.
  // Noise/rhythm controls still remain user-editable for every preset.
  static constexpr float kNoiseBias[10] = {
      0.92f, 0.42f, 0.18f, 0.18f, 0.24f,
      0.32f, 0.20f, 0.22f, 0.88f, 0.62f};
  static constexpr float kHighFrequencyBias[10] = {
      0.18f, 0.95f, 0.75f, 0.75f, 0.68f,
      0.82f, 0.54f, 0.16f, 0.08f, 1.0f};
  const float presetNoiseBias = kNoiseBias[p.preset];
  const float presetHighBias = kHighFrequencyBias[p.preset];
  const float noiseMix = p.randomness * (0.35f + 0.65f * presetNoiseBias);
  const float smoothness = std::clamp(
      p.smoothness * (1.0f - 0.30f * presetHighBias), 0.0f, 1.0f);

  const auto signal = [&](uint32_t channelSalt, double phase) {
    const double noise = cameraFractalNoise(time, frequency, seed ^ channelSalt);
    const double rhythm = cameraMultiOscillation(
        time, frequency * (0.65 + 0.75 * presetHighBias), phase, smoothness);
    return std::clamp(noise * noiseMix + rhythm * (1.0f - noiseMix), -1.0, 1.0);
  };

  double eventEnvelope = 1.0;
  CameraEventSample event{};
  if (!frozen && p.animation_mode == static_cast<int>(CameraAnimationMode::Burst)) {
    event = cameraEventAt(time, p.frequency_hz, p.burst_probability,
                          p.attack_seconds, p.hold_seconds,
                          p.decay_seconds, seed ^ 0x51ed270bU, false);
    eventEnvelope = event.envelope;
  } else if (!frozen &&
             p.animation_mode == static_cast<int>(CameraAnimationMode::Impact)) {
    event = cameraEventAt(time, p.frequency_hz, 1.0f,
                          p.attack_seconds, p.hold_seconds,
                          p.decay_seconds, seed ^ 0x68bc21ebU, true);
    eventEnvelope = event.envelope;
  }

  const double phaseX = cameraRandom01(seed ^ 0x7f4a7c15U) * kTwoPi;
  const double phaseY = cameraRandom01(seed ^ 0x632be59bU) * kTwoPi;
  const double phaseR = cameraRandom01(seed ^ 0x243f6a88U) * kTwoPi;
  const double phaseZ = cameraRandom01(seed ^ 0xb7e15162U) * kTwoPi;
  double motionX = signal(0x9e3779b9U, phaseX);
  double motionY = signal(0x85ebca6bU, phaseY);
  double motionR = signal(0xc2b2ae35U, phaseR);
  double motionZ = signal(0x27d4eb2fU, phaseZ);

  if (p.animation_mode == static_cast<int>(CameraAnimationMode::Impact) &&
      !frozen) {
    const double age = event.age;
    const double damping = 4.0 + 8.0 * p.smoothness;
    const double ring = std::exp(-damping * std::max(0.0, age)) *
        std::sin(kTwoPi * frequency * std::max(0.0, age));
    const double directionX = cameraRandomSigned(
        static_cast<int64_t>(event.seed), seed ^ 0x7f4a7c15U);
    const double directionY = cameraRandomSigned(
        static_cast<int64_t>(event.seed), seed ^ 0x632be59bU);
    const double directionR = cameraRandomSigned(
        static_cast<int64_t>(event.seed), seed ^ 0x243f6a88U);
    // The attack/hold/decay envelope already controls the impact's life.
    // Keep the damped oscillation as a directional accent without multiplying
    // that same decay envelope a second time.
    motionX = directionX * (0.76 + 0.24 * ring);
    motionY = directionY * (0.76 + 0.24 * ring);
    motionR = directionR * (0.82 + 0.18 * ring);
    motionZ = ring;
  }

  // Event strength is part of the seeded event profile. Continuous motion has
  // no event sample, and a zero-speed effect intentionally freezes a stable
  // pose, so only active burst/impact modes use the randomized multiplier.
  const float eventStrength =
      !frozen && p.animation_mode != static_cast<int>(CameraAnimationMode::Continuous)
          ? event.strength
          : 1.0f;
  const float amount = p.intensity * p.mix * static_cast<float>(eventEnvelope) *
                       eventStrength;
  float tx = static_cast<float>(motionX) * p.horizontal * amount;
  float ty = static_cast<float>(motionY) * p.vertical * amount;
  float rotation = static_cast<float>(motionR) *
      (p.rotation_degrees * 0.01745329251994329577f) * amount;
  const float artisticScale = std::clamp(
      1.0f + static_cast<float>(motionZ) * p.zoom * p.intensity *
          static_cast<float>(eventEnvelope) * eventStrength,
      0.1f, 2.0f);
  const float effectiveScale = 1.0f + (artisticScale - 1.0f) * p.mix;

  // Camera Shake keeps each channel independent. Presets that emphasize one
  // channel receive a small character weighting without forcing hidden UI
  // values or multiplying the master intensity a second time.
  if (p.preset == static_cast<int>(CameraShakePreset::Rotational)) {
    tx *= 0.35f;
    ty *= 0.35f;
  } else if (p.preset == static_cast<int>(CameraShakePreset::Zoom)) {
    tx *= 0.40f;
    ty *= 0.40f;
    rotation *= 0.35f;
  } else if (p.preset == static_cast<int>(CameraShakePreset::Cinematic)) {
    rotation *= 0.7f;
  } else if (p.preset == static_cast<int>(CameraShakePreset::Chaos)) {
    rotation *= 1.15f;
  }
  constexpr float kMaximumRotationRadians =
      20.0f * 0.01745329251994329577f;
  rotation = std::clamp(rotation, -kMaximumRotationRadians,
                        kMaximumRotationRadians);

  float finalScale = effectiveScale;
  if (amount > 0.0f && p.auto_zoom_mode ==
                           static_cast<int>(CameraAutoZoomMode::Dynamic)) {
    const float required = cameraCoverageScale(
        static_cast<float>(width), static_cast<float>(height),
        tx * width, ty * height, rotation, effectiveScale);
    finalScale = effectiveScale * required;
  } else if (p.intensity * p.mix > 0.0f && p.auto_zoom_mode ==
                                  static_cast<int>(CameraAutoZoomMode::StableCrop)) {
    const float presetRotationWeight =
        p.preset == static_cast<int>(CameraShakePreset::Chaos) ? 1.15f :
        p.preset == static_cast<int>(CameraShakePreset::Rotational) ? 0.35f :
        p.preset == static_cast<int>(CameraShakePreset::Zoom) ? 0.35f :
        p.preset == static_cast<int>(CameraShakePreset::Cinematic) ? 0.7f : 1.0f;
    const float stable = cameraStableCoverageScale(
        static_cast<float>(width), static_cast<float>(height),
        p.horizontal * p.intensity * p.mix,
        p.vertical * p.intensity * p.mix,
        p.rotation_degrees * 0.01745329251994329577f * p.intensity * p.mix *
            presetRotationWeight,
        1.0f - p.zoom * p.intensity * p.mix);
    finalScale = std::max(effectiveScale, stable);
  }

  if (!std::isfinite(tx) || !std::isfinite(ty) || !std::isfinite(rotation) ||
      !std::isfinite(finalScale) || finalScale <= 0.0f) {
    return {0.0f, 0.0f, 0.0f, 1.0f, p.edge_mode};
  }
  return {tx, ty, rotation, std::clamp(finalScale, 0.1f, 8.0f), p.edge_mode};
}

}  // namespace cinerok
