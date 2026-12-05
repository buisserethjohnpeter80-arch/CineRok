#version 100
precision highp float;
uniform sampler2D uTexSampler;
uniform float uRadius;
uniform float uMix;
uniform float uStepX;
uniform float uStepY;
varying vec2 vTexSamplingCoord;

void main() {
  vec4 original = texture2D(uTexSampler, vTexSamplingCoord);
  if (uRadius <= 0.01 || uMix <= 0.001) {
    gl_FragColor = original;
    return;
  }

  vec2 stepVector = vec2(uStepX, uStepY) * uRadius;
  vec4 colorSum = vec4(0.0);
  float weightSum = 0.0;

  // Nine taps per pass approximate a Gaussian kernel with a three-sigma radius.
  // The horizontal and vertical passes together form a separable blur.
  for (int tap = -4; tap <= 4; tap++) {
    float position = float(tap) * 0.25;
    float weight = exp(-4.5 * position * position);
    vec2 sampleCoord = clamp(
        vTexSamplingCoord + stepVector * position,
        vec2(0.0),
        vec2(1.0)
    );
    colorSum += texture2D(uTexSampler, sampleCoord) * weight;
    weightSum += weight;
  }

  vec4 blurred = colorSum / max(weightSum, 0.0001);
  gl_FragColor = vec4(mix(original.rgb, blurred.rgb, clamp(uMix, 0.0, 1.0)), original.a);
}
