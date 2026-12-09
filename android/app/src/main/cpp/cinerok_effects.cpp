#include <jni.h>
#include <algorithm>
#include <array>
#include <cmath>
#include "rgb_motion.h"
#include "camera_shake.h"

namespace {
int clampChannel(float value) {
  return std::clamp(static_cast<int>(std::lround(value)), 0, 255);
}
}

extern "C" JNIEXPORT jintArray JNICALL
Java_com_cinerok_cinerok_MainActivity_applyEffectNative(
    JNIEnv* env, jobject, jintArray input, jint effect, jfloat intensity) {
  const jsize length = env->GetArrayLength(input);
  jint* pixels = env->GetIntArrayElements(input, nullptr);
  if (pixels == nullptr) return input;
  const float amount = std::clamp(intensity, 0.0f, 1.0f);
  for (jsize i = 0; i < length; ++i) {
    const jint argb = pixels[i];
    const int alpha = (argb >> 24) & 0xff;
    const int red = (argb >> 16) & 0xff;
    const int green = (argb >> 8) & 0xff;
    const int blue = argb & 0xff;
    float r = red, g = green, b = blue;
    switch (effect) {
      case 1: {
        const float gray = 0.213f * red + 0.715f * green + 0.072f * blue;
        r = g = b = gray;
        break;
      }
      case 2:
        r = 0.55f * red + 0.35f * green + 0.10f * blue + 12.0f;
        g = 0.18f * red + 0.70f * green + 0.12f * blue + 8.0f;
        b = 0.10f * red + 0.28f * green + 0.62f * blue;
        break;
      case 3:
        r = (red - 128.0f) * 1.18f + 128.0f;
        g = (green - 128.0f) * 1.18f + 128.0f;
        b = (blue - 128.0f) * 1.18f + 128.0f;
        break;
      case 4:
        r = 255.0f - red;
        g = 255.0f - green;
        b = 255.0f - blue;
        break;
      default:
        break;
    }
    r = red + (r - red) * amount;
    g = green + (g - green) * amount;
    b = blue + (b - blue) * amount;
    pixels[i] = (alpha << 24) | (clampChannel(r) << 16) |
                (clampChannel(g) << 8) | clampChannel(b);
  }
  jintArray output = env->NewIntArray(length);
  if (output != nullptr) env->SetIntArrayRegion(output, 0, length, pixels);
  env->ReleaseIntArrayElements(input, pixels, JNI_ABORT);
  return output;
}

extern "C" JNIEXPORT void JNICALL
Java_com_cinerok_cinerok_MainActivity_evaluateRGBMotionNativeInto(
    JNIEnv* env, jobject, jint mode, jdouble time_seconds, jfloat intensity,
    jfloat speed, jfloat direction_degrees, jint seed, jfloatArray output) {
  if (output == nullptr || env->GetArrayLength(output) < 3) return;
  const auto safe_mode = static_cast<RGBMode>(std::clamp(mode, 0, 7));
  const RGBMotion motion = evaluateRGBMotion(
      safe_mode, time_seconds, intensity, speed, direction_degrees,
      static_cast<uint32_t>(seed));
  const jfloat values[] = {motion.x, motion.y, motion.radial};
  env->SetFloatArrayRegion(output, 0, 3, values);
}

extern "C" JNIEXPORT void JNICALL
Java_com_cinerok_cinerok_MainActivity_evaluateRGBMotionV2NativeInto(
    JNIEnv* env, jobject, jint mode, jdouble time_seconds, jfloat intensity,
    jfloat speed, jfloat direction_degrees, jint seed, jfloat randomness,
    jfloat burst_probability, jfloat burst_frequency, jfloat attack_seconds,
    jfloat hold_seconds, jfloat recovery_seconds, jfloat shake_horizontal,
    jfloat shake_vertical, jfloat pulse_minimum, jfloat pulse_frequency,
    jfloat phase_degrees, jfloat orbit_direction, jint preset_version,
    jfloatArray output) {
  if (output == nullptr || env->GetArrayLength(output) < 3) return;
  const auto safe_mode = static_cast<RGBMode>(std::clamp(mode, 0, 7));
  RGBMotionControls controls;
  controls.preset_version = preset_version;
  controls.randomness = randomness;
  controls.burst_probability = burst_probability;
  controls.burst_frequency = burst_frequency;
  controls.attack_seconds = attack_seconds;
  controls.hold_seconds = hold_seconds;
  controls.recovery_seconds = recovery_seconds;
  controls.shake_horizontal = shake_horizontal;
  controls.shake_vertical = shake_vertical;
  controls.pulse_minimum = pulse_minimum;
  controls.pulse_frequency = pulse_frequency;
  controls.phase_degrees = phase_degrees;
  controls.orbit_direction = orbit_direction;
  const RGBMotion motion = evaluateRGBMotionV2(
      safe_mode, time_seconds, intensity, speed, direction_degrees,
      static_cast<uint32_t>(seed), controls);
  const jfloat values[] = {motion.x, motion.y, motion.radial};
  env->SetFloatArrayRegion(output, 0, 3, values);
}

