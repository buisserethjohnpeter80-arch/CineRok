#version 100
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif

uniform sampler2D uPreviousFrame;
uniform sampler2D uCurrentFrame;
uniform vec2 uTexelSize;
varying vec2 vTexSamplingCoord;

float previousLuma(vec2 uv) {
  vec3 rgb = texture2D(uPreviousFrame, uv).rgb;
  return dot(rgb, vec3(0.299, 0.587, 0.114));
}

float currentLuma(vec2 uv) {
  vec3 rgb = texture2D(uCurrentFrame, uv).rgb;
  return dot(rgb, vec3(0.299, 0.587, 0.114));
}

void main() {
  vec2 p = vTexSamplingCoord;
  float a00 = 0.0;
  float a01 = 0.0;
  float a11 = 0.0;
  float b0 = 0.0;
  float b1 = 0.0;
  float centerIt = 0.0;
  float centerIx = 0.0;
  float centerIy = 0.0;

  // A bounded 3x3 Lucas-Kanade window keeps the estimate cheap enough for
  // live preview while rejecting flat or poorly conditioned regions.
  for (int y = -1; y <= 1; ++y) {
    for (int x = -1; x <= 1; ++x) {
      vec2 q = p + vec2(float(x), float(y)) * uTexelSize;
      float it = currentLuma(q) - previousLuma(q);
      float ix = 0.5 * (
          currentLuma(q + vec2(uTexelSize.x, 0.0)) -
          currentLuma(q - vec2(uTexelSize.x, 0.0)));
      float iy = 0.5 * (
          currentLuma(q + vec2(0.0, uTexelSize.y)) -
          currentLuma(q - vec2(0.0, uTexelSize.y)));
      a00 += ix * ix;
      a01 += ix * iy;
      a11 += iy * iy;
      b0 -= ix * it;
      b1 -= iy * it;
      if (x == 0 && y == 0) {
        centerIt = it;
        centerIx = ix;
        centerIy = iy;
      }
    }
  }

  float trace = a00 + a11;
  float discriminant = sqrt(max(
      0.0,
      (a00 - a11) * (a00 - a11) + 4.0 * a01 * a01));
  float minEigenvalue = 0.5 * (trace - discriminant);
  float determinant = a00 * a11 - a01 * a01;
  if (minEigenvalue < 0.00001 || determinant <= 0.00000001) {
    gl_FragColor = vec4(0.5, 0.5, 0.0, 1.0);
    return;
  }

  float inverseDeterminant = 1.0 / determinant;
  vec2 flow = vec2(
      (a11 * b0 - a01 * b1) * inverseDeterminant,
      (a00 * b1 - a01 * b0) * inverseDeterminant);
  float flowLength = length(flow);
  if (flowLength > 12.0) flow *= 12.0 / flowLength;

  // RG stores a bounded +/-16-analysis-pixel vector. Confidence combines
  // local texture conditioning with a center-pixel photometric residual.
  float conditioning = clamp(minEigenvalue / (minEigenvalue + 0.002), 0.0, 1.0);
  float residual = abs(centerIt + centerIx * flow.x + centerIy * flow.y);
  float consistency = clamp(1.0 - residual / 0.12, 0.0, 1.0);
  float confidence = conditioning * consistency;
  gl_FragColor = vec4(
      clamp(flow / 32.0 + 0.5, vec2(0.0), vec2(1.0)),
      confidence,
      1.0);
}
