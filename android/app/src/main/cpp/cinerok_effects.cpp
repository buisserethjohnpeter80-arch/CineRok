#include <jni.h>
#include <algorithm>
#include <array>
#include <cmath>
#include "rgb_motion.h"
#include "camera_shake.h"
#include "motion_blur.h"
#include "temporal_frame_pair.h"

namespace {
int clampChannel(float value) {
  return std::clamp(static_cast<int>(std::lround(value)), 0, 255);
}

cinerok::TemporalFrameRef temporalFrameFromArray(JNIEnv* env,
                                                 jlongArray values) {
  cinerok::TemporalFrameRef frame;
  if (values == nullptr || env->GetArrayLength(values) < 8) return frame;
  std::array<jlong, 8> fields{};
  env->GetLongArrayRegion(values, 0, static_cast<jsize>(fields.size()),
                          fields.data());
  if (env->ExceptionCheck()) return frame;
  frame.texture_id = static_cast<uint32_t>(std::max<jlong>(0, fields[0]));
  frame.source_id = static_cast<uint64_t>(fields[1]);
  frame.clip_id = static_cast<uint64_t>(fields[2]);
  frame.stream_generation = static_cast<uint64_t>(fields[3]);
  frame.source_timestamp_us = fields[4];
  frame.timeline_timestamp_us = fields[5];
  frame.width = static_cast<int>(std::clamp<jlong>(fields[6], 0, 16384));
  frame.height = static_cast<int>(std::clamp<jlong>(fields[7], 0, 16384));
  return frame;
}
}

extern "C" JNIEXPORT jint JNICALL
Java_com_cinerok_cinerok_CineRokTemporalFrameProvider_validateTemporalFramePairNative(
    JNIEnv* env, jobject, jlongArray previous_values, jlongArray current_values,
    jlong maximum_gap_us) {
  const auto previous = temporalFrameFromArray(env, previous_values);
  if (env->ExceptionCheck()) return static_cast<jint>(
      cinerok::TemporalFrameStatus::InvalidTimestamp);
  const auto current = temporalFrameFromArray(env, current_values);
  if (env->ExceptionCheck()) return static_cast<jint>(
      cinerok::TemporalFrameStatus::InvalidTimestamp);

  cinerok::TemporalFramePairer pairer(maximum_gap_us);
  const auto first = pairer.push(previous);
  if (first.status != cinerok::TemporalFrameStatus::AwaitingNeighbor) {
    return static_cast<jint>(first.status);
  }
  return static_cast<jint>(pairer.push(current).status);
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

  // Preserve callers compiled against the V1 19-value contract. V2 fields are
  // appended, so an older caller deterministically remains on V1 defaults.
  std::array<jfloat, 31> values{};
  values[19] = 1.0f;  // algorithm version
  values[20] = 1.0f;  // normal strength profile
  values[21] = 0.35f;
  values[22] = 0.25f;
  values[23] = 0.30f;
  values[24] = 0.0f;  // preset motion path
  values[25] = 0.30f;
  values[26] = 0.25f;
  values[27] = 0.25f;
  values[28] = 0.30f;
  values[29] = 7.0f;
  values[30] = 4.0f;  // smoothstep curve
  const jsize count = std::min(
      env->GetArrayLength(controls_array), static_cast<jsize>(values.size()));
  env->GetFloatArrayRegion(controls_array, 0, count, values.data());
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
  controls.auto_zoom_mode = asInt(16, 0, 3);
  controls.edge_mode = asInt(17, 0, 2);
  controls.mix = values[18];
  controls.algorithm_version = asInt(19, 1, 2);
  controls.strength_profile = asInt(20, 0, 3);
  controls.frequency_variation = values[21];
  controls.amplitude_variation = values[22];
  controls.direction_variation = values[23];
  controls.motion_path = asInt(24, 0, 6);
  controls.drift_amount = values[25];
  controls.vibration_amount = values[26];
  controls.channel_variation = values[27];
  controls.impact_rebound = values[28];
  controls.damping = values[29];
  controls.animation_curve = asInt(30, 0, 6);

  const double safeTime = std::isfinite(time_seconds)
      ? std::clamp(time_seconds, 0.0, 1.0e9) : 0.0;
  const cinerok::MotionEvaluationContext context{
      std::max(1, width), std::max(1, height),
      static_cast<int64_t>(safeTime * 1000000.0), 30.0};
  const auto state = cinerok::evaluateCameraMotion(controls, context);
  const jfloat result[] = {
      static_cast<jfloat>(state.translation_x),
      static_cast<jfloat>(state.translation_y),
      static_cast<jfloat>(state.rotation_radians),
      static_cast<jfloat>(state.final_scale),
      static_cast<jfloat>(state.edge_mode),
  };
  env->SetFloatArrayRegion(output, 0, 5, result);
  if (env->GetArrayLength(output) >= 21) {
    const jfloat metadata[] = {
        static_cast<jfloat>(state.artistic_scale),
        static_cast<jfloat>(state.coverage_scale),
        static_cast<jfloat>(state.anchor_x),
        static_cast<jfloat>(state.anchor_y),
        static_cast<jfloat>(state.effect_local_time_us / 1000000.0),
        static_cast<jfloat>(state.coordinate_space),
        static_cast<jfloat>(state.transform_order),
        static_cast<jfloat>(state.transform_matrix[0]),
        static_cast<jfloat>(state.transform_matrix[1]),
        static_cast<jfloat>(state.transform_matrix[2]),
        static_cast<jfloat>(state.transform_matrix[3]),
        static_cast<jfloat>(state.transform_matrix[4]),
        static_cast<jfloat>(state.transform_matrix[5]),
        static_cast<jfloat>(state.transform_matrix[6]),
        static_cast<jfloat>(state.transform_matrix[7]),
        static_cast<jfloat>(state.transform_matrix[8]),
    };
    env->SetFloatArrayRegion(output, 5, 16, metadata);
  }
}

