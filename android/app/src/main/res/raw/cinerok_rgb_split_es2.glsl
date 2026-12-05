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
uniform float uAlgorithmVersion;
uniform float uRadialCenterX;
uniform float uRadialCenterY;
uniform float uRadialReference;
uniform float uFalloff;
uniform float uEdgeMode;
varying vec2 vTexSamplingCoord;

vec2 mirrorUV(vec2 uv) {
  return 1.0 - abs(mod(uv, 2.0) - 1.0);
}

vec2 sampleUV(vec2 uv) {
  return uAlgorithmVersion < 2.0 || uEdgeMode < 0.5
      ? clamp(uv, 0.0, 1.0)
      : mirrorUV(uv);
}

void main() {
  vec2 uv = vTexSamplingCoord;
  float mixAmount = clamp(uMix, 0.0, 1.0);
  if (mixAmount <= 0.0 ||
      ((abs(uMotionX) + abs(uMotionY) + abs(uRadial)) <= 0.000001) ||
      (uRedOffset <= 0.0 && uBlueOffset <= 0.0)) {
    gl_FragColor = texture2D(uTexSampler, uv);
    return;
  }

  vec2 direction = vec2(uMotionX, uMotionY);
  if (uRadial > 0.0) {
    if (uAlgorithmVersion >= 2.0) {
      vec2 center = clamp(vec2(uRadialCenterX, uRadialCenterY), 0.0, 1.0);
      // uAspect is width / height. Measure the radial distance in frame-width units.
      vec2 scale = vec2(1.0, 1.0 / max(uAspect, 0.00001));
      vec2 delta = (uv - center) * scale;
      float distanceFromCenter = length(delta);
      float normalizedDistance = clamp(
          distanceFromCenter / max(uRadialReference, 0.00001),
          0.0,
          1.0
      );
      vec2 radialDirection = delta / max(distanceFromCenter, 0.00001);
      float radialEnvelope = pow(normalizedDistance, max(uFalloff, 0.1));
      direction = radialDirection * radialEnvelope * uRadial;
    } else {
      vec2 aspectDelta = (uv - vec2(0.5)) * vec2(1.0, uAspect);
      float distanceFromCenter = length(aspectDelta);
      direction = distanceFromCenter > 0.00001
          ? normalize(aspectDelta)
          : vec2(0.0);
      direction *= uRadial;
    }
  }
  float redAmount = uRedOffset * 0.01;
  float blueAmount = uBlueOffset * 0.01;
  vec2 redUv = sampleUV(uv + direction * vec2(redAmount, redAmount * uAspect));
  vec2 blueUv = sampleUV(uv - direction * vec2(blueAmount, blueAmount * uAspect));
  vec4 original = texture2D(uTexSampler, uv);
  vec4 redSample = texture2D(uTexSampler, redUv);
  vec4 blueSample = texture2D(uTexSampler, blueUv);
  vec4 split = vec4(redSample.r, original.g, blueSample.b, original.a);
  gl_FragColor = mix(original, split, mixAmount);
}
