#include <algorithm>
#include <array>
#include <cassert>
#include <cmath>
#include <cstdint>
#include <limits>
#include <vector>

#include "../android/app/src/main/cpp/optical_flow_reference.h"

namespace {
constexpr int kWidth = 128;
constexpr int kHeight = 96;

float sampleBilinear(const std::vector<float>& image, float x, float y) {
  x = std::clamp(x, 0.0f, static_cast<float>(kWidth - 1));
  y = std::clamp(y, 0.0f, static_cast<float>(kHeight - 1));
  const int x0 = static_cast<int>(std::floor(x));
  const int y0 = static_cast<int>(std::floor(y));
  const int x1 = std::min(x0 + 1, kWidth - 1);
  const int y1 = std::min(y0 + 1, kHeight - 1);
  const float fx = x - x0;
  const float fy = y - y0;
  const auto at = [&image](int px, int py) {
    return image[static_cast<size_t>(py * kWidth + px)];
  };
  const float top = at(x0, y0) * (1.0f - fx) + at(x1, y0) * fx;
  const float bottom = at(x0, y1) * (1.0f - fx) + at(x1, y1) * fx;
  return top * (1.0f - fy) + bottom * fy;
}

std::vector<float> makeTexturedFrame() {
  std::vector<float> image(static_cast<size_t>(kWidth * kHeight));
  for (int y = 0; y < kHeight; ++y) {
    for (int x = 0; x < kWidth; ++x) {
      const float xf = static_cast<float>(x);
      const float yf = static_cast<float>(y);
      image[static_cast<size_t>(y * kWidth + x)] =
          0.5f + 0.20f * std::sin(0.13f * xf) +
          0.18f * std::cos(0.11f * yf) +
          0.12f * std::sin(0.075f * xf + 0.09f * yf);
    }
  }
  return image;
}

// One Lucas-Kanade linearization over a textured synthetic image patch.
cinerok::OpticalFlowVector estimateTranslation(
    const std::vector<float>& previous, const std::vector<float>& current,
    int centerX, int centerY, int radius = 10) {
  float a00 = 0.0f;
  float a01 = 0.0f;
  float a11 = 0.0f;
  float b0 = 0.0f;
  float b1 = 0.0f;
  for (int y = centerY - radius; y <= centerY + radius; ++y) {
    for (int x = centerX - radius; x <= centerX + radius; ++x) {
      const float ix = 0.5f *
          (sampleBilinear(previous, static_cast<float>(x + 1),
                          static_cast<float>(y)) -
           sampleBilinear(previous, static_cast<float>(x - 1),
                          static_cast<float>(y)));
      const float iy = 0.5f *
          (sampleBilinear(previous, static_cast<float>(x),
                          static_cast<float>(y + 1)) -
           sampleBilinear(previous, static_cast<float>(x),
                          static_cast<float>(y - 1)));
      const float it = sampleBilinear(current, static_cast<float>(x),
                                      static_cast<float>(y)) -
                       sampleBilinear(previous, static_cast<float>(x),
                                      static_cast<float>(y));
      a00 += ix * ix;
      a01 += ix * iy;
      a11 += iy * iy;
      b0 -= ix * it;
      b1 -= iy * it;
    }
  }
  return cinerok::solveLucasKanadeNormalEquations(a00, a01, a11, b0, b1);
}

void testKnownSyntheticTranslations() {
  const auto previous = makeTexturedFrame();
  constexpr int centerX = kWidth / 2;
  constexpr int centerY = kHeight / 2;
  constexpr std::array<std::array<float, 2>, 3> translations{{
      {{1.0f, 0.0f}}, {{0.0f, -1.0f}}, {{0.75f, 0.5f}},
  }};
  for (const auto& displacement : translations) {
    std::vector<float> current(static_cast<size_t>(kWidth * kHeight));
    for (int y = 0; y < kHeight; ++y) {
      for (int x = 0; x < kWidth; ++x) {
        current[static_cast<size_t>(y * kWidth + x)] = sampleBilinear(
            previous, x - displacement[0], y - displacement[1]);
      }
    }
    const auto flow = estimateTranslation(previous, current, centerX, centerY);
    assert(flow.confidence > 0.0f);
    assert(std::abs(flow.x - displacement[0]) < 0.30f);
    assert(std::abs(flow.y - displacement[1]) < 0.30f);
  }
}

void testStaticAndLowTextureFrames() {
  const auto textured = makeTexturedFrame();
  const auto staticFlow =
      estimateTranslation(textured, textured, kWidth / 2, kHeight / 2);
  assert(staticFlow.confidence > 0.0f);
  assert(std::hypot(staticFlow.x, staticFlow.y) < 0.01f);

  const std::vector<float> flat(static_cast<size_t>(kWidth * kHeight), 0.5f);
  const auto unreliable =
      estimateTranslation(flat, flat, kWidth / 2, kHeight / 2);
  assert(unreliable.confidence == 0.0f);
  assert(unreliable.x == 0.0f && unreliable.y == 0.0f);
}

void testInvalidNormalEquationsAreRejected() {
  assert(cinerok::solveLucasKanadeNormalEquations(
             0.0f, 0.0f, 0.0f, 1.0f, 1.0f).confidence == 0.0f);
  assert(cinerok::solveLucasKanadeNormalEquations(
             std::numeric_limits<float>::quiet_NaN(), 0.0f, 1.0f,
             1.0f, 1.0f).confidence == 0.0f);
}
}  // namespace

int main() {
  testKnownSyntheticTranslations();
  testStaticAndLowTextureFrames();
  testInvalidNormalEquationsAreRejected();
  return 0;
}
