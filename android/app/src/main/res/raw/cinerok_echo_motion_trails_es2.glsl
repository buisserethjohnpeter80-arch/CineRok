#version 100
#ifdef GL_FRAGMENT_PRECISION_HIGH
precision highp float;
#else
precision mediump float;
#endif

uniform sampler2D uTexSampler;
uniform sampler2D uCopyOverrideSampler;
uniform sampler2D uEchoSampler0;
uniform sampler2D uEchoSampler1;
uniform sampler2D uEchoSampler2;
uniform sampler2D uEchoSampler3;
uniform sampler2D uEchoSampler4;
uniform float uEchoValid0;
uniform float uEchoValid1;
uniform float uEchoValid2;
uniform float uEchoValid3;
uniform float uEchoValid4;
uniform float uEchoCount;
uniform float uStartingIntensity;
uniform float uDecay;
uniform float uBlendMode;
uniform float uEchoStyle;
uniform float uLeftEnabled;
uniform float uRightEnabled;
uniform float uLeftCopies;
uniform float uRightCopies;
uniform float uSpacingX;
uniform float uSpacingY;
uniform float uStartOpacity;
uniform float uOpacityDecay;
uniform float uScaleDecay;
uniform float uRotationStep;
uniform vec2 uDirection;
uniform float uSymmetry;
uniform float uShowOriginal;
uniform float uFrameAspect;
uniform float uAlgorithmVersion;
uniform float uRgbOffset;
uniform float uSpiralRotation;
uniform float uSpiralSpread;
uniform float uTrailBlur;
uniform float uLiquidFlow;
uniform float uHalftoneSize;
uniform float uPosterizeLevels;
uniform float uMotionIsolation;
uniform float uFadeCurve;
uniform float uMaskType;
uniform vec4 uMaskBounds;
uniform float uMaskFeather;
uniform float uMaskAspect;
uniform vec4 uEchoTransform0;
uniform vec4 uEchoTransform1;
uniform vec4 uEchoTransform2;
uniform vec4 uEchoTransform3;
uniform vec4 uEchoTransform4;
uniform vec4 uEchoShape0;
uniform vec4 uEchoShape1;
uniform vec4 uEchoShape2;
uniform vec4 uEchoShape3;
uniform vec4 uEchoShape4;
uniform float uEchoBasePhase;
uniform float uMix;
varying vec2 vTexSamplingCoord;

vec3 popArt(vec3 source, vec2 pixelPosition) {
  float luminance = clamp(dot(source, vec3(0.299, 0.587, 0.114)), 0.0, 1.0);
  float levels = clamp(uPosterizeLevels, 2.0, 8.0);
  float stepped = floor(luminance * (levels - 1.0) + 0.5) / (levels - 1.0);
  vec3 ink;
  if (stepped < 0.25) {
    ink = vec3(0.025, 0.035, 0.16);
  } else if (stepped < 0.5) {
    ink = vec3(0.02, 0.62, 0.78);
  } else if (stepped < 0.75) {
    ink = vec3(0.88, 0.035, 0.28);
  } else {
    ink = vec3(1.0, 0.86, 0.12);
  }
  float cellSize = max(uHalftoneSize, 3.0);
  vec2 cell = fract(pixelPosition / cellSize) - 0.5;
  float dotRadius = (1.0 - clamp(luminance, 0.0, 1.0)) * 0.48;
  float dotInk = 1.0 - smoothstep(dotRadius - 0.035, dotRadius + 0.035, length(cell));
  return mix(ink, vec3(0.025, 0.02, 0.08), dotInk * 0.82);
}

