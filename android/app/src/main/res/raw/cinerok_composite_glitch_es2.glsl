#version 100
precision highp float;
uniform sampler2D uTexSampler;
uniform vec4 uGlitchParams0;
uniform vec4 uGlitchParams1;
uniform vec4 uGlitchParams2;
uniform vec4 uGlitchParams3;
uniform vec4 uGlitchParams4;
uniform vec4 uGlitchParams5;
uniform vec4 uGlitchParams6;
uniform vec4 uGlitchParams7;
uniform vec4 uGlitchParams8;
uniform vec4 uGlitchParams9;
uniform vec4 uGlitchParams10;
uniform vec4 uGlitchParams11;
uniform vec4 uGlitchParams12;
uniform vec4 uGlitchParams13;
#define uResolution uGlitchParams0.xy
#define uMix uGlitchParams0.z
#define uEdgeMode uGlitchParams0.w
#define uCompositeMode uGlitchParams1.x
#define uTimeSeconds uGlitchParams1.y
#define uGlitchIntensity uGlitchParams1.z
#define uEventEnvelope uGlitchParams1.w
#define uEventDirectionX uGlitchParams2.x
#define uEventDirectionY uGlitchParams2.y
#define uEventSeed uGlitchParams2.z
#define uEventIndex uGlitchParams2.w
#define uEventStrength uGlitchParams3.x
#define uSecondaryEnvelope uGlitchParams3.y
#define uTuningVersion uGlitchParams3.z
#define uStrengthProfile uGlitchParams3.w
#define uHorizontalSlice uGlitchParams4.x
#define uSliceDensity uGlitchParams4.y
#define uSliceProbability uGlitchParams4.z
#define uVerticalSlice uGlitchParams4.w
#define uStretchAmount uGlitchParams5.x
#define uStretchDirection uGlitchParams5.y
#define uStretchRegionCount uGlitchParams5.z
#define uStretchAnchor uGlitchParams5.w
#define uStretchSoftness uGlitchParams6.x
#define uBlockSize uGlitchParams6.y
#define uBlockAspect uGlitchParams6.z
#define uBlockProbability uGlitchParams6.w
#define uBlockBehavior uGlitchParams7.x
#define uNoiseAmount uGlitchParams7.y
#define uNoiseStreakAmount uGlitchParams7.z
#define uNoiseColorMode uGlitchParams7.w
#define uScanlineStrength uGlitchParams8.x
#define uScanlineDensity uGlitchParams8.y
#define uScanlineThickness uGlitchParams8.z
#define uScanlineSpeed uGlitchParams8.w
#define uBlurAmount uGlitchParams9.x
#define uBlurQuality uGlitchParams9.y
#define uRgbOffset uGlitchParams9.z
#define uWaveAmount uGlitchParams9.w
#define uWaveFrequency uGlitchParams10.x
#define uQuantization uGlitchParams10.y
#define uDirection uGlitchParams10.z
#define uSpatialJitterAmount uGlitchParams10.w
#define uProceduralOptions uGlitchParams11
#define uProceduralModuleEvents uGlitchParams12
#define uProceduralModuleKeys uGlitchParams13.xyz
#define uMotionX 0.0
#define uMotionY 0.0
#define uRadial 0.0
#define uRedOffset 0.0
#define uBlueOffset 0.0
#define uAspect 1.0
#define uAlgorithmVersion 2.0
#define uPresetVersion 2.0
#define uRadialCenterX 0.5
#define uRadialCenterY 0.5
#define uRadialReference 1.0
#define uFalloff 1.0
#define uMaximumDisplacementRatio 0.04
#define uRedChannelScale vec2(0.0)
#define uGreenChannelScale vec2(0.0)
#define uBlueChannelScale vec2(0.0)
varying vec2 vTexSamplingCoord;

float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
}

float strengthGain() {
  if (uStrengthProfile < 0.5) return 0.5;
  if (uStrengthProfile < 1.5) return 1.0;
  if (uStrengthProfile < 2.5) return 2.0;
  return 4.0;
}

float tunedCoefficient(float base, float ceiling) {
  return min(ceiling, base * strengthGain());
}

float proceduralRect(vec2 uv, vec2 center, vec2 halfSize, float softness) {
  vec2 edge = halfSize - abs(uv - center);
  return smoothstep(-softness, softness, min(edge.x, edge.y));
}

vec3 proceduralColor(float selector) {
  float band = mod(floor(selector * 6.0), 6.0);
  if (band < 1.0) return vec3(0.04, 0.88, 1.0);
  if (band < 2.0) return vec3(1.0, 0.04, 0.62);
  if (band < 3.0) return vec3(0.45, 1.0, 0.08);
  if (band < 4.0) return vec3(1.0, 0.52, 0.04);
  if (band < 5.0) return vec3(0.22, 0.24, 1.0);
  return vec3(0.90, 0.96, 1.0);
}

