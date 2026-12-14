#version 100
precision mediump float;
uniform sampler2D uTexSampler;
uniform float uPreset;
uniform float uFlashAmount;
uniform float uLeakPosition;
uniform float uLeakColor;
uniform float uLeakIntensity;
uniform float uLeakSpread;
uniform float uLeakWidth;
uniform float uLeakMovement;
uniform float uLeakSoftness;
uniform float uLeakPhaseCycles;
uniform float uLeakDirection;
uniform float uFrameAspect;
uniform vec4 uRaySource;
uniform vec4 uRayShape;
uniform vec4 uRayAnimation;
uniform vec4 uRayQuality;
varying vec2 vTexSamplingCoord;

vec3 leakTint(float preset) {
  if (preset < 0.5) return vec3(1.0, 0.28, 0.07);
  if (preset < 1.5) return vec3(1.0, 0.58, 0.12);
  if (preset < 2.5) return vec3(1.0, 0.08, 0.03);
  return vec3(0.15, 0.15, 1.0);
}

vec3 orbitCoreTint(float colorIndex) {
  if (colorIndex < 0.5) return vec3(1.0, 0.91, 0.70);
  if (colorIndex < 1.5) return vec3(1.0);
  if (colorIndex < 2.5) return vec3(1.0, 0.68, 0.20);
  if (colorIndex < 3.5) return vec3(0.30, 0.92, 1.0);
  return vec3(0.30, 0.48, 1.0);
}

vec3 orbitGlowTint(float colorIndex) {
  if (colorIndex < 0.5) return vec3(1.0, 0.57, 0.12);
  if (colorIndex < 1.5) return vec3(1.0, 0.34, 0.08);
  if (colorIndex < 2.5) return vec3(0.12, 0.75, 1.0);
  if (colorIndex < 3.5) return vec3(0.12, 0.34, 1.0);
  return vec3(1.0, 0.12, 0.62);
}

vec3 waveTint(float colorIndex) {
  if (colorIndex < 0.5) return vec3(0.10, 0.78, 1.0);
  if (colorIndex < 1.5) return vec3(1.0);
  if (colorIndex < 2.5) return vec3(1.0, 0.62, 0.12);
  if (colorIndex < 3.5) return vec3(0.18, 0.38, 1.0);
  return vec3(1.0, 0.12, 0.62);
}

float burstHash(float seed, float salt) {
  float value = fract(seed + salt * 0.61803398875);
  return fract((value + 0.1031) * (value * 17.0 + 0.11369));
}

vec3 burstHue(float hue) {
  vec3 p = abs(fract(hue + vec3(0.0, 0.6666667, 0.3333333)) * 6.0 - 3.0);
  return clamp(p - 1.0, 0.0, 1.0);
}

vec3 burstTint(float colorMode, float seed, float along) {
  float hue = fract(seed * 0.7919 + along * 0.19);
  if (colorMode < 0.5) {
    float palette = floor(hue * 6.0);
    if (palette < 1.0) return vec3(1.0, 0.86, 0.62);
    if (palette < 2.0) return vec3(1.0, 0.34, 0.22);
    if (palette < 3.0) return vec3(0.20, 0.82, 1.0);
    if (palette < 4.0) return vec3(0.52, 0.30, 1.0);
    if (palette < 5.0) return vec3(1.0, 0.25, 0.68);
    return vec3(0.65, 1.0, 0.34);
  }
  if (colorMode < 1.5) return burstHue(fract(0.035 + hue * 0.12)) * vec3(1.0, 0.88, 0.72);
  if (colorMode < 2.5) return burstHue(fract(0.48 + hue * 0.20)) * vec3(0.72, 0.90, 1.0);
  if (colorMode < 3.5) return burstHue(hue) * 1.15;
  if (colorMode < 4.5) return vec3(0.90, 0.97, 1.0);
  return burstHue(fract(hue + along * 0.36));
}

