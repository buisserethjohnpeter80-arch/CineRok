#version 100
precision highp float;
uniform sampler2D uTexSampler;
uniform float uTimeSeconds;
uniform float uIntensity;
uniform float uFrequency;
uniform float uSliceSize;
uniform float uRgbOffset;
uniform float uNoise;
uniform float uScanlines;
uniform float uBurst;
uniform float uSeed;
uniform float uMix;
uniform float uFrameHeight;
varying vec2 vTexSamplingCoord;

float hash21(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += vec2(dot(p, p + vec2(45.32)));
  return fract(p.x * p.y);
}

void main() {
  vec2 uv = vTexSamplingCoord;
  float amount = clamp(uIntensity, 0.0, 1.0);
  float temporalPosition = max(uTimeSeconds, 0.0) * max(uFrequency, 1.0);
  float stepId = floor(temporalPosition);
  float burstPhase = fract(temporalPosition);
  float burstRandom = hash21(vec2(stepId + uSeed * 13.0, uSeed * 31.0 + 7.0));
  float burstTrigger = step(0.72, burstRandom);
  float burstEnvelope = burstTrigger * (1.0 - smoothstep(0.30, 0.60, burstPhase));
  float activity = mix(1.0, burstEnvelope, clamp(uBurst, 0.0, 1.0));
  float row = floor(uv.y / max(uSliceSize * 0.01, 0.01));
  float sliceRandom = hash21(vec2(row + uSeed, stepId + uSeed * 17.0));
  float sliceShift = (sliceRandom - 0.5) * 0.08 * amount * activity;
  vec2 shiftedUv = clamp(uv + vec2(sliceShift, 0.0), 0.0, 1.0);
  float channelOffset = clamp(uRgbOffset, 0.0, 5.0) * 0.01 * amount * activity;
  vec4 original = texture2D(uTexSampler, uv);
  float red = texture2D(uTexSampler, clamp(shiftedUv + vec2(channelOffset, 0.0), 0.0, 1.0)).r;
  float green = texture2D(uTexSampler, shiftedUv).g;
  float blue = texture2D(uTexSampler, clamp(shiftedUv - vec2(channelOffset, 0.0), 0.0, 1.0)).b;
  float pixelRow = floor(uv.y * uFrameHeight);
  float darkLine = mod(pixelRow, 2.0);
  float scanline = 1.0 - darkLine * 0.08 * clamp(uScanlines, 0.0, 1.0);
  vec2 noiseCell = floor(uv * vec2(640.0, 360.0));
  float noiseValue = hash21(noiseCell + vec2(stepId + uSeed, uSeed * 31.0)) - 0.5;
  float noiseAmount = clamp(uNoise, 0.0, 100.0) * 0.01 * amount * activity * 0.08;
  vec3 glitched = clamp(
      vec3(red, green, blue) * scanline + vec3(noiseValue * noiseAmount),
      0.0,
      1.0
  );
  gl_FragColor = vec4(mix(original.rgb, glitched, clamp(uMix, 0.0, 1.0)), original.a);
}