float motionVisibility(vec3 current, vec3 previous) {
  float currentLuma = max(dot(current, vec3(0.299, 0.587, 0.114)), 0.04);
  float previousLuma = max(dot(previous, vec3(0.299, 0.587, 0.114)), 0.04);
  vec3 currentChroma = current / currentLuma;
  vec3 previousChroma = previous / previousLuma;
  float chromaChange = max(
      max(abs(currentChroma.r - previousChroma.r),
          abs(currentChroma.g - previousChroma.g)),
      abs(currentChroma.b - previousChroma.b)
  );
  float relativeLumaChange = abs(currentLuma - previousLuma)
      / max(currentLuma, previousLuma);
  // Chroma carries most of the motion signal. The smaller luminance term
  // keeps grayscale motion visible while reducing exposure flicker response.
  float motionSignal = max(chromaChange * 0.18, relativeLumaChange * 0.24);
  return smoothstep(0.055, 0.24, motionSignal);
}

vec3 styleEcho(vec3 source, float echoIndex, float cyclePhase) {
  if (uAlgorithmVersion < 1.5) return source;

  float luminance = dot(source, vec3(0.299, 0.587, 0.114));
  if (uEchoStyle < 0.5) return vec3(luminance);

  if (uEchoStyle < 1.5) {
    if (uAlgorithmVersion < 2.5) {
      if (echoIndex < 0.5) return luminance * vec3(1.0, 0.12, 0.05);
      if (echoIndex < 1.5) return luminance * vec3(0.12, 1.0, 0.18);
      if (echoIndex < 2.5) return luminance * vec3(0.08, 0.28, 1.0);
      if (echoIndex < 3.5) return luminance * vec3(1.0, 0.08, 0.72);
      return luminance * vec3(0.08, 0.88, 1.0);
    }
    // Keep each trail strongly chromatic and compress its peak brightness so
    // overlapping RGB copies do not wash into pale highlights.
    float rgbPulse = uAlgorithmVersion >= 4.0
        ? 0.78 + 0.22 * (0.5 + 0.5 * cos(cyclePhase))
        : 1.0;
    float rgbLevel = min(luminance * 0.86 * rgbPulse, 0.86);
    if (echoIndex < 0.5) return rgbLevel * vec3(1.0, 0.015, 0.006);
    if (echoIndex < 1.5) return rgbLevel * vec3(0.012, 1.0, 0.018);
    if (echoIndex < 2.5) return rgbLevel * vec3(0.008, 0.035, 1.0);
    if (echoIndex < 3.5) return rgbLevel * vec3(1.0, 0.008, 0.68);
    return rgbLevel * vec3(0.006, 0.78, 1.0);
  }
  if (uEchoStyle < 2.5) {
    return mix(source, luminance * vec3(0.55, 0.78, 1.0), 0.42);
  }
  if (uAlgorithmVersion >= 4.0 && uEchoStyle >= 3.5 && uEchoStyle < 4.5) {
    return mix(source, luminance * vec3(0.82, 0.9, 1.0), 0.18);
  }
  if (uAlgorithmVersion >= 4.0 && uEchoStyle >= 4.5) {
    return mix(source, luminance * vec3(0.5, 0.82, 0.9), 0.16);
  }
  // Extreme Echo keeps source color; its stronger trail comes from the
  // preset's denser, brighter, screen-blended temporal samples.
  return source;
}

vec2 transformEchoUvLegacy(vec2 uv, float echoIndex) {
  if (uAlgorithmVersion < 2.5 || uEchoStyle < 1.5 || uEchoStyle >= 2.5) {
    return uv;
  }

  float age = echoIndex + 1.0;
  float angle = radians(uSpiralRotation * age);
  float scale = 1.0 + clamp(uSpiralSpread, 0.0, 8.0) * 0.01 * age;
  vec2 centered = (uv - vec2(0.5)) / scale;
  float cosine = cos(angle);
  float sine = sin(angle);
  vec2 source = vec2(
      cosine * centered.x + sine * centered.y,
      -sine * centered.x + cosine * centered.y
  );
  return clamp(source + vec2(0.5), vec2(0.0), vec2(1.0));
}

float echoPhase(float echoIndex) {
  return fract(uEchoBasePhase + echoIndex * 0.173) * 6.28318530718;
}