vec4 overPremultiplied(vec4 front, vec4 back) {
  return front + back * (1.0 - front.a);
}

vec4 cinerokProceduralGlitch(vec2 uv, float timeSeconds, float eventKey,
    float activity, float preset) {
  if (activity <= 0.0001 && (uProceduralModuleEvents.y +
      uProceduralModuleEvents.z + uProceduralModuleEvents.w) <= 0.0001) {
    return vec4(0.0);
  }
  float cyber = 1.0 - step(0.5, abs(preset - 0.0));
  float impact = 1.0 - step(0.5, abs(preset - 4.0));
  float vhs = 1.0 - step(0.5, abs(preset - 2.0));
  float failure = 1.0 - step(0.5, abs(preset - 5.0));
  float profile = max(max(cyber, impact), max(vhs, failure));
  if (profile < 0.5) return vec4(0.0);

  // Warp only generated artwork for the CRT-glass module. Source pixels remain
  // untouched in Graphic Overlay mode; the soft edge falloff avoids hard borders.
  vec2 centered = (uv - 0.5) * vec2(
      uResolution.x / max(min(uResolution.x, uResolution.y), 1.0),
      uResolution.y / max(min(uResolution.x, uResolution.y), 1.0));
  float radius2 = dot(centered, centered);
  vec2 crtUv = centered * (1.0 + min(radius2, 1.0) * 0.075) /
      vec2(uResolution.x / max(min(uResolution.x, uResolution.y), 1.0),
           uResolution.y / max(min(uResolution.x, uResolution.y), 1.0)) + 0.5;
  float frame = floor(max(timeSeconds, 0.0) * 60.0);
  float eventTick = floor(max(timeSeconds, 0.0)
      * (12.0 + 18.0 * cyber + 24.0 * impact));
  float frameKey = eventKey + eventTick * 7.13;
  float eventPulse = clamp(activity, 0.0, 1.0);
  float streakEventKey = uProceduralModuleEvents.x > 0.5
      ? uProceduralModuleKeys.x : eventKey;
  float barsEventKey = uProceduralModuleEvents.x > 0.5
      ? uProceduralModuleKeys.y : eventKey;
  float fragmentsEventKey = uProceduralModuleEvents.x > 0.5
      ? uProceduralModuleKeys.z : eventKey;
  float streakPulse = eventPulse;
  float barsPulse = eventPulse;
  float fragmentsPulse = eventPulse;
  if (uProceduralModuleEvents.x > 0.5) {
    streakPulse = clamp(uProceduralModuleEvents.y * uGlitchIntensity * uMix, 0.0, 1.0);
    barsPulse = clamp(uProceduralModuleEvents.z * uGlitchIntensity * uMix, 0.0, 1.0);
    fragmentsPulse = clamp(uProceduralModuleEvents.w * uGlitchIntensity * uMix, 0.0, 1.0);
  }
  vec4 overlay = vec4(0.0);

  // 1. Horizontal Digital Streak Generator: independently seeded and moving.
  float streakRow = floor(crtUv.y * mix(96.0, 180.0, cyber));
  float streakHash = hash12(vec2(streakRow + streakEventKey + frameKey, floor(frame / 2.0)));
  float streakY = (streakRow + hash12(vec2(streakRow, streakEventKey + 11.0))) /
      mix(96.0, 180.0, cyber);
  float streakThickness = max(1.5 / max(uResolution.y, 1.0),
      mix(0.0010, 0.0065, hash12(vec2(streakRow, streakEventKey + 17.0))));
  float streakStart = fract(hash12(vec2(streakRow, streakEventKey + 23.0))
      + timeSeconds * (0.08 + hash12(vec2(streakRow, streakEventKey + 29.0)) * 0.48)
      * (hash12(vec2(streakRow, streakEventKey + 31.0)) < 0.5 ? -1.0 : 1.0));
  float streakLength = mix(0.06, 0.52,
      hash12(vec2(streakRow, streakEventKey + 37.0)));
  float streakX = fract(crtUv.x - streakStart + 1.0);
  float streakMask = step(0.965 - 0.035 * vhs - 0.055 * impact, streakHash)
      * (1.0 - smoothstep(streakThickness, streakThickness * 2.0,
          abs(crtUv.y - streakY)))
      * step(streakX, streakLength);
  vec3 streakColor = proceduralColor(hash12(vec2(streakRow, streakEventKey + 43.0)));
  float streakAlpha = streakMask * streakPulse * mix(0.72, 0.30, vhs);
  overlay = overPremultiplied(vec4(streakColor * streakAlpha, streakAlpha), overlay);

  // 2. Vertical Signal Bars with per-event color, height, and drift.
  float barId = floor(crtUv.x * 24.0);
  float barKey = hash12(vec2(barId + barsEventKey * 1.31, floor(frame / 3.0)));
  float barCenter = (barId + 0.5 + (barKey - 0.5) * 0.35) / 24.0;
  float barWidth = max(1.25 / max(uResolution.x, 1.0),
      mix(0.0018, 0.012, hash12(vec2(barId, barsEventKey + 51.0))));
  float barHeight = mix(0.12, 0.86, hash12(vec2(barId, barsEventKey + 59.0)));
  float barTop = hash12(vec2(barId, barsEventKey + 61.0)) * (1.0 - barHeight);
  float barMask = step(0.89 - 0.05 * cyber - 0.08 * impact, barKey)
      * proceduralRect(crtUv, vec2(barCenter, barTop + barHeight * 0.5),
          vec2(barWidth, barHeight * 0.5), 0.0005);
  float barSegment = step(0.62, fract(crtUv.y * 18.0 + eventKey * 0.013));
  vec3 barColor = proceduralColor(fract(crtUv.y * 0.81 + barKey));
  float barAlpha = barMask * mix(0.55, 0.22, vhs) * barsPulse;
  overlay = overPremultiplied(vec4(barColor * barAlpha * mix(0.72, 1.0, barSegment),
      barAlpha), overlay);

  // 3. RGB Interference: chromatic channels are generated as light, not sampled
  // from the source frame.
  float rgbPhase = fract(crtUv.y * (18.0 + 12.0 * cyber) + timeSeconds * 1.7
      + hash12(vec2(barsEventKey, 79.0)));
  float rgbBand = 1.0 - smoothstep(0.012, 0.035,
      min(rgbPhase, 1.0 - rgbPhase));
  float rgbGate = step(0.57, hash12(vec2(floor(crtUv.y * 32.0), frameKey + 83.0)));
  vec3 rgbColor = mix(vec3(1.0, 0.03, 0.12), vec3(0.02, 0.78, 1.0),
      step(0.5, fract(crtUv.y * 7.0 + barsEventKey)));
  float rgbAlpha = rgbBand * rgbGate * barsPulse * mix(0.50, 0.19, vhs);
  overlay = overPremultiplied(vec4(rgbColor * rgbAlpha, rgbAlpha), overlay);

  // 4. Digital Graphic Fragments: small localized blocks independent of footage.
  vec2 fragmentGrid = vec2(40.0, 24.0);
  vec2 fragmentId = floor(crtUv * fragmentGrid);
  float fragmentHash = hash12(fragmentId + vec2(frameKey, fragmentsEventKey * 0.37));
  vec2 fragmentCell = (fragmentId + 0.5) / fragmentGrid;
  vec2 fragmentSize = vec2(mix(0.006, 0.040,
      hash12(fragmentId + fragmentsEventKey + 97.0)), mix(0.003, 0.025,
      hash12(fragmentId + fragmentsEventKey + 101.0)));
  float fragmentMask = step(0.982 - 0.05 * cyber - 0.06 * impact, fragmentHash)
      * proceduralRect(crtUv, fragmentCell, fragmentSize, 0.001);
  vec3 fragmentColor = proceduralColor(hash12(fragmentId + fragmentsEventKey + 107.0));
  float fragmentAlpha = fragmentMask * fragmentsPulse * mix(0.86, 0.40, vhs);
  overlay = overPremultiplied(vec4(fragmentColor * fragmentAlpha, fragmentAlpha), overlay);

  // 5. CRT Curvature and Scanline Simulation.
  float scanPhase = fract(crtUv.y * uResolution.y * 0.28 + timeSeconds * 11.0);
  float scanMask = 1.0 - smoothstep(0.04, 0.19, scanPhase);
  float scanAlpha = scanMask * eventPulse * mix(0.14, 0.34, vhs);
  float edgeDistance = min(min(crtUv.x, 1.0 - crtUv.x),
      min(crtUv.y, 1.0 - crtUv.y));
  float curvedEdge = 1.0 - smoothstep(0.015, 0.11, edgeDistance);
  float edgeAlpha = curvedEdge * eventPulse * 0.12;
  overlay = overPremultiplied(vec4(vec3(0.0), edgeAlpha), overlay);
  overlay = overPremultiplied(vec4(vec3(0.0), scanAlpha), overlay);

  // 6. Animated Signal Static: bounded, sub-frame seeded colored grain.
  vec2 staticCell = floor(crtUv * uResolution / 3.0);
  float staticHash = hash12(staticCell + vec2(frame, eventKey + 127.0));
  float staticMask = step(0.988 - 0.012 * failure, staticHash);
  vec3 staticColor = proceduralColor(hash12(staticCell + eventKey + 131.0));
  float staticAlpha = staticMask * eventPulse * mix(0.46, 0.28, vhs);
  overlay = overPremultiplied(vec4(staticColor * staticAlpha, staticAlpha), overlay);

  // 7. Localized Light Smear with soft edges and an independently moving origin.
  float smearId = floor(crtUv.y * 9.0);
  float smearKey = hash12(vec2(smearId, floor(frame / 5.0) + eventKey + 139.0));
  float smearY = (smearId + 0.5 + (smearKey - 0.5) * 0.7) / 9.0;
  float smearHalfHeight = mix(0.003, 0.022, hash12(vec2(smearId, eventKey + 149.0)));
  float smearStart = fract(hash12(vec2(smearId, eventKey + 151.0)) + timeSeconds * 0.11);
  float smearLength = mix(0.10, 0.48, hash12(vec2(smearId, eventKey + 157.0)));
  float smearX = fract(crtUv.x - smearStart + 1.0);
  float smearMask = step(0.91, smearKey)
      * (1.0 - smoothstep(smearHalfHeight, smearHalfHeight * 2.2,
          abs(crtUv.y - smearY))) * step(smearX, smearLength);
  vec3 smearColor = proceduralColor(smearKey);
  float smearAlpha = smearMask * eventPulse * mix(0.55, 0.24, vhs);
  overlay = overPremultiplied(vec4(smearColor * smearAlpha, smearAlpha), overlay);

  // 8. Interference Bands vary in width, position, color, and lifetime.
  float bandId = floor(crtUv.y * 8.0);
  float bandKey = hash12(vec2(bandId, floor(frame / 4.0) + eventKey + 163.0));
  float bandCenter = (bandId + 0.5 + (bandKey - 0.5) * 0.6) / 8.0;
  float bandHeight = mix(0.006, 0.045, hash12(vec2(bandId, eventKey + 167.0)));
  float bandMask = step(0.70, bandKey) * (1.0 - smoothstep(bandHeight,
      bandHeight * 1.8, abs(crtUv.y - bandCenter)));
  vec3 bandColor = proceduralColor(hash12(vec2(bandId, eventKey + 173.0)));
  float bandAlpha = bandMask * eventPulse * mix(0.50, 0.34, vhs);
  overlay = overPremultiplied(vec4(bandColor * bandAlpha, bandAlpha), overlay);

  // 9. Localized Signal Dropout: short opaque-dark slices, never a full-frame flash.
  float dropId = floor(crtUv.y * 22.0);
  float dropKey = hash12(vec2(dropId, floor(frame / 6.0) + eventKey + 179.0));
  float dropStart = hash12(vec2(dropId, eventKey + 181.0));
  float dropLength = mix(0.05, 0.34, hash12(vec2(dropId, eventKey + 191.0)));
  float dropX = fract(crtUv.x - dropStart + 1.0);
  float dropHeight = max(1.5 / max(uResolution.y, 1.0),
      mix(0.002, 0.018, hash12(vec2(dropId, eventKey + 193.0))));
  float dropMask = step(0.965, dropKey) * step(dropX, dropLength)
      * (1.0 - smoothstep(dropHeight, dropHeight * 1.8,
          abs(crtUv.y - (dropId + 0.5) / 22.0)));
  float dropAlpha = dropMask * eventPulse * mix(0.72, 0.50, vhs);
  overlay = overPremultiplied(vec4(vec3(0.0), dropAlpha), overlay);

  // 10. Every module shares the native timeline event key/envelope; the
  // independent per-module hashes give each burst its own size, hue and motion.
  float cappedAlpha = min(overlay.a, 0.88);
  float capScale = cappedAlpha / max(overlay.a, 0.000001);
  overlay.rgb *= capScale * clamp(uProceduralOptions.z, 0.0, 1.0);
  overlay.a = cappedAlpha * clamp(uProceduralOptions.z, 0.0, 1.0);
  return overlay;
}

