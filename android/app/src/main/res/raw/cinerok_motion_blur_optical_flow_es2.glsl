#version 100
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif

uniform sampler2D uTexSampler;
uniform sampler2D uFlowSampler;
uniform vec2 uFrameSize;
uniform vec2 uAnalysisSize;
uniform float uMotionScale;
uniform float uMaximumBlur;
uniform float uMix;
uniform float uShutterPhase;
uniform float uEdgeMode;
uniform float uFlowValid;
uniform float uSampleCount;
uniform float uAdaptiveSampling;
varying vec2 vTexSamplingCoord;

float mirrorCoordinate(float value) {
  float folded = mod(value, 2.0);
  return 1.0 - abs(folded - 1.0);
}

vec2 edgeCoordinate(vec2 uv) {
  if (uEdgeMode > 0.5 && uEdgeMode < 1.5) {
    return vec2(mirrorCoordinate(uv.x), mirrorCoordinate(uv.y));
  }
  return clamp(uv, vec2(0.0), vec2(1.0));
}

vec4 sampleSource(vec2 uv) {
  if (uEdgeMode > 2.5 &&
      (uv.x < 0.0 || uv.x > 1.0 || uv.y < 0.0 || uv.y > 1.0)) {
    return vec4(0.0);
  }
  return texture2D(uTexSampler, edgeCoordinate(uv));
}

void main() {
  vec2 p = vTexSamplingCoord;
  vec4 sharp = texture2D(uTexSampler, p);
  if (uFlowValid < 0.5 || uMix <= 0.0001 ||
      uMotionScale <= 0.0001 || uMaximumBlur <= 0.0) {
    gl_FragColor = sharp;
    return;
  }

  vec4 flowSample = texture2D(uFlowSampler, p);
  float confidence = clamp(flowSample.b, 0.0, 1.0);
  if (confidence < 0.025) {
    gl_FragColor = sharp;
    return;
  }

  // Must match the signed +/-32 analysis-pixel encoding from the LK pass.
  vec2 flowAnalysisPixels = (flowSample.rg - 0.5) * 64.0;
  vec2 flowFramePixels = flowAnalysisPixels * uFrameSize / uAnalysisSize;
  vec2 blurPixels = flowFramePixels * uMotionScale;
  float blurLength = length(blurPixels);
  float maximumPixels = min(uFrameSize.x, uFrameSize.y) * uMaximumBlur;
  if (blurLength > maximumPixels && maximumPixels > 0.0) {
    blurPixels *= maximumPixels / blurLength;
  }
  vec2 blurUv = blurPixels / uFrameSize;

  float count = clamp(uSampleCount, 2.0, 17.0);
  if (uAdaptiveSampling > 0.5 && blurLength < 2.0) count = min(count, 5.0);
  vec4 accumulated = vec4(0.0);
  float totalWeight = 0.0;
  for (int i = 0; i < 17; ++i) {
    if (float(i) >= count) break;
    float position = float(i) / (count - 1.0);
    if (uShutterPhase < 0.5) {
      position -= 1.0;
    } else if (uShutterPhase < 1.5) {
      position -= 0.5;
    }
    vec4 color = sampleSource(p + blurUv * position);
    accumulated += color;
    totalWeight += 1.0;
  }

  vec4 blurred = totalWeight > 0.0 ? accumulated / totalWeight : sharp;
  gl_FragColor = mix(sharp, blurred, clamp(uMix * confidence, 0.0, 1.0));
}
