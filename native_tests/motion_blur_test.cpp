#include <cassert>
#include <cmath>
#include <cstdint>

#include "../android/app/src/main/cpp/motion_blur.h"

namespace {
cinerok::CameraMotionState translationAt(int64_t time_us,
                                         double pixels_per_second,
                                         int width) {
  cinerok::CameraMotionState state;
  state.effect_local_time_us = time_us;
  const double x = pixels_per_second * time_us / 1.0e6 / width;
  state.transform_matrix = {1.0, 0.0, x,
                            0.0, 1.0, 0.0,
                            0.0, 0.0, 1.0};
  return state;
}

cinerok::CameraMotionState translationVectorAt(int64_t time_us,
                                                double x_pixels_per_second,
                                                double y_pixels_per_second,
                                                int width, int height) {
  cinerok::CameraMotionState state;
  state.effect_local_time_us = time_us;
  const double x = x_pixels_per_second * time_us / 1.0e6 / width;
  const double y = y_pixels_per_second * time_us / 1.0e6 / height;
  state.transform_matrix = {1.0, 0.0, x,
                            0.0, 1.0, y,
                            0.0, 0.0, 1.0};
  return state;
}

cinerok::CameraMotionState rotationAt(int64_t time_us, int width, int height) {
  constexpr double kPi = 3.14159265358979323846;
  const double angle = 4.0 * std::sin(time_us / 1.0e6 * 12.0) * kPi / 180.0;
  const double c = std::cos(angle);
  const double s = std::sin(angle);
  const double aspectYtoX = static_cast<double>(height) / width;
  const double aspectXtoY = static_cast<double>(width) / height;
  cinerok::CameraMotionState state;
  state.effect_local_time_us = time_us;
  state.transform_matrix = {
      c, -s * aspectYtoX, 0.5 - c * 0.5 + s * aspectYtoX * 0.5,
      s * aspectXtoY, c, 0.5 - s * aspectXtoY * 0.5 - c * 0.5,
      0.0, 0.0, 1.0};
  return state;
}

cinerok::CameraMotionState zoomAt(int64_t time_us) {
  const double seconds = time_us / 1.0e6;
  const double scale = 1.0 + 0.12 * std::sin(seconds * 11.0);
  cinerok::CameraMotionState state;
  state.effect_local_time_us = time_us;
  state.transform_matrix = {
      scale, 0.0, 0.5 - 0.5 * scale,
      0.0, scale, 0.5 - 0.5 * scale,
      0.0, 0.0, 1.0,
  };
  return state;
}
}  // namespace