float trailFadeWeight(float echoIndex, float count, float decay) {
  if (echoIndex < 0.5) return 1.0;
  if (uAlgorithmVersion < 7.0) return pow(decay, echoIndex);
  float age = echoIndex / max(count - 1.0, 1.0);
  float fadeProgress = age;
  if (uFadeCurve > 0.5 && uFadeCurve < 1.5) {
    fadeProgress = smoothstep(0.0, 1.0, age);
  } else if (uFadeCurve >= 1.5) {
    fadeProgress = sqrt(age);
  }
  return 1.0 - fadeProgress * (1.0 - decay);
}

float effectMaskCoverage(vec2 uv) {
  if (uMaskType < 0.5 || uAlgorithmVersion < 10.0) return 1.0;
  vec2 delta = uv - uMaskBounds.xy;
  float distanceFromCenter;
  if (uMaskType < 1.5) {
    distanceFromCenter = length(vec2(delta.x, delta.y / max(uMaskAspect, 0.0001)))
        / max(uMaskBounds.z, 0.0001);
  } else if (uMaskType < 2.5) {
    distanceFromCenter = length(delta / max(uMaskBounds.zw, vec2(0.0001)));
  } else {
    distanceFromCenter = max(
        abs(delta.x) / max(uMaskBounds.z, 0.0001),
        abs(delta.y) / max(uMaskBounds.w, 0.0001)
    );
  }
  float feather = clamp(uMaskFeather, 0.0, 0.5);
  if (feather <= 0.0001) return 1.0 - step(1.0, distanceFromCenter);
  return 1.0 - smoothstep(1.0 - feather, 1.0 + feather, distanceFromCenter);
}

vec3 transformEchoUvV4(
    vec2 uv,
    float echoIndex,
    float count,
    vec4 echoTransform,
    vec4 echoShape,
    float phase
) {
  float age = clamp((echoIndex + 1.0) / max(count, 1.0), 0.0, 1.0);
  vec2 centered = uv - vec2(0.5) - echoTransform.xy;
  vec2 rotated = vec2(
      echoTransform.z * centered.x + echoTransform.w * centered.y,
      -echoTransform.w * centered.x + echoTransform.z * centered.y
  );
  vec2 sourceUv = rotated * echoShape.x + vec2(0.5);

  if (uEchoStyle > 4.5 && uLiquidFlow > 0.0001) {
    float flow = clamp(uLiquidFlow, 0.0, 1.0) * age * 0.014;
    sourceUv.x += sin(uv.y * 18.8496 + phase) * flow;
    sourceUv.y += cos(uv.x * 12.5664 - phase * 0.8) * flow * 0.7;
  }
  float coverageX = smoothstep(-0.006, 0.0, sourceUv.x)
      * (1.0 - smoothstep(1.0, 1.006, sourceUv.x));
  float coverageY = smoothstep(-0.006, 0.0, sourceUv.y)
      * (1.0 - smoothstep(1.0, 1.006, sourceUv.y));
  return vec3(clamp(sourceUv, vec2(0.0), vec2(1.0)), coverageX * coverageY);
}

vec3 getEchoCoordinates(
    vec2 uv,
    float echoIndex,
    float count,
    vec4 echoTransform,
    vec4 echoShape,
    float phase
) {
  if (uAlgorithmVersion >= 4.0) {
    return transformEchoUvV4(uv, echoIndex, count, echoTransform, echoShape, phase);
  }
  return vec3(transformEchoUvLegacy(uv, echoIndex), 1.0);
}

vec3 softenEchoSample(vec3 centerSample, vec3 smearSample, float echoIndex) {
  if (uAlgorithmVersion < 4.0 || uTrailBlur <= 0.0001) return centerSample;
  float age = clamp((echoIndex + 1.0) / max(uEchoCount, 1.0), 0.0, 1.0);
  float blurMix = clamp(uTrailBlur, 0.0, 1.0) * (0.12 + age * 0.28);
  return mix(centerSample, smearSample, blurMix);
}

