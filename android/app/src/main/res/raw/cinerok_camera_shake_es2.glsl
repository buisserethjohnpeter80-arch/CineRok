#version 100
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif

uniform sampler2D uTexSampler;
uniform vec2 uResolution;
uniform vec2 uTranslation;
uniform float uRotation;
uniform float uScale;
uniform float uEdgeMode;

varying vec2 vTexSamplingCoord;

float mirrorCoordinate(float value) {
  float folded = mod(value, 2.0);
  return 1.0 - abs(folded - 1.0);
}

void main() {
  vec2 safeResolution = max(uResolution, vec2(1.0));
  vec2 center = vec2(0.5);
  // Work in physical pixel coordinates so portrait and landscape footage
  // rotate correctly without aspect-ratio distortion.
  vec2 outputPosition = (vTexSamplingCoord - center) * safeResolution;
  vec2 translationPixels = uTranslation * safeResolution;
  vec2 p = outputPosition - translationPixels;

  float c = cos(uRotation);
  float s = sin(uRotation);
  vec2 sourcePosition = vec2(
      c * p.x + s * p.y,
     -s * p.x + c * p.y
  );
  sourcePosition /= max(uScale, 0.0001);
  vec2 sourceUv = sourcePosition / safeResolution + center;

  if (uEdgeMode > 1.5) {
    if (sourceUv.x < 0.0 || sourceUv.x > 1.0 ||
        sourceUv.y < 0.0 || sourceUv.y > 1.0) {
      gl_FragColor = vec4(0.0);
      return;
    }
  } else if (uEdgeMode > 0.5) {
    sourceUv = vec2(mirrorCoordinate(sourceUv.x), mirrorCoordinate(sourceUv.y));
  } else {
    sourceUv = clamp(sourceUv, vec2(0.0), vec2(1.0));
  }

  // One source sample per output pixel; alpha is passed through unchanged.
  gl_FragColor = texture2D(uTexSampler, sourceUv);
}
