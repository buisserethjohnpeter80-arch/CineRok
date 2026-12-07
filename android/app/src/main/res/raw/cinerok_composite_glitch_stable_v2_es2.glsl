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
uniform float uCompositeMode;
uniform float uTimeSeconds;
uniform float uGlitchIntensity;
uniform float uEventEnvelope;
uniform float uEventDirectionX;
uniform float uEventDirectionY;
uniform float uEventSeed;
uniform float uEventIndex;
uniform float uHorizontalSlice;
uniform float uSliceDensity;
uniform float uSliceProbability;
uniform float uVerticalSlice;
uniform float uStretchAmount;
uniform float uStretchDirection;
uniform float uStretchRegionCount;
uniform float uStretchAnchor;
uniform float uStretchSoftness;
uniform float uBlockSize;
uniform float uBlockAspect;
uniform float uBlockProbability;
uniform float uBlockBehavior;
uniform float uNoiseAmount;
uniform float uNoiseStreakAmount;
uniform float uNoiseColorMode;
uniform float uScanlineStrength;
uniform float uScanlineDensity;
uniform float uScanlineThickness;
uniform float uScanlineSpeed;
uniform float uBlurAmount;
uniform float uBlurQuality;
uniform float uRgbOffset;
uniform float uWaveAmount;
uniform float uWaveFrequency;
uniform float uQuantization;
uniform float uDirection;
uniform float uSpatialJitterAmount;
varying vec2 vTexSamplingCoord;

float hash12(vec2 p) {
  vec3 p3 = fract(vec3(p.xyx) * 0.1031);
  p3 += dot(p3, p3.yzx + 33.33);
  return fract((p3.x + p3.y) * p3.z);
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
  float eventKey = uEventSeed + uEventIndex * 17.0;
  float directionRadians = radians(uDirection);
  vec2 glitchDirection = normalize(vec2(cos(directionRadians), sin(directionRadians))
      + vec2(uEventDirectionX, uEventDirectionY) * 0.25);
  if (composite > 0.5 && (mixAmount <= 0.0 || event <= 0.00001)) {
    gl_FragColor = texture2D(uTexSampler, uv);
    return;
  }

  if (composite > 0.5) {
    vec2 pixel = uv * uResolution;
    float sliceCount = max(1.0, uSliceDensity);
    float row = floor(uv.y * sliceCount);
    float rowRandom = hash12(vec2(row + eventKey, floor(uTimeSeconds * 30.0)));
    float rowActive = step(1.0 - clamp(uSliceProbability, 0.0, 1.0), rowRandom);
    float sliceShift = (rowRandom * 2.0 - 1.0) * uHorizontalSlice
        * 0.05 * event * rowActive;
    float column = floor(uv.x * sliceCount * 0.6);
    float columnRandom = hash12(vec2(column + eventKey * 1.7, floor(uTimeSeconds * 24.0)));
    float columnActive = step(1.0 - clamp(uSliceProbability * 0.65, 0.0, 1.0), columnRandom);
    float verticalShift = (columnRandom * 2.0 - 1.0) * uVerticalSlice
        * 0.035 * event * columnActive;
    // Stable V2 keeps its legacy X/Y axes unless Kotlin explicitly enables
    // directional slices for Cyber Glitch or Glitch Impact. The shared
    // direction also incorporates the deterministic per-event variation.
    if (abs(uMotionX) > 0.5) {
      vec2 perpendicularDirection = vec2(-glitchDirection.y, glitchDirection.x);
      uv += glitchDirection * sliceShift + perpendicularDirection * verticalShift;
    } else {
      uv += vec2(sliceShift, verticalShift);
    }

    float wave = sin(uv.y * max(1.0, uWaveFrequency) * 6.2831853
        + uTimeSeconds * 4.0 + eventKey) * uWaveAmount * 0.025 * event;
    uv += vec2(wave, wave * glitchDirection.y * 0.25);

    // V2 keeps its original result at strength 1. Enhanced profiles can send
    // up to 2.8, yielding a bounded 15x pixel stretch without invalid UVs.
    float stretchFactor = 1.0 + clamp(uStretchAmount, 0.0, 2.8) * 5.0;
    for (int region = 0; region < 6; region++) {
      float regionIndex = float(region);
      float regionKey = eventKey + regionIndex * 43.0;
      vec2 center = vec2(hash12(vec2(regionKey, 71.0)), hash12(vec2(regionKey, 113.0)));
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
    vec2 blockDimensions = max(vec2(4.0), uBlockSize * max(referenceScale, 0.25) * aspectScale);
    vec2 blockGrid = max(uResolution / blockDimensions, vec2(1.0));
    vec2 blockId = floor(uv * blockGrid);
    float blockKey = hash12(blockId + vec2(eventKey, eventKey * 0.37));
    float blockActive = step(1.0 - clamp(uBlockProbability, 0.0, 1.0), blockKey) * event;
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
    uv += jitter * (uSpatialJitterAmount * 0.003 * event);
    uv = sampleUV(uv);
  }
  if (mixAmount <= 0.0 || (composite < 0.5 &&
      ((abs(uMotionX) + abs(uMotionY) + abs(uRadial)) <= 0.000001) ||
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
    float rgb = uRgbOffset * 0.05 * uGlitchIntensity * uEventEnvelope;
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
    float blur = clamp(uBlurAmount * 0.006 * event, 0.0, 0.025);
    float rgb = uRgbOffset * 0.05 * uGlitchIntensity * uEventEnvelope;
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
    center.rgb *= 1.0 - line * clamp(uScanlineStrength, 0.0, 1.0) * 0.16 * event;
    vec2 noiseCell = floor(postUV * uResolution * 0.35)
        + vec2(eventKey, floor(uTimeSeconds * 30.0));
    float noiseAmount = clamp(uNoiseAmount, 0.0, 2.0) * 0.12 * event;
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
    float streakNoise = (hash12(vec2(streakRow, eventKey + 271.0)) - 0.5)
        * clamp(uNoiseStreakAmount, 0.0, 2.0) * 0.42 * streakMask * event;
    vec2 corruptionAspect = uBlockAspect < 0.5 ? vec2(1.0)
        : (uBlockAspect < 1.5 ? vec2(1.8, 1.0) : vec2(1.0, 1.8));
    float corruptionScale = min(uResolution.x, uResolution.y) / 1080.0;
    vec2 corruptionSize = max(vec2(4.0), uBlockSize * max(corruptionScale, 0.25) * corruptionAspect);
    vec2 corruptionGrid = max(uResolution / corruptionSize, vec2(1.0));
    vec2 corruptionId = floor(postUV * corruptionGrid);
    float corruptionKey = hash12(corruptionId + vec2(eventKey, eventKey * 0.37));
    float corruptionActive = step(1.0 - clamp(uBlockProbability, 0.0, 1.0), corruptionKey) * event;
    float blockCorruption = uBlockBehavior >= 1.5
        ? corruptionActive * (hash12(corruptionId + eventKey + 53.0) * 2.0 - 1.0)
        : 0.0;
    center.rgb = clamp(center.rgb + colorNoise + vec3(streakNoise)
        + vec3(blockCorruption * 0.22), 0.0, 1.0);
    float quantizeAmount = clamp(uQuantization, 0.0, 1.0) * event;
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
  gl_FragColor = mix(texture2D(uTexSampler, vTexSamplingCoord), processed, mixAmount);
}
