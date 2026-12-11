#version 100
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif

uniform sampler2D uPreviousFrame;
uniform sampler2D uCurrentFrame;
uniform sampler2D uInitialFlow;
uniform vec2 uTexelSize;
uniform vec2 uInitialFlowScale;
uniform float uHasInitialFlow;
uniform float uIterations;
varying vec2 vTexSamplingCoord;

float previousLuma(vec2 uv) {
  vec3 rgb = texture2D(uPreviousFrame, uv).rgb;
  return dot(rgb, vec3(0.299, 0.587, 0.114));
}

float currentLuma(vec2 uv) {
  vec3 rgb = texture2D(uCurrentFrame, uv).rgb;
  return dot(rgb, vec3(0.299, 0.587, 0.114));
}

float windowWeight(int x, int y) {
  float wx = x == 0 ? 2.0 : 1.0;
  float wy = y == 0 ? 2.0 : 1.0;
  return wx * wy;
}

void main() {
  vec2 p = vTexSamplingCoord;
  vec2 flow = vec2(0.0);
  float inheritedConfidence = 0.0;
  if (uHasInitialFlow > 0.5) {
    vec4 initial = texture2D(uInitialFlow, p);
    if (initial.b > 0.025) {
      // RG stores a signed flow range of +/-32 analysis pixels.
      flow = (initial.rg - 0.5) * 64.0 * uInitialFlowScale;
      inheritedConfidence = clamp(initial.b, 0.0, 1.0);
    }
  }

  float finalA00 = 0.0;
  float finalA01 = 0.0;
  float finalA11 = 0.0;
  float finalResidual = 1.0;
  float finalWeight = 1.0;
  float validStructure = 1.0;

  // Coarse levels solve large displacements first; finer levels refine that
  // estimate. Three fixed levels keep the work bounded on GLES 2 devices.
  for (int iteration = 0; iteration < 4; ++iteration) {
    if (float(iteration) >= uIterations) break;
    float a00 = 0.0;
    float a01 = 0.0;
    float a11 = 0.0;
    float b0 = 0.0;
    float b1 = 0.0;
    float residualSum = 0.0;
    float weightSum = 0.0;

    for (int y = -1; y <= 1; ++y) {
      for (int x = -1; x <= 1; ++x) {
        vec2 q = p + vec2(float(x), float(y)) * uTexelSize;
        // Flow is defined in the forward direction (previous -> current).
        // Warp the previous image backward from current coordinates to match
        // that convention and the sign used by the normal-equation solve.
        vec2 warpedPrevious = q - flow * uTexelSize;
        float current = currentLuma(q);
        float previous = previousLuma(warpedPrevious);
        float it = current - previous;
        float ix = 0.5 * (
            currentLuma(q + vec2(uTexelSize.x, 0.0)) -
            currentLuma(q - vec2(uTexelSize.x, 0.0)));
        float iy = 0.5 * (
            currentLuma(q + vec2(0.0, uTexelSize.y)) -
            currentLuma(q - vec2(0.0, uTexelSize.y)));
        float weight = windowWeight(x, y);
        a00 += weight * ix * ix;
        a01 += weight * ix * iy;
        a11 += weight * iy * iy;
        b0 -= weight * ix * it;
        b1 -= weight * iy * it;
        residualSum += weight * abs(it);
        weightSum += weight;
      }
    }

    float trace = a00 + a11;
    float discriminant = sqrt(max(
        0.0,
        (a00 - a11) * (a00 - a11) + 4.0 * a01 * a01));
    float minEigenvalue = 0.5 * (trace - discriminant);
    float determinant = a00 * a11 - a01 * a01;
    finalA00 = a00;
    finalA01 = a01;
    finalA11 = a11;
    finalResidual = residualSum;
    finalWeight = weightSum;

    if (minEigenvalue < 0.00001 || determinant <= 0.00000001) {
      validStructure = 0.0;
      break;
    }

    float inverseDeterminant = 1.0 / determinant;
    vec2 delta = vec2(
        (a11 * b0 - a01 * b1) * inverseDeterminant,
        (a00 * b1 - a01 * b0) * inverseDeterminant);
    float deltaLength = length(delta);
    if (deltaLength > 3.0) delta *= 3.0 / deltaLength;
    flow += delta;
    float flowLength = length(flow);
    if (flowLength > 32.0) flow *= 32.0 / flowLength;
  }

  if (validStructure < 0.5) {
    // Flat or one-dimensional image regions cannot produce a reliable local
    // Lucas-Kanade update. Keep the interpolated coarser estimate there so
    // blur does not collapse into thin edge-only streaks or patchy motion.
    gl_FragColor = vec4(
        clamp(flow / 64.0 + 0.5, vec2(0.0), vec2(1.0)),
        inheritedConfidence,
        1.0);
    return;
  }

  // Score the final, refined correspondence rather than the estimate from
  // just before the last Lucas-Kanade update.
  finalResidual = 0.0;
  finalWeight = 0.0;
  for (int y = -1; y <= 1; ++y) {
    for (int x = -1; x <= 1; ++x) {
      vec2 q = p + vec2(float(x), float(y)) * uTexelSize;
      float residual = abs(
          currentLuma(q) - previousLuma(q - flow * uTexelSize));
      float weight = windowWeight(x, y);
      finalResidual += weight * residual;
      finalWeight += weight;
    }
  }

  // Confidence rejects flat regions and pixels whose brightness does not
  // agree with the estimated correspondence (common at occlusion boundaries).
  float trace = finalA00 + finalA11;
  float discriminant = sqrt(max(
      0.0,
      (finalA00 - finalA11) * (finalA00 - finalA11) +
          4.0 * finalA01 * finalA01));
  float minEigenvalue = 0.5 * (trace - discriminant);
  float conditioning = clamp(minEigenvalue / (minEigenvalue + 0.002), 0.0, 1.0);
  float meanResidual = finalResidual / max(finalWeight, 1.0);
  float photometricConsistency = clamp(1.0 - meanResidual / 0.16, 0.0, 1.0);
  float confidence = conditioning * photometricConsistency;

  gl_FragColor = vec4(
      clamp(flow / 64.0 + 0.5, vec2(0.0), vec2(1.0)),
      confidence,
      1.0);
}
