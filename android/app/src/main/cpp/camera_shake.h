#pragma once

#include <algorithm>
#include <array>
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
  SmoothAdaptive = 3,
};

enum class CameraEdgeMode : int {
  Clamp = 0,
  Mirror = 1,
  Transparent = 2,
};

enum class CameraMotionPath : int {
  Preset = 0,
  Horizontal = 1,
  Vertical = 2,
  Diagonal = 3,
  Circular = 4,
  Elliptical = 5,
  Organic = 6,
};

enum class CameraAnimationCurve : int {
  Linear = 0,
  EaseIn = 1,
  EaseOut = 2,
  EaseInOut = 3,
  Smoothstep = 4,
  ExponentialDecay = 5,
  DampedBounce = 6,
};

enum class CameraStrengthProfile : int {
  Soft = 0,
  Normal = 1,
  Hard = 2,
  Extreme = 3,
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
  // Parameters below are read only by algorithm V2. Keeping V1's original
  // inputs and defaults intact preserves saved projects and golden renders.
  int algorithm_version = 1;
  int strength_profile = static_cast<int>(CameraStrengthProfile::Normal);
  float frequency_variation = 0.35f;
  float amplitude_variation = 0.25f;
  float direction_variation = 0.30f;
  int motion_path = static_cast<int>(CameraMotionPath::Preset);
  float drift_amount = 0.30f;
  float vibration_amount = 0.25f;
  float channel_variation = 0.25f;
  float impact_rebound = 0.30f;
  float damping = 7.0f;
  int animation_curve = static_cast<int>(CameraAnimationCurve::Smoothstep);
};

struct CameraShakeFrame {
  float translation_x;  // fraction of frame width
  float translation_y;  // fraction of frame height
  float rotation_radians;
  float scale;
  int edge_mode;
};

enum class CameraCoordinateSpace : int {
  NormalizedFrame = 0,
};

enum class CameraTransformOrder : int {
  ScaleRotateTranslate = 0,
};

struct MotionEvaluationContext {
  int width = 1;
  int height = 1;
  int64_t effect_local_time_us = 0;
  // Used to cap procedural vibration below the temporal Nyquist limit.
  double effective_frame_rate_hz = 30.0;
};

