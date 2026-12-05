#version 100
precision highp float;
uniform sampler2D uTexSampler;
uniform float uMotionX;
uniform float uMotionY;
uniform float uRadial;
uniform float uRedOffset;
uniform float uBlueOffset;
uniform float uAspect;
uniform vec2 uResolution;
uniform float uMix;
uniform float uAlgorithmVersion;
uniform float uPresetVersion;
uniform float uRadialCenterX;
uniform float uRadialCenterY;
uniform float uRadialReference;
uniform float uFalloff;
uniform float uEdgeMode;
uniform float uMaximumDisplacementRatio;
uniform vec2 uRedChannelScale;
uniform vec2 uGreenChannelScale;
uniform vec2 uBlueChannelScale;
varying vec2 vTexSamplingCoord;

vec2 mirrorUV(vec2 uv) {
  return 1.0 - abs(mod(uv, 2.0) - 1.0);
}

vec2 sampleUV(vec2 uv) {
  return uAlgorithmVersion < 2.0 || uEdgeMode < 0.5
      ? clamp(uv, 0.0, 1.0)
      : mirrorUV(uv);
}

vec2 boundedChannelScale(vec2 scale) {
  float magnitude = length(scale);
  return magnitude > 1.0 ? scale / magnitude : scale;
}

void main() {
  vec2 uv = vTexSamplingCoord;
  float mixAmount = clamp(uMix, 0.0, 1.0);
  if (mixAmount <= 0.0 ||
      ((abs(uMotionX) + abs(uMotionY) + abs(uRadial)) <= 0.000001) ||
      (uRedOffset <= 0.0 && uBlueOffset <= 0.0 &&
       length(uRedChannelScale) <= 0.000001 &&
       length(uGreenChannelScale) <= 0.000001 &&
       length(uBlueChannelScale) <= 0.000001)) {
    gl_FragColor = texture2D(uTexSampler, uv);
    return;
  }

  vec2 direction = vec2(uMotionX, uMotionY);
  if (uRadial > 0.0) {
    if (uAlgorithmVersion >= 2.0) {
      vec2 center = clamp(vec2(uRadialCenterX, uRadialCenterY), 0.0, 1.0);
      // Measure radial distance in units of the frame's shorter side.
      vec2 scale = uPresetVersion >= 2.0
          ? uResolution / max(min(uResolution.x, uResolution.y), 1.0)
          : vec2(1.0, 1.0 / max(uAspect, 0.00001));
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
  vec2 redUv;
  vec2 greenUv;
  vec2 blueUv;
  if (uPresetVersion >= 2.0) {
    vec2 shortSideScale = uResolution / max(min(uResolution.x, uResolution.y), 1.0);
    vec2 inverseScale = 1.0 / max(shortSideScale, vec2(0.00001));
    vec2 redDisplacement = direction * boundedChannelScale(uRedChannelScale) *
        uMaximumDisplacementRatio * inverseScale;
    vec2 greenDisplacement = direction * boundedChannelScale(uGreenChannelScale) *
        uMaximumDisplacementRatio * inverseScale;
    vec2 blueDisplacement = direction * boundedChannelScale(uBlueChannelScale) *
        uMaximumDisplacementRatio * inverseScale;
    redUv = sampleUV(uv + redDisplacement);
    greenUv = sampleUV(uv + greenDisplacement);
    blueUv = sampleUV(uv + blueDisplacement);
  } else {
    float redAmount = uRedOffset * 0.01;
    float blueAmount = uBlueOffset * 0.01;
    redUv = sampleUV(uv + direction * vec2(redAmount, redAmount * uAspect));
    greenUv = uv;
    blueUv = sampleUV(uv - direction * vec2(blueAmount, blueAmount * uAspect));
  }
  vec4 original = texture2D(uTexSampler, uv);
  float red = texture2D(uTexSampler, redUv).r;
  float green = texture2D(uTexSampler, greenUv).g;
  float blue = texture2D(uTexSampler, blueUv).b;
  vec4 split = vec4(red, green, blue, original.a);
  gl_FragColor = mix(original, split, mixAmount);
}