int main() {
  assert(std::abs(cinerok::motionBlurExposureUs(180.0, 24.0, 100.0) -
                  20833.333333) < 0.01);
  assert(std::abs(cinerok::motionBlurExposureUs(180.0, 30.0, 100.0) -
                  16666.666667) < 0.01);
  assert(std::abs(cinerok::motionBlurExposureUs(360.0, 60.0, 200.0) -
                  33333.333333) < 0.01);
  assert(cinerok::motionBlurExposureUs(360.0, 0.0, 100.0) == 0.0);
  assert(cinerok::motionBlurQualityLimit(3, 17) == 17);
  assert(cinerok::motionBlurQualityLimit(2, 9) == 9);
  assert(cinerok::motionBlurQualityLimit(0, 33) == 5);
  assert(cinerok::motionBlurEdgeMode(0, 0) == 0);
  assert(cinerok::motionBlurEdgeMode(0, 2) == 2);
  assert(cinerok::motionBlurEdgeMode(1, 0) == 1);
  assert(cinerok::motionBlurEdgeMode(2, 1) == 0);
  assert(cinerok::motionBlurEdgeMode(3, 0) == 2);

  constexpr int width = 1920;
  constexpr int height = 1080;
  auto translate = [=](int64_t time_us) {
    return translationAt(time_us, 1200.0, width);
  };
  const auto centered = cinerok::evaluateTransformMotionBlur(
      translate, 500000, 0, 1000000, width, height, 30.0, 180.0, 100.0,
      cinerok::MotionBlurShutterPhase::Centered, 0.20, 17, true);
  assert(centered.sample_count > 1 && centered.sample_count <= 17);
  assert(centered.effective_exposure_scale > 0.0 &&
         centered.effective_exposure_scale <= 1.0);
  double totalWeight = 0.0;
  for (int i = 0; i < centered.sample_count; ++i) {
    totalWeight += centered.samples[static_cast<size_t>(i)].weight;
    assert(std::isfinite(centered.samples[static_cast<size_t>(i)].motion.transform_matrix[2]));
  }
  assert(std::abs(totalWeight - 1.0) < 1.0e-6);

  const auto leading = cinerok::evaluateTransformMotionBlur(
      translate, 500000, 0, 1000000, width, height, 30.0, 180.0, 100.0,
      cinerok::MotionBlurShutterPhase::Leading, 0.20, 9, false);
  const auto trailing = cinerok::evaluateTransformMotionBlur(
      translate, 500000, 0, 1000000, width, height, 30.0, 180.0, 100.0,
      cinerok::MotionBlurShutterPhase::Trailing, 0.20, 9, false);
  assert(leading.sample_count == 9 && trailing.sample_count == 9);
  assert(leading.samples[0].motion.effect_local_time_us > 500000);
  assert(trailing.samples[8].motion.effect_local_time_us < 500000);

  const auto startBounded = cinerok::evaluateTransformMotionBlur(
      translate, 0, 0, 1000000, width, height, 30.0, 180.0, 100.0,
      cinerok::MotionBlurShutterPhase::Centered, 0.20, 9, false);
  assert(startBounded.samples[0].motion.effect_local_time_us >= 0);

  const auto capped = cinerok::evaluateTransformMotionBlur(
      translate, 500000, 0, 1000000, width, height, 30.0, 360.0, 200.0,
      cinerok::MotionBlurShutterPhase::Centered, 0.02, 17, true);
  assert(capped.maximum_excursion_pixels <= 0.02 * height + 0.75);

  auto still = [](int64_t time_us) {
    cinerok::CameraMotionState state;
    state.effect_local_time_us = time_us;
    return state;
  };
  const auto staticResult = cinerok::evaluateTransformMotionBlur(
      still, 300000, 0, 1000000, width, height, 30.0, 180.0, 100.0,
      cinerok::MotionBlurShutterPhase::Centered, 0.10, 33, true);
  assert(staticResult.sample_count == 1);
  assert(staticResult.samples[0].motion.effect_local_time_us == 300000);

  auto rotation = [=](int64_t time_us) { return rotationAt(time_us, width, height); };
  const auto rotational = cinerok::evaluateTransformMotionBlur(
      rotation, 200000, 0, 1000000, width, height, 30.0, 360.0, 100.0,
      cinerok::MotionBlurShutterPhase::Centered, 0.20, 17, true);
  assert(rotational.sample_count > 1);

  auto vertical = [=](int64_t time_us) {
    return translationVectorAt(time_us, 0.0, 900.0, width, height);
  };
  const auto verticalBlur = cinerok::evaluateTransformMotionBlur(
      vertical, 500000, 0, 1000000, width, height, 30.0, 180.0, 100.0,
      cinerok::MotionBlurShutterPhase::Centered, 0.20, 17, true);
  assert(verticalBlur.sample_count > 1);

  auto diagonal = [=](int64_t time_us) {
    return translationVectorAt(time_us, 900.0, -600.0, width, height);
  };
  const auto diagonalBlur = cinerok::evaluateTransformMotionBlur(
      diagonal, 500000, 0, 1000000, width, height, 30.0, 180.0, 100.0,
      cinerok::MotionBlurShutterPhase::Centered, 0.20, 17, true);
  assert(diagonalBlur.sample_count > 1);

  auto zoom = [](int64_t time_us) { return zoomAt(time_us); };
  const auto zoomBlur = cinerok::evaluateTransformMotionBlur(
      zoom, 200000, 0, 1000000, width, height, 30.0, 360.0, 100.0,
      cinerok::MotionBlurShutterPhase::Centered, 0.20, 17, true);
  assert(zoomBlur.sample_count > 1);

  auto oscillating = [=](int64_t time_us) {
    cinerok::CameraMotionState state;
    state.effect_local_time_us = time_us;
    const double x = 0.025 * std::sin(time_us / 1.0e6 * 2.0 * 3.141592653589793);
    state.transform_matrix[2] = x;
    return state;
  };
  const auto oscillatingBlur = cinerok::evaluateTransformMotionBlur(
      oscillating, 500000, 0, 1000000, width, height, 30.0, 360.0, 100.0,
      cinerok::MotionBlurShutterPhase::Centered, 0.20, 17, true);
  assert(oscillatingBlur.path_length_pixels >
         oscillatingBlur.maximum_excursion_pixels);
  assert(oscillatingBlur.sample_count > 1);

  const auto repeated = cinerok::evaluateTransformMotionBlur(
      translate, 500000, 0, 1000000, width, height, 30.0, 180.0, 100.0,
      cinerok::MotionBlurShutterPhase::Centered, 0.20, 17, true);
  assert(repeated.sample_count == centered.sample_count);
  for (int i = 0; i < centered.sample_count; ++i) {
    assert(centered.samples[static_cast<size_t>(i)].motion.effect_local_time_us ==
           repeated.samples[static_cast<size_t>(i)].motion.effect_local_time_us);
  }
}
