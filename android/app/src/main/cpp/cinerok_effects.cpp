#include <jni.h>
#include <algorithm>
#include <cmath>
#include "rgb_motion.h"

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

extern "C" JNIEXPORT jdoubleArray JNICALL
Java_com_cinerok_cinerok_MainActivity_evaluateRGBMotionNative(
    JNIEnv* env, jobject, jint mode, jdouble time_seconds, jfloat intensity,
    jfloat speed, jfloat direction_degrees, jint seed) {
  const auto safe_mode = static_cast<RGBMode>(std::clamp(mode, 0, 7));
  const RGBMotion motion = evaluateRGBMotion(
      safe_mode, time_seconds, intensity, speed, direction_degrees,
      static_cast<uint32_t>(seed));
  const jdouble values[] = {motion.x, motion.y, motion.radial};
  jdoubleArray result = env->NewDoubleArray(3);
  if (result != nullptr) env->SetDoubleArrayRegion(result, 0, 3, values);
  return result;
}
