#version 100
precision highp float;
uniform sampler2D uTexSampler;
uniform vec2 uResolution;
uniform float uTimeSeconds;
uniform float uMix;
uniform float uIntensity;
uniform float uStreakAmount;
uniform float uStreakDensity;
uniform float uStreakLength;
uniform float uStreakThickness;
uniform float uStreakLifetime;
uniform float uStreakGlow;
uniform float uDirection;
uniform float uDirectionVariation;
uniform float uSpeed;
uniform float uPalette;
uniform float uBlendMode;
uniform float uAnimationMode;
uniform float uSeed;
uniform float uEventEnvelope;
uniform float uEventSeed;
uniform float uEventIndex;
uniform float uEventStrength;
varying vec2 vTexSamplingCoord;

float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

float capsuleDistance(vec2 p, vec2 a, vec2 b, out float projection) {
  vec2 pa = p - a;
  vec2 ba = b - a;
  float denominator = max(dot(ba, ba), 0.000001);
  projection = clamp(dot(pa, ba) / denominator, 0.0, 1.0);
  return length(pa - ba * projection);
}

vec3 streakPalette(float selector) {
  float band = mod(floor(selector * 6.0), 6.0);
  vec3 neon = band < 1.0 ? vec3(0.04, 0.90, 1.0)
      : band < 2.0 ? vec3(1.0, 0.06, 0.58)
      : band < 3.0 ? vec3(0.48, 0.20, 1.0)
      : band < 4.0 ? vec3(0.10, 0.34, 1.0)
      : band < 5.0 ? vec3(1.0, 0.38, 0.08)
      : vec3(1.0, 0.95, 0.82);
  vec3 cool = band < 2.0 ? vec3(0.02, 0.88, 1.0)
      : band < 4.0 ? vec3(0.18, 0.34, 1.0)
      : vec3(0.62, 0.90, 1.0);
  vec3 warm = band < 2.0 ? vec3(1.0, 0.24, 0.04)
      : band < 4.0 ? vec3(1.0, 0.58, 0.12)
      : vec3(1.0, 0.90, 0.50);
  vec3 mono = band < 4.0 ? vec3(0.62, 0.72, 0.80) : vec3(1.0);
  if (uPalette < 0.5) return neon;
  if (uPalette < 1.5) return cool;
  if (uPalette < 2.5) return warm;
  return mono;
}

vec3 blendColor(vec3 base, vec3 light, float mode) {
  if (mode < 0.5) return light;
  if (mode < 1.5) return 1.0 - (1.0 - base) * (1.0 - light);
  return min(base + light, vec3(1.0));
}