vec3 spatialBlendColor(vec3 destination, vec3 source, float mode) {
  if (mode > 0.5 && mode < 1.5) {
    return 1.0 - (1.0 - destination) * (1.0 - source);
  }
  if (mode > 1.5 && mode < 2.5) return min(destination + source, vec3(1.0));
  if (mode >= 2.5) return max(destination, source);
  return source;
}

vec4 spatialOver(vec4 destination, vec4 source, float opacity, float mode) {
  float sourceAlpha = clamp(source.a * opacity, 0.0, 1.0);
  float destinationAlpha = clamp(destination.a, 0.0, 1.0);
  float outputAlpha = sourceAlpha + destinationAlpha * (1.0 - sourceAlpha);
  if (outputAlpha <= 0.00001) return vec4(0.0);
  vec3 blended = spatialBlendColor(destination.rgb, source.rgb, mode);
  vec3 outputPremultiplied =
      destination.rgb * destinationAlpha * (1.0 - sourceAlpha) +
      source.rgb * sourceAlpha * (1.0 - destinationAlpha) +
      blended * sourceAlpha * destinationAlpha;
  return vec4(outputPremultiplied / outputAlpha, outputAlpha);
}

vec4 spatialEchoCopy(vec2 p, vec4 destination, float side, float index,
                     float copies, float blendMode) {
  if (index <= copies) {
      vec2 displacement = vec2(uSpacingX, uSpacingY) * (index * 0.01);
      displacement = vec2(
          displacement.x * uDirection.x - displacement.y * uDirection.y,
          displacement.x * uDirection.y + displacement.y * uDirection.x
      ) * side;
      float overrideX = ((index - 1.0) * 2.0 + 0.5) / 20.0;
      float overrideY = side < 0.0 ? 0.25 : 0.75;
      vec4 overrideA = texture2D(uCopyOverrideSampler, vec2(overrideX, overrideY));
      vec4 overrideB = texture2D(
          uCopyOverrideSampler, vec2(overrideX + 1.0 / 20.0, overrideY)
      );
      bool hasOverride = overrideA.r > 0.5;
      if (!hasOverride || overrideA.g > 0.5) {
      if (hasOverride) {
        displacement = vec2(overrideA.a, overrideB.r) * 2.0 - vec2(1.0);
      }
      float rotationDirection = mix(1.0, side, uSymmetry);
      float rotation = hasOverride
          ? overrideB.b * 360.0 - 180.0
          : uRotationStep * index * rotationDirection;
      float angle = rotation * 0.01745329252;
      float aspect = max(uFrameAspect, 0.0001);
      vec2 centered = p - vec2(0.5) - displacement;
      centered.x *= aspect;
      float cosine = cos(angle);
      float sine = sin(angle);
      vec2 rotated = vec2(
          centered.x * cosine + centered.y * sine,
          -centered.x * sine + centered.y * cosine
      );
      rotated.x /= aspect;
      float scale = hasOverride
          ? mix(0.1, 2.0, overrideB.g)
          : max(0.1, 1.0 - index * uScaleDecay * 0.01);
      vec2 sourceUv = rotated / scale + vec2(0.5);
      vec4 source = vec4(0.0);
      if (sourceUv.x >= 0.0 && sourceUv.x <= 1.0 &&
          sourceUv.y >= 0.0 && sourceUv.y <= 1.0) {
        source = texture2D(uTexSampler, sourceUv);
      }
      float opacity = hasOverride
          ? overrideA.b
          : uStartOpacity * pow(uOpacityDecay, index - 1.0);
      destination = spatialOver(destination, source, opacity, blendMode);
      }
  }
  return destination;
}

