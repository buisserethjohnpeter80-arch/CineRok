#ifndef CINEROK_OPTICAL_FLOW_REFERENCE_H_
#define CINEROK_OPTICAL_FLOW_REFERENCE_H_

#include <algorithm>
#include <cmath>

namespace cinerok {

struct OpticalFlowVector {
  float x = 0.0f;
  float y = 0.0f;
  float confidence = 0.0f;
};

// Reference implementation of the local Lucas-Kanade normal-equation solve.
// The production GPU estimator must match these signs, units, conditioning,
// and conservative low-texture behavior before it is connected to FX004.
inline OpticalFlowVector solveLucasKanadeNormalEquations(
    float a00, float a01, float a11, float b0, float b1,
    float minimumEigenvalue = 1.0e-5f) {
  if (!std::isfinite(a00) || !std::isfinite(a01) ||
      !std::isfinite(a11) || !std::isfinite(b0) ||
      !std::isfinite(b1) || !std::isfinite(minimumEigenvalue)) {
    return {};
  }

  const float trace = a00 + a11;
  const float discriminant = std::sqrt(std::max(
      0.0f, (a00 - a11) * (a00 - a11) + 4.0f * a01 * a01));
  const float minEigenvalue = 0.5f * (trace - discriminant);
  const float determinant = a00 * a11 - a01 * a01;
  if (minEigenvalue < std::max(0.0f, minimumEigenvalue) ||
      !std::isfinite(determinant) || determinant <= 1.0e-12f) {
    return {};
  }

  const float inverseDeterminant = 1.0f / determinant;
  const float x = (a11 * b0 - a01 * b1) * inverseDeterminant;
  const float y = (a00 * b1 - a01 * b0) * inverseDeterminant;
  if (!std::isfinite(x) || !std::isfinite(y)) return {};

  // A bounded conditioning score; this is not the production confidence
  // metric, which must additionally include residual and consistency checks.
  const float confidence = std::clamp(
      minEigenvalue / (minEigenvalue + 0.01f), 0.0f, 1.0f);
  return {x, y, confidence};
}

}  // namespace cinerok

#endif  // CINEROK_OPTICAL_FLOW_REFERENCE_H_