vec4 blendProcedural(vec4 base, vec4 overlay, float mode) {
  float baseAlpha = clamp(base.a, 0.0, 1.0);
  float overAlpha = clamp(overlay.a, 0.0, 1.0);
  vec3 baseColor = baseAlpha > 0.00001 ? base.rgb / baseAlpha : vec3(0.0);
  vec3 overColor = overAlpha > 0.00001 ? overlay.rgb / overAlpha : vec3(0.0);
  vec3 blendColor = overColor;
  if (mode >= 0.5 && mode < 1.5) {
    blendColor = 1.0 - (1.0 - baseColor) * (1.0 - overColor);
  } else if (mode >= 1.5) {
    blendColor = min(vec3(1.0), baseColor + overColor);
  }
  float outAlpha = overAlpha + baseAlpha * (1.0 - overAlpha);
  vec3 outPremultiplied = (1.0 - overAlpha) * base.rgb
      + (1.0 - baseAlpha) * overlay.rgb
      + baseAlpha * overAlpha * blendColor;
  return vec4(outPremultiplied, outAlpha);
}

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
  float composite = step(0.5, uCompositeMode);
  float event = clamp(uEventEnvelope, 0.0, 1.0) * clamp(uGlitchIntensity, 0.0, 1.0);
  if (uCompositeMode > 0.5 && uTuningVersion >= 3.0) {
    float primaryEvent = clamp(uEventEnvelope * uEventStrength, 0.0, 1.0);
    float secondaryEvent = clamp(uSecondaryEnvelope, 0.0, 1.0);
    event = clamp(max(primaryEvent, secondaryEvent) * clamp(uGlitchIntensity, 0.0, 1.0), 0.0, 1.0);
  }
  float eventKey = uEventSeed + uEventIndex * 17.0;
  float directionRadians = radians(uDirection);
  vec2 glitchDirection = normalize(vec2(cos(directionRadians), sin(directionRadians))
      + vec2(uEventDirectionX, uEventDirectionY) * 0.25);
  if (mixAmount <= 0.0) {
    gl_FragColor = texture2D(uTexSampler, uv);
    return;
  }

  if (composite > 0.5 && event <= 0.00001 &&
      (uProceduralOptions.x < 1.5 || uProceduralOptions.z <= 0.0001)) {
    gl_FragColor = texture2D(uTexSampler, uv);
    return;
  }

  if (composite > 0.5) {
    vec2 pixel = uv * uResolution;
    float sliceCount = max(1.0, uSliceDensity);
    float row = floor(uv.y * sliceCount);
    float rowRandom = hash12(vec2(row + eventKey, floor(uTimeSeconds * 30.0)));
    float rowActive = step(1.0 - clamp(uSliceProbability, 0.0, 1.0), rowRandom);
    float horizontalLimit = uTuningVersion >= 3.0 ? tunedCoefficient(0.05, 0.20) : 0.05;
    float sliceShift = (rowRandom * 2.0 - 1.0) * uHorizontalSlice
        * horizontalLimit * event * rowActive;
    if (uTuningVersion >= 3.0) {
      float fineRow = floor(uv.y * sliceCount * 2.4);
      float fineRandom = hash12(vec2(fineRow + eventKey * 1.31, floor(uTimeSeconds * 37.0)));
      float fineActive = step(1.0 - clamp(uSliceProbability * 0.55, 0.0, 1.0), fineRandom);
      float coarseShift = (rowRandom * 2.0 - 1.0) * 0.68 * rowActive;
      float fineShift = (fineRandom * 2.0 - 1.0) * 0.32 * fineActive;
      sliceShift = (coarseShift + fineShift) * uHorizontalSlice * horizontalLimit * event;
    }
    float column = floor(uv.x * sliceCount * 0.6);
    float columnRandom = hash12(vec2(column + eventKey * 1.7, floor(uTimeSeconds * 24.0)));
    float columnActive = step(1.0 - clamp(uSliceProbability * 0.65, 0.0, 1.0), columnRandom);
    float verticalLimit = uTuningVersion >= 3.0 ? tunedCoefficient(0.035, 0.15) : 0.035;
    float verticalShift = (columnRandom * 2.0 - 1.0) * uVerticalSlice
        * verticalLimit * event * columnActive;
    if (uTuningVersion >= 3.0) {
      float fineColumn = floor(uv.x * sliceCount * 1.8);
      float fineColumnRandom = hash12(vec2(fineColumn + eventKey * 2.11, floor(uTimeSeconds * 19.0)));
      float fineColumnActive = step(1.0 - clamp(uSliceProbability * 0.42, 0.0, 1.0), fineColumnRandom);
      float coarseVertical = (columnRandom * 2.0 - 1.0) * 0.72 * columnActive;
      float fineVertical = (fineColumnRandom * 2.0 - 1.0) * 0.28 * fineColumnActive;
      verticalShift = (coarseVertical + fineVertical) * uVerticalSlice * verticalLimit * event;
    }
    uv += vec2(sliceShift, verticalShift);

    float waveLimit = uTuningVersion >= 3.0 ? tunedCoefficient(0.025, 0.10) : 0.025;
    float wavePhaseOffset = uTuningVersion >= 3.0
        ? hash12(vec2(floor(uTimeSeconds * 2.0), eventKey + 19.0)) * 6.2831853 : 0.0;
    if (uTuningVersion >= 3.0) {
      float directionJitter = hash12(vec2(floor(uTimeSeconds * 0.7), eventKey + 307.0)) - 0.5;
      float dynamicAngle = directionRadians + directionJitter * 0.9;
      glitchDirection = normalize(vec2(cos(dynamicAngle), sin(dynamicAngle))
          + vec2(uEventDirectionX, uEventDirectionY) * 0.25);
    }
    float wave = sin(uv.y * max(1.0, uWaveFrequency) * 6.2831853
        + uTimeSeconds * 4.0 + eventKey + wavePhaseOffset) * uWaveAmount * waveLimit * event;
    uv += vec2(wave, wave * glitchDirection.y * 0.25);

    float stretchCoefficient = uTuningVersion >= 3.0
        ? min(15.0, 5.0 * strengthGain()) : 5.0;
    float stretchFactor = 1.0 + clamp(uStretchAmount, 0.0, 1.0) * stretchCoefficient;
    for (int region = 0; region < 6; region++) {
      float regionIndex = float(region);
      float regionKey = eventKey + regionIndex * 43.0;
      float regionTimeKey = uTuningVersion >= 3.0 ? floor(uTimeSeconds * 1.7) : 0.0;
      vec2 center = vec2(hash12(vec2(regionKey + regionTimeKey, 71.0)), hash12(vec2(regionKey + regionTimeKey, 113.0)));
      vec2 halfSize = vec2(0.06 + hash12(vec2(regionKey, 149.0)) * 0.14,
          0.025 + hash12(vec2(regionKey, 181.0)) * 0.075);
      if (uStretchDirection >= 0.5) halfSize = halfSize.yx;
      vec2 edgeDistance = halfSize - abs(uv - center);
      float regionInterior = min(edgeDistance.x, edgeDistance.y);
      float softness = max(0.001, clamp(uStretchSoftness, 0.0, 0.5));
      float regionMask = smoothstep(0.0, softness, regionInterior)
          * step(regionIndex + 0.5, uStretchRegionCount);
      if (uStretchDirection < 0.5) {
        float anchorX = center.x;
        if (uStretchAnchor >= 0.5 && uStretchAnchor < 1.5) anchorX -= halfSize.x;
        else if (uStretchAnchor >= 1.5) anchorX += halfSize.x;
        float stretchedX = anchorX + (uv.x - anchorX) / stretchFactor;
        uv.x = mix(uv.x, stretchedX, regionMask * event);
      } else {
        float anchorY = center.y;
        if (uStretchAnchor >= 0.5 && uStretchAnchor < 1.5) anchorY -= halfSize.y;
        else if (uStretchAnchor >= 1.5) anchorY += halfSize.y;
        float stretchedY = anchorY + (uv.y - anchorY) / stretchFactor;
        uv.y = mix(uv.y, stretchedY, regionMask * event);
      }
    }

    float referenceScale = min(uResolution.x, uResolution.y) / 1080.0;
    vec2 aspectScale = uBlockAspect < 0.5 ? vec2(1.0)
        : (uBlockAspect < 1.5 ? vec2(1.8, 1.0) : vec2(1.0, 1.8));
    float blockScale = uTuningVersion >= 3.0
        ? mix(0.68, 1.42, hash12(vec2(floor(uTimeSeconds * 1.3), eventKey + 401.0))) : 1.0;
    vec2 blockDimensions = max(vec2(4.0), uBlockSize * blockScale * max(referenceScale, 0.25) * aspectScale);
    vec2 blockGrid = max(uResolution / blockDimensions, vec2(1.0));
    vec2 blockId = floor(uv * blockGrid);
    float blockKey = hash12(blockId + vec2(eventKey, eventKey * 0.37));
    float blockProbability = uTuningVersion >= 3.0
        ? clamp(uBlockProbability * strengthGain(), 0.0, 1.0)
        : clamp(uBlockProbability, 0.0, 1.0);
    float blockActive = step(1.0 - blockProbability, blockKey) * event;
    if (uBlockBehavior < 0.5) {
      vec2 blockOffset = vec2(hash12(blockId + eventKey + 7.0),
          hash12(blockId + eventKey + 29.0)) * 2.0 - 1.0;
      uv += blockOffset * (blockDimensions / max(uResolution, vec2(1.0))) * blockActive;
    } else if (uBlockBehavior < 1.5) {
      vec2 local = fract(uv * blockGrid);
      vec2 blockStep = floor(vec2(hash12(blockId + eventKey + 7.0),
          hash12(blockId + eventKey + 29.0)) * 5.0) - 2.0;
      vec2 sourceBlock = mod(blockId + blockStep + blockGrid, blockGrid);
      uv = mix(uv, (sourceBlock + local) / blockGrid, blockActive);
    }

    vec2 jitterCell = floor(uv * max(blockGrid * 2.0, vec2(1.0)));
    vec2 jitter = vec2(hash12(jitterCell + eventKey + 91.0),
        hash12(jitterCell + eventKey + 137.0)) * 2.0 - 1.0;
    float jitterLimit = uTuningVersion >= 3.0 ? tunedCoefficient(0.003, 0.015) : 0.003;
    uv += jitter * (uSpatialJitterAmount * jitterLimit * event);
    uv = sampleUV(uv);
  }
  if (composite < 0.5 && (uProceduralOptions.x < 0.5 || uProceduralOptions.z <= 0.0001) &&
      ((abs(uMotionX) + abs(uMotionY) + abs(uRadial)) <= 0.000001 ||
       (uRedOffset <= 0.0 && uBlueOffset <= 0.0 &&
        length(uRedChannelScale) <= 0.000001 &&
        length(uGreenChannelScale) <= 0.000001 &&
        length(uBlueChannelScale) <= 0.000001))) {
    gl_FragColor = texture2D(uTexSampler, uv);
    return;
  }

  vec2 direction = vec2(uMotionX, uMotionY);
  if (composite > 0.5) {
    direction = glitchDirection;
  } else if (uRadial > 0.0) {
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
  if (composite > 0.5) {
    float rgbLimit = uTuningVersion >= 3.0 ? tunedCoefficient(0.05, 0.12) : 0.05;
    float rgb = uRgbOffset * rgbLimit * event;
    redUv = sampleUV(uv + direction * rgb);
    greenUv = uv;
    blueUv = sampleUV(uv - direction * rgb);
  } else if (uPresetVersion >= 2.0) {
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
  vec4 processed;
  if (composite > 0.5) {
    float blurLimit = uTuningVersion >= 3.0 ? tunedCoefficient(0.006, 0.025) : 0.006;
    float blur = clamp(uBlurAmount * blurLimit * event, 0.0, 0.025);
    float rgbLimit = uTuningVersion >= 3.0 ? tunedCoefficient(0.05, 0.12) : 0.05;
    float rgb = uRgbOffset * rgbLimit * event;
    vec4 center = vec4(texture2D(uTexSampler, redUv).r,
        texture2D(uTexSampler, greenUv).g, texture2D(uTexSampler, blueUv).b, original.a);
    if (blur > 0.0001) {
      vec4 sum = vec4(0.0);
      float totalWeight = 0.0;
      for (int tap = 0; tap < 7; tap++) {
        float includeTap = 1.0;
        if (uBlurQuality < 0.5 && tap != 0 && tap != 3 && tap != 6) includeTap = 0.0;
        if (uBlurQuality >= 0.5 && uBlurQuality < 1.5
            && tap != 0 && tap != 1 && tap != 3 && tap != 5 && tap != 6) includeTap = 0.0;
        float tapWeight = tap == 3 ? 10.0 : ((tap == 1 || tap == 5) ? 4.0 : 1.0);
        if (uBlurQuality < 0.5) tapWeight = tap == 3 ? 2.0 : 1.0;
        else if (uBlurQuality < 1.5 && (tap == 1 || tap == 5)) tapWeight = 4.0;
        float position = (float(tap) / 6.0 - 0.5) * 2.0;
        vec2 tapUv = sampleUV(uv + direction * blur * position);
        if (includeTap > 0.5) {
          vec4 tapColor = vec4(
              texture2D(uTexSampler, sampleUV(tapUv + direction * rgb)).r,
              texture2D(uTexSampler, tapUv).g,
              texture2D(uTexSampler, sampleUV(tapUv - direction * rgb)).b,
              original.a
          );
          sum += tapColor * tapWeight;
          totalWeight += tapWeight;
        }
      }
      center = sum / max(totalWeight, 0.0001);
    }
    vec2 postUV = vTexSamplingCoord;
    float linePhase = fract(postUV.y * uScanlineDensity + uTimeSeconds * uScanlineSpeed);
    float line = 1.0 - step(clamp(uScanlineThickness, 0.01, 0.5), linePhase);
    float scanlineCoefficient = uTuningVersion >= 3.0
        ? min(0.50, 0.16 * strengthGain()) : 0.16;
    center.rgb *= 1.0 - line * clamp(uScanlineStrength, 0.0, 1.0) * scanlineCoefficient * event;
    vec2 noiseCell = floor(postUV * uResolution * 0.35)
        + vec2(eventKey, floor(uTimeSeconds * 30.0));
    float noiseLimit = uTuningVersion >= 3.0 ? tunedCoefficient(0.12, 0.30) : 0.12;
    float noiseAmount = clamp(uNoiseAmount, 0.0, 1.0) * noiseLimit * event;
    float monoNoise = (hash12(noiseCell) - 0.5) * noiseAmount;
    vec3 colorNoise = uNoiseColorMode < 0.5 ? vec3(monoNoise)
        : (vec3(hash12(noiseCell + 17.0), hash12(noiseCell + 43.0),
            hash12(noiseCell + 89.0)) - 0.5) * noiseAmount;
    float streakRow = floor(postUV.y * uResolution.y / 3.0);
    float streakKey = hash12(vec2(streakRow + eventKey * 2.7, floor(uTimeSeconds * 18.0)));
    float streakStart = hash12(vec2(streakRow, eventKey + 211.0));
    float streakLength = 0.03 + hash12(vec2(streakRow, eventKey + 239.0)) * 0.4;
    float streakMask = step(0.94, streakKey) * step(streakStart, postUV.x)
        * step(postUV.x, streakStart + streakLength);
    float streakStrength = uTuningVersion >= 3.0 ? 0.56 : 0.42;
    float streakNoise = (hash12(vec2(streakRow, eventKey + 271.0)) - 0.5)
        * clamp(uNoiseStreakAmount * (uTuningVersion >= 3.0 ? strengthGain() : 1.0), 0.0, 1.0)
        * streakStrength * streakMask * event;
    vec2 corruptionAspect = uBlockAspect < 0.5 ? vec2(1.0)
        : (uBlockAspect < 1.5 ? vec2(1.8, 1.0) : vec2(1.0, 1.8));
    float corruptionScale = min(uResolution.x, uResolution.y) / 1080.0;
    vec2 corruptionSize = max(vec2(4.0), uBlockSize * max(corruptionScale, 0.25) * corruptionAspect);
    vec2 corruptionGrid = max(uResolution / corruptionSize, vec2(1.0));
    vec2 corruptionId = floor(postUV * corruptionGrid);
    float corruptionKey = hash12(corruptionId + vec2(eventKey, eventKey * 0.37));
    float corruptionActive = step(1.0 - blockProbability, corruptionKey) * event;
    float blockCorruption = uBlockBehavior >= 1.5
        ? corruptionActive * (hash12(corruptionId + eventKey + 53.0) * 2.0 - 1.0)
        : 0.0;
    float corruptionStrength = uTuningVersion >= 3.0
        ? min(0.75, 0.22 * strengthGain()) : 0.22;
    center.rgb = clamp(center.rgb + colorNoise + vec3(streakNoise)
        + vec3(blockCorruption * corruptionStrength), 0.0, 1.0);
    float quantizeGain = uTuningVersion >= 3.0 ? strengthGain() : 1.0;
    float quantizeAmount = clamp(uQuantization * quantizeGain, 0.0, 1.0) * event;
    if (quantizeAmount > 0.0001) {
      float levels = mix(256.0, 8.0, quantizeAmount);
      center.rgb = floor(center.rgb * levels + 0.5) / levels;
    }
    processed = center;
  } else {
    float red = texture2D(uTexSampler, redUv).r;
    float green = texture2D(uTexSampler, greenUv).g;
    float blue = texture2D(uTexSampler, blueUv).b;
    processed = vec4(red, green, blue, original.a);
  }
  vec4 sourceFrame = texture2D(uTexSampler, vTexSamplingCoord);
  vec4 baseFrame = mix(sourceFrame, processed, mixAmount);
  if (uTuningVersion >= 4.0 && uProceduralOptions.x > 0.5 && uProceduralOptions.z > 0.0001) {
    // V5 applies Mix to generated graphics as well as source distortion.
    // Keep the V4 path unchanged for saved-project visual compatibility.
    float proceduralActivity = clamp(event, 0.0, 1.0);
    if (uTuningVersion >= 5.0) proceduralActivity *= mixAmount;
    vec4 graphics = cinerokProceduralGlitch(
        vTexSamplingCoord, uTimeSeconds, eventKey, proceduralActivity,
        uProceduralOptions.w);
    baseFrame = blendProcedural(baseFrame, graphics, uProceduralOptions.y);
  }
  gl_FragColor = baseFrame;
}
