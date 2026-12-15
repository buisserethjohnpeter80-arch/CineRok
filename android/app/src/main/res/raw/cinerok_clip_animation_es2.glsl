#version 100
precision mediump float;
uniform sampler2D uTexSampler;
uniform float uDx;
uniform float uDy;
uniform float uScale;
uniform float uRotation;
uniform float uOpacity;
varying vec2 vTexSamplingCoord;

void main() {
  vec2 center = vec2(0.5);
  vec2 p = vTexSamplingCoord - center - vec2(uDx, uDy);
  float c = cos(uRotation);
  float s = sin(uRotation);
  vec2 sourcePosition = vec2(
    c * p.x + s * p.y,
    -s * p.x + c * p.y
  ) / max(uScale, 0.0001);
  vec2 sourceUv = sourcePosition + center;
  if (sourceUv.x < 0.0 || sourceUv.x > 1.0 ||
      sourceUv.y < 0.0 || sourceUv.y > 1.0) {
    gl_FragColor = vec4(0.0);
  } else {
    vec4 color = texture2D(uTexSampler, sourceUv);
    gl_FragColor = vec4(color.rgb, color.a * uOpacity);
  }
}
