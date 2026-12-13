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
  if (uPreset > 2.5) {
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
  float travelingBloom = exp(-travelDistance * travelDistance / 0.065);
  float travelingCore = exp(-travelDistance * travelDistance / 0.0065);
  float travelFade = smoothstep(0.0, 0.055, travelPhase) *
    (1.0 - smoothstep(0.945, 1.0, travelPhase));
  leakColor += tint * (travelingBloom * 0.46 * travelFade);
  leakColor += warmCore * (travelingCore * 0.82 * travelFade);
  leakColor *= clamp(uLeakIntensity * slowPulse, 0.0, 1.0);
  leakColor = clamp(leakColor, 0.0, 1.0);
  vec3 screenBlend = vec3(1.0) - (vec3(1.0) - source.rgb) * (vec3(1.0) - leakColor);
  gl_FragColor = vec4(screenBlend, source.a);
}
