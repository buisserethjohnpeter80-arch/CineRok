#version 100
precision highp float;

uniform sampler2D uTexSampler;
uniform vec2 uResolution;
uniform vec2 uRedChannelScale;
uniform vec2 uGreenChannelScale;
uniform vec2 uBlueChannelScale;
uniform vec4 uMotionAndAspect; // motion x/y, radial amount, aspect
uniform vec4 uFrameOptions; // mix, algorithm version, preset version, edge mode
uniform vec4 uRadialOptions; // center x/y, radial reference, falloff
uniform vec4 uDisplacementOptions; // max ratio, legacy red offset, legacy blue offset
varying vec2 vTexSamplingCoord;

vec2 sampleUV(vec2 uv) {
  if (uFrameOptions.y < 2.0 || uFrameOptions.w < 0.5) {
    return clamp(uv, 0.0, 1.0);
  }
  return 1.0 - abs(mod(uv, 2.0) - 1.0);
}

vec2 boundedChannelScale(vec2 scale) {
  float magnitude = length(scale);
  return magnitude > 1.0 ? scale / magnitude : scale;
}

void main() {
  vec2 uv = vTexSamplingCoord;
  vec2 direction = uMotionAndAspect.xy;
  float radial = uMotionAndAspect.z;

  if (radial > 0.0) {
    vec2 center = clamp(uRadialOptions.xy, 0.0, 1.0);
    vec2 scale = uFrameOptions.z >= 2.0
        ? uResolution / max(min(uResolution.x, uResolution.y), 1.0)
        : vec2(1.0, 1.0 / max(uMotionAndAspect.w, 0.00001));
    vec2 delta = (uv - center) * scale;
    float distanceFromCenter = length(delta);
    float normalizedDistance = clamp(
        distanceFromCenter / max(uRadialOptions.z, 0.00001), 0.0, 1.0);
    vec2 radialDirection = delta / max(distanceFromCenter, 0.00001);
    direction = radialDirection * pow(normalizedDistance, max(uRadialOptions.w, 0.1)) * radial;
  }

  vec2 redUV;
  vec2 greenUV;
  vec2 blueUV;
  if (uFrameOptions.z >= 2.0) {
    vec2 shortSideScale = uResolution / max(min(uResolution.x, uResolution.y), 1.0);
    vec2 inverseScale = 1.0 / max(shortSideScale, vec2(0.00001));
    redUV = sampleUV(uv + direction * boundedChannelScale(uRedChannelScale)
        * uDisplacementOptions.x * inverseScale);
    greenUV = sampleUV(uv + direction * boundedChannelScale(uGreenChannelScale)
        * uDisplacementOptions.x * inverseScale);
    blueUV = sampleUV(uv + direction * boundedChannelScale(uBlueChannelScale)
        * uDisplacementOptions.x * inverseScale);
  } else {
    float redAmount = uDisplacementOptions.y * 0.01;
    float blueAmount = uDisplacementOptions.z * 0.01;
    redUV = sampleUV(uv + direction * vec2(redAmount, redAmount * uMotionAndAspect.w));
    greenUV = uv;
    blueUV = sampleUV(uv - direction * vec2(blueAmount, blueAmount * uMotionAndAspect.w));
  }

  vec4 source = texture2D(uTexSampler, uv);
  vec4 split = vec4(
      texture2D(uTexSampler, redUV).r,
      texture2D(uTexSampler, greenUV).g,
      texture2D(uTexSampler, blueUV).b,
      source.a);
  gl_FragColor = mix(source, split, clamp(uFrameOptions.x, 0.0, 1.0));
}
