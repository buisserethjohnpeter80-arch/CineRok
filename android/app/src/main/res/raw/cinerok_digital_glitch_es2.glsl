#version 100
precision highp float;
uniform sampler2D uTexSampler;
uniform float uTimeSeconds;
uniform float uIntensity;
uniform float uFrequency;
uniform float uSliceSize;
uniform float uRgbOffset;
uniform float uNoise;
uniform float uSeed;
uniform float uMix;
uniform float uFrameHeight;
varying vec2 vTexSamplingCoord;

float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}

void main() {
  vec2 uv = vTexSamplingCoord;
  float amount = clamp(uIntensity, 0.0, 1.0);
  float stepId = floor(max(uTimeSeconds, 0.0) * max(uFrequency, 1.0));
  float row = floor(uv.y / max(uSliceSize * 0.01, 0.01));
  float sliceRandom = hash21(vec2(row + uSeed, stepId + uSeed * 17.0));
  float sliceShift = (sliceRandom - 0.5) * 0.08 * amount;
  vec2 shiftedUv = clamp(uv + vec2(sliceShift, 0.0), 0.0, 1.0);
  float channelOffset = clamp(uRgbOffset, 0.0, 5.0) * 0.01 * amount;
  vec4 original = texture2D(uTexSampler, uv);
  float red = texture2D(uTexSampler, clamp(shiftedUv + vec2(channelOffset, 0.0), 0.0, 1.0)).r;
  float green = texture2D(uTexSampler, shiftedUv).g;
  float blue = texture2D(uTexSampler, clamp(shiftedUv - vec2(channelOffset, 0.0), 0.0, 1.0)).b;
  float pixelRow = floor(uv.y * uFrameHeight);
  float scanline = 0.96 + 0.04 * sin(pixelRow * 3.14159265);
  vec2 noiseCell = floor(uv * vec2(640.0, 360.0));
  float noiseValue = hash21(noiseCell + vec2(stepId + uSeed, uSeed * 31.0)) - 0.5;
  float noiseAmount = clamp(uNoise, 0.0, 100.0) * 0.01 * amount * 0.08;
  vec3 glitched = vec3(red, green, blue) * scanline + vec3(noiseValue * noiseAmount);
  gl_FragColor = vec4(mix(original.rgb, glitched, clamp(uMix, 0.0, 1.0)), original.a);
}