struct CameraMotionState {
  double translation_x = 0.0;  // normalized frame width
  double translation_y = 0.0;  // normalized frame height
  double rotation_radians = 0.0;
  double artistic_scale = 1.0;
  double coverage_scale = 1.0;
  double final_scale = 1.0;
  double anchor_x = 0.5;
  double anchor_y = 0.5;
  CameraCoordinateSpace coordinate_space =
      CameraCoordinateSpace::NormalizedFrame;
  CameraTransformOrder transform_order =
      CameraTransformOrder::ScaleRotateTranslate;
  int edge_mode = static_cast<int>(CameraEdgeMode::Mirror);
  int64_t effect_local_time_us = 0;
  // Forward affine matrix in normalized frame coordinates. Texture shaders
  // may invert this matrix for source sampling; the motion is frame independent.
  std::array<double, 9> transform_matrix{
      1.0, 0.0, 0.0,
      0.0, 1.0, 0.0,
      0.0, 0.0, 1.0,
  };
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

inline CameraShakeFrame evaluateCameraShakeV1(double timelineSeconds,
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

struct CameraShakeV2Profile {
  double drift_weight;
  double vibration_weight;
  double noise_bias;
  double frequency_modulation_rate;
  double amplitude_modulation_rate;
  float amplitude_gain;
  float rotation_bias;
  float zoom_bias;
  CameraMotionPath path;
};

inline const CameraShakeV2Profile& cameraShakeV2Profile(int preset) {
  static constexpr CameraShakeV2Profile kProfiles[10] = {
      // drift, vibration, noise, frequency rate, amplitude rate, gain,
      // rotation bias, zoom bias, default path
      {0.78, 0.18, 0.86, 0.18, 0.42, 0.92f, 0.72f, 0.25f, CameraMotionPath::Organic},
      {0.08, 0.94, 0.44, 0.52, 0.83, 1.12f, 1.12f, 0.80f, CameraMotionPath::Diagonal},
      {0.12, 0.45, 0.24, 0.38, 0.57, 1.00f, 0.30f, 0.00f, CameraMotionPath::Horizontal},
      {0.15, 0.42, 0.24, 0.35, 0.58, 1.00f, 0.30f, 0.00f, CameraMotionPath::Vertical},
      {0.42, 0.35, 0.40, 0.28, 0.78, 1.00f, 0.62f, 1.00f, CameraMotionPath::Elliptical},
      {0.04, 0.82, 0.40, 0.62, 0.72, 1.08f, 1.00f, 0.78f, CameraMotionPath::Diagonal},
      {0.34, 0.40, 0.22, 0.30, 0.62, 1.00f, 1.30f, 0.12f, CameraMotionPath::Organic},
      {0.46, 0.14, 0.28, 0.22, 0.68, 1.00f, 0.18f, 1.45f, CameraMotionPath::Elliptical},
      {0.92, 0.05, 0.82, 0.10, 0.32, 0.72f, 0.45f, 0.00f, CameraMotionPath::Organic},
      {0.18, 0.96, 0.66, 0.75, 0.90, 1.18f, 1.20f, 1.00f, CameraMotionPath::Diagonal},
  };
  return kProfiles[std::clamp(preset, 0, 9)];
}

inline float cameraCurveValue(int curve, float value) {
  const float x = std::clamp(std::isfinite(value) ? value : 0.0f, 0.0f, 1.0f);
  switch (static_cast<CameraAnimationCurve>(std::clamp(curve, 0, 6))) {
    case CameraAnimationCurve::Linear:
      return x;
    case CameraAnimationCurve::EaseIn:
      return x * x;
    case CameraAnimationCurve::EaseOut:
      return 1.0f - (1.0f - x) * (1.0f - x);
    case CameraAnimationCurve::EaseInOut:
      return x < 0.5f ? 2.0f * x * x
                      : 1.0f - std::pow(-2.0f * x + 2.0f, 2.0f) * 0.5f;
    case CameraAnimationCurve::Smoothstep:
      return cameraSmoothStep(x);
    case CameraAnimationCurve::ExponentialDecay: {
      constexpr float kDecay = 6.0f;
      return (1.0f - std::exp(-kDecay * x)) /
             (1.0f - std::exp(-kDecay));
    }
    case CameraAnimationCurve::DampedBounce: {
      constexpr float kTwoPi = 6.28318530717958647692f;
      return std::clamp(1.0f - std::exp(-7.0f * x) *
                                  std::cos(kTwoPi * 2.0f * x),
                        0.0f, 1.0f);
    }
  }
  return x;
}

inline double cameraModulatedPhase(double time, double baseFrequency,
                                   double modulationFrequency,
                                   double modulationDepth,
                                   double initialPhase) {
  constexpr double kTwoPi = 6.28318530717958647692;
  const double t = std::isfinite(time) ? std::clamp(time, 0.0, 1.0e9) : 0.0;
  const double frequency = std::max(0.0, baseFrequency);
  const double modulationHz = std::max(0.000001, modulationFrequency);
  const double depth = std::clamp(modulationDepth, 0.0, 0.95);
  const double integrated = kTwoPi * frequency * t +
      frequency * depth / modulationHz *
          (1.0 - std::cos(kTwoPi * modulationHz * t));
  return std::remainder(initialPhase + integrated, kTwoPi);
}

struct CameraShakeV2Event {
  float envelope = 0.0f;
  float age = 0.0f;
  float strength = 0.0f;
  float duration = 0.0f;
  uint32_t seed = 0U;
};

inline CameraShakeV2Event cameraShakeV2EventAt(
    double time, float frequency, float probability, float attack,
    float hold, float decay, int curve, uint32_t seed, bool impact) {
  CameraShakeV2Event best{};
  if (!std::isfinite(time) || time < 0.0) return best;
  const double period = 1.0 / std::max(0.1f, frequency);
  const int64_t slotNow = static_cast<int64_t>(std::floor(time / period));
  float bestScore = 0.0f;
  for (int back = 0; back < 5; ++back) {
    const int64_t slot = slotNow - back;
    const uint32_t key = cameraHash32(seed ^ static_cast<uint32_t>(slot) *
                                                 0x9e3779b9U);
    if (!impact && cameraRandom01(key ^ 0x68bc21ebU) >= probability) continue;

    const float durationJitter = cameraRandom01(key ^ 0x3c6ef372U);
    const float requested = std::max(0.04f, attack + hold + decay);
    const float duration = std::max(
        0.025f, std::min(static_cast<float>(period) *
                             (0.32f + durationJitter * 0.60f),
                         requested * (0.72f + durationJitter * 0.70f)));
    const double offset = impact
        ? 0.0
        : static_cast<double>(cameraRandom01(key ^ 0xa511e9b3U)) * period * 0.18;
    const double start = static_cast<double>(slot) * period + offset;
    const float age = static_cast<float>(time - start);
    const float eventAttack = std::min(
        attack * (0.65f + cameraRandom01(key ^ 0x243f6a88U) * 0.7f),
        duration * 0.28f);
    const float eventHold = std::min(
        hold * (0.55f + cameraRandom01(key ^ 0x85ebca6bU) * 0.75f),
        duration * 0.34f);
    const float eventDecay = std::max(0.0f, duration - eventAttack - eventHold);

    float envelope = 0.0f;
    if (age >= 0.0f && age < eventAttack && eventAttack > 0.0001f) {
      envelope = cameraCurveValue(curve, age / eventAttack);
    } else if (age >= eventAttack && age < eventAttack + eventHold) {
      envelope = 1.0f;
    } else if (age >= eventAttack + eventHold && age < duration &&
               eventDecay > 0.0001f) {
      const float recovery = (age - eventAttack - eventHold) / eventDecay;
      envelope = 1.0f - cameraCurveValue(curve, recovery);
    }
    const float strength = 0.68f +
        0.67f * cameraRandom01(key ^ 0x94d049bbU);
    const float score = envelope * strength;
    if (score > bestScore) {
      bestScore = score;
      best = {envelope, age, strength, duration, key};
    }
  }
  return best;
}

inline double cameraChannelEnvelope(double time, double rate,
                                    float variation, uint32_t seed) {
  const double noise = cameraFractalNoise(time, rate, seed);
  return std::clamp(1.0 + static_cast<double>(variation) * 0.55 * noise,
                    0.20, 1.80);
}

inline double cameraTrigMaximum(double cosineWeight, double sineWeight,
                                double maxAngle) {
  const auto value = [cosineWeight, sineWeight](double theta) {
    return cosineWeight * std::cos(theta) + sineWeight * std::sin(theta);
  };
  double maximum = std::max(value(0.0), value(maxAngle));
  const double stationary = std::atan2(sineWeight, cosineWeight);
  if (stationary > 0.0 && stationary < maxAngle) {
    maximum = std::max(maximum, value(stationary));
  }
  return maximum;
}

inline float cameraStableCoverageScaleV2(float width, float height,
                                         float maxTx, float maxTy,
                                         float maxRotation,
                                         float minimumArtisticScale) {
  if (!std::isfinite(width) || !std::isfinite(height) || width <= 0.0f ||
      height <= 0.0f) return 1.0f;
  const double aspect = static_cast<double>(height) / width;
  const double inverseAspect = static_cast<double>(width) / height;
  const double tx = std::abs(maxTx);
  const double ty = std::abs(maxTy);
  const double angle = std::clamp(std::abs(static_cast<double>(maxRotation)),
                                  0.0, 0.3490658503988659);
  const double widthMaximum = cameraTrigMaximum(
      1.0 + 2.0 * tx, aspect * (1.0 + 2.0 * ty), angle);
  const double heightMaximum = cameraTrigMaximum(
      1.0 + 2.0 * ty, inverseAspect * (1.0 + 2.0 * tx), angle);
  const double required = std::max({1.0, widthMaximum, heightMaximum});
  const double base = std::max(0.1, static_cast<double>(minimumArtisticScale));
  return static_cast<float>(std::max(1.0, required / base));
}

inline CameraMotionState evaluateCameraMotionV2(
    const CameraShakeControls& input, const MotionEvaluationContext& context) {
  constexpr double kTwoPi = 6.28318530717958647692;
  CameraShakeControls p = input;
  p.preset = std::clamp(p.preset, 0, 9);
  p.intensity = std::clamp(std::isfinite(p.intensity) ? p.intensity : 0.0f,
                           0.0f, 1.0f);
  p.mix = std::clamp(std::isfinite(p.mix) ? p.mix : 1.0f, 0.0f, 1.0f);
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
      std::isfinite(p.burst_probability) ? p.burst_probability : 0.72f,
      0.0f, 1.0f);
  p.frequency_variation = std::clamp(
      std::isfinite(p.frequency_variation) ? p.frequency_variation : 0.35f,
      0.0f, 0.95f);
  p.amplitude_variation = std::clamp(
      std::isfinite(p.amplitude_variation) ? p.amplitude_variation : 0.25f,
      0.0f, 1.0f);
  p.direction_variation = std::clamp(
      std::isfinite(p.direction_variation) ? p.direction_variation : 0.30f,
      0.0f, 1.0f);
  p.drift_amount = std::clamp(
      std::isfinite(p.drift_amount) ? p.drift_amount : 0.30f, 0.0f, 1.0f);
  p.vibration_amount = std::clamp(
      std::isfinite(p.vibration_amount) ? p.vibration_amount : 0.25f,
      0.0f, 1.0f);
  p.channel_variation = std::clamp(
      std::isfinite(p.channel_variation) ? p.channel_variation : 0.25f,
      0.0f, 1.0f);
  p.impact_rebound = std::clamp(
      std::isfinite(p.impact_rebound) ? p.impact_rebound : 0.30f,
      0.0f, 1.0f);
  p.damping = std::clamp(std::isfinite(p.damping) ? p.damping : 7.0f,
                         0.5f, 20.0f);
  p.strength_profile = std::clamp(p.strength_profile, 0, 3);
  p.motion_path = std::clamp(p.motion_path, 0, 6);
  p.animation_curve = std::clamp(p.animation_curve, 0, 6);
  p.animation_mode = std::clamp(p.animation_mode, 0, 2);
  p.auto_zoom_mode = std::clamp(p.auto_zoom_mode, 0, 3);
  p.edge_mode = std::clamp(p.edge_mode, 0, 2);

  CameraMotionState identity{};
  identity.effect_local_time_us = std::max<int64_t>(0, context.effect_local_time_us);
  identity.edge_mode = p.edge_mode;
  if (context.width <= 0 || context.height <= 0 || p.intensity <= 0.0f ||
      p.mix <= 0.0f) return identity;

  const double timestamp = std::max<int64_t>(0, context.effect_local_time_us) /
                           1000000.0;
  const bool frozen = p.speed <= 0.00001f;
  const double time = frozen ? 0.371234567 :
      std::clamp(timestamp * p.speed, 0.0, 1.0e9);
  const CameraShakeV2Profile& profile = cameraShakeV2Profile(p.preset);
  const float baseFrequency = p.frequency_hz;
  const double modulationRate = profile.frequency_modulation_rate;
  const double modulationDepth = std::clamp(
      static_cast<double>(p.frequency_variation) *
          (0.45 + profile.vibration_weight * 0.42),
      0.0, 0.95);
  const double basePhase = cameraModulatedPhase(
      time, baseFrequency, modulationRate, modulationDepth,
      cameraRandom01(p.seed ^ 0x7f4a7c15U) * kTwoPi);
  const double nyquistSafeFrequency = std::max(
      0.1, std::max(1.0, context.effective_frame_rate_hz) * 0.40);
  const double highFrequency = std::min(
      baseFrequency * (2.0 + profile.vibration_weight * 2.4),
      nyquistSafeFrequency);
  const double highPhase = cameraModulatedPhase(
      time, highFrequency, modulationRate * 1.31, modulationDepth * 0.55,
      cameraRandom01(p.seed ^ 0x85ebca6bU) * kTwoPi);

  CameraShakeV2Event event{};
  double eventEnvelope = 1.0;
  if (!frozen && p.animation_mode !=
                     static_cast<int>(CameraAnimationMode::Continuous)) {
    event = cameraShakeV2EventAt(
        time, baseFrequency, p.burst_probability, p.attack_seconds,
        p.hold_seconds, p.decay_seconds, p.animation_curve,
        p.seed ^ (p.animation_mode == 1 ? 0x51ed270bU : 0x68bc21ebU),
        p.animation_mode == static_cast<int>(CameraAnimationMode::Impact));
    eventEnvelope = event.envelope;
  }

  const double amplitudeNoise = cameraFractalNoise(
      time, profile.amplitude_modulation_rate, p.seed ^ 0xc2b2ae35U);
  const double curvedAmplitudeNoise = 2.0 * cameraCurveValue(
      p.animation_curve, static_cast<float>(0.5 + 0.5 * amplitudeNoise)) - 1.0;
  const double amplitudeModulation = std::clamp(
      1.0 + static_cast<double>(p.amplitude_variation) *
                0.72 * curvedAmplitudeNoise,
      0.12, 1.88);
  const double lowNoiseX = cameraFractalNoise(
      time, profile.drift_weight + 0.12, p.seed ^ 0x9e3779b9U);
  const double lowNoiseY = cameraFractalNoise(
      time, profile.drift_weight + 0.12, p.seed ^ 0x632be59bU);
  const double driftWeight = profile.drift_weight * p.drift_amount;
  const double vibrationWeight = profile.vibration_weight * p.vibration_amount;
  const double bodyWeight = 1.0;
  const double sumWeights = std::max(0.0001, driftWeight + bodyWeight + vibrationWeight);
  const auto channelMotion = [&](uint32_t salt, double lowNoise,
                                 double phaseOffset) {
    const double body = std::sin(basePhase + phaseOffset);
    const double vibration = std::sin(highPhase + phaseOffset * 1.37 + 0.8);
    const double procedural = (driftWeight * lowNoise + bodyWeight * body +
                               vibrationWeight * vibration) / sumWeights;
    const double noise = cameraFractalNoise(time, baseFrequency, p.seed ^ salt);
    const double noiseWeight = std::clamp(
        static_cast<double>(p.randomness) * (0.35 + 0.65 * profile.noise_bias),
        0.0, 1.0);
    return std::clamp(procedural * (1.0 - noiseWeight) + noise * noiseWeight,
                      -1.0, 1.0);
  };

  double motionX = channelMotion(0x9e3779b9U, lowNoiseX, 0.0);
  double motionY = channelMotion(0x85ebca6bU, lowNoiseY, 1.61);
  double motionR = channelMotion(0xc2b2ae35U,
      cameraFractalNoise(time, profile.drift_weight + 0.12,
                         p.seed ^ 0x243f6a88U), 2.37);
  double motionZ = channelMotion(0x27d4eb2fU,
      cameraFractalNoise(time, profile.drift_weight + 0.12,
                         p.seed ^ 0xb7e15162U), 0.91);

  if (p.animation_mode == static_cast<int>(CameraAnimationMode::Impact) && !frozen) {
    const double age = std::max(0.0, static_cast<double>(event.age));
    const double frequency = std::min(
        static_cast<double>(baseFrequency), nyquistSafeFrequency);
    const double primary = std::exp(-p.damping * age) *
        std::sin(kTwoPi * frequency * age +
                 cameraRandom01(event.seed ^ 0x243f6a88U) * 0.35);
    const double reboundAge = std::max(0.0, age - 0.035);
    const double reboundFrequency = std::min(frequency * 1.7, nyquistSafeFrequency);
    const double secondary = age < 0.035 ? 0.0 :
        std::exp(-p.damping * 1.65 * reboundAge) *
        std::sin(kTwoPi * reboundFrequency * reboundAge + 1.2);
    const double directionX = cameraRandomSigned(
        static_cast<int64_t>(event.seed), p.seed ^ 0x7f4a7c15U);
    const double directionY = cameraRandomSigned(
        static_cast<int64_t>(event.seed), p.seed ^ 0x632be59bU);
    const double directionR = cameraRandomSigned(
        static_cast<int64_t>(event.seed), p.seed ^ 0x243f6a88U);
    motionX = directionX * (0.72 + 0.28 * primary + p.impact_rebound * secondary);
    motionY = directionY * (0.72 + 0.28 * primary - p.impact_rebound * secondary * 0.72);
    motionR = directionR * (0.78 + 0.22 * primary + p.impact_rebound * secondary * 0.45);
    motionZ = primary + p.impact_rebound * secondary;
  }

  int selectedPath = p.motion_path;
  if (selectedPath == static_cast<int>(CameraMotionPath::Preset)) {
    selectedPath = static_cast<int>(profile.path);
  }
  // These two preset identities are strict axis-constrained motions.
  if (p.preset == static_cast<int>(CameraShakePreset::Horizontal)) {
    selectedPath = static_cast<int>(CameraMotionPath::Horizontal);
  } else if (p.preset == static_cast<int>(CameraShakePreset::Vertical)) {
    selectedPath = static_cast<int>(CameraMotionPath::Vertical);
  }
  const double directionPhase = cameraRandom01(p.seed ^ 0xa511e9b3U) * kTwoPi;
  const double directionModulation = std::sin(cameraModulatedPhase(
      time, 0.16 + profile.frequency_modulation_rate * 0.28,
      0.09 + profile.frequency_modulation_rate * 0.2,
      p.frequency_variation * 0.25, directionPhase));
  const double directionNoise = cameraFractalNoise(
      time, 0.22, p.seed ^ 0x94d049bbU);
  const double angle = directionPhase +
      p.direction_variation * (1.05 * directionModulation + 0.25 * directionNoise);
  double pathX = motionX;
  double pathY = motionY;
  switch (static_cast<CameraMotionPath>(selectedPath)) {
    case CameraMotionPath::Preset:
    case CameraMotionPath::Organic:
      pathX = motionX + p.direction_variation * 0.12 *
          std::sin(angle) * motionY;
      pathY = motionY + p.direction_variation * 0.12 *
          std::cos(angle) * motionX;
      break;
    case CameraMotionPath::Horizontal:
      pathX = motionX;
      pathY = 0.0;
      break;
    case CameraMotionPath::Vertical:
      pathX = 0.0;
      pathY = motionY;
      break;
    case CameraMotionPath::Diagonal: {
      const double along = 0.5 * (motionX + motionY);
      pathX = along * std::cos(angle);
      pathY = along * std::sin(angle);
      break;
    }
    case CameraMotionPath::Circular: {
      const double radiusPixels = std::max(
          static_cast<double>(p.horizontal) * context.width,
          static_cast<double>(p.vertical) * context.height);
      const double pathPhase = basePhase +
          p.direction_variation * 0.35 * directionModulation;
      pathX = radiusPixels * std::cos(pathPhase) / context.width /
              std::max(0.0001, static_cast<double>(p.horizontal));
      pathY = radiusPixels * std::sin(pathPhase) / context.height /
              std::max(0.0001, static_cast<double>(p.vertical));
      break;
    }
    case CameraMotionPath::Elliptical:
      pathX = std::sin(basePhase + p.direction_variation * 0.35 * directionModulation);
      pathY = std::sin(basePhase + 1.5707963267948966 +
                       p.direction_variation * 0.35 * directionModulation);
      break;
  }

  const float profileStrength[4] = {0.5f, 1.0f, 1.6f, 2.3f};
  const double eventStrength = !frozen && p.animation_mode != 0
      ? event.strength : 1.0;
  const double amount = p.intensity * p.mix * profileStrength[p.strength_profile] *
                        amplitudeModulation * eventEnvelope * eventStrength *
                        profile.amplitude_gain;
  const double channelX = cameraChannelEnvelope(
      time, 0.43, p.channel_variation, p.seed ^ 0x243f6a88U);
  const double channelY = cameraChannelEnvelope(
      time, 0.39, p.channel_variation, p.seed ^ 0x85ebca6bU);
  const double channelR = cameraChannelEnvelope(
      time, 0.31, p.channel_variation, p.seed ^ 0xc2b2ae35U);
  const double channelZ = cameraChannelEnvelope(
      time, 0.27, p.channel_variation, p.seed ^ 0x27d4eb2fU);
  double tx = pathX * p.horizontal * amount * channelX;
  double ty = pathY * p.vertical * amount * channelY;
  double rotation = motionR * p.rotation_degrees *
      0.01745329251994329577 * amount * channelR * profile.rotation_bias;
  const double zoomPulse = motionZ * p.zoom * profile.zoom_bias *
      p.intensity * p.mix * profileStrength[p.strength_profile] *
      profile.amplitude_gain * amplitudeModulation * eventEnvelope *
      eventStrength * channelZ;
  const double artisticScale = std::clamp(1.0 + zoomPulse, 0.1, 2.0);
  tx = std::clamp(tx, -0.35, 0.35);
  ty = std::clamp(ty, -0.35, 0.35);
  rotation = std::clamp(rotation, -0.3490658503988659, 0.3490658503988659);

  double finalScale = artisticScale;
  double coverageScale = 1.0;
  const float frameWidth = static_cast<float>(context.width);
  const float frameHeight = static_cast<float>(context.height);
  if (eventEnvelope > 0.0 && p.auto_zoom_mode ==
                                 static_cast<int>(CameraAutoZoomMode::Dynamic)) {
    const double required = cameraCoverageScale(
        frameWidth, frameHeight, static_cast<float>(tx * frameWidth),
        static_cast<float>(ty * frameHeight), static_cast<float>(rotation),
        static_cast<float>(artisticScale));
    coverageScale = required;
    finalScale = artisticScale * coverageScale;
  } else if (eventEnvelope > 0.0 &&
             (p.auto_zoom_mode == static_cast<int>(CameraAutoZoomMode::StableCrop) ||
              p.auto_zoom_mode == static_cast<int>(CameraAutoZoomMode::SmoothAdaptive))) {
    // Stable Crop must bound the actual selected path, including circular
    // paths expressed in physical pixels, the maximum channel gain, and the
    // stronger impact rebound. The old generic bound could underestimate
    // portrait circular motion and let uncovered edges appear.
    const double baseAmountBound = p.intensity * p.mix *
        profileStrength[p.strength_profile] * profile.amplitude_gain *
        1.72 * 1.35;
    const double impactMotionBound = p.animation_mode ==
            static_cast<int>(CameraAnimationMode::Impact)
        ? 2.0 : 1.0;
    double pathBoundX = 1.12;
    double pathBoundY = 1.12;
    if (selectedPath == static_cast<int>(CameraMotionPath::Horizontal)) {
      pathBoundY = 0.0;
    } else if (selectedPath == static_cast<int>(CameraMotionPath::Vertical)) {
      pathBoundX = 0.0;
    } else if (selectedPath == static_cast<int>(CameraMotionPath::Diagonal) ||
               selectedPath == static_cast<int>(CameraMotionPath::Elliptical)) {
      pathBoundX = 1.0;
      pathBoundY = 1.0;
    } else if (selectedPath == static_cast<int>(CameraMotionPath::Circular)) {
      const double radiusPixels = std::max(
          static_cast<double>(p.horizontal) * context.width,
          static_cast<double>(p.vertical) * context.height);
      pathBoundX = p.horizontal > 0.0f
          ? radiusPixels /
                (context.width * std::max(0.0001, static_cast<double>(p.horizontal)))
          : 0.0;
      pathBoundY = p.vertical > 0.0f
          ? radiusPixels /
                (context.height * std::max(0.0001, static_cast<double>(p.vertical)))
          : 0.0;
    }
    const double translationBound = baseAmountBound * 1.8 * impactMotionBound;
    const float maxTx = static_cast<float>(std::min(
        0.35, p.horizontal * pathBoundX * translationBound));
    const float maxTy = static_cast<float>(std::min(
        0.35, p.vertical * pathBoundY * translationBound));
    const double rotationMotionBound = p.animation_mode ==
            static_cast<int>(CameraAnimationMode::Impact)
        ? 1.45 : 1.0;
    const float maxRotation = std::min(
        0.3490658503988659f,
        p.rotation_degrees * 0.01745329251994329577f *
            static_cast<float>(baseAmountBound * 1.8 * rotationMotionBound) *
            profile.rotation_bias);
    const double zoomMotionBound = p.animation_mode ==
            static_cast<int>(CameraAnimationMode::Impact)
        ? 2.0 : 1.0;
    const float minimumArtisticScale = static_cast<float>(std::max(
        0.1, 1.0 - p.zoom * profile.zoom_bias * baseAmountBound * 1.8 *
                 zoomMotionBound));
    const double stable = cameraStableCoverageScaleV2(
        frameWidth, frameHeight, maxTx, maxTy, maxRotation,
        minimumArtisticScale);
    const double current = cameraCoverageScale(
        frameWidth, frameHeight, static_cast<float>(tx * frameWidth),
        static_cast<float>(ty * frameHeight), static_cast<float>(rotation),
        static_cast<float>(artisticScale));
    if (p.auto_zoom_mode == static_cast<int>(CameraAutoZoomMode::StableCrop)) {
      coverageScale = stable;
      finalScale = std::max(artisticScale, stable * artisticScale);
    } else {
      const double adapt = 0.35 + 0.55 * p.smoothness;
      coverageScale = std::max(current, 1.0 + (stable - 1.0) * adapt);
      finalScale = artisticScale * coverageScale;
    }
  }
  finalScale = std::clamp(finalScale, 0.1, 8.0);

  CameraMotionState state{};
  state.translation_x = tx;
  state.translation_y = ty;
  state.rotation_radians = rotation;
  state.artistic_scale = artisticScale;
  state.coverage_scale = coverageScale;
  state.final_scale = finalScale;
  state.edge_mode = p.edge_mode;
  state.effect_local_time_us = std::max<int64_t>(0, context.effect_local_time_us);
  const double c = std::cos(rotation);
  const double s = std::sin(rotation);
  const double aspectYtoX = static_cast<double>(context.height) / context.width;
  const double aspectXtoY = static_cast<double>(context.width) / context.height;
  // Row-major forward matrix in normalized-frame coordinates; positive motion
  // transforms the image, while the GL preview samples its inverse mapping.
  state.transform_matrix = {
      finalScale * c,
      -finalScale * s * aspectYtoX,
      0.5 + tx - finalScale * c * 0.5 + finalScale * s * aspectYtoX * 0.5,
      finalScale * s * aspectXtoY,
      finalScale * c,
      0.5 + ty - finalScale * s * aspectXtoY * 0.5 - finalScale * c * 0.5,
      0.0, 0.0, 1.0,
  };
  return state;
}

inline CameraMotionState evaluateCameraMotion(
    const CameraShakeControls& controls,
    const MotionEvaluationContext& context) {
  if (controls.algorithm_version >= 2) {
    return evaluateCameraMotionV2(controls, context);
  }
  const double seconds = std::max<int64_t>(0, context.effect_local_time_us) /
                         1000000.0;
  const CameraShakeFrame legacy = evaluateCameraShakeV1(
      seconds, controls, context.width, context.height);
  CameraMotionState state{};
  state.translation_x = legacy.translation_x;
  state.translation_y = legacy.translation_y;
  state.rotation_radians = legacy.rotation_radians;
  state.final_scale = legacy.scale;
  state.artistic_scale = legacy.scale;
  state.coverage_scale = 1.0;
  state.edge_mode = legacy.edge_mode;
  state.effect_local_time_us = std::max<int64_t>(0, context.effect_local_time_us);
  const double c = std::cos(state.rotation_radians);
  const double s = std::sin(state.rotation_radians);
  const double aspectYtoX = context.height > 0 && context.width > 0
      ? static_cast<double>(context.height) / context.width : 1.0;
  const double aspectXtoY = context.height > 0 && context.width > 0
      ? static_cast<double>(context.width) / context.height : 1.0;
  const double scale = state.final_scale;
  state.transform_matrix = {
      scale * c,
      -scale * s * aspectYtoX,
      0.5 + state.translation_x - scale * c * 0.5 + scale * s * aspectYtoX * 0.5,
      scale * s * aspectXtoY,
      scale * c,
      0.5 + state.translation_y - scale * s * aspectXtoY * 0.5 - scale * c * 0.5,
      0.0, 0.0, 1.0,
  };
  return state;
}

inline CameraShakeFrame evaluateCameraShake(double timelineSeconds,
                                            const CameraShakeControls& controls,
                                            int width, int height) {
  if (controls.algorithm_version < 2) {
    return evaluateCameraShakeV1(timelineSeconds, controls, width, height);
  }
  const double safeSeconds = std::isfinite(timelineSeconds)
      ? std::clamp(timelineSeconds, 0.0, 1.0e9) : 0.0;
  const MotionEvaluationContext context{
      width, height, static_cast<int64_t>(safeSeconds * 1000000.0), 30.0};
  const CameraMotionState state = evaluateCameraMotionV2(controls, context);
  return {static_cast<float>(state.translation_x),
          static_cast<float>(state.translation_y),
          static_cast<float>(state.rotation_radians),
          static_cast<float>(state.final_scale), state.edge_mode};
}

}  // namespace cinerok
