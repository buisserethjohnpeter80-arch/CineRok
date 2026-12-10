#ifndef CINEROK_MOTION_BLUR_H_
#define CINEROK_MOTION_BLUR_H_

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>

#include "camera_shake.h"

namespace cinerok {

enum class MotionBlurShutterPhase : int {
  Leading = 0,
  Centered = 1,
  Trailing = 2,
};

struct MotionBlurSample {
  CameraMotionState motion{};
  double weight = 1.0;
};

struct MotionBlurEvaluation {
  CameraMotionState sharp{};
  std::array<MotionBlurSample, 33> samples{};
  int sample_count = 1;
  int edge_mode = static_cast<int>(CameraEdgeMode::Mirror);
  double requested_exposure_us = 0.0;
  double effective_exposure_scale = 1.0;
  double maximum_excursion_pixels = 0.0;
  double path_length_pixels = 0.0;
};

inline double motionBlurExposureUs(double shutter_angle_degrees,
                                   double output_frame_rate,
                                   double strength) {
  if (!std::isfinite(output_frame_rate) || output_frame_rate <= 0.0) return 0.0;
  const double angle = std::clamp(
      std::isfinite(shutter_angle_degrees) ? shutter_angle_degrees : 180.0,
      0.0, 360.0);
  const double amount = std::clamp(
      std::isfinite(strength) ? strength : 100.0, 0.0, 200.0) / 100.0;
  return angle / (360.0 * output_frame_rate) * amount * 1.0e6;
}

inline int motionBlurQualityLimit(int requested_quality, int gpu_sample_limit) {
  constexpr std::array<int, 4> limits{5, 9, 17, 33};
  const int index = std::clamp(requested_quality, 0, 3);
  const int supported = std::clamp(gpu_sample_limit, 1, 33);
  return std::min(limits[static_cast<size_t>(index)], supported);
}

inline int motionBlurEdgeMode(int requested_mode, int camera_mode) {
  // Public FX004 choices: Auto=0, Mirror=1, Clamp=2, Transparent=3.
  // Camera Shake's internal enum: Clamp=0, Mirror=1, Transparent=2.
  switch (std::clamp(requested_mode, 0, 3)) {
    case 0: return std::clamp(camera_mode, 0, 2);
    case 1: return static_cast<int>(CameraEdgeMode::Mirror);
    case 2: return static_cast<int>(CameraEdgeMode::Clamp);
    default: return static_cast<int>(CameraEdgeMode::Transparent);
  }
}

namespace motion_blur_detail {

inline int64_t boundedTime(int64_t value, int64_t start, int64_t end) {
  if (end < start) std::swap(start, end);
  return std::clamp(value, start, end);
}

inline std::array<double, 2> transformPoint(const CameraMotionState& motion,
                                            double x, double y) {
  const auto& m = motion.transform_matrix;
  return {m[0] * x + m[1] * y + m[2],
          m[3] * x + m[4] * y + m[5]};
}

inline double pixelDistance(const std::array<double, 2>& a,
                            const std::array<double, 2>& b,
                            int width, int height) {
  const double dx = (a[0] - b[0]) * width;
  const double dy = (a[1] - b[1]) * height;
  return std::hypot(dx, dy);
}

struct MotionEstimate {
  double maximum_excursion_pixels = 0.0;
  double path_length_pixels = 0.0;
};

template <typename Evaluator>
MotionEstimate estimateMotion(Evaluator&& evaluate,
                              int64_t start_us,
                              int64_t end_us,
                              int width,
                              int height) {
  constexpr int kProbeCount = 9;
  constexpr std::array<std::array<double, 2>, 5> kPoints{{
      {{0.5, 0.5}}, {{0.0, 0.0}}, {{1.0, 0.0}},
      {{0.0, 1.0}}, {{1.0, 1.0}},
  }};
  std::array<std::array<std::array<double, 2>, kProbeCount>, kPoints.size()> positions{};
  for (int sample = 0; sample < kProbeCount; ++sample) {
    const double position = static_cast<double>(sample) / (kProbeCount - 1);
    const int64_t timestamp = static_cast<int64_t>(std::llround(
        start_us + (end_us - start_us) * position));
    const auto motion = evaluate(timestamp);
    for (size_t point = 0; point < kPoints.size(); ++point) {
      positions[point][static_cast<size_t>(sample)] = transformPoint(
          motion, kPoints[point][0], kPoints[point][1]);
    }
  }

  MotionEstimate result;
  for (const auto& pointPositions : positions) {
    double pointPath = 0.0;
    for (int sample = 1; sample < kProbeCount; ++sample) {
      pointPath += pixelDistance(pointPositions[static_cast<size_t>(sample - 1)],
                                 pointPositions[static_cast<size_t>(sample)],
                                 width, height);
    }
    result.path_length_pixels = std::max(result.path_length_pixels, pointPath);
    for (int first = 0; first < kProbeCount; ++first) {
      for (int second = first + 1; second < kProbeCount; ++second) {
        result.maximum_excursion_pixels = std::max(
            result.maximum_excursion_pixels,
            pixelDistance(pointPositions[static_cast<size_t>(first)],
                          pointPositions[static_cast<size_t>(second)], width, height));
      }
    }
  }
  return result;
}

inline int quantizedSampleCount(double path_length_pixels, int maximum_samples) {
  if (!std::isfinite(path_length_pixels) || path_length_pixels < 0.25) return 1;
  constexpr std::array<int, 5> variants{3, 5, 9, 17, 33};
  const int desired = static_cast<int>(std::ceil(path_length_pixels / 2.0)) + 1;
  for (int variant : variants) {
    if (variant >= desired && variant <= maximum_samples) return variant;
  }
  int supported = 1;
  for (int variant : variants) {
    if (variant <= maximum_samples) supported = variant;
  }
  return supported;
}

inline std::array<double, 6> inverseAffine(const CameraMotionState& motion) {
  const auto& m = motion.transform_matrix;
  const double determinant = m[0] * m[4] - m[1] * m[3];
  if (!std::isfinite(determinant) || std::abs(determinant) < 1.0e-8) {
    return {1.0, 0.0, 0.0, 0.0, 1.0, 0.0};
  }
  const double inverseDeterminant = 1.0 / determinant;
  const double a = m[4] * inverseDeterminant;
  const double b = -m[1] * inverseDeterminant;
  const double c = -m[3] * inverseDeterminant;
  const double d = m[0] * inverseDeterminant;
  return {a, b, -(a * m[2] + b * m[5]),
          c, d, -(c * m[2] + d * m[5])};
}

}  // namespace motion_blur_detail

template <typename Evaluator>
MotionBlurEvaluation evaluateTransformMotionBlur(
    Evaluator&& evaluate,
    int64_t current_time_us,
    int64_t bounds_start_us,
    int64_t bounds_end_us,
    int width,
    int height,
    double output_frame_rate,
    double shutter_angle_degrees,
    double strength,
    MotionBlurShutterPhase phase,
    double maximum_blur_ratio,
    int maximum_samples,
    bool adaptive_sampling) {
  MotionBlurEvaluation result;
  width = std::max(width, 1);
  height = std::max(height, 1);
  if (bounds_end_us < bounds_start_us) std::swap(bounds_start_us, bounds_end_us);
  current_time_us = motion_blur_detail::boundedTime(
      current_time_us, bounds_start_us, bounds_end_us);
  maximum_samples = std::clamp(maximum_samples, 1, 33);
  result.sharp = evaluate(current_time_us);
  result.edge_mode = result.sharp.edge_mode;
  result.requested_exposure_us = motionBlurExposureUs(
      shutter_angle_degrees, output_frame_rate, strength);
  maximum_blur_ratio = std::clamp(
      std::isfinite(maximum_blur_ratio) ? maximum_blur_ratio : 0.10,
      0.0, 0.20);

  if (result.requested_exposure_us <= 0.0 || maximum_blur_ratio <= 0.0 ||
      maximum_samples <= 1 || width <= 1 || height <= 1) {
    result.samples[0] = {result.sharp, 1.0};
    return result;
  }

  const auto interval = [&](double exposure_us) {
    double start = static_cast<double>(current_time_us);
    double end = static_cast<double>(current_time_us);
    switch (phase) {
      case MotionBlurShutterPhase::Leading:
        end += exposure_us;
        break;
      case MotionBlurShutterPhase::Trailing:
        start -= exposure_us;
        break;
      case MotionBlurShutterPhase::Centered:
      default:
        start -= exposure_us * 0.5;
        end += exposure_us * 0.5;
        break;
    }
    start = std::clamp(start, static_cast<double>(bounds_start_us),
                       static_cast<double>(bounds_end_us));
    end = std::clamp(end, static_cast<double>(bounds_start_us),
                     static_cast<double>(bounds_end_us));
    if (end < start) std::swap(start, end);
    return std::array<int64_t, 2>{static_cast<int64_t>(std::llround(start)),
                                  static_cast<int64_t>(std::llround(end))};
  };

  const double maximum_blur_pixels = maximum_blur_ratio * std::min(width, height);
  double exposure_scale = 1.0;
  motion_blur_detail::MotionEstimate estimate;
  std::array<int64_t, 2> exposure_interval{};
  for (int iteration = 0; iteration < 4; ++iteration) {
    exposure_interval = interval(result.requested_exposure_us * exposure_scale);
    estimate = motion_blur_detail::estimateMotion(
        evaluate, exposure_interval[0], exposure_interval[1], width, height);
    if (estimate.maximum_excursion_pixels <= maximum_blur_pixels + 0.25) break;
    const double reduction = std::clamp(
        maximum_blur_pixels / std::max(estimate.maximum_excursion_pixels, 0.25) * 0.94,
        0.05, 0.95);
    exposure_scale *= reduction;
  }

  exposure_interval = interval(result.requested_exposure_us * exposure_scale);
  estimate = motion_blur_detail::estimateMotion(
      evaluate, exposure_interval[0], exposure_interval[1], width, height);
  result.effective_exposure_scale = exposure_scale;
  result.maximum_excursion_pixels = estimate.maximum_excursion_pixels;
  result.path_length_pixels = estimate.path_length_pixels;
  if (estimate.maximum_excursion_pixels < 0.25 ||
      exposure_interval[0] == exposure_interval[1]) {
    result.samples[0] = {result.sharp, 1.0};
    return result;
  }

  result.sample_count = adaptive_sampling
      ? motion_blur_detail::quantizedSampleCount(estimate.path_length_pixels,
                                                maximum_samples)
      : maximum_samples;
  result.sample_count = std::clamp(result.sample_count, 1, maximum_samples);
  if (result.sample_count == 1) {
    result.samples[0] = {result.sharp, 1.0};
    return result;
  }

  const double start = exposure_interval[0];
  const double duration = exposure_interval[1] - exposure_interval[0];
  const double weight = 1.0 / result.sample_count;
  for (int sample = 0; sample < result.sample_count; ++sample) {
    const double position = (sample + 0.5) / result.sample_count;
    const int64_t timestamp = static_cast<int64_t>(std::llround(
        start + duration * position));
    result.samples[static_cast<size_t>(sample)] = {
        evaluate(motion_blur_detail::boundedTime(timestamp, bounds_start_us,
                                                 bounds_end_us)),
        weight};
  }
  return result;
}

}  // namespace cinerok

#endif  // CINEROK_MOTION_BLUR_H_