extern "C" JNIEXPORT void JNICALL
Java_com_cinerok_cinerok_MainActivity_evaluateCameraShakeMotionBlurNativeInto(
    JNIEnv* env, jobject, jlong current_time_us, jint width, jint height,
    jdouble output_frame_rate, jfloat shutter_angle, jfloat blur_strength,
    jint shutter_phase, jfloat maximum_blur_ratio, jint maximum_samples,
    jboolean adaptive_sampling, jint blur_edge_mode, jlong bounds_start_us,
    jlong bounds_end_us, jfloatArray controls_array, jfloatArray output) {
  constexpr jsize kMaximumSamples = 33;
  constexpr jsize kHeaderSize = 11;
  constexpr jsize kValuesPerSample = 7;
  constexpr jsize kOutputSize = kHeaderSize + kMaximumSamples * kValuesPerSample;
  if (output == nullptr || env->GetArrayLength(output) < kOutputSize) return;
  if (controls_array == nullptr || env->GetArrayLength(controls_array) < 19) return;

  std::array<jfloat, 31> values{};
  values[19] = 1.0f;
  values[20] = 1.0f;
  values[21] = 0.35f;
  values[22] = 0.25f;
  values[23] = 0.30f;
  values[24] = 0.0f;
  values[25] = 0.30f;
  values[26] = 0.25f;
  values[27] = 0.25f;
  values[28] = 0.30f;
  values[29] = 7.0f;
  values[30] = 4.0f;
  const jsize control_count = std::min(
      env->GetArrayLength(controls_array), static_cast<jsize>(values.size()));
  env->GetFloatArrayRegion(controls_array, 0, control_count, values.data());
  if (env->ExceptionCheck()) return;
  for (jfloat value : values) {
    if (!std::isfinite(value)) return;
  }

  const auto as_int = [&values](size_t index, int minimum, int maximum) {
    return static_cast<int>(std::lround(std::clamp(
        values[index], static_cast<float>(minimum), static_cast<float>(maximum))));
  };
  cinerok::CameraShakeControls shake;
  shake.preset = as_int(0, 0, 9);
  shake.intensity = values[1];
  shake.speed = values[2];
  shake.horizontal = values[3];
  shake.vertical = values[4];
  shake.rotation_degrees = values[5];
  shake.zoom = values[6];
  shake.frequency_hz = values[7];
  shake.randomness = values[8];
  shake.smoothness = values[9];
  shake.attack_seconds = values[10];
  shake.hold_seconds = values[11];
  shake.decay_seconds = values[12];
  shake.seed = static_cast<uint32_t>(std::lround(std::clamp(values[13], 0.0f, 9999.0f)));
  shake.animation_mode = as_int(14, 0, 2);
  shake.burst_probability = values[15];
  shake.auto_zoom_mode = as_int(16, 0, 3);
  shake.edge_mode = as_int(17, 0, 2);
  shake.mix = values[18];
  shake.algorithm_version = as_int(19, 1, 2);
  shake.strength_profile = as_int(20, 0, 3);
  shake.frequency_variation = values[21];
  shake.amplitude_variation = values[22];
  shake.direction_variation = values[23];
  shake.motion_path = as_int(24, 0, 6);
  shake.drift_amount = values[25];
  shake.vibration_amount = values[26];
  shake.channel_variation = values[27];
  shake.impact_rebound = values[28];
  shake.damping = values[29];
  shake.animation_curve = as_int(30, 0, 6);

  const auto evaluate = [&shake, width, height](int64_t time_us) {
    const cinerok::MotionEvaluationContext context{
        std::max(1, width), std::max(1, height), std::max<int64_t>(0, time_us), 30.0};
    return cinerok::evaluateCameraMotion(shake, context);
  };
  const auto phase = static_cast<cinerok::MotionBlurShutterPhase>(
      std::clamp(shutter_phase, 0, 2));
  const auto evaluation = cinerok::evaluateTransformMotionBlur(
      evaluate, current_time_us, bounds_start_us, bounds_end_us, width, height,
      output_frame_rate, shutter_angle, blur_strength, phase, maximum_blur_ratio,
      maximum_samples, adaptive_sampling == JNI_TRUE);

  std::array<jfloat, kOutputSize> packed{};
  packed[0] = static_cast<jfloat>(evaluation.sample_count);
  packed[1] = static_cast<jfloat>(evaluation.effective_exposure_scale);
  packed[2] = static_cast<jfloat>(evaluation.maximum_excursion_pixels);
  packed[3] = static_cast<jfloat>(
      cinerok::motionBlurEdgeMode(blur_edge_mode, evaluation.edge_mode));
  packed[4] = static_cast<jfloat>(evaluation.path_length_pixels);
  const auto sharp = cinerok::motion_blur_detail::inverseAffine(evaluation.sharp);
  for (size_t i = 0; i < sharp.size(); ++i) {
    packed[5 + i] = static_cast<jfloat>(sharp[i]);
  }
  for (jsize index = 0; index < kMaximumSamples; ++index) {
    const auto& sample = evaluation.samples[static_cast<size_t>(index)];
    const auto inverse = cinerok::motion_blur_detail::inverseAffine(sample.motion);
    const jsize start = kHeaderSize + index * kValuesPerSample;
    for (size_t coefficient = 0; coefficient < inverse.size(); ++coefficient) {
      packed[static_cast<size_t>(start) + coefficient] =
          static_cast<jfloat>(inverse[coefficient]);
    }
    packed[static_cast<size_t>(start) + 6] = index < evaluation.sample_count
        ? static_cast<jfloat>(sample.weight) : 0.0f;
  }
  env->SetFloatArrayRegion(output, 0, kOutputSize, packed.data());
}