vec3 flareTint(float colorMode, float seed) {
  if (colorMode < 0.5) return vec3(1.0, 0.68, 0.27);
  if (colorMode < 1.5) return vec3(0.28, 0.68, 1.0);
  if (colorMode < 2.5) return vec3(0.94, 0.98, 1.0);
  return burstHue(fract(seed)) * 1.08;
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
  if (uPreset > 6.5 && uPreset < 7.5) {
    float shortSide = min(aspect, 1.0);
    vec2 frameSize = vec2(aspect / shortSide, 1.0 / shortSide);
    vec2 point = vec2(p.x, 1.0 - p.y) * frameSize;
    vec2 center = frameSize * 0.5;
    float mode = floor(uRaySource.x + 0.5);
    float speed = clamp(uRaySource.y, 0.2, 2.0);
    float intensity = clamp(uLeakIntensity, 0.0, 1.0);
    float phase = clamp(uLeakPhaseCycles, 0.0, 0.999999);
    float eased = phase * phase * (3.0 - 2.0 * phase);
    float colorMode = floor(uRayShape.x + 0.5);
    float seed = uRayShape.y;
    float opticalStyle = floor(uRayQuality.w + 0.5);
    float envelope = pow(max(sin(phase * 3.14159265), 0.0), 0.65);
    vec2 flareSource = center;
    float streakAngle = 0.0;
    if (mode < 0.5) {
      flareSource = vec2(mix(-0.12, 1.12, eased) * frameSize.x, frameSize.y * 0.42);
    } else if (mode < 1.5) {
      flareSource = vec2(frameSize.x * 0.55, mix(1.12, -0.12, eased) * frameSize.y);
    } else if (mode < 2.5) {
      flareSource = vec2(mix(-0.10, 1.10, eased) * frameSize.x,
        mix(1.08, -0.08, eased) * frameSize.y);
      streakAngle = -0.7853982;
    } else if (mode < 3.5) {
      float edge = floor(seed * 4.0);
      flareSource = edge < 0.5 ? vec2(mix(-0.08, 0.58, eased) * frameSize.x, frameSize.y * 0.24)
        : edge < 1.5 ? vec2(mix(1.08, 0.42, eased) * frameSize.x, frameSize.y * 0.76)
        : edge < 2.5 ? vec2(frameSize.x * 0.76, mix(-0.08, 0.58, eased) * frameSize.y)
        : vec2(frameSize.x * 0.24, mix(1.08, 0.42, eased) * frameSize.y);
      // Keep the anamorphic streak aligned to the lens even when the source enters vertically.
    } else if (mode < 4.5) {
      flareSource = vec2(frameSize.x * 0.52, frameSize.y * 0.45);
      envelope = 0.55 + 0.45 * (0.5 + 0.5 * sin(phase * 6.2831853));
      if (opticalStyle > 0.5) flareSource = vec2(frameSize.x * 0.27, frameSize.y * 0.57);
    } else {
      flareSource = center + vec2(
        frameSize.x * 0.36 * sin(phase * 6.2831853),
        frameSize.y * 0.28 * sin(phase * 12.5663706 + 0.6));
      streakAngle = 0.08 * sin(phase * 6.2831853);
    }
    float alpha = intensity * envelope;
    if (alpha > 0.002) {
      vec3 tint = opticalStyle > 0.5 ? vec3(0.15, 0.67, 1.0) : flareTint(colorMode, phase);
      vec2 axis = vec2(cos(streakAngle), sin(streakAngle));
      vec2 relative = point - flareSource;
      float radialDistance = length(relative);
      float diagonal = length(frameSize);
      float coreRadius = shortSide * (0.012 + intensity * 0.012);
      float glowRadius = shortSide * (0.12 + intensity * 0.08);
      float bloom = exp(-radialDistance * radialDistance / max(glowRadius * glowRadius, 0.00001));
      float core = exp(-radialDistance * radialDistance / max(coreRadius * coreRadius, 0.000001));
      float along = dot(relative, axis);
      float across = abs(dot(relative, vec2(-axis.y, axis.x)));
      float streakFalloff = exp(-across * across / max(pow(shortSide * 0.008, 2.0), 0.000001));
      streakFalloff *= 1.0 - smoothstep(diagonal * 0.48, diagonal * 0.72, abs(along));
      vec3 light = tint * bloom * alpha * 0.44;
      light += mix(tint, vec3(1.0), 0.65) * core * alpha * 2.2;
      light += mix(tint, vec3(1.0), 0.32) * streakFalloff * alpha * 0.62;
      if (opticalStyle > 0.5) {
        float cyanLine = exp(-pow((across - shortSide * 0.005) / max(shortSide * 0.002, 0.0001), 2.0));
        float violetLine = exp(-pow((across + shortSide * 0.006) / max(shortSide * 0.0026, 0.0001), 2.0));
        float lineFade = 1.0 - smoothstep(diagonal * 0.30, diagonal * 0.72, abs(along));
        light += vec3(0.10, 0.62, 1.0) * cyanLine * lineFade * alpha * 0.34;
        light += vec3(0.36, 0.18, 0.82) * violetLine * lineFade * alpha * 0.17;
        vec2 secondary = flareSource + vec2(0.0, -frameSize.y * 0.30);
        vec2 starRelative = point - secondary;
        float starDistance = length(starRelative);
        float starRadius = shortSide * 0.006;
        float starGlow = exp(-starDistance * starDistance / max(pow(shortSide * 0.055, 2.0), 0.000001));
        float starCore = exp(-starDistance * starDistance / max(starRadius * starRadius, 0.000001));
        light += vec3(1.0, 0.54, 0.16) * starGlow * alpha * 0.62;
        light += vec3(1.0, 0.82, 0.48) * starCore * alpha * 2.8;
        for (int i = 0; i < 4; i++) {
          vec2 starAxis = i == 0 ? vec2(1.0, 0.0)
            : i == 1 ? vec2(0.0, 1.0)
            : i == 2 ? vec2(0.7071, 0.7071)
            : vec2(0.7071, -0.7071);
          float starAlong = abs(dot(starRelative, starAxis));
          float starAcross = abs(dot(starRelative, vec2(-starAxis.y, starAxis.x)));
          float starRay = exp(-starAcross * starAcross / max(pow(shortSide * 0.0018, 2.0), 0.000001));
          starRay *= 1.0 - smoothstep(shortSide * 0.006, shortSide * (i < 2 ? 0.11 : 0.075), starAlong);
          light += vec3(1.0, 0.72, 0.32) * starRay * alpha * (i < 2 ? 0.48 : 0.25);
        }
        vec2 ellipseOffset = (point - center) / vec2(frameSize.x * 0.47, frameSize.y * 0.38);
        float ellipseRadius = length(ellipseOffset);
        float haloRing = exp(-pow((ellipseRadius - 1.0) / 0.035, 2.0));
        float haloArc = 0.55 + 0.45 * smoothstep(-0.35, 0.75, ellipseOffset.y);
        light += vec3(0.16, 0.22, 0.34) * haloRing * haloArc * alpha * 0.22;
      }
      // Optical ghosts appear along the source-to-center axis.
      vec2 ghostAxis = center - flareSource;
      float ghostAxisLength = length(ghostAxis);
      vec2 ghostDirection = ghostAxisLength > 0.0001 ? ghostAxis / ghostAxisLength : vec2(1.0, 0.0);
      for (int i = 1; i <= 4; i++) {
        float t = float(i) * 0.31;
        vec2 ghostCenter = flareSource + ghostAxis * t;
        float ghostRadius = shortSide * (0.010 + mod(float(i), 2.0) * 0.009);
        vec2 ghostRelative = point - ghostCenter;
        float ghostAspect = mod(float(i), 2.0) < 0.5 ? 1.45 : 0.82;
        float ghostAlong = dot(ghostRelative, axis) / max(ghostRadius * ghostAspect, 0.0001);
        float ghostAcross = dot(ghostRelative, vec2(-axis.y, axis.x)) * ghostAspect / max(ghostRadius, 0.0001);
        float ghostDistance = length(vec2(ghostAlong, ghostAcross));
        float ghostRing = exp(-pow((ghostDistance - 1.0) / 0.28, 2.0));
        float ghostFill = exp(-ghostDistance * ghostDistance * 5.0);
        float redRing = exp(-pow((length(vec2(ghostAlong - 0.055, ghostAcross)) - 1.0) / 0.28, 2.0));
        float blueRing = exp(-pow((length(vec2(ghostAlong + 0.055, ghostAcross)) - 1.0) / 0.28, 2.0));
        vec3 ghostTint = flareTint(colorMode, phase + float(i) * 0.19);
        vec3 ghostColor = ghostTint * ghostRing * 0.12
          + vec3(ghostTint.r * redRing, ghostTint.g * ghostRing, ghostTint.b * blueRing) * 0.035
          + mix(ghostTint, vec3(1.0), 0.25) * ghostFill * 0.045;
        light += ghostColor * alpha * (1.0 - float(i) * 0.12);
      }
      // A compact radial fan adds directional atmosphere.
      for (int i = 0; i < 5; i++) {
        float side = float(i - 2);
        float absoluteSide = abs(side);
        float rayCos = absoluteSide < 0.5 ? 1.0 : absoluteSide < 1.5 ? 0.983844 : 0.935897;
        float raySin = absoluteSide < 0.5 ? 0.0 : absoluteSide < 1.5 ? 0.17903 : 0.352274;
        raySin *= side < 0.0 ? -1.0 : 1.0;
        vec2 rayAxis = vec2(ghostDirection.x * rayCos - ghostDirection.y * raySin,
          ghostDirection.x * raySin + ghostDirection.y * rayCos);
        float rayAlong = dot(relative, rayAxis);
        float rayAcross = abs(dot(relative, vec2(-rayAxis.y, rayAxis.x)));
        float ray = exp(-rayAcross * rayAcross / max(pow(shortSide * 0.005, 2.0), 0.000001));
        ray *= smoothstep(0.0, shortSide * 0.025, rayAlong)
          * (1.0 - smoothstep(diagonal * 0.18, diagonal * 0.46, rayAlong));
        light += tint * ray * alpha * 0.08;
      }
      light = light / (vec3(1.0) + light * 0.42);
      vec3 highlightHeadroom = clamp(vec3(1.0) - source.rgb, 0.0, 1.0);
      vec3 result = source.rgb + highlightHeadroom * (vec3(1.0) - exp(-light));
      gl_FragColor = vec4(mix(source.rgb, result, clamp(uFlashAmount, 0.0, 1.0)), source.a);
      return;
    }
    gl_FragColor = source;
    return;
  }
  if (uPreset > 5.5) {
    float frameWidth = aspect / min(aspect, 1.0);
    float frameHeight = 1.0 / min(aspect, 1.0);
    vec2 frameSize = vec2(frameWidth, frameHeight);
    vec2 point = vec2(p.x, 1.0 - p.y) * frameSize;
    float mode = floor(uRaySource.x + 0.5);
    float speed = clamp(uRaySource.y, 0.2, 2.0);
    float phase = clamp(uLeakPhaseCycles, 0.0, 0.999999);
    float intensity = clamp(uLeakIntensity, 0.0, 1.0);
    float seed = uRayAnimation.x;
    float colorMode = floor(uRayShape.x + 0.5);
    float diagonal = length(frameSize);
    vec2 center = frameSize * 0.5;
    vec3 light = vec3(0.0);
    float count = mode > 6.5 ? 8.0 : mode > 4.5 ? 7.0 : 5.0;
    for (int i = 0; i < 8; i++) {
      if (float(i) < count) {
        float index = float(i);
        float r0 = burstHash(seed, index * 11.1 + 1.0);
        float r1 = burstHash(seed, index * 17.7 + 2.0);
        float r2 = burstHash(seed, index * 23.3 + 3.0);
        float r3 = burstHash(seed, index * 29.9 + 4.0);
        float start = 0.02 + r0 * 0.12 + index / count * 0.04;
        float duration = 0.45 + r1 * 0.35;
        float life = (phase - start) / duration;
        if (life >= 0.0 && life <= 1.0) {
          float envelope = smoothstep(0.0, 0.16, life) * (1.0 - smoothstep(0.66, 1.0, life));
          float motion = smoothstep(0.0, 1.0, clamp(life * (0.62 + speed * 0.40), 0.0, 1.0));
          float angle = (r0 - 0.5) * 1.05;
          vec2 origin = vec2(mix(0.12, 0.88, r1) * frameWidth,
            mix(0.12, 0.88, r2) * frameHeight);
          float curve = 0.0;
          if (mode < 0.5) {
            angle = r0 < 0.5 ? 0.0 : 3.14159265;
            origin = vec2(r0 < 0.5 ? -0.14 : frameWidth + 0.14, mix(0.08, 0.92, r1) * frameHeight);
          } else if (mode < 1.5) {
            angle = r0 < 0.5 ? 1.5707963 : -1.5707963;
            origin = vec2(mix(0.08, 0.92, r1) * frameWidth,
              r0 < 0.5 ? -0.14 : frameHeight + 0.14);
          } else if (mode < 2.5) {
            angle = (r0 < 0.5 ? 1.0 : -1.0) * (0.58 + r1 * 0.38);
            origin = vec2(r0 < 0.5 ? -0.12 : frameWidth + 0.12, mix(0.12, 0.88, r2) * frameHeight);
          } else if (mode < 3.5) {
            angle = r0 < 0.5 ? 0.0 : 3.14159265;
            origin = vec2(r0 < 0.5 ? -0.12 : frameWidth + 0.12, mix(0.12, 0.88, r2) * frameHeight);
            curve = (r1 < 0.5 ? -1.0 : 1.0) * (0.12 + r2 * 0.28);
          } else if (mode < 4.5) {
            float edge = floor(r0 * 4.0);
            origin = edge < 0.5 ? vec2(frameWidth * r1, -0.08)
              : edge < 1.5 ? vec2(frameWidth + 0.08, frameHeight * r1)
              : edge < 2.5 ? vec2(frameWidth * r1, frameHeight + 0.08)
              : vec2(-0.08, frameHeight * r1);
            angle = atan(center.y - origin.y, center.x - origin.x) + (r2 - 0.5) * 0.48;
          } else if (mode < 5.5) {
            angle = mod(index, 4.0) * 0.78539816 + 0.39269908;
            origin = center;
          } else if (mode < 6.5) {
            angle = r0 * 6.2831853;
          } else {
            angle = r0 * 6.2831853;
            curve = (r1 - 0.5) * 0.46;
          }
          vec2 direction = vec2(cos(angle), sin(angle));
          vec2 normal = vec2(-direction.y, direction.x);
          float trailLength = diagonal * (0.13 + r3 * 0.24) * (0.55 + intensity * 0.65);
          float streakLength = diagonal * (0.035 + r2 * 0.13);
          vec2 head = origin + direction * (motion * diagonal * (mode > 4.5 && mode < 5.5 ? 0.75 : 1.15));
          vec2 relative = point - head;
          float along = dot(relative, direction);
          float across = dot(relative, normal);
          float bend = curve * diagonal * sin(clamp(-along / max(trailLength, 0.001), 0.0, 1.0) * 3.14159265);
          float distanceFromPath = abs(across - bend);
          float width = diagonal * (0.0016 + burstHash(seed, index * 31.3 + 5.0) * 0.0048)
            * (0.58 + intensity * 0.9) * (mode > 6.5 ? 0.82 : 1.0);
          float tailProfile = exp(-max(-along, 0.0) / max(trailLength * 0.34, 0.001));
          float headProfile = exp(-pow(max(along, 0.0) / max(streakLength * 0.42, 0.001), 2.0));
          float lengthProfile = along < 0.0 ? tailProfile : headProfile;
          float filament = exp(-distanceFromPath * distanceFromPath / max(width * width * 1.4, 0.000001));
          float halo = exp(-distanceFromPath * distanceFromPath / max(width * width * 30.0, 0.000001));
          float core = exp(-dot(relative, relative) / max(width * width * 5.0, 0.000001));
          float flicker = 0.92 + 0.08 * sin(phase * 6.2831853 + index * 2.1 + r3 * 6.0);
          float amount = envelope * intensity * (0.72 + r2 * 0.38) * flicker;
          vec3 tint = burstTint(colorMode, seed + index * 0.071, clamp(-along / max(trailLength, 0.001), 0.0, 1.0));
          light += tint * (filament * lengthProfile * amount * 0.82 + halo * lengthProfile * amount * 0.24);
          light += mix(tint, vec3(1.0), 0.52) * core * amount * 1.55;
        }
      }
    }
    light = clamp(light, 0.0, 1.0);
    vec3 result = min(source.rgb + light, vec3(1.0));
    gl_FragColor = vec4(mix(source.rgb, result, clamp(uFlashAmount, 0.0, 1.0)), source.a);
    return;
  }
  if (uPreset > 4.5 && uPreset < 5.5) {
    float shortSide = min(aspect, 1.0);
    float frameWidth = aspect / shortSide;
    float frameHeight = 1.0 / shortSide;
    vec2 frameSize = vec2(frameWidth, frameHeight);
    vec2 point = vec2(p.x, 1.0 - p.y) * frameSize;
    vec2 center = uRaySource.xy / 100.0 * frameSize;
    float angle = uRayShape.w * 0.0174532925;
    vec2 axis = vec2(cos(angle), sin(angle));
    vec2 normal = vec2(-axis.y, axis.x);
    vec2 relative = point - center;
    float axisLength = max(frameWidth, frameHeight) * uRayShape.x / 100.0;
    float alongRaw = dot(relative, axis) / max(axisLength, 0.001) + 0.5;
    float across = dot(relative, normal);
    float waveCount = clamp(floor(uRayShape.y + 0.5), 1.0, 5.0);
    float frequency = clamp(floor(uRaySource.w + 0.5), 1.0, 8.0);
    float amplitude = uRaySource.z / 100.0 / shortSide;
    float spacing = uRayShape.z / 100.0 / shortSide;
    float phaseCycles = uLeakPhaseCycles;
    float phase = phaseCycles * 6.2831853;
    float direction = uRayAnimation.y;
    float loopMode = uRayAnimation.z;
    float phaseOffset = phaseCycles;
    float headProgress = loopMode < 0.5
      ? fract(direction < 0.0 ? 1.0 - phaseOffset : phaseOffset)
      : loopMode < 1.5
      ? (direction < 0.0
          ? 1.0 - (0.5 - 0.5 * cos(phaseOffset * 6.2831853))
          : 0.5 - 0.5 * cos(phaseOffset * 6.2831853))
      : fract(uRayAnimation.x);
    float travelDirection = loopMode > 0.5 && loopMode < 1.5 && phaseCycles > 0.5
      ? -direction : direction;
    float turbulence = clamp(uLeakMovement, 0.0, 1.0);
    float softness = clamp(uLeakSoftness, 0.0, 1.0);
    float trailLength = clamp(uRayQuality.x / 100.0, 0.05, 0.9);
    float decay = mix(0.35, 4.0, clamp(uRayQuality.y / 100.0, 0.0, 1.0));
    float thickness = max(0.001, uRayQuality.z / 100.0 / shortSide);
    float pulse = 1.0 + clamp(uLeakWidth, 0.0, 1.0) * sin(phase);
    vec3 coreTint = waveTint(uLeakColor);
    vec3 glowTint = waveTint(uRayAnimation.w);
    vec3 light = vec3(0.0);
    float alpha = 0.0;
    for (int i = 0; i < 5; i++) {
      if (float(i) < waveCount && alongRaw >= 0.0 && alongRaw <= 1.0) {
        float waveHead = fract(headProgress + float(i) / waveCount);
        float independentPhase = float(i) * 6.2831853 / waveCount;
        float wavePhase = 6.2831853 * frequency * alongRaw;
        float localWavePhase = wavePhase + independentPhase
          + sin(phase + alongRaw * 6.2831853 * frequency * 2.0 + float(i))
            * turbulence * 0.32;
        float waveOffset = (float(i) - (waveCount - 1.0) * 0.5) * spacing;
        float pathY = amplitude * sin(localWavePhase) + waveOffset;
        float distancePath = abs(across - pathY);
        float travel = travelDirection < 0.0
          ? mod(alongRaw - waveHead + 1.0, 1.0)
          : mod(waveHead - alongRaw + 1.0, 1.0);
        float withinTrail = 1.0 - smoothstep(trailLength * 0.94, trailLength, travel);
        float edgeFade = smoothstep(0.0, 0.035, alongRaw)
          * (1.0 - smoothstep(0.965, 1.0, alongRaw));
        float thicknessFade = mix(1.25, 0.48, clamp(travel / max(trailLength, 0.001), 0.0, 1.0));
        float width = thickness * thicknessFade;
        float filament = 1.0 - smoothstep(width * mix(0.35, 1.0, softness),
          width * mix(1.15, 2.5, softness), distancePath);
        float tailFade = exp(-travel / max(trailLength, 0.001) * decay);
        float spatialFade = pow(max(sin(alongRaw * 3.14159265), 0.0), 0.55);
        float bodyStrength = edgeFade * spatialFade
          * (0.62 + 0.38 * withinTrail * tailFade);
        float glowRadius = max(uLeakPosition / 100.0 / shortSide, width * 2.0);
        float halo = exp(-distancePath * distancePath /
          max(glowRadius * glowRadius, width * width * 32.0));
        float headY = amplitude * sin(6.2831853 * frequency * waveHead
          + independentPhase + sin(phase + waveHead * 6.2831853 * frequency * 2.0 + float(i))
            * turbulence * 0.32) + waveOffset;
        float headDistance = length(vec2((alongRaw - waveHead) * axisLength, across - headY));
        float core = exp(-headDistance * headDistance / max(width * width * 2.5, 0.00001));
        float coreFilament = 1.0 - smoothstep(width * 0.08, width * 0.5, distancePath);
        float intensity = clamp(uLeakIntensity * uLeakSpread * pulse, 0.0, 1.0);
        float glowLevel = intensity;
        float gradientMode = uRayQuality.w;
        vec3 trailTint = mix(glowTint, coreTint, 0.42);
        if (gradientMode > 0.5 && gradientMode < 1.5) {
          trailTint = mix(glowTint, coreTint, clamp(travel / max(trailLength, 0.001), 0.0, 1.0));
        } else if (gradientMode > 1.5) {
          trailTint = vec3(0.5 + 0.5 * sin(alongRaw * frequency * 6.2831853),
            0.5 + 0.5 * sin(alongRaw * frequency * 6.2831853 + 2.094),
            0.5 + 0.5 * sin(alongRaw * frequency * 6.2831853 + 4.188));
        }
        light += trailTint * (filament * bodyStrength * glowLevel * 0.72
          + halo * bodyStrength * glowLevel * 0.24);
        light += mix(coreTint, vec3(1.0), 0.64)
          * coreFilament * bodyStrength * intensity * 0.82;
        light += coreTint * core * intensity * edgeFade * 0.46;
        alpha = max(alpha, clamp((filament * bodyStrength * glowLevel
          + coreFilament * bodyStrength * intensity * 0.64
          + core * intensity * edgeFade * 0.32), 0.0, 1.0));
      }
    }
    light = clamp(light, 0.0, 1.0);
    vec3 result = uLeakDirection < 0.5 ? mix(source.rgb, light, alpha)
      : uLeakDirection < 1.5 ? min(source.rgb + light, vec3(1.0))
      : vec3(1.0) - (vec3(1.0) - source.rgb) * (vec3(1.0) - light);
    gl_FragColor = vec4(mix(source.rgb, result, clamp(uFlashAmount, 0.0, 1.0)), source.a);
    return;
  }
  if (uPreset > 3.5 && uPreset < 4.5) {
    float shortSide = min(aspect, 1.0);
    float frameWidth = aspect / shortSide;
    float frameHeight = 1.0 / shortSide;
    vec2 frameSize = vec2(frameWidth, frameHeight);
    vec2 uv = vec2(p.x, 1.0 - p.y);
    vec2 pixel = uv * frameSize;
    vec2 center = vec2(uRaySource.xy) / 100.0 * frameSize;
    float rx = max(0.025, uRaySource.z / 100.0 / shortSide);
    float ry = max(0.02, uRaySource.w / 100.0 / shortSide);
    float ax = uRayShape.z * 0.0174532925;
    float ay = uRayShape.w * 0.0174532925;
    float az = uRayAnimation.x * 0.0174532925;
    float cx = cos(ax), sx = sin(ax), cy = cos(ay), sy = sin(ay);
    float cz = cos(az), sz = sin(az);
    vec3 basisX = vec3(rx * cy * cz, rx * cy * sz, -rx * sy);
    vec3 basisY = vec3(ry * (sx * sy * cz - cx * sz),
      ry * (sx * sy * sz + cx * cz), ry * sx * cy);
    float determinant = basisX.x * basisY.y - basisX.y * basisY.x;
    determinant = (determinant < 0.0 ? -1.0 : 1.0) * max(abs(determinant), 0.025);
    vec2 delta = pixel - center;
    float qx = (delta.x * basisY.y - delta.y * basisY.x) / determinant;
    float qy = (basisX.x * delta.y - basisX.y * delta.x) / determinant;
    float angle = atan(qy, qx);
    float radial = length(delta);
    float orbitCount = clamp(floor(uRayShape.x + 0.5), 1.0, 5.0);
    float spacing = uRayShape.y / 100.0 / shortSide;
    float phase = uRayAnimation.y;
    float direction = uRayAnimation.z;
    float trailLength = clamp(uRayQuality.x / 100.0, 0.08, 0.95) * 6.2831853;
    float thickness = max(0.001, uRayQuality.y / 100.0 / shortSide);
    float decay = mix(0.65, 3.6, clamp(uRayQuality.z / 100.0, 0.0, 1.0));
    float pulse = 1.0 + clamp(uLeakWidth, 0.0, 1.0) * sin(uLeakPhaseCycles * 6.2831853);
    float turbulence = clamp(uLeakMovement, 0.0, 1.0);
    float perspective = clamp(uLeakSoftness, 0.0, 1.0);
    vec3 coreTint = orbitCoreTint(uLeakColor);
    vec3 glowTint = orbitGlowTint(uRayAnimation.w);
    vec3 light = vec3(0.0);
    float alpha = 0.0;
    for (int i = 0; i < 5; i++) {
      if (float(i) < orbitCount) {
        float orbitOffset = (float(i) - (orbitCount - 1.0) * 0.5) * spacing;
        float orbitRx = max(0.02, rx + orbitOffset);
        float orbitRy = max(0.02, ry + orbitOffset * ry / max(rx, 0.02));
        float head = direction * (phase + float(i) * 6.2831853 / orbitCount);
        float tail = mod(direction * (head - angle) + 6.2831853, 6.2831853);
        float along = tail / max(trailLength, 0.001);
        float wobble = sin(angle * 5.0 + phase * 0.35 + float(i)) * turbulence * thickness * 0.8;
        float depth = basisX.z * cos(angle) + basisY.z * sin(angle);
        float depthScale = clamp(1.0 + depth * perspective * 0.28, 0.68, 1.32);
        float orbitRadius = length(vec2(basisX.x * cos(angle) + basisY.x * sin(angle),
          basisX.y * cos(angle) + basisY.y * sin(angle))) * depthScale;
        float localRadius = length(vec2(orbitRx * cos(angle), orbitRy * sin(angle)));
        float distanceFromPath = abs(radial - max(0.02, orbitRadius + (localRadius - orbitRadius) * (1.0 - perspective * 0.25)));
        float width = thickness * depthScale;
        float ribbon = 1.0 - smoothstep(width * 0.45, width * 1.65, max(0.0, distanceFromPath + wobble));
        float tailFade = (1.0 - smoothstep(0.90, 1.0, along)) * exp(-along * decay);
        float halo = exp(-distanceFromPath * distanceFromPath /
          max(uLeakPosition * uLeakPosition * 0.0001, width * width * 18.0));
        float headDistance = length(delta - vec2(basisX.x * cos(head) + basisY.x * sin(head),
          basisX.y * cos(head) + basisY.y * sin(head)) * depthScale);
        float core = exp(-headDistance * headDistance / max(width * width * 3.0, 0.00001));
        float coreAmount = max(0.0, uLeakIntensity) * pulse;
        float glowAmount = max(0.0, uRayQuality.w / 100.0) * pulse;
        light += glowTint * (ribbon * tailFade * glowAmount * 0.78
          + halo * tailFade * uLeakSpread * 0.22);
        light += coreTint * (core * coreAmount * 1.8 + ribbon * tailFade * coreAmount * 0.30);
        alpha = max(alpha, clamp(ribbon * tailFade * max(coreAmount, glowAmount)
          + core * coreAmount, 0.0, 1.0));
      }
    }
    light = clamp(light, 0.0, 1.0);
    vec3 result = uLeakDirection < 0.5 ? min(source.rgb + light, vec3(1.0))
      : uLeakDirection < 1.5 ? vec3(1.0) - (vec3(1.0) - source.rgb) * (vec3(1.0) - light)
      : mix(source.rgb, light, clamp(alpha, 0.0, 1.0));
    gl_FragColor = vec4(mix(source.rgb, result, clamp(uFlashAmount, 0.0, 1.0)), source.a);
    return;
  }
  if (uPreset > 2.5 && uPreset < 3.5) {
    float shortSideScale = min(aspect, 1.0);
    float frameWidth = aspect / shortSideScale;
    float frameHeight = 1.0 / shortSideScale;
    float sweepProgress = uRayShape.x;
    if (sweepProgress < 0.0 || sweepProgress > 1.0) {
      gl_FragColor = source;
      return;
    }
    vec2 direction = normalize(uRaySource.xy);
    vec2 topLeftUv = vec2(p.x, 1.0 - p.y);
    vec2 sweepPosition = topLeftUv * vec2(frameWidth, frameHeight);
    float projection = dot(sweepPosition, direction);
    float projectedX = direction.x * frameWidth;
    float projectedY = direction.y * frameHeight;
    float projectionMin = min(0.0, projectedX) + min(0.0, projectedY);
    float projectionMax = max(0.0, projectedX) + max(0.0, projectedY);
    float easedProgress = sweepProgress * sweepProgress * (3.0 - 2.0 * sweepProgress);
    float halfWidth = max(0.004, min(frameWidth, frameHeight) * uRaySource.z * 0.005);
    float travelPadding = halfWidth * 4.5;
    float sweepCenter = mix(
      projectionMin - travelPadding,
      projectionMax + travelPadding,
      easedProgress
    );
    float bandPosition = abs(projection - sweepCenter) / halfWidth;
    float shape = floor(uRayShape.y + 0.5);
    float beamProfile = shape < 0.5
      ? max(0.0, 1.0 - bandPosition)
      : shape < 1.5
      ? exp(-bandPosition * bandPosition * 2.4)
      : pow(max(0.0, 1.0 - bandPosition), 7.0);
    float halo = exp(-bandPosition * bandPosition * 0.22) * 0.16;
    float core = exp(-bandPosition * bandPosition * 10.0) * 0.28;
    vec3 sweepTint = vec3(1.0);
    if (uRayAnimation.x >= 0.5 && uRayAnimation.x < 1.5) sweepTint = vec3(1.0, 0.78, 0.55);
    else if (uRayAnimation.x >= 1.5 && uRayAnimation.x < 2.5) sweepTint = vec3(0.65, 0.82, 1.0);
    else if (uRayAnimation.x >= 2.5) sweepTint = vec3(1.0, 0.72, 0.28);
    vec2 directionUv = normalize(direction) * vec2(
      shortSideScale / aspect, shortSideScale
    ) * (uRaySource.w * 0.001);
    vec2 aheadUv = clamp(topLeftUv + directionUv, vec2(0.0), vec2(1.0));
    vec2 behindUv = clamp(topLeftUv - directionUv, vec2(0.0), vec2(1.0));
    vec3 aheadColor = texture2D(uTexSampler, vec2(aheadUv.x, 1.0 - aheadUv.y)).rgb;
    vec3 behindColor = texture2D(uTexSampler, vec2(behindUv.x, 1.0 - behindUv.y)).rgb;
    float aheadLuma = dot(aheadColor, vec3(0.2126, 0.7152, 0.0722));
    float behindLuma = dot(behindColor, vec3(0.2126, 0.7152, 0.0722));
    float edge = max(0.0, aheadLuma - behindLuma) * uRayShape.w / 100.0;
    float intensity = clamp(uRayShape.z / 100.0, 0.0, 1.0);
    vec3 sweepLight = sweepTint * ((beamProfile + halo) * intensity);
    sweepLight += vec3(1.0) * (core + edge * beamProfile) * intensity;
    sweepLight = clamp(sweepLight, 0.0, 1.0);
    vec3 sweepResult = uRayAnimation.y >= 0.5
      ? min(source.rgb + sweepLight, vec3(1.0))
      : vec3(1.0) - (vec3(1.0) - source.rgb) * (vec3(1.0) - sweepLight);
    gl_FragColor = vec4(sweepResult, source.a);
    return;
  }
  if (uPreset > 1.5) {
    float shortSideScale = min(aspect, 1.0);
    float frameWidth = aspect / shortSideScale;
    float frameHeight = 1.0 / shortSideScale;
    vec2 topLeftPosition = vec2(p.x, 1.0 - p.y);
    vec2 raySourceUv = uRaySource.xy / 100.0;
    float animationPhase = uRayAnimation.y * 6.2831853;
    float motion = clamp(uRayAnimation.z / 100.0, 0.0, 1.0);
    raySourceUv = clamp(
      raySourceUv + vec2(sin(animationPhase) * 0.012, cos(animationPhase * 0.73) * 0.01) * motion,
      vec2(0.0), vec2(1.0)
    );
    vec2 rayPosition = topLeftPosition * vec2(frameWidth, frameHeight);
    vec2 sourcePoint = raySourceUv * vec2(frameWidth, frameHeight);
    vec2 rayVector = rayPosition - sourcePoint;
    float rayDistance = length(rayVector);
    float sourceThreshold = clamp(uRayQuality.x / 100.0, 0.0, 0.98);
    float sourceEmission = 0.0;
    float centerAngle = uRaySource.z * 0.0174532925 + sin(animationPhase) * 0.13962634 * motion;
    float rayAngle = atan(rayVector.y, rayVector.x);
    float angleDelta = atan(sin(rayAngle - centerAngle), cos(rayAngle - centerAngle));
    float halfSpread = max(0.08726646, uRaySource.w * 0.008726646);
    float softness = clamp(uRayShape.z / 100.0, 0.1, 1.0);
    float blur = clamp(uRayQuality.y / 100.0, 0.0, 1.0);
    float angularSoftness = min(halfSpread * 0.7, mix(0.006, 0.065, softness) + blur * 0.055);
    float fan = 1.0 - smoothstep(
      max(0.0, halfSpread - angularSoftness), halfSpread, abs(angleDelta)
    );
    if (fan > 0.001) {
      for (int sampleIndex = 0; sampleIndex < 6; sampleIndex++) {
        float sampleT = (float(sampleIndex) + 1.0) / 6.0;
        vec2 samplePosition = mix(topLeftPosition, raySourceUv, sampleT);
        vec3 sampleColor = texture2D(
          uTexSampler, vec2(samplePosition.x, 1.0 - samplePosition.y)
        ).rgb;
        float sampleLuma = dot(sampleColor, vec3(0.2126, 0.7152, 0.0722));
        float emission = smoothstep(sourceThreshold, min(sourceThreshold + 0.18, 1.0), sampleLuma);
        sourceEmission = max(sourceEmission, emission);
      }
    }
    float rayCoordinate = angleDelta / halfSpread;
    float spoke = 0.5 + 0.5 * cos(rayCoordinate * max(uRayShape.x, 1.0) * 3.14159265);
    float sharpness = mix(18.0, 1.8, max(softness, blur));
    float rayPattern = pow(max(spoke, 0.0), sharpness);
    float maximumDistance = max(0.15, length(vec2(frameWidth, frameHeight)) * uRayShape.y / 100.0);
    float lengthFade = 1.0 - smoothstep(maximumDistance * 0.72, maximumDistance, rayDistance);
    float startFade = smoothstep(0.015, 0.12, rayDistance);
    float haze = exp(-rayDistance * rayDistance / max(maximumDistance * maximumDistance * 0.34, 0.01));
    float sourceBloom = exp(-rayDistance * rayDistance / 0.025) * sourceEmission;
    vec3 rayTint = vec3(1.0, 0.34, 0.08);
    if (uRayAnimation.x >= 0.5 && uRayAnimation.x < 1.5) rayTint = vec3(1.0, 0.62, 0.19);
    else if (uRayAnimation.x >= 1.5 && uRayAnimation.x < 2.5) rayTint = vec3(1.0, 0.94, 0.78);
    else if (uRayAnimation.x >= 2.5) rayTint = vec3(0.2, 0.42, 1.0);
    vec3 hotTint = mix(rayTint, vec3(1.0), 0.62);
    float pulse = 0.94 + 0.06 * (0.5 + 0.5 * sin(animationPhase));
    float strength = clamp(uRayShape.w / 100.0 * pulse, 0.0, 1.0);
    float atmosphere = clamp(uRayQuality.z / 100.0, 0.0, 1.0);
    float dust = 0.5 + 0.25 * sin(rayPosition.x * 27.0 + animationPhase * 1.2)
      + 0.25 * sin(rayPosition.y * 19.0 - animationPhase * 0.8);
    float atmosphereModulation = mix(1.0, 0.38 + dust * 0.8, atmosphere);
    vec3 rays = rayTint * (fan * rayPattern * lengthFade * startFade * 0.92
      + fan * haze * 0.2) * sourceEmission * atmosphereModulation;
    rays += hotTint * sourceBloom * 0.78;
    rays *= strength;
    rays = clamp(rays, 0.0, 1.0);
    vec3 rayScreen = vec3(1.0) - (vec3(1.0) - source.rgb) * (vec3(1.0) - rays);
    gl_FragColor = vec4(rayScreen, source.a);
    return;
  }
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
    edgeDistance = 1.0 / min(aspect, 1.0) - normalized.y;
    along = normalized.x;
    alongLength = aspect / min(aspect, 1.0);
  } else if (uLeakPosition < 3.5) {
    edgeDistance = normalized.y;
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
  float travelRange = 1.0;
  float travelCoord = 0.0;
  float travelPerpCoord = 0.0;
  if (uLeakDirection < 0.5) {
    travelRange = aspect / min(aspect, 1.0);
    travelCoord = normalized.x / travelRange;
    travelPerpCoord = normalized.y;
  } else if (uLeakDirection < 1.5) {
    travelRange = aspect / min(aspect, 1.0);
    travelCoord = 1.0 - normalized.x / travelRange;
    travelPerpCoord = normalized.y;
  } else if (uLeakDirection < 2.5) {
    travelRange = 1.0 / min(aspect, 1.0);
    travelCoord = 1.0 - normalized.y / travelRange;
    travelPerpCoord = normalized.x;
  } else {
    travelRange = 1.0 / min(aspect, 1.0);
    travelCoord = normalized.y / travelRange;
    travelPerpCoord = normalized.x;
  }
  float travelPhase = clamp(uLeakPhaseCycles, 0.0, 1.0);
  float travelWave = (sin(travelPerpCoord * 12.0 + phase) * 0.018 +
    sin(travelPerpCoord * 23.0 - phase * 1.7) * 0.008) * movement;
  float travelDistance = (travelCoord - travelPhase - travelWave) * travelRange;
  float travelWidthScale = mix(0.45, 2.4, clamp(uLeakWidth, 0.10, 1.0));
  float travelingBloom = exp(-travelDistance * travelDistance /
    (0.065 * travelWidthScale * travelWidthScale));
  float travelingCore = exp(-travelDistance * travelDistance /
    (0.0065 * travelWidthScale * travelWidthScale));
  float travelFade = smoothstep(0.0, 0.055, travelPhase) *
    (1.0 - smoothstep(0.945, 1.0, travelPhase));
  leakColor += tint * (travelingBloom * 0.46 * travelFade);
  leakColor += warmCore * (travelingCore * 0.82 * travelFade);
  leakColor *= clamp(uLeakIntensity * slowPulse, 0.0, 1.0);
  leakColor = clamp(leakColor, 0.0, 1.0);
  vec3 screenBlend = vec3(1.0) - (vec3(1.0) - source.rgb) * (vec3(1.0) - leakColor);
  gl_FragColor = vec4(screenBlend, source.a);
}
