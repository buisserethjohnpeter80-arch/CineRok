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
uniform float uMotionValue;
uniform float uFisheyeTanAngle;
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
  // The V3 mapping caps at 0.85. Bulge therefore never reverses the radial
  // map (minimum scale 0.15), and existing V1/V2 strengths remain unchanged.
  float strength = clamp(uStrength, 0.0, 0.85);

  // Zero amount and zero mix are exact pass-through cases. This also avoids
  // unnecessary radial math while the effect is disabled in the UI.
  float animatedStrength = abs(uMotionValue);
  if (amount <= 0.000001 ||
      (uMode < 1.5 && strength <= 0.000001) ||
      (uMode >= 1.5 && animatedStrength <= 0.000001)) {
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

  vec2 sourcePosition = p;
  if (uMode < 1.5) {
    // Keep the established Bulge/Pinch V1-V3 mapping unchanged.
    float scale = uMode < 0.5
        ? 1.0 - strength * influence
        : 1.0 + strength * influence;
    sourcePosition = p * scale;
  } else if (uMode < 2.5) {
    // Fisheye Pulse. Positive angles use a bounded tangent radial projection;
    // negative values use a separate monotonic compression curve rather than
    // relying on tan(-theta), which is symmetric and would not reverse it.
    float theta = clamp(uMotionValue, -0.45, 1.35);
    float mappedRadius;
    if (theta >= 0.0) {
      if (theta < 0.0001) {
        mappedRadius = rho;
      } else {
        mappedRadius = tan(theta * rho) / max(uFisheyeTanAngle, 0.0001);
      }
    } else {
      float compression = clamp(-theta, 0.0, 0.45);
      mappedRadius = rho + compression * rho * (1.0 - rho);
    }
    // Fade the radial map back to identity with zero slope near the boundary.
    // Both branches remain monotonic and meet exactly at rho=1.
    float boundary = smoothstep(0.82, 1.0, rho);
    mappedRadius = mix(mappedRadius, rho, boundary);
    sourcePosition = p * (mappedRadius / max(rho, 0.00001));
  } else {
    // Vortex Spin uses inverse texture mapping. In bottom-left-origin GLSL
    // coordinates a positive source-sample rotation produces clockwise visual
    // movement in the output image.
    float weight = pow(
        max(1.0 - rho, 0.0),
        clamp(uFalloff, 1.0, 5.0)
    );
    float twist = clamp(uMotionValue, -18.85, 18.85) * weight;
    float c = cos(twist);
    float s = sin(twist);
    sourcePosition = vec2(
        p.x * c - p.y * s,
        p.x * s + p.y * c
    );
  }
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
