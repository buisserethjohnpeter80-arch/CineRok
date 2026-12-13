#version 100
precision mediump float;
uniform sampler2D uTexSampler;
uniform float uPreset;
uniform float uFlashAmount;
uniform float uLeakPosition;
uniform float uLeakColor;
uniform float uLeakIntensity;
uniform float uLeakSpread;
uniform float uLeakMovement;
uniform float uLeakSoftness;
uniform float uLeakPhaseCycles;
uniform float uFrameAspect;
varying vec2 vTexSamplingCoord;

vec3 leakTint(float preset) {
  if (preset < 0.5) return vec3(1.0, 0.28, 0.07);
  if (preset < 1.5) return vec3(1.0, 0.58, 0.12);
  if (preset < 2.5) return vec3(1.0, 0.08, 0.03);
  return vec3(0.15, 0.15, 1.0);
}

void main() {
  vec4 source = texture2D(uTexSampler, vTexSamplingCoord);
  if (uPreset < 0.5) {
    gl_FragColor = vec4(
      mix(source.rgb, vec3(1.0), clamp(uFlashAmount, 0.0, 1.0)),
      source.a
    );
    return;
  }

  float aspect = max(uFrameAspect, 0.0001);
  vec2 p = vTexSamplingCoord;
  vec2 normalized = p * vec2(aspect / min(aspect, 1.0), 1.0 / min(aspect, 1.0));
  float phase = uLeakPhaseCycles * 6.2831853;
  float movement = clamp(uLeakMovement, 0.0, 1.0);
  float edgeDistance = 0.0;
  float along = 0.0;
  float alongLength = 1.0;

  if (uLeakPosition < 0.5) {
    edgeDistance = normalized.x;
    along = normalized.y;
    alongLength = 1.0 / min(aspect, 1.0);
  } else if (uLeakPosition < 1.5) {
    edgeDistance = aspect / min(aspect, 1.0) - normalized.x;
    along = normalized.y;
    alongLength = 1.0 / min(aspect, 1.0);
  } else if (uLeakPosition < 2.5) {
    edgeDistance = normalized.y;
    along = normalized.x;
    alongLength = aspect / min(aspect, 1.0);
  } else if (uLeakPosition < 3.5) {
    edgeDistance = 1.0 / min(aspect, 1.0) - normalized.y;
    along = normalized.x;
    alongLength = aspect / min(aspect, 1.0);
  } else {
    edgeDistance = min(
      min(normalized.x, aspect / min(aspect, 1.0) - normalized.x),
      min(normalized.y, 1.0 / min(aspect, 1.0) - normalized.y)
    );
    along = normalized.x;
    alongLength = aspect / min(aspect, 1.0);
  }

  float center = alongLength * (0.5 + sin(phase) * 0.18 * movement);
  float center2 = alongLength * (0.5 + sin(phase * 2.0 + 0.9) * 0.24 * movement);
  float alongDistance = abs(along - center) / max(alongLength * 0.58, 0.0001);
  float coreAlongDistance = abs(along - center2) / max(alongLength * 0.36, 0.0001);
  float alongCoverage = 0.52 + 0.48 * exp(-alongDistance * alongDistance);
  float coreAlongCoverage = 0.34 + 0.66 * exp(-coreAlongDistance * coreAlongDistance);
  float organicEdge =
    sin(along * 8.0 + phase) * 0.04 +
    sin(along * 19.0 - phase * 2.0) * 0.018 +
    sin(along * 37.0 + phase * 3.0) * 0.007;
  float spread = max(
    0.06,
    clamp(uLeakSpread, 0.10, 1.0) *
      (0.82 + 0.18 * sin(phase * 2.0) * movement) + organicEdge * movement
  );
  float softness = spread * mix(0.12, 0.78, clamp(uLeakSoftness, 0.10, 1.0));
  float irregularBoundary = organicEdge * movement * 0.45;
  float edgeGlow = 1.0 - smoothstep(
    max(0.0, spread - softness), max(0.01, spread + irregularBoundary), edgeDistance
  );
  float bloomWidth = min(1.45, spread * 1.55);
  float bloomSoftness = max(softness, bloomWidth * 0.48);
  float bloom = 1.0 - smoothstep(
    max(0.0, bloomWidth - bloomSoftness), bloomWidth, edgeDistance
  );
  float coreWidth = max(0.025, spread * (0.10 + 0.13 * uLeakSoftness));
  float coreDistance = (edgeDistance - spread * 0.18) / coreWidth;
  float hotCore = exp(-coreDistance * coreDistance) * coreAlongCoverage;
  float slowPulse = 0.88 + 0.12 * (0.5 + 0.5 * sin(phase));
  vec3 tint = leakTint(uLeakColor);
  vec3 warmCore = mix(tint, vec3(1.0, 0.76, 0.48), 0.38);
  vec3 leakColor = tint * (edgeGlow * alongCoverage * 0.62 + bloom * 0.16);
  leakColor += warmCore * (hotCore * 0.34);
  leakColor *= clamp(uLeakIntensity * slowPulse, 0.0, 1.0);
  leakColor = clamp(leakColor, 0.0, 1.0);
  vec3 screenBlend = vec3(1.0) - (vec3(1.0) - source.rgb) * (vec3(1.0) - leakColor);
  gl_FragColor = vec4(screenBlend, source.a);
}
