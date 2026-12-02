#version 100
precision highp float;
uniform sampler2D uTexSampler;
uniform float uMotionX;
uniform float uMotionY;
uniform float uRadial;
uniform float uRedOffset;
uniform float uBlueOffset;
uniform float uAspect;
uniform float uMix;
varying vec2 vTexSamplingCoord;

void main() {
  vec2 uv = vTexSamplingCoord;
  vec2 direction = vec2(uMotionX, uMotionY);
  if (uRadial > 0.0) {
    vec2 aspectDelta = (uv - vec2(0.5)) * vec2(1.0, uAspect);
    float distanceFromCenter = length(aspectDelta);
    direction = distanceFromCenter > 0.00001
        ? normalize(aspectDelta)
        : vec2(0.0);
    direction *= uRadial;
  }
  float redAmount = uRedOffset * 0.01;
  float blueAmount = uBlueOffset * 0.01;
  vec2 redUv = clamp(uv + direction * vec2(redAmount, redAmount * uAspect), 0.0, 1.0);
  vec2 blueUv = clamp(uv - direction * vec2(blueAmount, blueAmount * uAspect), 0.0, 1.0);
  vec4 original = texture2D(uTexSampler, uv);
  vec4 redSample = texture2D(uTexSampler, redUv);
  vec4 blueSample = texture2D(uTexSampler, blueUv);
  vec4 split = vec4(redSample.r, original.g, blueSample.b, original.a);
  gl_FragColor = mix(original, split, clamp(uMix, 0.0, 1.0));
}
