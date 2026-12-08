#version 100
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif

uniform sampler2D uTexSampler;
uniform vec2 uResolution;
uniform vec2 uCenter;
uniform float uRadius;
uniform float uStrength;
uniform float uFalloff;
uniform float uZoom;
uniform float uMode;
uniform float uEdgeMode;
uniform float uMix;

varying vec2 vTexSamplingCoord;

vec2 resolveEdge(vec2 uv, out float valid) {
  valid = 1.0;
  if (uEdgeMode < 0.5) {
    return clamp(uv, 0.0, 1.0);
  }
  if (uEdgeMode < 1.5) {
    return 1.0 - abs(mod(uv, 2.0) - 1.0);
  }
  if (uEdgeMode < 2.5) {
    return fract(uv);
  }

  valid = step(0.0, uv.x) * step(0.0, uv.y)
      * step(uv.x, 1.0) * step(uv.y, 1.0);
  return clamp(uv, 0.0, 1.0);
}

void main() {
  vec2 uv = vTexSamplingCoord;
  float amount = clamp(uMix, 0.0, 1.0);
  float strength = clamp(uStrength, 0.0, 0.45);

  // Zero amount and zero mix are exact pass-through cases. This also avoids
  // unnecessary radial math while the effect is disabled in the UI.
  if (amount <= 0.000001 || strength <= 0.000001) {
    gl_FragColor = texture2D(uTexSampler, uv);
    return;
  }

  vec2 safeResolution = max(uResolution, vec2(1.0));
  float shortSide = max(min(safeResolution.x, safeResolution.y), 1.0);
  vec2 aspect = safeResolution / shortSide;
  vec2 p = (uv - clamp(uCenter, 0.0, 1.0)) * aspect;
  float radius = max(clamp(uRadius, 0.05, 2.0), 0.0001);
  float distanceFromCenter = length(p);

  if (distanceFromCenter >= radius) {
    gl_FragColor = texture2D(uTexSampler, uv);
    return;
  }

  float rho = clamp(distanceFromCenter / radius, 0.0, 1.0);
  // Smoothstep gives zero slope at the circular boundary. Raising this bounded
  // envelope controls falloff without creating a hard edge.
  float envelope = 1.0 - smoothstep(0.0, 1.0, rho);
  float influence = pow(max(envelope, 0.0), clamp(uFalloff, 0.5, 5.0));

  // This is inverse texture mapping: output pixels select source coordinates.
  // Pulling the source radius inward creates a magnifying Bulge; pushing it
  // outward creates the opposite Pinch. The bounded coefficient prevents
  // radial reversal/foldover for the supported falloff range.
  float scale = uMode < 0.5
      ? 1.0 - strength * influence
      : 1.0 + strength * influence;
  vec2 sourcePosition = p * scale;
  vec2 sampleUV = sourcePosition / aspect + clamp(uCenter, 0.0, 1.0);
  // Values above one crop inward to hide exposed borders; lower values widen
  // the visible sample area and rely on the chosen edge mode for new margins.
  sampleUV = clamp(uCenter, 0.0, 1.0)
      + (sampleUV - clamp(uCenter, 0.0, 1.0)) * clamp(uZoom, 0.5, 3.0);
  float valid;
  sampleUV = resolveEdge(sampleUV, valid);

  vec4 distorted = texture2D(uTexSampler, sampleUV) * valid;
  if (amount >= 0.999999) {
    gl_FragColor = distorted;
    return;
  }
  vec4 original = texture2D(uTexSampler, uv);
  gl_FragColor = mix(original, distorted, amount);
}