void main() {
  vec4 base = texture2D(uTexSampler, vTexSamplingCoord);
  float density = clamp(floor(uStreakDensity + 0.5), 0.0, 4.0);
  float amount = clamp(uStreakAmount, 0.0, 1.0)
      * clamp(uIntensity, 0.0, 1.0) * clamp(uMix, 0.0, 1.0);
  if (density < 0.5 || amount <= 0.00001) {
    gl_FragColor = base;
    return;
  }

  vec2 resolution = max(uResolution, vec2(1.0));
  vec2 pixel = vTexSamplingCoord * resolution;
  float lifetime = clamp(uStreakLifetime, 0.08, 0.90);
  float eventEnvelope = uSpeed <= 0.0001 ? 1.0 : clamp(uEventEnvelope, 0.0, 1.0);
  float animationGate = uAnimationMode < 0.5
      ? max(0.28, eventEnvelope)
      : eventEnvelope;
  float baseAngle = radians(mod(uDirection, 360.0));
  float variation = clamp(uDirectionVariation, 0.0, 1.0) * 0.78539816339;
  float referenceScale = min(resolution.x, resolution.y) / 1080.0;
  float feather = max(0.55, referenceScale * 0.75);
  float lengthPixels = clamp(uStreakLength, 0.03, 0.65) * resolution.x;
  float velocity = mix(0.2, 2.0, clamp(uSpeed, 0.0, 1.0));
  vec3 generatedLight = vec3(0.0);

  // Fixed GLES2 workload: four independently seeded analytical streaks.
  for (int streakId = 0; streakId < 4; streakId++) {
    if (float(streakId) < density) {
      float id = float(streakId);
      float idLifetime = clamp(lifetime * mix(0.72, 1.28,
          hash12(vec2(uSeed + id * 47.0, 7.0))), 0.08, 0.90);
      float motionTime = uSpeed <= 0.0001 ? idLifetime * 0.5 : max(uTimeSeconds, 0.0);
      float lifecycle = uSpeed <= 0.0001 ? 0.0 : floor(motionTime / idLifetime);
      float age = uSpeed <= 0.0001 ? idLifetime * 0.5 : mod(motionTime, idLifetime);
      float age01 = clamp(age / idLifetime, 0.0, 1.0);
      float attack = smoothstep(0.0, max(0.008, idLifetime * 0.12), age);
      float release = 1.0 - smoothstep(idLifetime * 0.76, idLifetime, age);
      float lifeEnvelope = attack * release;
      float eventStrength = uSpeed <= 0.0001 ? 1.0 : clamp(uEventStrength, 0.0, 2.0);
      float streakEnvelope = lifeEnvelope * animationGate * eventStrength;
      float eventSalt = uAnimationMode < 0.5 ? 0.0
          : uEventSeed * 0.013 + uEventIndex * 19.0;
      float propertySeed = uSeed + eventSalt + lifecycle * 131.0 + id * 47.0;
      float angleJitter = (hash12(vec2(propertySeed, 37.0)) - 0.5) * 2.0 * variation;
      float angle = baseAngle + angleJitter;
      vec2 direction = vec2(cos(angle), sin(angle));
      float directionSign = hash12(vec2(propertySeed, 41.0)) < 0.5 ? -1.0 : 1.0;
      vec2 velocityDirection = direction * directionSign;
      vec2 perpendicular = vec2(-velocityDirection.y, velocityDirection.x);
      float length = lengthPixels * mix(0.55, 1.0,
          hash12(vec2(propertySeed, 53.0)));
      float streakVelocity = velocity * mix(0.60, 1.40,
          hash12(vec2(propertySeed, 59.0)));
      vec2 center;
      if (uSpeed <= 0.0001) {
        center = vec2(hash12(vec2(propertySeed, 11.0)) * resolution.x,
            hash12(vec2(propertySeed, 23.0)) * resolution.y);
      } else {
        float halfAlong = 0.5 * (abs(velocityDirection.x) * resolution.x
            + abs(velocityDirection.y) * resolution.y);
        float crossHalf = 0.5 * (abs(perpendicular.x) * resolution.x
            + abs(perpendicular.y) * resolution.y);
        float across = (hash12(vec2(propertySeed, 29.0)) * 2.0 - 1.0) * crossHalf;
        float spawnBeyond = length * mix(0.25, 1.10,
            hash12(vec2(propertySeed, 31.0)));
        vec2 start = 0.5 * resolution - velocityDirection * (halfAlong + spawnBeyond)
            + perpendicular * across;
        float travel = streakVelocity * resolution.x * age;
        center = start + velocityDirection * travel;
      }
      vec2 a = center - velocityDirection * length * age01 * 0.20;
      vec2 b = a + velocityDirection * length;
      float projection = 0.0;
      float distanceToLine = capsuleDistance(pixel, a, b, projection);
      float thickness = uStreakThickness * mix(0.65, 1.35,
          hash12(vec2(propertySeed, 43.0)));
      float radius = max(0.5, thickness * max(referenceScale, 0.25) * 0.5);
      float core = 1.0 - smoothstep(radius, radius + feather, distanceToLine);
      float edgeDistance = max(distanceToLine - radius, 0.0);
      float glow = clamp(uStreakGlow * mix(0.65, 1.35,
          hash12(vec2(propertySeed, 47.0))), 0.0, 1.0);
      float sigma = max(1.0, referenceScale * (2.0 + glow * 5.0));
      float innerSigma = max(0.8, sigma * 0.35);
      float innerRatio = edgeDistance / innerSigma;
      float outerRatio = edgeDistance / sigma;
      float innerGlow = exp(-0.5 * innerRatio * innerRatio);
      float outerGlow = exp(-0.5 * outerRatio * outerRatio);
      float tail = mix(0.18, 1.0, smoothstep(0.0, 1.0, projection));
      float variationStrength = mix(0.58, 1.0, hash12(vec2(propertySeed, 67.0)));
      float brightness = streakEnvelope * variationStrength * tail;
      vec3 color = streakPalette(hash12(vec2(propertySeed, 79.0)));
      generatedLight += color * (core + innerGlow * 0.45 + outerGlow * 0.18) * brightness;
    }
  }

  float overlayAlpha = clamp(max(max(generatedLight.r, generatedLight.g), generatedLight.b)
      * amount, 0.0, 0.92);
  if (overlayAlpha <= 0.00001) {
    gl_FragColor = base;
    return;
  }
  vec3 light = clamp(generatedLight, 0.0, 1.0);
  float baseAlpha = clamp(base.a, 0.0, 1.0);
  vec3 baseStraight = base.rgb / max(baseAlpha, 0.00001);
  vec3 mixed = blendColor(baseStraight, light, uBlendMode);
  float outAlpha = overlayAlpha + baseAlpha * (1.0 - overlayAlpha);
  // Porter-Duff source-over with the selected blend function at the overlap.
  // This keeps generated RGB correctly premultiplied when the input is transparent.
  vec3 outPremultiplied =
      base.rgb * (1.0 - overlayAlpha)
      + light * overlayAlpha * (1.0 - baseAlpha)
      + mixed * overlayAlpha * baseAlpha;
  gl_FragColor = vec4(outPremultiplied, outAlpha);
}