extern "C" JNIEXPORT void JNICALL
Java_com_cinerok_cinerok_MainActivity_evaluateGlitchAnimationNativeInto(
    JNIEnv* env, jobject, jdouble time_seconds, jfloat speed, jint seed,
    jint animation_mode, jfloat frequency_hz, jfloat probability,
    jfloat attack_seconds, jfloat hold_seconds, jfloat recovery_seconds,
    jfloat randomness, jint algorithm_version, jfloatArray output) {
  if (output == nullptr || env->GetArrayLength(output) < 7) return;
  GlitchAnimationControls controls;
  controls.algorithm_version = algorithm_version;
  controls.animation_mode = std::clamp(animation_mode, 0, 2);
  controls.frequency_hz = frequency_hz;
  controls.probability = probability;
  controls.attack_seconds = attack_seconds;
  controls.hold_seconds = hold_seconds;
  controls.recovery_seconds = recovery_seconds;
  controls.randomness = randomness;
  const auto state = evaluateGlitchAnimation(
      time_seconds, speed, static_cast<uint32_t>(std::max(seed, 0)), controls);
  const jfloat values[] = {
      state.envelope, state.direction_x, state.direction_y,
      state.event_seed, state.event_index, state.event_strength,
      state.secondary_envelope,
  };
  env->SetFloatArrayRegion(output, 0, 7, values);
  if (env->GetArrayLength(output) >= 13 && algorithm_version >= 5) {
    const jfloat proceduralValues[] = {
        state.procedural_envelopes[0],
        state.procedural_envelopes[1],
        state.procedural_envelopes[2],
        state.procedural_seeds[0],
        state.procedural_seeds[1],
        state.procedural_seeds[2],
    };
    env->SetFloatArrayRegion(output, 7, 6, proceduralValues);
  }
}

extern "C" JNIEXPORT void JNICALL
Java_com_cinerok_cinerok_MainActivity_evaluateGlitchAnimationStableV2NativeInto(
    JNIEnv* env, jobject, jdouble time_seconds, jfloat speed, jint seed,
    jint animation_mode, jfloat frequency_hz, jfloat probability,
    jfloat attack_seconds, jfloat hold_seconds, jfloat recovery_seconds,
    jfloat randomness, jfloatArray output) {
  if (output == nullptr || env->GetArrayLength(output) < 5) return;
  GlitchAnimationControls controls;
  controls.algorithm_version = 2;
  controls.animation_mode = std::clamp(animation_mode, 0, 2);
  controls.frequency_hz = frequency_hz;
  controls.probability = probability;
  controls.attack_seconds = attack_seconds;
  controls.hold_seconds = hold_seconds;
  controls.recovery_seconds = recovery_seconds;
  controls.randomness = randomness;
  const auto state = evaluateGlitchAnimation(
      time_seconds, speed, static_cast<uint32_t>(std::max(seed, 0)), controls);
  const jfloat values[] = {
      state.envelope, state.direction_x, state.direction_y,
      state.event_seed, state.event_index,
  };
  env->SetFloatArrayRegion(output, 0, 5, values);
}

extern "C" JNIEXPORT void JNICALL
Java_com_cinerok_cinerok_MainActivity_evaluateCameraShakeNativeInto(
    JNIEnv* env, jobject, jdouble time_seconds, jint width, jint height,
    jfloatArray controls_array, jfloatArray output) {
  if (output == nullptr || env->GetArrayLength(output) < 5) return;

  // Initialize the result to the identity transform so malformed input can
  // never leave stale values in the renderer's reused output buffer.
  const jfloat identity[] = {0.0f, 0.0f, 0.0f, 1.0f, 0.0f};
  env->SetFloatArrayRegion(output, 0, 5, identity);
  if (controls_array == nullptr || env->GetArrayLength(controls_array) < 19) return;

  std::array<jfloat, 19> values{};
  env->GetFloatArrayRegion(controls_array, 0, static_cast<jsize>(values.size()),
                           values.data());
  if (env->ExceptionCheck()) return;
  for (jfloat value : values) {
    if (!std::isfinite(value)) return;
  }

  const auto asInt = [&values](size_t index, int minimum, int maximum) {
    const float bounded = std::clamp(values[index], static_cast<float>(minimum),
                                     static_cast<float>(maximum));
    return static_cast<int>(std::lround(bounded));
  };
  cinerok::CameraShakeControls controls;
  controls.preset = asInt(0, 0, 9);
  controls.intensity = values[1];
  controls.speed = values[2];
  controls.horizontal = values[3];
  controls.vertical = values[4];
  controls.rotation_degrees = values[5];
  controls.zoom = values[6];
  controls.frequency_hz = values[7];
  controls.randomness = values[8];
  controls.smoothness = values[9];
  controls.attack_seconds = values[10];
  controls.hold_seconds = values[11];
  controls.decay_seconds = values[12];
  controls.seed = static_cast<uint32_t>(std::lround(
      std::clamp(values[13], 0.0f, 9999.0f)));
  controls.animation_mode = asInt(14, 0, 2);
  controls.burst_probability = values[15];
  controls.auto_zoom_mode = asInt(16, 0, 2);
  controls.edge_mode = asInt(17, 0, 2);
  controls.mix = values[18];

  const auto frame = cinerok::evaluateCameraShake(
      time_seconds, controls, std::max(1, width), std::max(1, height));
  const jfloat result[] = {
      frame.translation_x,
      frame.translation_y,
      frame.rotation_radians,
      frame.scale,
      static_cast<jfloat>(frame.edge_mode),
  };
  env->SetFloatArrayRegion(output, 0, 5, result);
}