void main() {
  vec2 p = vTexSamplingCoord;
  vec4 sharp = texture2D(uTexSampler, p);
  if (uAlgorithmVersion >= 11.0 && uEchoStyle > 6.5) {
    float mixAmount = clamp(uMix, 0.0, 1.0);
    float blendMode = clamp(uBlendMode, 0.0, 3.0);
    vec4 composite = vec4(0.0);
    for (int copyIndex = 10; copyIndex >= 1; copyIndex--) {
      float index = float(copyIndex);
      if (uLeftEnabled > 0.5) {
        composite = spatialEchoCopy(p, composite, -1.0, index, uLeftCopies, blendMode);
      }
      if (uRightEnabled > 0.5) {
        composite = spatialEchoCopy(p, composite, 1.0, index, uRightCopies, blendMode);
      }
    }
    if (uShowOriginal > 0.5) {
      composite = spatialOver(composite, sharp, 1.0, 0.0);
    }
    float effectAmount = mixAmount * effectMaskCoverage(p);
    float outputAlpha = mix(sharp.a, composite.a, effectAmount);
    vec3 outputPremultiplied = mix(
        sharp.rgb * sharp.a,
        composite.rgb * composite.a,
        effectAmount
    );
    gl_FragColor = vec4(
        outputPremultiplied / max(outputAlpha, 0.00001),
        outputAlpha
    );
    return;
  }
  vec3 currentSource = sharp.rgb;
  float count = clamp(uEchoCount, 0.0, 5.0);
  float intensity = clamp(uStartingIntensity, 0.0, 1.0);
  float decay = clamp(uDecay, 0.0, 1.0);
  float mixAmount = clamp(uMix, 0.0, 1.0);
  if (count < 0.5 || intensity <= 0.0001 || mixAmount <= 0.0001) {
    gl_FragColor = sharp;
    return;
  }
  if (uAlgorithmVersion >= 5.0 && uEchoStyle > 5.5) {
    sharp.rgb = popArt(sharp.rgb, gl_FragCoord.xy);
  }

  vec3 blendSum = sharp.rgb;
  float blendWeight = 1.0;
  vec3 composite = sharp.rgb;

  if (count > 0.5 && uEchoValid0 > 0.5) {
    float age = 1.0 / max(count, 1.0);
    vec4 echoTransform = uEchoTransform0;
    vec4 echoShape = uEchoShape0;
    float phase = echoPhase(0.0);
    vec3 echoCoordinates = getEchoCoordinates(
        p + vec2(-uRgbOffset * 0.2, 0.0), 0.0, count,
        echoTransform, echoShape, phase
    );
    float opacity = uAlgorithmVersion >= 4.0 ? echoShape.y : 1.0;
    float weight = intensity * trailFadeWeight(0.0, count, decay)
        * opacity * echoCoordinates.z;
    vec2 echoUv = echoCoordinates.xy;
    vec3 echoSample = texture2D(uEchoSampler0, echoUv).rgb;
    if (uAlgorithmVersion >= 6.0) {
      weight *= mix(1.0, motionVisibility(currentSource, echoSample), uMotionIsolation);
    }
    if (uAlgorithmVersion >= 4.0 && uTrailBlur > 0.0001) {
      vec2 smearUv = clamp(
          echoUv - echoShape.zw * uTrailBlur * 0.012 * age,
          vec2(0.0), vec2(1.0)
      );
      echoSample = softenEchoSample(
          echoSample, texture2D(uEchoSampler0, smearUv).rgb, 0.0
      );
    }
    vec3 echo = styleEcho(echoSample, 0.0, phase);
    if (uAlgorithmVersion >= 5.0 && uEchoStyle > 5.5) {
      echo = popArt(echoSample, gl_FragCoord.xy);
    }
    blendSum += echo * weight;
    blendWeight += weight;
    if (uBlendMode > 0.5 && uBlendMode < 1.5) {
      composite = 1.0 - (1.0 - composite) * (1.0 - echo * weight);
    } else if (uBlendMode < 2.5) {
      composite = min(composite + echo * weight, vec3(1.0));
    } else {
      composite = max(composite, echo * weight);
    }
  }
  if (count > 1.5 && uEchoValid1 > 0.5) {
    float age = 2.0 / max(count, 1.0);
    vec4 echoTransform = uEchoTransform1;
    vec4 echoShape = uEchoShape1;
    float phase = echoPhase(1.0);
    vec3 echoCoordinates = getEchoCoordinates(
        p + vec2(uRgbOffset * 0.4, 0.0), 1.0, count,
        echoTransform, echoShape, phase
    );
    float opacity = uAlgorithmVersion >= 4.0 ? echoShape.y : 1.0;
    float weight = intensity * trailFadeWeight(1.0, count, decay)
        * opacity * echoCoordinates.z;
    vec2 echoUv = echoCoordinates.xy;
    vec3 echoSample = texture2D(uEchoSampler1, echoUv).rgb;
    if (uAlgorithmVersion >= 6.0) {
      weight *= mix(1.0, motionVisibility(currentSource, echoSample), uMotionIsolation);
    }
    if (uAlgorithmVersion >= 4.0 && uTrailBlur > 0.0001) {
      vec2 smearUv = clamp(
          echoUv - echoShape.zw * uTrailBlur * 0.012 * age,
          vec2(0.0), vec2(1.0)
      );
      echoSample = softenEchoSample(
          echoSample, texture2D(uEchoSampler1, smearUv).rgb, 1.0
      );
    }
    vec3 echo = styleEcho(echoSample, 1.0, phase);
    if (uAlgorithmVersion >= 5.0 && uEchoStyle > 5.5) {
      echo = popArt(echoSample, gl_FragCoord.xy);
    }
    blendSum += echo * weight;
    blendWeight += weight;
    if (uBlendMode > 0.5 && uBlendMode < 1.5) {
      composite = 1.0 - (1.0 - composite) * (1.0 - echo * weight);
    } else if (uBlendMode < 2.5) {
      composite = min(composite + echo * weight, vec3(1.0));
    } else {
      composite = max(composite, echo * weight);
    }
  }
  if (count > 2.5 && uEchoValid2 > 0.5) {
    float age = 3.0 / max(count, 1.0);
    vec4 echoTransform = uEchoTransform2;
    vec4 echoShape = uEchoShape2;
    float phase = echoPhase(2.0);
    vec3 echoCoordinates = getEchoCoordinates(
        p + vec2(-uRgbOffset * 0.6, 0.0), 2.0, count,
        echoTransform, echoShape, phase
    );
    float opacity = uAlgorithmVersion >= 4.0 ? echoShape.y : 1.0;
    float weight = intensity * trailFadeWeight(2.0, count, decay)
        * opacity * echoCoordinates.z;
    vec2 echoUv = echoCoordinates.xy;
    vec3 echoSample = texture2D(uEchoSampler2, echoUv).rgb;
    if (uAlgorithmVersion >= 6.0) {
      weight *= mix(1.0, motionVisibility(currentSource, echoSample), uMotionIsolation);
    }
    if (uAlgorithmVersion >= 4.0 && uTrailBlur > 0.0001) {
      vec2 smearUv = clamp(
          echoUv - echoShape.zw * uTrailBlur * 0.012 * age,
          vec2(0.0), vec2(1.0)
      );
      echoSample = softenEchoSample(
          echoSample, texture2D(uEchoSampler2, smearUv).rgb, 2.0
      );
    }
    vec3 echo = styleEcho(echoSample, 2.0, phase);
    if (uAlgorithmVersion >= 5.0 && uEchoStyle > 5.5) {
      echo = popArt(echoSample, gl_FragCoord.xy);
    }
    blendSum += echo * weight;
    blendWeight += weight;
    if (uBlendMode > 0.5 && uBlendMode < 1.5) {
      composite = 1.0 - (1.0 - composite) * (1.0 - echo * weight);
    } else if (uBlendMode < 2.5) {
      composite = min(composite + echo * weight, vec3(1.0));
    } else {
      composite = max(composite, echo * weight);
    }
  }
  if (count > 3.5 && uEchoValid3 > 0.5) {
    float age = 4.0 / max(count, 1.0);
    vec4 echoTransform = uEchoTransform3;
    vec4 echoShape = uEchoShape3;
    float phase = echoPhase(3.0);
    vec3 echoCoordinates = getEchoCoordinates(
        p + vec2(uRgbOffset * 0.8, 0.0), 3.0, count,
        echoTransform, echoShape, phase
    );
    float opacity = uAlgorithmVersion >= 4.0 ? echoShape.y : 1.0;
    float weight = intensity * trailFadeWeight(3.0, count, decay)
        * opacity * echoCoordinates.z;
    vec2 echoUv = echoCoordinates.xy;
    vec3 echoSample = texture2D(uEchoSampler3, echoUv).rgb;
    if (uAlgorithmVersion >= 6.0) {
      weight *= mix(1.0, motionVisibility(currentSource, echoSample), uMotionIsolation);
    }
    if (uAlgorithmVersion >= 4.0 && uTrailBlur > 0.0001) {
      vec2 smearUv = clamp(
          echoUv - echoShape.zw * uTrailBlur * 0.012 * age,
          vec2(0.0), vec2(1.0)
      );
      echoSample = softenEchoSample(
          echoSample, texture2D(uEchoSampler3, smearUv).rgb, 3.0
      );
    }
    vec3 echo = styleEcho(echoSample, 3.0, phase);
    if (uAlgorithmVersion >= 5.0 && uEchoStyle > 5.5) {
      echo = popArt(echoSample, gl_FragCoord.xy);
    }
    blendSum += echo * weight;
    blendWeight += weight;
    if (uBlendMode > 0.5 && uBlendMode < 1.5) {
      composite = 1.0 - (1.0 - composite) * (1.0 - echo * weight);
    } else if (uBlendMode < 2.5) {
      composite = min(composite + echo * weight, vec3(1.0));
    } else {
      composite = max(composite, echo * weight);
    }
  }
  if (count > 4.5 && uEchoValid4 > 0.5) {
    float age = 5.0 / max(count, 1.0);
    vec4 echoTransform = uEchoTransform4;
    vec4 echoShape = uEchoShape4;
    float phase = echoPhase(4.0);
    vec3 echoCoordinates = getEchoCoordinates(
        p + vec2(-uRgbOffset, 0.0), 4.0, count,
        echoTransform, echoShape, phase
    );
    float opacity = uAlgorithmVersion >= 4.0 ? echoShape.y : 1.0;
    float weight = intensity * trailFadeWeight(4.0, count, decay)
        * opacity * echoCoordinates.z;
    vec2 echoUv = echoCoordinates.xy;
    vec3 echoSample = texture2D(uEchoSampler4, echoUv).rgb;
    if (uAlgorithmVersion >= 6.0) {
      weight *= mix(1.0, motionVisibility(currentSource, echoSample), uMotionIsolation);
    }
    if (uAlgorithmVersion >= 4.0 && uTrailBlur > 0.0001) {
      vec2 smearUv = clamp(
          echoUv - echoShape.zw * uTrailBlur * 0.012 * age,
          vec2(0.0), vec2(1.0)
      );
      echoSample = softenEchoSample(
          echoSample, texture2D(uEchoSampler4, smearUv).rgb, 4.0
      );
    }
    vec3 echo = styleEcho(echoSample, 4.0, phase);
    if (uAlgorithmVersion >= 5.0 && uEchoStyle > 5.5) {
      echo = popArt(echoSample, gl_FragCoord.xy);
    }
    blendSum += echo * weight;
    blendWeight += weight;
    if (uBlendMode > 0.5 && uBlendMode < 1.5) {
      composite = 1.0 - (1.0 - composite) * (1.0 - echo * weight);
    } else if (uBlendMode < 2.5) {
      composite = min(composite + echo * weight, vec3(1.0));
    } else {
      composite = max(composite, echo * weight);
    }
  }

  vec3 effected = uBlendMode < 0.5
      ? blendSum / max(blendWeight, 0.0001)
      : composite;
  vec3 withEffect = mix(sharp.rgb, effected, mixAmount);
  gl_FragColor = vec4(
      mix(currentSource, withEffect, effectMaskCoverage(p)),
      sharp.a
  );
}
