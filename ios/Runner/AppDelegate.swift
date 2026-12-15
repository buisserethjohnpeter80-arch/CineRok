import Flutter
import AVFoundation
import CoreImage
import Photos
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CineRokMediaPlugin") else {
      return
    }
    CineRokMediaPlugin.register(
      with: registrar
    )
  }
}

fileprivate final class CineRokMediaPlugin: NSObject, FlutterPlugin {
  private let thumbnailQueue = DispatchQueue(
    label: "com.cinerok.media-thumbnails",
    qos: .utility
  )
  private let exportQueue = DispatchQueue(
    label: "com.cinerok.video-export",
    qos: .userInitiated
  )
  private static let rgbSplitKernel = CIKernel(source: """
    vec2 cinerokMirrorUV(vec2 uv) {
      return vec2(1.0) - abs(mod(uv, vec2(2.0)) - vec2(1.0));
    }
    kernel vec4 cinerokRgbSplit(sampler source, float motionX, float motionY,
        float radial, float redOffset, float blueOffset, float mixAmount,
        float originX, float originY, float imageWidth, float imageHeight,
        float algorithmVersion, float centerX, float centerY, float falloff,
        float edgeMode, float radialReference, float presetVersion,
        float maximumDisplacementRatio, float redScaleX, float redScaleY,
        float greenScaleX, float greenScaleY, float blueScaleX, float blueScaleY) {
      vec2 p = destCoord();
      vec2 direction = vec2(motionX, motionY);
      float aspect = imageWidth / max(imageHeight, 1.0);
      if (radial > 0.0) {
        if (algorithmVersion >= 2.0) {
          vec2 center = vec2(originX + imageWidth * clamp(centerX, 0.0, 1.0),
                             originY + imageHeight * clamp(centerY, 0.0, 1.0));
          vec2 scale = presetVersion >= 2.0
              ? vec2(imageWidth, imageHeight) / max(min(imageWidth, imageHeight), 1.0)
              : vec2(1.0, 1.0 / max(aspect, 0.00001));
          vec2 delta = ((p - center) / vec2(max(imageWidth, 1.0), max(imageHeight, 1.0))) * scale;
          float distanceFromCenter = length(delta);
          float normalizedDistance = clamp(
              distanceFromCenter / max(radialReference, 0.00001), 0.0, 1.0);
          vec2 radialDirection = delta / max(distanceFromCenter, 0.00001);
          float radialEnvelope = pow(normalizedDistance, max(falloff, 0.1));
          direction = radialDirection * radialEnvelope * radial;
        } else {
          vec2 center = vec2(originX + imageWidth * 0.5,
                             originY + imageHeight * 0.5);
          vec2 delta = p - center;
          delta.y = delta.y / max(aspect, 0.0001);
          float distanceFromCenter = length(delta);
          direction = distanceFromCenter > 0.0001
              ? normalize(delta) * radial
              : vec2(0.0);
        }
      }
      vec2 redPoint;
      vec2 greenPoint;
      vec2 bluePoint;
      if (presetVersion >= 2.0) {
        float shortSide = min(imageWidth, imageHeight);
        vec2 redScale = vec2(redScaleX, redScaleY);
        vec2 greenScale = vec2(greenScaleX, greenScaleY);
        vec2 blueScale = vec2(blueScaleX, blueScaleY);
        redScale = length(redScale) > 1.0 ? normalize(redScale) : redScale;
        greenScale = length(greenScale) > 1.0 ? normalize(greenScale) : greenScale;
        blueScale = length(blueScale) > 1.0 ? normalize(blueScale) : blueScale;
        redPoint = p + direction * redScale
            * maximumDisplacementRatio * shortSide;
        greenPoint = p + direction * greenScale
            * maximumDisplacementRatio * shortSide;
        bluePoint = p + direction * blueScale
            * maximumDisplacementRatio * shortSide;
      } else {
        vec2 legacyScale = algorithmVersion < 2.0 ? vec2(1.0, aspect) : vec2(1.0);
        redPoint = p + direction * legacyScale * redOffset;
        greenPoint = p;
        bluePoint = p - direction * legacyScale * blueOffset;
      }
      vec2 minSamplePoint = vec2(originX, originY) + vec2(0.5);
      vec2 maxSamplePoint = vec2(originX, originY)
          + vec2(max(imageWidth, 1.0), max(imageHeight, 1.0)) - vec2(0.5);
      if (algorithmVersion >= 2.0 && edgeMode >= 0.5) {
        vec2 redLocal = (redPoint - vec2(originX, originY))
            / vec2(max(imageWidth, 1.0), max(imageHeight, 1.0));
        vec2 greenLocal = (greenPoint - vec2(originX, originY))
            / vec2(max(imageWidth, 1.0), max(imageHeight, 1.0));
        vec2 blueLocal = (bluePoint - vec2(originX, originY))
            / vec2(max(imageWidth, 1.0), max(imageHeight, 1.0));
        redPoint = vec2(originX, originY) + cinerokMirrorUV(redLocal)
            * vec2(imageWidth, imageHeight);
        greenPoint = vec2(originX, originY) + cinerokMirrorUV(greenLocal)
            * vec2(imageWidth, imageHeight);
        bluePoint = vec2(originX, originY) + cinerokMirrorUV(blueLocal)
            * vec2(imageWidth, imageHeight);
          redPoint = clamp(redPoint, minSamplePoint, maxSamplePoint);
          greenPoint = clamp(greenPoint, minSamplePoint, maxSamplePoint);
          bluePoint = clamp(bluePoint, minSamplePoint, maxSamplePoint);
      } else {
        redPoint = clamp(redPoint, minSamplePoint, maxSamplePoint);
        greenPoint = clamp(greenPoint, minSamplePoint, maxSamplePoint);
        bluePoint = clamp(bluePoint, minSamplePoint, maxSamplePoint);
      }
      vec4 original = sample(source, samplerTransform(source, p));
      float red = sample(source, samplerTransform(source, redPoint)).r;
      float green = sample(source, samplerTransform(source, greenPoint)).g;
      float blue = sample(source, samplerTransform(source, bluePoint)).b;
      return mix(original, vec4(red, green, blue, original.a),
                  clamp(mixAmount, 0.0, 1.0));
    }
    """)
  private static let digitalGlitchKernel = CIKernel(source: """
    float cinerokHash(vec2 p) {
      p = p * vec2(123.34, 456.21);
      p = p - floor(p);
      p += vec2(dot(p, p + vec2(45.32)));
      float value = p.x * p.y;
      return value - floor(value);
    }
    kernel vec4 cinerokDigitalGlitch(sampler source, float timeSeconds,
        float intensity, float frequency, float slicePercent, float rgbOffset,
        float noiseAmount, float scanlineAmount, float burstAmount, float seed,
        float mixAmount, float originX, float originY, float imageWidth,
        float imageHeight) {
      vec2 p = destCoord();
      float temporalPosition = max(timeSeconds, 0.0) * max(frequency, 1.0);
      float stepId = floor(temporalPosition);
      float burstPhase = temporalPosition - stepId;
      float burstRandom = cinerokHash(vec2(stepId + seed * 13.0, seed * 31.0 + 7.0));
      float burstTrigger = step(0.72, burstRandom);
      float burstEnvelope = burstTrigger * (1.0 - smoothstep(0.30, 0.60, burstPhase));
      float activity = mix(1.0, burstEnvelope, clamp(burstAmount, 0.0, 1.0));
      float sliceHeight = max(imageHeight * clamp(slicePercent, 1.0, 25.0) * 0.01, 1.0);
      float row = floor((p.y - originY) / sliceHeight);
      float shift = (cinerokHash(vec2(row + seed, stepId + seed * 17.0)) - 0.5)
          * imageWidth * 0.08 * clamp(intensity, 0.0, 1.0) * activity;
      vec2 shifted = p + vec2(shift, 0.0);
      float channelOffset = imageWidth * clamp(rgbOffset, 0.0, 5.0) * 0.01
          * clamp(intensity, 0.0, 1.0) * activity;
      vec2 minSampleCoord = vec2(originX, originY) + vec2(0.5);
      vec2 maxSampleCoord = vec2(originX, originY)
          + vec2(max(imageWidth, 1.0), max(imageHeight, 1.0)) - vec2(0.5);
      vec2 redCoord = clamp(shifted + vec2(channelOffset, 0.0), minSampleCoord, maxSampleCoord);
      vec2 greenCoord = clamp(shifted, minSampleCoord, maxSampleCoord);
      vec2 blueCoord = clamp(shifted - vec2(channelOffset, 0.0), minSampleCoord, maxSampleCoord);
      vec4 original = sample(source, samplerTransform(source, p));
      float red = sample(source, samplerTransform(source, redCoord)).r;
      float green = sample(source, samplerTransform(source, greenCoord)).g;
      float blue = sample(source, samplerTransform(source, blueCoord)).b;
      float pixelRow = floor(p.y - originY);
      float darkLine = mod(pixelRow, 2.0);
      float scanline = 1.0 - darkLine * 0.08 * clamp(scanlineAmount, 0.0, 1.0);
      vec2 normalizedPosition = (p - vec2(originX, originY))
          / vec2(max(imageWidth, 1.0), max(imageHeight, 1.0));
      vec2 noiseCell = floor(normalizedPosition * vec2(640.0, 360.0));
      float noise = (cinerokHash(noiseCell + vec2(stepId + seed, seed * 31.0)) - 0.5)
          * clamp(noiseAmount, 0.0, 100.0) * 0.0008
          * clamp(intensity, 0.0, 1.0) * activity;
      vec3 glitched = clamp(
          vec3(red, green, blue) * scanline + vec3(noise),
          0.0,
          1.0
      );
      return vec4(mix(original.rgb, glitched, clamp(mixAmount, 0.0, 1.0)), original.a);
    }
    """)
  private static let compositeGlitchKernel = CIKernel(source: """
    float cinerokCompositeHash(vec2 p) {
      vec3 p3 = fract(vec3(p.xyx) * 0.1031);
      p3 += dot(p3, p3.yzx + 33.33);
      return fract((p3.x + p3.y) * p3.z);
    }
    kernel vec4 cinerokCompositeGlitch(sampler source, float timeSeconds,
        float intensity, float envelope, float eventStrength, float secondaryEnvelope,
        float tuningVersion, float strengthProfile, float eventSeed, float eventIndex,
        float directionX, float directionY, float sliceAmount, float sliceDensity,
        float sliceProbability, float verticalAmount, float stretchAmount,
        float stretchDirection, vec3 stretchOptions,
        float blockSize, float blockProbability, float blockBehavior,
        vec2 noiseOptions, float scanlineStrength, float scanlineDensity,
        vec4 scanlineOptions,
        float blurAmount, float waveAmount, float waveFrequency, float quantization,
        float spatialJitterAmount, float directionDegrees, float originX, float originY,
        float imageWidth, float imageHeight) {
      vec2 p = destCoord();
      vec2 size = vec2(max(imageWidth, 1.0), max(imageHeight, 1.0));
      vec2 uv = (p - vec2(originX, originY)) / size;
      float activity = clamp(intensity, 0.0, 1.0) * clamp(envelope, 0.0, 1.0);
      float gain = strengthProfile < 0.5 ? 0.5 : (strengthProfile < 1.5 ? 1.0
          : (strengthProfile < 2.5 ? 2.0 : 4.0));
      if (tuningVersion >= 3.0) {
        activity = clamp(intensity, 0.0, 1.0)
            * max(clamp(envelope * eventStrength, 0.0, 1.0), clamp(secondaryEnvelope, 0.0, 1.0));
      }
      float eventKey = eventSeed + eventIndex * 17.0;
      float row = floor(uv.y * max(sliceDensity, 1.0));
      float rowRandom = cinerokCompositeHash(vec2(row + eventKey, floor(timeSeconds * 30.0)));
      float rowActive = step(1.0 - clamp(sliceProbability, 0.0, 1.0), rowRandom);
      float xLimit = tuningVersion >= 3.0 ? min(0.20, 0.05 * gain) : 0.05;
      float xShift = (rowRandom * 2.0 - 1.0) * sliceAmount * xLimit * activity * rowActive;
      if (tuningVersion >= 3.0) {
        float fineRow = floor(uv.y * max(sliceDensity, 1.0) * 2.4);
        float fineRandom = cinerokCompositeHash(vec2(fineRow + eventKey * 1.31, floor(timeSeconds * 37.0)));
        float fineActive = step(1.0 - clamp(sliceProbability * 0.55, 0.0, 1.0), fineRandom);
        float coarseShift = (rowRandom * 2.0 - 1.0) * 0.68 * rowActive;
        float fineShift = (fineRandom * 2.0 - 1.0) * 0.32 * fineActive;
        xShift = (coarseShift + fineShift) * sliceAmount * xLimit * activity;
      }
      float column = floor(uv.x * max(sliceDensity * 0.6, 1.0));
      float colRandom = cinerokCompositeHash(vec2(column + eventKey * 1.7, floor(timeSeconds * 24.0)));
      float yLimit = tuningVersion >= 3.0 ? min(0.15, 0.035 * gain) : 0.035;
      float yShift = (colRandom * 2.0 - 1.0) * verticalAmount * yLimit * activity
          * step(1.0 - sliceProbability * 0.65, colRandom);
      if (tuningVersion >= 3.0) {
        float fineColumn = floor(uv.x * max(sliceDensity * 1.8, 1.0));
        float fineColumnRandom = cinerokCompositeHash(vec2(fineColumn + eventKey * 2.11, floor(timeSeconds * 19.0)));
        float fineColumnActive = step(1.0 - clamp(sliceProbability * 0.42, 0.0, 1.0), fineColumnRandom);
        float coarseVertical = (colRandom * 2.0 - 1.0) * 0.72
            * step(1.0 - sliceProbability * 0.65, colRandom);
        float fineVertical = (fineColumnRandom * 2.0 - 1.0) * 0.28 * fineColumnActive;
        yShift = (coarseVertical + fineVertical) * verticalAmount * yLimit * activity;
      }
      uv += vec2(xShift, yShift);
      float angle = directionDegrees * 0.01745329252;
      vec2 direction = normalize(vec2(cos(angle), sin(angle)) + vec2(directionX, directionY) * 0.25);
      if (tuningVersion >= 3.0) {
        float directionJitter = cinerokCompositeHash(vec2(floor(timeSeconds * 0.7), eventKey + 307.0)) - 0.5;
        angle += directionJitter * 0.9;
        direction = normalize(vec2(cos(angle), sin(angle)) + vec2(directionX, directionY) * 0.25);
      }
      float wave = sin(uv.y * max(waveFrequency, 1.0) * 6.2831853 + timeSeconds * 4.0 + eventKey)
          * waveAmount * (tuningVersion >= 3.0 ? min(0.10, 0.025 * gain) : 0.025) * activity;
      uv += vec2(wave, wave * direction.y * 0.25);
      float stretchFactor = 1.0 + clamp(stretchAmount, 0.0, 1.0)
          * (tuningVersion >= 3.0 ? min(15.0, 5.0 * gain) : 5.0);
      for (int region = 0; region < 6; region++) {
        float regionIndex = float(region);
        float regionKey = eventKey + regionIndex * 43.0;
        vec2 center = vec2(cinerokCompositeHash(vec2(regionKey, 71.0)),
            cinerokCompositeHash(vec2(regionKey, 113.0)));
        vec2 halfSize = vec2(0.06 + cinerokCompositeHash(vec2(regionKey, 149.0)) * 0.14,
            0.025 + cinerokCompositeHash(vec2(regionKey, 181.0)) * 0.075);
        if (stretchDirection >= 0.5) halfSize = halfSize.yx;
        vec2 edgeDistance = halfSize - abs(uv - center);
        float regionInterior = min(edgeDistance.x, edgeDistance.y);
        float regionMask = smoothstep(0.0, max(0.001, stretchOptions.y), regionInterior)
            * step(regionIndex + 0.5, stretchOptions.x);
        if (stretchDirection < 0.5) {
          float anchorX = center.x;
          if (stretchOptions.z >= 0.5 && stretchOptions.z < 1.5) anchorX -= halfSize.x;
          else if (stretchOptions.z >= 1.5) anchorX += halfSize.x;
          float stretchedX = anchorX + (uv.x - anchorX) / stretchFactor;
          uv.x = mix(uv.x, stretchedX, regionMask * activity);
        } else {
          float anchorY = center.y;
          if (stretchOptions.z >= 0.5 && stretchOptions.z < 1.5) anchorY -= halfSize.y;
          else if (stretchOptions.z >= 1.5) anchorY += halfSize.y;
          float stretchedY = anchorY + (uv.y - anchorY) / stretchFactor;
          uv.y = mix(uv.y, stretchedY, regionMask * activity);
        }
      }
      float referenceScale = min(size.x, size.y) / 1080.0;
      vec2 aspectScale = scanlineOptions.z < 0.5 ? vec2(1.0)
          : (scanlineOptions.z < 1.5 ? vec2(1.8, 1.0) : vec2(1.0, 1.8));
      float blockScale = tuningVersion >= 3.0
          ? mix(0.68, 1.42, cinerokCompositeHash(vec2(floor(timeSeconds * 1.3), eventKey + 401.0))) : 1.0;
      vec2 blockDimensions = max(vec2(4.0), blockSize * blockScale * max(referenceScale, 0.25) * aspectScale);
      vec2 blockGrid = max(size / blockDimensions, vec2(1.0));
      vec2 blockId = floor(uv * blockGrid);
      float blockKey = cinerokCompositeHash(blockId + vec2(eventKey, eventKey * 0.37));
      float tunedBlockProbability = tuningVersion >= 3.0
          ? clamp(blockProbability * gain, 0.0, 1.0) : blockProbability;
      float blockActive = step(1.0 - tunedBlockProbability, blockKey) * activity;
      vec2 blockOffset = vec2(cinerokCompositeHash(blockId + eventKey + 7.0),
          cinerokCompositeHash(blockId + eventKey + 29.0)) * 2.0 - 1.0;
      if (blockBehavior < 0.5) {
        uv += blockOffset * (blockDimensions / size) * blockActive;
      } else if (blockBehavior < 1.5) {
        vec2 local = fract(uv * blockGrid);
        vec2 blockStep = floor(vec2(cinerokCompositeHash(blockId + eventKey + 7.0),
            cinerokCompositeHash(blockId + eventKey + 29.0)) * 5.0) - 2.0;
        vec2 sourceBlock = mod(blockId + blockStep + blockGrid, blockGrid);
        uv = mix(uv, (sourceBlock + local) / blockGrid, blockActive);
      }
      vec2 jitterCell = floor(uv * blockGrid * 2.0);
      uv += (vec2(cinerokCompositeHash(jitterCell + eventKey + 91.0),
          cinerokCompositeHash(jitterCell + eventKey + 137.0)) * 2.0 - 1.0)
          * spatialJitterAmount * (tuningVersion >= 3.0 ? min(0.015, 0.003 * gain) : 0.003) * activity;
      vec2 sampleUV = scanlineOptions.y < 0.5 ? clamp(uv, 0.0, 1.0)
          : 1.0 - abs(mod(uv, 2.0) - 1.0);
      vec2 samplePoint = vec2(originX, originY) + sampleUV * size;
      vec2 lo = vec2(originX, originY) + vec2(0.5);
      vec2 hi = vec2(originX, originY) + size - vec2(0.5);
      samplePoint = clamp(samplePoint, lo, hi);
      vec4 color = sample(source, samplerTransform(source, samplePoint));
      float blur = clamp(blurAmount * (tuningVersion >= 3.0 ? min(0.025, 0.006 * gain) : 0.006) * activity, 0.0, 0.025);
      if (blur > 0.0001) {
        vec2 stepVector = direction * blur * min(imageWidth, imageHeight);
        vec2 blurA = uv + stepVector / size;
        vec2 blurB = uv - stepVector / size;
        if (scanlineOptions.y < 0.5) {
          blurA = clamp(blurA, 0.0, 1.0);
          blurB = clamp(blurB, 0.0, 1.0);
        } else {
          blurA = 1.0 - abs(mod(blurA, 2.0) - 1.0);
          blurB = 1.0 - abs(mod(blurB, 2.0) - 1.0);
        }
        vec2 a = vec2(originX, originY) + blurA * size;
        vec2 b = vec2(originX, originY) + blurB * size;
        color = (color * 2.0 + sample(source, samplerTransform(source, a))
            + sample(source, samplerTransform(source, b))) * 0.25;
      }
      float linePhase = fract(uv.y * scanlineDensity);
      float line = 1.0 - step(clamp(scanlineOptions.x, 0.01, 0.5), linePhase);
      float scanlineCoefficient = tuningVersion >= 3.0 ? min(0.50, 0.16 * gain) : 0.16;
      color.rgb *= 1.0 - line * scanlineStrength * scanlineCoefficient * activity;
      vec2 noiseCell = floor(uv * size * 0.35) + vec2(eventKey, floor(timeSeconds * 30.0));
      float noiseAmount = min(0.30, max(0.0, noiseOptions.x)
          * (tuningVersion >= 3.0 ? min(0.30, 0.12 * gain) : 0.12) * activity);
      float monoNoise = (cinerokCompositeHash(noiseCell) - 0.5) * noiseAmount;
      vec3 colorNoise = scanlineOptions.w < 0.5 ? vec3(monoNoise)
          : (vec3(cinerokCompositeHash(noiseCell + 17.0), cinerokCompositeHash(noiseCell + 43.0),
              cinerokCompositeHash(noiseCell + 89.0)) - 0.5) * noiseAmount;
      float streakRow = floor(uv.y * size.y / 3.0);
      float streakKey = cinerokCompositeHash(vec2(streakRow + eventKey * 2.7, floor(timeSeconds * 18.0)));
      float streakStart = cinerokCompositeHash(vec2(streakRow, eventKey + 211.0));
      float streakLength = 0.03 + cinerokCompositeHash(vec2(streakRow, eventKey + 239.0)) * 0.4;
      float streakMask = step(0.94, streakKey) * step(streakStart, uv.x)
          * step(uv.x, streakStart + streakLength);
      float streakNoise = (cinerokCompositeHash(vec2(streakRow, eventKey + 271.0)) - 0.5)
          * clamp(noiseOptions.y, 0.0, 1.0) * (tuningVersion >= 3.0 ? 0.56 : 0.42) * streakMask * activity;
      color.rgb = clamp(color.rgb + colorNoise + vec3(streakNoise), 0.0, 1.0);
      float quantizeAmount = quantization * activity;
      if (quantizeAmount > 0.0001) {
        float levels = mix(256.0, 8.0, quantizeAmount);
        color.rgb = floor(color.rgb * levels + 0.5) / levels;
      }
      return color;
    }
    """)
  private static let mixKernel = CIKernel(source: """
    kernel vec4 cinerokMix(sampler original, sampler processed, float amount) {
      vec2 p = destCoord();
      vec4 base = sample(original, samplerTransform(original, p));
      vec4 result = sample(processed, samplerTransform(processed, p));
      return mix(base, result, clamp(amount, 0.0, 1.0));
    }
    """)
  private static let lightLeakKernel = CIKernel(source: """
    kernel vec4 cinerokLightLeak(sampler source, float intensity, float spread, float travelWidth,
        float movement, float softnessAmount, float phaseCycles, float position, float colorPreset,
        float direction,
        float originX, float originY, float imageWidth, float imageHeight) {
      vec2 p = destCoord();
      vec2 uv = (p - vec2(originX, originY)) / vec2(imageWidth, imageHeight);
      vec4 base = sample(source, samplerTransform(source, p));
      float aspect = max(imageWidth / max(imageHeight, 1.0), 0.0001);
      float shortSideScale = min(aspect, 1.0);
      vec2 normalized = uv * vec2(aspect / shortSideScale, 1.0 / shortSideScale);
      float phase = phaseCycles * 6.2831853;
      float edgeDistance = 0.0;
      float along = 0.0;
      float alongLength = 1.0;
      if (position < 0.5) {
        edgeDistance = normalized.x;
        along = normalized.y;
        alongLength = 1.0 / shortSideScale;
      } else if (position < 1.5) {
        edgeDistance = aspect / shortSideScale - normalized.x;
        along = normalized.y;
        alongLength = 1.0 / shortSideScale;
      } else if (position < 2.5) {
        edgeDistance = 1.0 / shortSideScale - normalized.y;
        along = normalized.x;
        alongLength = aspect / shortSideScale;
      } else if (position < 3.5) {
        edgeDistance = normalized.y;
        along = normalized.x;
        alongLength = aspect / shortSideScale;
      } else {
        edgeDistance = min(
          min(normalized.x, aspect / shortSideScale - normalized.x),
          min(normalized.y, 1.0 / shortSideScale - normalized.y));
        along = normalized.x;
        alongLength = aspect / shortSideScale;
      }
      float center = alongLength * (0.5 + sin(phase) * 0.18 * movement);
      float center2 = alongLength * (0.5 + sin(phase * 2.0 + 0.9) * 0.24 * movement);
      float alongDistance = abs(along - center) / max(alongLength * 0.58, 0.0001);
      float coreAlongDistance = abs(along - center2) / max(alongLength * 0.36, 0.0001);
      float alongCoverage = 0.52 + 0.48 * exp(-alongDistance * alongDistance);
      float coreAlongCoverage = 0.34 + 0.66 * exp(-coreAlongDistance * coreAlongDistance);
      float organicEdge = sin(along * 8.0 + phase) * 0.04
          + sin(along * 19.0 - phase * 2.0) * 0.018
          + sin(along * 37.0 + phase * 3.0) * 0.007;
      float dynamicSpread = max(0.06,
          spread * (0.82 + 0.18 * sin(phase * 2.0) * movement)
          + organicEdge * movement);
      float edgeSoftness = dynamicSpread * mix(0.12, 0.78, clamp(softnessAmount, 0.1, 1.0));
      float irregularBoundary = organicEdge * movement * 0.45;
      float edgeGlow = 1.0 - smoothstep(
          max(0.0, dynamicSpread - edgeSoftness),
          max(0.01, dynamicSpread + irregularBoundary), edgeDistance);
      float bloomWidth = min(1.45, dynamicSpread * 1.55);
      float bloomSoftness = max(edgeSoftness, bloomWidth * 0.48);
      float bloom = 1.0 - smoothstep(
          max(0.0, bloomWidth - bloomSoftness), bloomWidth, edgeDistance);
      float coreWidth = max(0.025, dynamicSpread * (0.10 + 0.13 * softnessAmount));
      float coreDistance = (edgeDistance - dynamicSpread * 0.18) / coreWidth;
      float hotCore = exp(-coreDistance * coreDistance) * coreAlongCoverage;
      float slowPulse = 0.88 + 0.12 * (0.5 + 0.5 * sin(phase));
      vec3 tint = vec3(1.0, 0.28, 0.07);
      if (colorPreset > 0.5 && colorPreset < 1.5) tint = vec3(1.0, 0.58, 0.12);
      else if (colorPreset > 1.5 && colorPreset < 2.5) tint = vec3(1.0, 0.08, 0.03);
      else if (colorPreset > 2.5) tint = vec3(0.15, 0.15, 1.0);
      vec3 warmCore = mix(tint, vec3(1.0, 0.76, 0.48), 0.38);
      vec3 leakColor = tint * (edgeGlow * alongCoverage * 0.62 + bloom * 0.16);
      leakColor += warmCore * (hotCore * 0.34);
      float travelRange = 1.0;
      float travelCoord = 0.0;
      float travelPerpCoord = 0.0;
      if (direction < 0.5) {
        travelRange = aspect / shortSideScale;
        travelCoord = normalized.x / travelRange;
        travelPerpCoord = normalized.y;
      } else if (direction < 1.5) {
        travelRange = aspect / shortSideScale;
        travelCoord = 1.0 - normalized.x / travelRange;
        travelPerpCoord = normalized.y;
      } else if (direction < 2.5) {
        travelRange = 1.0 / shortSideScale;
        travelCoord = 1.0 - normalized.y / travelRange;
        travelPerpCoord = normalized.x;
      } else {
        travelRange = 1.0 / shortSideScale;
        travelCoord = normalized.y / travelRange;
        travelPerpCoord = normalized.x;
      }
      float travelPhase = clamp(phaseCycles, 0.0, 1.0);
      float travelWave = (sin(travelPerpCoord * 12.0 + phase) * 0.018
          + sin(travelPerpCoord * 23.0 - phase * 1.7) * 0.008) * movement;
      float travelDistance = (travelCoord - travelPhase - travelWave) * travelRange;
      float travelWidthScale = mix(0.45, 2.4, clamp(travelWidth, 0.10, 1.0));
      float travelingBloom = exp(-travelDistance * travelDistance
          / (0.065 * travelWidthScale * travelWidthScale));
      float travelingCore = exp(-travelDistance * travelDistance
          / (0.0065 * travelWidthScale * travelWidthScale));
      float travelFade = smoothstep(0.0, 0.055, travelPhase)
          * (1.0 - smoothstep(0.945, 1.0, travelPhase));
      leakColor += tint * (travelingBloom * 0.46 * travelFade);
      leakColor += warmCore * (travelingCore * 0.82 * travelFade);
      leakColor *= clamp(intensity * slowPulse, 0.0, 1.0);
      leakColor = clamp(leakColor, 0.0, 1.0);
      vec3 screenBlend = vec3(1.0) - (vec3(1.0) - base.rgb) * (vec3(1.0) - leakColor);
      return vec4(screenBlend, base.a);
    }
    """)
  private static let lightRaysKernel = CIKernel(source: """
    kernel vec4 cinerokLightRays(sampler source, float intensity, float sourceX,
        float sourceY, float angleDegrees, float spreadDegrees, float rayCount,
        float rayLength, float softnessAmount, float colorPreset, float phaseCycles,
        float motionAmount, float threshold, float blur, float atmosphereAmount,
        float originX, float originY, float imageWidth, float imageHeight) {
      vec2 p = destCoord();
      vec2 uv = (p - vec2(originX, originY)) / vec2(imageWidth, imageHeight);
      vec4 base = sample(source, samplerTransform(source, p));
      float aspect = max(imageWidth / max(imageHeight, 1.0), 0.0001);
      float shortSideScale = min(aspect, 1.0);
      float frameWidth = aspect / shortSideScale;
      float frameHeight = 1.0 / shortSideScale;
      vec2 topLeftPosition = vec2(uv.x, 1.0 - uv.y);
      float animationPhase = phaseCycles * 6.2831853;
      float motion = clamp(motionAmount / 100.0, 0.0, 1.0);
      vec2 raySourceUv = vec2(sourceX, sourceY) / 100.0;
      raySourceUv = clamp(raySourceUv + vec2(sin(animationPhase) * 0.012,
          cos(animationPhase * 0.73) * 0.01) * motion, vec2(0.0), vec2(1.0));
      vec2 normalized = topLeftPosition * vec2(frameWidth, frameHeight);
      vec2 sourcePoint = raySourceUv * vec2(frameWidth, frameHeight);
      vec2 rayVector = normalized - sourcePoint;
      float rayDistance = length(rayVector);
      float sourceThreshold = clamp(threshold / 100.0, 0.0, 0.98);
      float sourceEmission = 0.0;
      float centerAngle = angleDegrees * 0.0174532925
          + sin(animationPhase) * 0.13962634 * motion;
      float rayAngle = atan(rayVector.y, rayVector.x);
      float angleDelta = atan(sin(rayAngle - centerAngle), cos(rayAngle - centerAngle));
      float halfSpread = max(0.08726646, spreadDegrees * 0.008726646);
      float softness = clamp(softnessAmount / 100.0, 0.1, 1.0);
      float blurAmount = clamp(blur / 100.0, 0.0, 1.0);
      float angularSoftness = min(halfSpread * 0.7,
          mix(0.006, 0.065, softness) + blurAmount * 0.055);
      float fan = 1.0 - smoothstep(max(0.0, halfSpread - angularSoftness),
          halfSpread, abs(angleDelta));
      if (fan > 0.001) {
        for (int sampleIndex = 0; sampleIndex < 6; sampleIndex++) {
          float sampleT = (float(sampleIndex) + 1.0) / 6.0;
          vec2 samplePosition = mix(topLeftPosition, raySourceUv, sampleT);
          vec2 sampleUv = vec2(samplePosition.x, 1.0 - samplePosition.y);
          vec2 samplePoint = vec2(originX, originY)
              + sampleUv * vec2(imageWidth, imageHeight);
          vec3 sampleColor = sample(source, samplerTransform(source, samplePoint)).rgb;
          float sampleLuma = dot(sampleColor, vec3(0.2126, 0.7152, 0.0722));
          float emission = smoothstep(sourceThreshold,
              min(sourceThreshold + 0.18, 1.0), sampleLuma);
          sourceEmission = max(sourceEmission, emission);
        }
      }
      float rayCoordinate = angleDelta / halfSpread;
      float spoke = 0.5 + 0.5 * cos(rayCoordinate * max(rayCount, 1.0) * 3.14159265);
      float sharpness = mix(18.0, 1.8, max(softness, blurAmount));
      float rayPattern = pow(max(spoke, 0.0), sharpness);
      float maximumDistance = max(0.15,
          length(vec2(frameWidth, frameHeight)) * rayLength / 100.0);
      float lengthFade = 1.0 - smoothstep(maximumDistance * 0.72,
          maximumDistance, rayDistance);
      float startFade = smoothstep(0.015, 0.12, rayDistance);
      float haze = exp(-rayDistance * rayDistance
          / max(maximumDistance * maximumDistance * 0.34, 0.01));
      float sourceBloom = exp(-rayDistance * rayDistance / 0.025) * sourceEmission;
      vec3 tint = vec3(1.0, 0.34, 0.08);
      if (colorPreset >= 0.5 && colorPreset < 1.5) tint = vec3(1.0, 0.62, 0.19);
      else if (colorPreset >= 1.5 && colorPreset < 2.5) tint = vec3(1.0, 0.94, 0.78);
      else if (colorPreset >= 2.5) tint = vec3(0.2, 0.42, 1.0);
      vec3 hotTint = mix(tint, vec3(1.0), 0.62);
      float pulse = 0.94 + 0.06 * (0.5 + 0.5 * sin(animationPhase));
      float strength = clamp(intensity / 100.0 * pulse, 0.0, 1.0);
      float atmosphere = clamp(atmosphereAmount / 100.0, 0.0, 1.0);
      float dust = 0.5 + 0.25 * sin(normalized.x * 27.0 + animationPhase * 1.2)
          + 0.25 * sin(normalized.y * 19.0 - animationPhase * 0.8);
      float atmosphereModulation = mix(1.0, 0.38 + dust * 0.8, atmosphere);
      vec3 rays = tint * (fan * rayPattern * lengthFade * startFade * 0.92
          + fan * haze * 0.2) * sourceEmission * atmosphereModulation;
      rays += hotTint * sourceBloom * 0.78;
      rays *= strength;
      rays = clamp(rays, 0.0, 1.0);
      vec3 rayScreen = vec3(1.0) - (vec3(1.0) - base.rgb) * (vec3(1.0) - rays);
      return vec4(rayScreen, base.a);
    }
    """)
  private static let lightSweepKernel = CIKernel(source: """
    kernel vec4 cinerokLightSweep(sampler source, float directionX, float directionY,
        float progress, float widthPercent, float shape, float intensity,
        float edgeIntensity, float edgeThickness, float colorPreset, float reception,
        float originX, float originY, float imageWidth, float imageHeight) {
      vec2 p = destCoord();
      vec2 uv = (p - vec2(originX, originY)) / vec2(imageWidth, imageHeight);
      vec4 base = sample(source, samplerTransform(source, p));
      if (progress < 0.0 || progress > 1.0) return base;
      float aspect = max(imageWidth / max(imageHeight, 1.0), 0.0001);
      float shortSideScale = min(aspect, 1.0);
      float frameWidth = aspect / shortSideScale;
      float frameHeight = 1.0 / shortSideScale;
      vec2 direction = normalize(vec2(directionX, directionY));
      vec2 topLeftUv = vec2(uv.x, 1.0 - uv.y);
      vec2 sweepPosition = topLeftUv * vec2(frameWidth, frameHeight);
      float projection = dot(sweepPosition, direction);
      float projectedX = direction.x * frameWidth;
      float projectedY = direction.y * frameHeight;
      float projectionMin = min(0.0, projectedX) + min(0.0, projectedY);
      float projectionMax = max(0.0, projectedX) + max(0.0, projectedY);
      float easedProgress = progress * progress * (3.0 - 2.0 * progress);
      float halfWidth = max(0.004,
          min(frameWidth, frameHeight) * widthPercent * 0.005);
      float travelPadding = halfWidth * 4.5;
      float sweepCenter = mix(
          projectionMin - travelPadding,
          projectionMax + travelPadding,
          easedProgress);
      float bandPosition = abs(projection - sweepCenter) / halfWidth;
      float beamProfile = shape < 0.5
          ? max(0.0, 1.0 - bandPosition)
          : shape < 1.5
          ? exp(-bandPosition * bandPosition * 2.4)
          : pow(max(0.0, 1.0 - bandPosition), 7.0);
      float halo = exp(-bandPosition * bandPosition * 0.22) * 0.16;
      float core = exp(-bandPosition * bandPosition * 10.0) * 0.28;
      vec3 tint = vec3(1.0);
      if (colorPreset >= 0.5 && colorPreset < 1.5) tint = vec3(1.0, 0.78, 0.55);
      else if (colorPreset >= 1.5 && colorPreset < 2.5) tint = vec3(0.65, 0.82, 1.0);
      else if (colorPreset >= 2.5) tint = vec3(1.0, 0.72, 0.28);
      vec2 uvStep = direction * vec2(shortSideScale / aspect, shortSideScale)
          * (edgeThickness * 0.001);
      vec2 aheadUv = clamp(topLeftUv + uvStep, vec2(0.0), vec2(1.0));
      vec2 behindUv = clamp(topLeftUv - uvStep, vec2(0.0), vec2(1.0));
      vec2 aheadPoint = vec2(originX, originY)
          + vec2(aheadUv.x, 1.0 - aheadUv.y) * vec2(imageWidth, imageHeight);
      vec2 behindPoint = vec2(originX, originY)
          + vec2(behindUv.x, 1.0 - behindUv.y) * vec2(imageWidth, imageHeight);
      vec3 aheadColor = sample(source, samplerTransform(source, aheadPoint)).rgb;
      vec3 behindColor = sample(source, samplerTransform(source, behindPoint)).rgb;
      float aheadLuma = dot(aheadColor, vec3(0.2126, 0.7152, 0.0722));
      float behindLuma = dot(behindColor, vec3(0.2126, 0.7152, 0.0722));
      float edge = max(0.0, aheadLuma - behindLuma) * edgeIntensity / 100.0;
      float strength = clamp(intensity / 100.0, 0.0, 1.0);
      vec3 sweepLight = tint * ((beamProfile + halo) * strength);
      sweepLight += vec3(1.0) * (core + edge * beamProfile) * strength;
      sweepLight = clamp(sweepLight, 0.0, 1.0);
      vec3 result = reception >= 0.5
          ? min(base.rgb + sweepLight, vec3(1.0))
          : vec3(1.0) - (vec3(1.0) - base.rgb) * (vec3(1.0) - sweepLight);
      return vec4(result, base.a);
    }
    """)
  private static let orbitLoopKernel = CIKernel(source: """
    kernel vec4 cinerokOrbitLoop(sampler source, vec4 orbitSource, vec4 orbitShape,
        vec4 orbitAnimation, vec4 orbitQuality, vec4 orbitLight, vec4 orbitColor,
        float mixAmount, float timeSeconds, float pulseSpeed, float originX, float originY,
        float imageWidth, float imageHeight) {
      vec2 p = destCoord();
      vec2 uv = (p - vec2(originX, originY)) / vec2(imageWidth, imageHeight);
      vec4 base = sample(source, samplerTransform(source, p));
      float aspect = max(imageWidth / max(imageHeight, 1.0), 0.0001);
      float shortSide = min(aspect, 1.0);
      vec2 frameSize = vec2(aspect / shortSide, 1.0 / shortSide);
      vec2 pixel = vec2(uv.x, 1.0 - uv.y) * frameSize;
      vec2 center = orbitSource.xy / 100.0 * frameSize;
      float rx = max(0.025, orbitSource.z / 100.0 / shortSide);
      float ry = max(0.02, orbitSource.w / 100.0 / shortSide);
      float ax = orbitShape.z * 0.0174532925;
      float ay = orbitShape.w * 0.0174532925;
      float az = orbitAnimation.x * 0.0174532925;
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
      float count = clamp(floor(orbitShape.x + 0.5), 1.0, 5.0);
      float phase = mod(timeSeconds * orbitLight.w, 1.0) * 6.2831853
          + orbitAnimation.y * 0.0174532925;
      float pulsePhase = phase * max(pulseSpeed, 0.0);
      float pulse = 1.0 + orbitLight.z * 0.01 * sin(pulsePhase);
      float spacing = orbitShape.y / 100.0 / shortSide;
      float trailLength = clamp(orbitQuality.x / 100.0, 0.08, 0.95) * 6.2831853;
      float thickness = max(0.001, orbitQuality.y / 100.0 / shortSide);
      float decay = mix(0.65, 3.6, clamp(orbitQuality.z / 100.0, 0.0, 1.0));
      float turbulence = clamp(orbitColor.z / 100.0, 0.0, 1.0);
      float perspective = clamp(orbitColor.y / 100.0, 0.0, 1.0);
      vec3 coreTint = vec3(1.0, 0.91, 0.70);
      if (orbitColor.x >= 0.5 && orbitColor.x < 1.5) coreTint = vec3(1.0);
      else if (orbitColor.x >= 1.5 && orbitColor.x < 2.5) coreTint = vec3(1.0, 0.68, 0.20);
      else if (orbitColor.x >= 2.5 && orbitColor.x < 3.5) coreTint = vec3(0.30, 0.92, 1.0);
      else if (orbitColor.x >= 3.5) coreTint = vec3(0.30, 0.48, 1.0);
      vec3 glowTint = vec3(1.0, 0.57, 0.12);
      if (orbitAnimation.w >= 0.5 && orbitAnimation.w < 1.5) glowTint = vec3(1.0, 0.34, 0.08);
      else if (orbitAnimation.w >= 1.5 && orbitAnimation.w < 2.5) glowTint = vec3(0.12, 0.75, 1.0);
      else if (orbitAnimation.w >= 2.5 && orbitAnimation.w < 3.5) glowTint = vec3(0.12, 0.34, 1.0);
      else if (orbitAnimation.w >= 3.5) glowTint = vec3(1.0, 0.12, 0.62);
      vec3 light = vec3(0.0);
      float alpha = 0.0;
      for (int i = 0; i < 5; i++) {
        if (float(i) < count) {
          float offset = (float(i) - (count - 1.0) * 0.5) * spacing;
          float orbitRx = max(0.02, rx + offset);
          float orbitRy = max(0.02, ry + offset * ry / max(rx, 0.02));
          float head = (orbitAnimation.z < 0.0 ? -1.0 : 1.0)
              * (phase + float(i) * 6.2831853 / count);
          float tail = mod((orbitAnimation.z < 0.0 ? -1.0 : 1.0)
              * (head - angle) + 6.2831853, 6.2831853);
          float along = tail / max(trailLength, 0.001);
          float wobble = sin(angle * 5.0 + phase * 0.35 + float(i)) * turbulence * thickness * 0.8;
          float depth = basisX.z * cos(angle) + basisY.z * sin(angle);
          float depthScale = clamp(1.0 + depth * perspective * 0.28, 0.68, 1.32);
          float orbitRadius = length(vec2(basisX.x * cos(angle) + basisY.x * sin(angle),
              basisX.y * cos(angle) + basisY.y * sin(angle))) * depthScale;
          float localRadius = length(vec2(orbitRx * cos(angle), orbitRy * sin(angle)));
          float distancePath = abs(radial - max(0.02,
              orbitRadius + (localRadius - orbitRadius) * (1.0 - perspective * 0.25)));
          float width = thickness * depthScale;
          float ribbon = 1.0 - smoothstep(width * 0.45, width * 1.65, max(0.0, distancePath + wobble));
          float tailFade = (1.0 - smoothstep(0.90, 1.0, along)) * exp(-along * decay);
          float halo = exp(-distancePath * distancePath
              / max(orbitLight.y * orbitLight.y * 0.0001, width * width * 18.0));
          vec2 headPoint = vec2(basisX.x * cos(head) + basisY.x * sin(head),
              basisX.y * cos(head) + basisY.y * sin(head)) * depthScale;
          float core = exp(-dot(delta - headPoint, delta - headPoint)
              / max(width * width * 3.0, 0.00001));
          float amount = max(0.0, orbitLight.x / 100.0) * pulse;
          light += glowTint * (ribbon * tailFade * amount * 0.78 + halo * tailFade * amount * 0.22);
          light += coreTint * (core * amount * 1.8 + ribbon * tailFade * amount * 0.30);
          alpha = max(alpha, clamp(ribbon * tailFade * amount + core * amount, 0.0, 1.0));
        }
      }
      light = clamp(light, 0.0, 1.0);
      vec3 result = orbitColor.w < 0.5 ? min(base.rgb + light, vec3(1.0))
          : orbitColor.w < 1.5
          ? vec3(1.0) - (vec3(1.0) - base.rgb) * (vec3(1.0) - light)
          : mix(base.rgb, light, clamp(alpha, 0.0, 1.0));
      return vec4(mix(base.rgb, result, clamp(mixAmount, 0.0, 1.0)), base.a);
    }
    """)
  private static let waveLoopKernel = CIKernel(source: """
    kernel vec4 cinerokWaveLoop(sampler source, vec4 waveSource, vec4 waveShape,
        vec4 waveAnimation, vec4 waveQuality, vec4 waveLight, float mixAmount,
        float timeSeconds, float speed, float phaseOffset, float pulseAmount,
        float blendMode, float originX, float originY, float imageWidth, float imageHeight) {
      vec2 p = destCoord();
      vec2 uv = (p - vec2(originX, originY)) / vec2(imageWidth, imageHeight);
      vec4 base = sample(source, samplerTransform(source, p));
      float aspect = max(imageWidth / max(imageHeight, 1.0), 0.0001);
      float shortSide = min(aspect, 1.0);
      vec2 frameSize = vec2(aspect / shortSide, 1.0 / shortSide);
      vec2 point = vec2(uv.x, 1.0 - uv.y) * frameSize;
      vec2 center = waveSource.xy / 100.0 * frameSize;
      float angle = waveShape.w * 0.0174532925;
      vec2 axis = vec2(cos(angle), sin(angle));
      vec2 normal = vec2(-axis.y, axis.x);
      vec2 relative = point - center;
      float axisLength = max(frameSize.x, frameSize.y) * waveShape.x / 100.0;
      float along = dot(relative, axis) / max(axisLength, 0.001) + 0.5;
      float across = dot(relative, normal);
    float count = clamp(floor(waveShape.y + 0.5), 1.0, 5.0);
      float frequency = clamp(floor(waveSource.w + 0.5), 1.0, 8.0);
      float amplitude = waveSource.z / 100.0 / shortSide;
      float spacing = waveShape.z / 100.0 / shortSide;
      float phase = fract(timeSeconds * speed + phaseOffset / 360.0);
      float phaseRadians = phase * 6.2831853;
      float direction = waveAnimation.x;
      float loopMode = waveAnimation.y;
      float head = loopMode < 0.5
          ? mod(direction < 0.0 ? 1.0 - phase : phase, 1.0)
          : loopMode < 1.5
          ? (direction < 0.0 ? 1.0 - (0.5 - 0.5 * cos(phaseRadians))
              : 0.5 - 0.5 * cos(phaseRadians))
          : mod(phaseOffset / 360.0, 1.0);
      float travelDirection = loopMode > 0.5 && loopMode < 1.5 && phase > 0.5
          ? -direction : direction;
      float trailLength = clamp(waveQuality.x / 100.0, 0.05, 0.9);
      float decay = mix(0.35, 4.0, clamp(waveQuality.y / 100.0, 0.0, 1.0));
      float thickness = max(0.001, waveQuality.z / 100.0 / shortSide);
      float turbulence = fract(waveQuality.w) * 100.0;
      float gradientMode = floor(waveQuality.w + 0.001);
      float softness = clamp(waveLight.w, 0.0, 1.0);
      float pulse = 1.0 + clamp(pulseAmount, 0.0, 1.0) * sin(phaseRadians);
      vec3 coreTint = vec3(0.10, 0.78, 1.0);
      float coreColorIndex = waveAnimation.z;
      if (coreColorIndex >= 0.5 && coreColorIndex < 1.5) coreTint = vec3(1.0);
      else if (coreColorIndex >= 1.5 && coreColorIndex < 2.5) coreTint = vec3(1.0, 0.62, 0.12);
      else if (coreColorIndex >= 2.5 && coreColorIndex < 3.5) coreTint = vec3(0.18, 0.38, 1.0);
      else if (coreColorIndex >= 3.5) coreTint = vec3(1.0, 0.12, 0.62);
      vec3 glowTint = vec3(0.10, 0.78, 1.0);
      float glowColorIndex = waveAnimation.w;
      if (glowColorIndex >= 0.5 && glowColorIndex < 1.5) glowTint = vec3(0.10, 0.38, 1.0);
      else if (glowColorIndex >= 1.5 && glowColorIndex < 2.5) glowTint = vec3(1.0, 0.62, 0.12);
      else if (glowColorIndex >= 2.5 && glowColorIndex < 3.5) glowTint = vec3(0.55, 0.20, 1.0);
      else if (glowColorIndex >= 3.5) glowTint = vec3(1.0, 0.12, 0.62);
      vec3 light = vec3(0.0);
      float alpha = 0.0;
      for (int i = 0; i < 5; i++) {
        if (float(i) < count && along >= 0.0 && along <= 1.0) {
          float waveHead = fract(head + float(i) / count);
          float offsetPhase = float(i) * 6.2831853 / count;
          float wobble = sin(phaseRadians + along * frequency * 12.56637 + float(i))
              * turbulence * 0.32;
          float pathY = amplitude * sin(along * frequency * 6.2831853 + offsetPhase + wobble)
              + (float(i) - (count - 1.0) * 0.5) * spacing;
          float distancePath = abs(across - pathY);
          float trail = travelDirection < 0.0 ? mod(along - waveHead + 1.0, 1.0)
              : mod(waveHead - along + 1.0, 1.0);
          float trailMask = 1.0 - smoothstep(trailLength * 0.94, trailLength, trail);
          float edgeFade = smoothstep(0.0, 0.035, along) * (1.0 - smoothstep(0.965, 1.0, along));
          float tailFade = exp(-trail / max(trailLength, 0.001) * decay);
          float spatialFade = pow(max(sin(along * 3.14159265), 0.0), 0.55);
          float bodyStrength = edgeFade * spatialFade * (0.62 + 0.38 * trailMask * tailFade);
          float width = thickness * mix(1.25, 0.48, clamp(trail / max(trailLength, 0.001), 0.0, 1.0));
          float filament = 1.0 - smoothstep(width * mix(0.35, 1.0, softness),
              width * mix(1.15, 2.5, softness), distancePath);
          float glowRadius = max(waveLight.z / 100.0 / shortSide, width * 2.0);
          float glow = exp(-distancePath * distancePath
              / max(glowRadius * glowRadius, width * width * 32.0));
          float headY = amplitude * sin(waveHead * frequency * 6.2831853 + offsetPhase
              + sin(phaseRadians + waveHead * frequency * 12.56637 + float(i))
                  * turbulence * 0.32)
              + (float(i) - (count - 1.0) * 0.5) * spacing;
          float headDistance = length(vec2((along - waveHead) * axisLength, across - headY));
          float core = exp(-headDistance * headDistance / max(width * width * 2.5, 0.00001));
          float coreFilament = 1.0 - smoothstep(width * 0.08, width * 0.5, distancePath);
          float intensity = clamp(waveLight.x * waveLight.y * pulse, 0.0, 1.0);
          vec3 tint = mix(glowTint, coreTint, 0.42);
          if (gradientMode > 0.5 && gradientMode < 1.5)
              tint = mix(glowTint, coreTint, clamp(trail / max(trailLength, 0.001), 0.0, 1.0));
          else if (gradientMode >= 1.5)
              tint = 0.5 + 0.5 * sin(vec3(along * frequency * 6.2831853,
                  along * frequency * 6.2831853 + 2.094, along * frequency * 6.2831853 + 4.188));
          light += tint * (filament * bodyStrength * intensity * 0.72
              + glow * bodyStrength * intensity * 0.24);
          light += mix(coreTint, vec3(1.0), 0.64)
              * coreFilament * bodyStrength * intensity * 0.82;
          light += coreTint * core * intensity * edgeFade * 0.46;
          alpha = max(alpha, clamp((filament * bodyStrength
              + coreFilament * bodyStrength * 0.64 + core * edgeFade * 0.32)
              * intensity, 0.0, 1.0));
        }
      }
      light = clamp(light, 0.0, 1.0);
      vec3 result = blendMode < 0.5 ? mix(base.rgb, light, alpha)
          : blendMode < 1.5 ? min(base.rgb + light, vec3(1.0))
          : vec3(1.0) - (vec3(1.0) - base.rgb) * (vec3(1.0) - light);
      return vec4(mix(base.rgb, result, clamp(mixAmount, 0.0, 1.0)), base.a);
    }
    """)
  private static let lightGlitchBurstKernel = CIKernel(source: """
    float cinerokBurstHash(float seed, float salt) {
      float value = fract(seed + salt * 0.61803398875);
      return fract((value + 0.1031) * (value * 17.0 + 0.11369));
    }
    vec3 cinerokBurstHue(float hue) {
      vec3 p = abs(fract(hue + vec3(0.0, 0.6666667, 0.3333333)) * 6.0 - 3.0);
      return clamp(p - 1.0, 0.0, 1.0);
    }
    vec3 cinerokBurstTint(float colorMode, float seed, float along) {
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
      if (colorMode < 1.5) return cinerokBurstHue(fract(0.035 + hue * 0.12)) * vec3(1.0, 0.88, 0.72);
      if (colorMode < 2.5) return cinerokBurstHue(fract(0.48 + hue * 0.20)) * vec3(0.72, 0.90, 1.0);
      if (colorMode < 3.5) return cinerokBurstHue(hue) * 1.15;
      if (colorMode < 4.5) return vec3(0.90, 0.97, 1.0);
      return cinerokBurstHue(fract(hue + along * 0.36));
    }
    kernel vec4 cinerokLightGlitchBurst(sampler source, vec4 burstSettings,
        vec4 burstAnimation, vec4 imageBounds, float mixAmount) {
      vec2 p = destCoord();
      vec4 base = sample(source, samplerTransform(source, p));
      float aspect = max(imageBounds.z / max(imageBounds.w, 1.0), 0.0001);
      float shortSide = min(aspect, 1.0);
      vec2 frameSize = vec2(aspect / shortSide, 1.0 / shortSide);
      vec2 uv = (p - imageBounds.xy) / imageBounds.zw;
      vec2 point = vec2(uv.x, 1.0 - uv.y) * frameSize;
      float mode = floor(burstSettings.x + 0.5);
      float intensity = clamp(burstSettings.y, 0.0, 1.0);
      float speed = clamp(burstSettings.z, 0.2, 2.0);
      float frequency = clamp(burstSettings.w, 0.15, 3.0);
      float colorMode = floor(burstAnimation.x + 0.5);
      float seed = burstAnimation.y;
      float phase = clamp(burstAnimation.z, 0.0, 0.999999);
      float diagonal = length(frameSize);
      vec2 center = frameSize * 0.5;
      vec3 light = vec3(0.0);
      float count = mode > 6.5 ? 8.0 : mode > 4.5 ? 7.0 : 5.0;
      for (int i = 0; i < 8; i++) {
        if (float(i) < count) {
          float index = float(i);
          float r0 = cinerokBurstHash(seed, index * 11.1 + 1.0);
          float r1 = cinerokBurstHash(seed, index * 17.7 + 2.0);
          float r2 = cinerokBurstHash(seed, index * 23.3 + 3.0);
          float r3 = cinerokBurstHash(seed, index * 29.9 + 4.0);
          float start = 0.02 + r0 * 0.12 + index / count * 0.04;
          float duration = 0.45 + r1 * 0.35;
          float life = (phase - start) / duration;
          if (life >= 0.0 && life <= 1.0) {
            float envelope = smoothstep(0.0, 0.16, life) * (1.0 - smoothstep(0.66, 1.0, life));
            float motion = smoothstep(0.0, 1.0, clamp(life * (0.62 + speed * 0.40), 0.0, 1.0));
            float angle = (r0 - 0.5) * 1.05;
            vec2 origin = vec2(mix(0.12, 0.88, r1) * frameSize.x,
                mix(0.12, 0.88, r2) * frameSize.y);
            float curve = 0.0;
            if (mode < 0.5) {
              angle = r0 < 0.5 ? 0.0 : 3.14159265;
              origin = vec2(r0 < 0.5 ? -0.14 : frameSize.x + 0.14, mix(0.08, 0.92, r1) * frameSize.y);
            } else if (mode < 1.5) {
              angle = r0 < 0.5 ? 1.5707963 : -1.5707963;
              origin = vec2(mix(0.08, 0.92, r1) * frameSize.x, r0 < 0.5 ? -0.14 : frameSize.y + 0.14);
            } else if (mode < 2.5) {
              angle = (r0 < 0.5 ? 1.0 : -1.0) * (0.58 + r1 * 0.38);
              origin = vec2(r0 < 0.5 ? -0.12 : frameSize.x + 0.12, mix(0.12, 0.88, r2) * frameSize.y);
            } else if (mode < 3.5) {
              angle = r0 < 0.5 ? 0.0 : 3.14159265;
              origin = vec2(r0 < 0.5 ? -0.12 : frameSize.x + 0.12, mix(0.12, 0.88, r2) * frameSize.y);
              curve = (r1 < 0.5 ? -1.0 : 1.0) * (0.12 + r2 * 0.28);
            } else if (mode < 4.5) {
              float edge = floor(r0 * 4.0);
              origin = edge < 0.5 ? vec2(frameSize.x * r1, -0.08)
                : edge < 1.5 ? vec2(frameSize.x + 0.08, frameSize.y * r1)
                : edge < 2.5 ? vec2(frameSize.x * r1, frameSize.y + 0.08)
                : vec2(-0.08, frameSize.y * r1);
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
            float width = diagonal * (0.0016 + cinerokBurstHash(seed, index * 31.3 + 5.0) * 0.0048)
                * (0.58 + intensity * 0.9) * (mode > 6.5 ? 0.82 : 1.0);
            float tailProfile = exp(-max(-along, 0.0) / max(trailLength * 0.34, 0.001));
            float headProfile = exp(-pow(max(along, 0.0) / max(streakLength * 0.42, 0.001), 2.0));
            float lengthProfile = along < 0.0 ? tailProfile : headProfile;
            float filament = exp(-distanceFromPath * distanceFromPath / max(width * width * 1.4, 0.000001));
            float halo = exp(-distanceFromPath * distanceFromPath / max(width * width * 30.0, 0.000001));
            float core = exp(-dot(relative, relative) / max(width * width * 5.0, 0.000001));
            float flicker = 0.92 + 0.08 * sin(phase * 6.2831853 + index * 2.1 + r3 * 6.0);
            float amount = envelope * intensity * (0.72 + r2 * 0.38) * flicker;
            vec3 tint = cinerokBurstTint(colorMode, seed + index * 0.071,
                clamp(-along / max(trailLength, 0.001), 0.0, 1.0));
            light += tint * (filament * lengthProfile * amount * 0.82 + halo * lengthProfile * amount * 0.24);
            light += mix(tint, vec3(1.0), 0.52) * core * amount * 1.55;
          }
        }
      }
      light = clamp(light, 0.0, 1.0);
      vec3 result = min(base.rgb + light, vec3(1.0));
      return vec4(mix(base.rgb, result, clamp(mixAmount, 0.0, 1.0)), base.a);
    }
    """)
  private static let cinematicFlareKernel = CIKernel(source: """
    vec3 cinerokFlareTint(float mode, float seed) {
      if (mode < 0.5) return vec3(1.0, 0.68, 0.27);
      if (mode < 1.5) return vec3(0.28, 0.68, 1.0);
      if (mode < 2.5) return vec3(0.94, 0.98, 1.0);
      vec3 p = abs(fract(seed + vec3(0.0, 0.6666667, 0.3333333)) * 6.0 - 3.0);
      return clamp(p - 1.0, 0.0, 1.0) * 1.08;
    }
    kernel vec4 cinerokCinematicFlare(sampler source, vec4 flareSettings,
        vec4 flareTiming, vec4 imageBounds, float mixAmount) {
      vec2 p = destCoord();
      vec4 base = sample(source, samplerTransform(source, p));
      float aspect = max(imageBounds.z / max(imageBounds.w, 1.0), 0.0001);
      float shortSide = min(aspect, 1.0);
      vec2 frameSize = vec2(aspect / shortSide, 1.0 / shortSide);
      vec2 uv = (p - imageBounds.xy) / imageBounds.zw;
      vec2 point = vec2(uv.x, 1.0 - uv.y) * frameSize;
      vec2 center = frameSize * 0.5;
      float mode = floor(flareSettings.x + 0.5);
      float intensity = clamp(flareSettings.y, 0.0, 1.0);
      float colorMode = floor(flareSettings.z + 0.5);
      float seed = flareSettings.w;
      float phase = clamp(flareTiming.x, 0.0, 0.999999);
      float opticalStyle = floor(flareTiming.y + 0.5);
      float eased = phase * phase * (3.0 - 2.0 * phase);
      float envelope = pow(max(sin(phase * 3.14159265), 0.0), 0.65);
      vec2 sourcePoint = center;
      float streakAngle = 0.0;
      if (mode < 0.5) sourcePoint = vec2(mix(-0.12, 1.12, eased) * frameSize.x, frameSize.y * 0.42);
      else if (mode < 1.5) {
        sourcePoint = vec2(frameSize.x * 0.55, mix(1.12, -0.12, eased) * frameSize.y);
      } else if (mode < 2.5) {
        sourcePoint = vec2(mix(-0.10, 1.10, eased) * frameSize.x,
          mix(1.08, -0.08, eased) * frameSize.y);
        streakAngle = -0.7853982;
      } else if (mode < 3.5) {
        float edge = floor(seed * 4.0);
        if (edge < 0.5) sourcePoint = vec2(mix(-0.08, 0.58, eased) * frameSize.x, frameSize.y * 0.24);
        else if (edge < 1.5) sourcePoint = vec2(mix(1.08, 0.42, eased) * frameSize.x, frameSize.y * 0.76);
        else if (edge < 2.5) sourcePoint = vec2(frameSize.x * 0.76, mix(-0.08, 0.58, eased) * frameSize.y);
        else sourcePoint = vec2(frameSize.x * 0.24, mix(1.08, 0.42, eased) * frameSize.y);
        // Keep the anamorphic streak aligned to the lens even when the source enters vertically.
      } else if (mode < 4.5) {
        sourcePoint = vec2(frameSize.x * 0.52, frameSize.y * 0.45);
        envelope = 0.55 + 0.45 * (0.5 + 0.5 * sin(phase * 6.2831853));
        if (opticalStyle > 0.5) sourcePoint = vec2(frameSize.x * 0.27, frameSize.y * 0.57);
      } else {
        sourcePoint = center + vec2(frameSize.x * 0.36 * sin(phase * 6.2831853),
          frameSize.y * 0.28 * sin(phase * 12.5663706 + 0.6));
        streakAngle = 0.08 * sin(phase * 6.2831853);
      }
      float alpha = intensity * envelope;
      if (alpha <= 0.002) return base;
      vec3 tint = opticalStyle > 0.5 ? vec3(0.15, 0.67, 1.0) : cinerokFlareTint(colorMode, phase);
      vec2 axis = vec2(cos(streakAngle), sin(streakAngle));
      vec2 relative = point - sourcePoint;
      float radialDistance = length(relative);
      float diagonal = length(frameSize);
      float coreRadius = shortSide * (0.012 + intensity * 0.012);
      float glowRadius = shortSide * (0.12 + intensity * 0.08);
      float bloom = exp(-radialDistance * radialDistance / max(glowRadius * glowRadius, 0.00001));
      float core = exp(-radialDistance * radialDistance / max(coreRadius * coreRadius, 0.000001));
      float along = dot(relative, axis);
      float across = abs(dot(relative, vec2(-axis.y, axis.x)));
      float streak = exp(-across * across / max(pow(shortSide * 0.008, 2.0), 0.000001));
      streak *= 1.0 - smoothstep(diagonal * 0.48, diagonal * 0.72, abs(along));
      vec3 light = tint * bloom * alpha * 0.44;
      light += mix(tint, vec3(1.0), 0.65) * core * alpha * 2.2;
      light += mix(tint, vec3(1.0), 0.32) * streak * alpha * 0.62;
      if (opticalStyle > 0.5) {
        float cyanLine = exp(-pow((across - shortSide * 0.005) / max(shortSide * 0.002, 0.0001), 2.0));
        float violetLine = exp(-pow((across + shortSide * 0.006) / max(shortSide * 0.0026, 0.0001), 2.0));
        float lineFade = 1.0 - smoothstep(diagonal * 0.30, diagonal * 0.72, abs(along));
        light += vec3(0.10, 0.62, 1.0) * cyanLine * lineFade * alpha * 0.34;
        light += vec3(0.36, 0.18, 0.82) * violetLine * lineFade * alpha * 0.17;
        vec2 secondary = sourcePoint + vec2(0.0, -frameSize.y * 0.30);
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
      vec2 ghostAxis = center - sourcePoint;
      float ghostAxisLength = length(ghostAxis);
      vec2 ghostDirection = ghostAxisLength > 0.0001 ? ghostAxis / ghostAxisLength : vec2(1.0, 0.0);
      for (int i = 1; i <= 4; i++) {
        float fi = float(i);
        float t = fi * 0.31;
        vec2 ghostCenter = sourcePoint + ghostAxis * t;
        float ghostRadius = shortSide * (0.010 + mod(fi, 2.0) * 0.009);
        vec2 ghostRelative = point - ghostCenter;
        float ghostAspect = mod(fi, 2.0) < 0.5 ? 1.45 : 0.82;
        float ghostAlong = dot(ghostRelative, axis) / max(ghostRadius * ghostAspect, 0.0001);
        float ghostAcross = dot(ghostRelative, vec2(-axis.y, axis.x)) * ghostAspect / max(ghostRadius, 0.0001);
        float ghostDistance = length(vec2(ghostAlong, ghostAcross));
        float ring = exp(-pow((ghostDistance - 1.0) / 0.28, 2.0));
        float fill = exp(-ghostDistance * ghostDistance * 5.0);
        float redRing = exp(-pow((length(vec2(ghostAlong - 0.055, ghostAcross)) - 1.0) / 0.28, 2.0));
        float blueRing = exp(-pow((length(vec2(ghostAlong + 0.055, ghostAcross)) - 1.0) / 0.28, 2.0));
        vec3 ghostTint = cinerokFlareTint(colorMode, phase + fi * 0.19);
        vec3 ghostColor = ghostTint * ring * 0.12
          + vec3(ghostTint.r * redRing, ghostTint.g * ring, ghostTint.b * blueRing) * 0.035
          + mix(ghostTint, vec3(1.0), 0.25) * fill * 0.045;
        light += ghostColor * alpha * (1.0 - fi * 0.12);
      }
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
      vec3 highlightHeadroom = clamp(vec3(1.0) - base.rgb, 0.0, 1.0);
      vec3 result = base.rgb + highlightHeadroom * (vec3(1.0) - exp(-light));
      return vec4(mix(base.rgb, result, clamp(mixAmount, 0.0, 1.0)), base.a);
    }
    """)
  private static let proceduralGlitchKernel = CIKernel(source: """
    float cinerokProcHash(vec2 p) {
      vec3 p3 = fract(vec3(p.xyx) * 0.1031);
      p3 += dot(p3, p3.yzx + 33.33);
      return fract((p3.x + p3.y) * p3.z);
    }
    vec3 cinerokProcColor(float selector) {
      float band = mod(floor(selector * 6.0), 6.0);
      if (band < 1.0) return vec3(0.04, 0.88, 1.0);
      if (band < 2.0) return vec3(1.0, 0.04, 0.62);
      if (band < 3.0) return vec3(0.45, 1.0, 0.08);
      if (band < 4.0) return vec3(1.0, 0.52, 0.04);
      if (band < 5.0) return vec3(0.22, 0.24, 1.0);
      return vec3(0.90, 0.96, 1.0);
    }
    float cinerokProcRect(vec2 uv, vec2 center, vec2 halfSize, float softness) {
      vec2 edge = halfSize - abs(uv - center);
      return smoothstep(-softness, softness, min(edge.x, edge.y));
    }
    vec4 cinerokProcOver(vec4 front, vec4 back) {
      return front + back * (1.0 - front.a);
    }
    vec4 cinerokBlend(vec4 base, vec4 over, float mode) {
      float ba = clamp(base.a, 0.0, 1.0);
      float oa = clamp(over.a, 0.0, 1.0);
      vec3 cb = ba > 0.00001 ? base.rgb / ba : vec3(0.0);
      vec3 co = oa > 0.00001 ? over.rgb / oa : vec3(0.0);
      vec3 blend = co;
      if (mode >= 0.5 && mode < 1.5) blend = 1.0 - (1.0 - cb) * (1.0 - co);
      else if (mode >= 1.5) blend = min(vec3(1.0), cb + co);
      float alpha = oa + ba * (1.0 - oa);
      vec3 premul = (1.0 - oa) * base.rgb + (1.0 - ba) * over.rgb + ba * oa * blend;
      return vec4(premul, alpha);
    }
    kernel vec4 cinerokProceduralGlitch(sampler source, float timeSeconds,
        float activity, float eventSeed, float eventIndex,
        float useModuleEvents, float streakActivity, float barsActivity,
        float fragmentsActivity, float streakKey, float barsKey, float fragmentsKey,
        float proceduralAmount, float preset, float blendMode,
        float originX, float originY, float imageWidth, float imageHeight) {
      vec2 p = destCoord();
      vec2 size = vec2(max(imageWidth, 1.0), max(imageHeight, 1.0));
      vec4 base = sample(source, samplerTransform(source, p));
      float cyber = 1.0 - step(0.5, abs(preset - 0.0));
      float impact = 1.0 - step(0.5, abs(preset - 4.0));
      float vhs = 1.0 - step(0.5, abs(preset - 2.0));
      float failure = 1.0 - step(0.5, abs(preset - 5.0));
      if ((activity <= 0.0001 && streakActivity <= 0.0001
          && barsActivity <= 0.0001 && fragmentsActivity <= 0.0001)
          || proceduralAmount <= 0.0001
          || max(max(cyber, impact), max(vhs, failure)) < 0.5) return base;
      vec2 uv = (p - vec2(originX, originY)) / size;
      vec2 aspect = size / max(min(size.x, size.y), 1.0);
      vec2 centered = (uv - 0.5) * aspect;
      float radius2 = dot(centered, centered);
      vec2 curved = centered * (1.0 + min(radius2, 1.0) * 0.075) / aspect + 0.5;
      float frame = floor(max(timeSeconds, 0.0) * 60.0);
      float eventKey = eventSeed + eventIndex * 17.0;
      float eventTick = floor(max(timeSeconds, 0.0)
          * (12.0 + 18.0 * cyber + 24.0 * impact));
      float frameKey = eventKey + eventTick * 7.13;
      float streakEventKey = useModuleEvents > 0.5 ? streakKey : eventKey;
      float barsEventKey = useModuleEvents > 0.5 ? barsKey : eventKey;
      float fragmentsEventKey = useModuleEvents > 0.5 ? fragmentsKey : eventKey;
      float pulse = clamp(activity * proceduralAmount, 0.0, 1.0);
      float streakPulse = useModuleEvents > 0.5
          ? clamp(streakActivity, 0.0, 1.0) * proceduralAmount : pulse;
      float barsPulse = useModuleEvents > 0.5
          ? clamp(barsActivity, 0.0, 1.0) * proceduralAmount : pulse;
      float fragmentsPulse = useModuleEvents > 0.5
          ? clamp(fragmentsActivity, 0.0, 1.0) * proceduralAmount : pulse;
      vec4 overlay = vec4(0.0);

      // Horizontal digital streaks.
      float row = floor(curved.y * mix(96.0, 180.0, cyber));
      float rowKey = cinerokProcHash(vec2(row + streakEventKey + frameKey, floor(frame / 2.0)));
      float rowCount = mix(96.0, 180.0, cyber);
      float rowY = (row + cinerokProcHash(vec2(row, streakEventKey + 11.0))) / rowCount;
      float lineH = max(1.5 / size.y, mix(0.001, 0.0065,
          cinerokProcHash(vec2(row, streakEventKey + 17.0))));
      float lineStart = fract(cinerokProcHash(vec2(row, streakEventKey + 23.0))
          + timeSeconds * (0.08 + cinerokProcHash(vec2(row, streakEventKey + 29.0)) * 0.48)
          * (cinerokProcHash(vec2(row, streakEventKey + 31.0)) < 0.5 ? -1.0 : 1.0));
      float lineLength = mix(0.06, 0.52, cinerokProcHash(vec2(row, streakEventKey + 37.0)));
      float lineX = fract(curved.x - lineStart + 1.0);
      float streak = step(0.965 - 0.035 * vhs - 0.055 * impact, rowKey)
          * (1.0 - smoothstep(lineH, lineH * 2.0, abs(curved.y - rowY)))
          * step(lineX, lineLength);
      vec3 streakRgb = cinerokProcColor(cinerokProcHash(vec2(row, streakEventKey + 43.0)));
      float streakA = streak * streakPulse * mix(0.72, 0.30, vhs);
      overlay = cinerokProcOver(vec4(streakRgb * streakA, streakA), overlay);

      // Vertical signal bars and independently generated RGB interference.
      float bar = floor(curved.x * 24.0);
      float barKey = cinerokProcHash(vec2(bar + barsEventKey * 1.31, floor(frame / 3.0)));
      float barX = (bar + 0.5 + (barKey - 0.5) * 0.35) / 24.0;
      float barW = max(1.25 / size.x, mix(0.0018, 0.012,
          cinerokProcHash(vec2(bar, barsEventKey + 51.0))));
      float barH = mix(0.12, 0.86, cinerokProcHash(vec2(bar, barsEventKey + 59.0)));
      float barTop = cinerokProcHash(vec2(bar, barsEventKey + 61.0)) * (1.0 - barH);
      float barMask = step(0.89 - 0.05 * cyber - 0.08 * impact, barKey)
          * cinerokProcRect(curved, vec2(barX, barTop + barH * 0.5), vec2(barW, barH * 0.5), 0.0005);
      float segment = step(0.62, fract(curved.y * 18.0 + eventKey * 0.013));
      vec3 barRgb = cinerokProcColor(fract(curved.y * 0.81 + barKey));
      float barA = barMask * barsPulse * mix(0.55, 0.22, vhs);
      overlay = cinerokProcOver(vec4(barRgb * barA * mix(0.72, 1.0, segment), barA), overlay);
      float rgbPhase = fract(curved.y * (18.0 + 12.0 * cyber) + timeSeconds * 1.7
          + cinerokProcHash(vec2(barsEventKey, 79.0)));
      float rgbBand = 1.0 - smoothstep(0.012, 0.035, min(rgbPhase, 1.0 - rgbPhase));
      float rgbGate = step(0.57, cinerokProcHash(vec2(floor(curved.y * 32.0), frameKey + 83.0)));
      vec3 rgbColor = mix(vec3(1.0, 0.03, 0.12), vec3(0.02, 0.78, 1.0),
          step(0.5, fract(curved.y * 7.0 + barsEventKey)));
      float rgbA = rgbBand * rgbGate * barsPulse * mix(0.50, 0.19, vhs);
      overlay = cinerokProcOver(vec4(rgbColor * rgbA, rgbA), overlay);

      // Bright local fragments and fine, animated static.
      vec2 grid = vec2(40.0, 24.0);
      vec2 cell = floor(curved * grid);
      float fragmentKey = cinerokProcHash(cell + vec2(frameKey, fragmentsEventKey * 0.37));
      vec2 center = (cell + 0.5) / grid;
      vec2 fragmentSize = vec2(mix(0.006, 0.040, cinerokProcHash(cell + fragmentsEventKey + 97.0)),
          mix(0.003, 0.025, cinerokProcHash(cell + fragmentsEventKey + 101.0)));
      float fragment = step(0.982 - 0.05 * cyber - 0.06 * impact, fragmentKey)
          * cinerokProcRect(curved, center, fragmentSize, 0.001);
      vec3 fragmentRgb = cinerokProcColor(cinerokProcHash(cell + fragmentsEventKey + 107.0));
      float fragmentA = fragment * fragmentsPulse * mix(0.86, 0.40, vhs);
      overlay = cinerokProcOver(vec4(fragmentRgb * fragmentA, fragmentA), overlay);
      vec2 staticCell = floor(curved * size / 3.0);
      float staticKey = cinerokProcHash(staticCell + vec2(frame, eventKey + 127.0));
      float staticA = step(0.988 - 0.012 * failure, staticKey) * pulse * mix(0.46, 0.28, vhs);
      vec3 staticRgb = cinerokProcColor(cinerokProcHash(staticCell + eventKey + 131.0));
      overlay = cinerokProcOver(vec4(staticRgb * staticA, staticA), overlay);

      // Soft light smear and wide interference bands.
      float smearId = floor(curved.y * 9.0);
      float smearKey = cinerokProcHash(vec2(smearId, floor(frame / 5.0) + eventKey + 139.0));
      float smearY = (smearId + 0.5 + (smearKey - 0.5) * 0.7) / 9.0;
      float smearH = mix(0.003, 0.022, cinerokProcHash(vec2(smearId, eventKey + 149.0)));
      float smearStart = fract(cinerokProcHash(vec2(smearId, eventKey + 151.0)) + timeSeconds * 0.11);
      float smearLen = mix(0.10, 0.48, cinerokProcHash(vec2(smearId, eventKey + 157.0)));
      float smearX = fract(curved.x - smearStart + 1.0);
      float smear = step(0.91, smearKey)
          * (1.0 - smoothstep(smearH, smearH * 2.2, abs(curved.y - smearY)))
          * step(smearX, smearLen);
      vec3 smearRgb = cinerokProcColor(smearKey);
      float smearA = smear * pulse * mix(0.55, 0.24, vhs);
      overlay = cinerokProcOver(vec4(smearRgb * smearA, smearA), overlay);
      float bandId = floor(curved.y * 8.0);
      float bandKey = cinerokProcHash(vec2(bandId, floor(frame / 4.0) + eventKey + 163.0));
      float bandY = (bandId + 0.5 + (bandKey - 0.5) * 0.6) / 8.0;
      float bandH = mix(0.006, 0.045, cinerokProcHash(vec2(bandId, eventKey + 167.0)));
      float band = step(0.70, bandKey) * (1.0 - smoothstep(bandH, bandH * 1.8, abs(curved.y - bandY)));
      vec3 bandRgb = cinerokProcColor(cinerokProcHash(vec2(bandId, eventKey + 173.0)));
      float bandA = band * pulse * mix(0.50, 0.34, vhs);
      overlay = cinerokProcOver(vec4(bandRgb * bandA, bandA), overlay);

      // Localized dropout, scanlines and curved CRT edge shade.
      float dropId = floor(curved.y * 22.0);
      float dropKey = cinerokProcHash(vec2(dropId, floor(frame / 6.0) + eventKey + 179.0));
      float dropStart = cinerokProcHash(vec2(dropId, eventKey + 181.0));
      float dropLength = mix(0.05, 0.34, cinerokProcHash(vec2(dropId, eventKey + 191.0)));
      float dropX = fract(curved.x - dropStart + 1.0);
      float dropH = max(1.5 / size.y, mix(0.002, 0.018, cinerokProcHash(vec2(dropId, eventKey + 193.0))));
      float drop = step(0.965, dropKey) * step(dropX, dropLength)
          * (1.0 - smoothstep(dropH, dropH * 1.8, abs(curved.y - (dropId + 0.5) / 22.0)));
      float dropA = drop * pulse * mix(0.72, 0.50, vhs);
      overlay = cinerokProcOver(vec4(vec3(0.0), dropA), overlay);
      float scanPhase = fract(curved.y * size.y * 0.28 + timeSeconds * 11.0);
      float scanA = (1.0 - smoothstep(0.04, 0.19, scanPhase)) * pulse * mix(0.14, 0.34, vhs);
      float edgeDistance = min(min(curved.x, 1.0 - curved.x), min(curved.y, 1.0 - curved.y));
      float edgeA = (1.0 - smoothstep(0.015, 0.11, edgeDistance)) * pulse * 0.12;
      overlay = cinerokProcOver(vec4(vec3(0.0), edgeA), overlay);
      overlay = cinerokProcOver(vec4(vec3(0.0), scanA), overlay);
      float cappedAlpha = min(overlay.a, 0.88);
      float capScale = cappedAlpha / max(overlay.a, 0.000001);
      overlay.rgb *= capScale * proceduralAmount;
      overlay.a = cappedAlpha * proceduralAmount;
      return cinerokBlend(base, overlay, blendMode);
    }
    """)
  private static let directionalBlurKernel = CIKernel(source: """
    float cinerokPostHash(vec2 p) {
      vec3 p3 = fract(vec3(p.xyx) * 0.1031);
      p3 += dot(p3, p3.yzx + 33.33);
      return fract((p3.x + p3.y) * p3.z);
    }
    kernel vec4 cinerokDirectionalBlur(sampler source, float radius,
        float quality, float directionX, float directionY, float edgeMode,
        float originX, float originY, float imageWidth, float imageHeight,
        float scanlineStrength, float scanlineDensity, float scanlineThickness,
        float scanlineSpeed, float noiseAmount, float noiseStreakAmount,
        float noiseColorMode,
        float timeSeconds, float eventSeed, float eventIndex,
        float quantization, float intensity, float envelope,
        float blockSize, float blockProbability, float blockBehavior, float blockAspect,
        float tuningVersion, float strengthProfile) {
      vec2 p = destCoord();
      vec2 size = vec2(max(imageWidth, 1.0), max(imageHeight, 1.0));
      float gain = strengthProfile < 0.5 ? 0.5 : (strengthProfile < 1.5 ? 1.0
          : (strengthProfile < 2.5 ? 2.0 : 4.0));
      vec2 uv = (p - vec2(originX, originY)) / size;
      vec2 direction = normalize(vec2(directionX, directionY));
      float activity = clamp(intensity, 0.0, 1.0) * clamp(envelope, 0.0, 1.0);
      float eventKey = eventSeed + eventIndex * 17.0;
      vec4 sum = vec4(0.0);
      float totalWeight = 0.0;
      for (int tap = 0; tap < 7; tap++) {
        float includeTap = 1.0;
        if (quality < 0.5 && tap != 0 && tap != 3 && tap != 6) includeTap = 0.0;
        if (quality >= 0.5 && quality < 1.5
            && tap != 0 && tap != 1 && tap != 3 && tap != 5 && tap != 6) includeTap = 0.0;
        float weight = tap == 3 ? 10.0 : ((tap == 1 || tap == 5) ? 4.0 : 1.0);
        if (quality < 0.5) weight = tap == 3 ? 2.0 : 1.0;
        float position = (float(tap) / 6.0 - 0.5) * 2.0;
        if (includeTap > 0.5) {
          vec2 sampleUV = uv + direction * radius * position;
          if (edgeMode < 0.5) sampleUV = clamp(sampleUV, 0.0, 1.0);
          else sampleUV = 1.0 - abs(mod(sampleUV, 2.0) - 1.0);
          vec2 point = vec2(originX, originY) + sampleUV * size;
          sum += sample(source, samplerTransform(source, point)) * weight;
          totalWeight += weight;
        }
      }
      vec4 color = sum / max(totalWeight, 0.0001);
      float linePhase = fract(uv.y * scanlineDensity + timeSeconds * scanlineSpeed);
      float line = 1.0 - step(clamp(scanlineThickness, 0.01, 0.5), linePhase);
      color.rgb *= 1.0 - line * scanlineStrength * 0.16 * activity;
      vec2 noiseCell = floor(uv * size * 0.35) + vec2(eventKey, floor(timeSeconds * 30.0));
      float noiseCoefficient = tuningVersion >= 3.0 ? min(0.30, 0.12 * gain) : 0.12;
      float monoNoise = (cinerokPostHash(noiseCell) - 0.5) * noiseAmount * noiseCoefficient * activity;
      vec3 colorNoise = noiseColorMode < 0.5 ? vec3(monoNoise)
          : (vec3(cinerokPostHash(noiseCell + 17.0), cinerokPostHash(noiseCell + 43.0),
              cinerokPostHash(noiseCell + 89.0)) - 0.5) * noiseAmount * noiseCoefficient * activity;
      float streakRow = floor(uv.y * size.y / 3.0);
      float streakKey = cinerokPostHash(vec2(streakRow + eventKey * 2.7, floor(timeSeconds * 18.0)));
      float streakStart = cinerokPostHash(vec2(streakRow, eventKey + 211.0));
      float streakLength = 0.03 + cinerokPostHash(vec2(streakRow, eventKey + 239.0)) * 0.4;
      float streakMask = step(0.94, streakKey) * step(streakStart, uv.x)
          * step(uv.x, streakStart + streakLength);
      float streakNoise = (cinerokPostHash(vec2(streakRow, eventKey + 271.0)) - 0.5)
          * clamp(noiseStreakAmount * (tuningVersion >= 3.0 ? gain : 1.0), 0.0, 1.0)
          * (tuningVersion >= 3.0 ? 0.56 : 0.42) * streakMask * activity;
      vec2 aspectScale = blockAspect < 0.5 ? vec2(1.0)
          : (blockAspect < 1.5 ? vec2(1.8, 1.0) : vec2(1.0, 1.8));
      float blockScale = tuningVersion >= 3.0
          ? mix(0.68, 1.42, cinerokPostHash(vec2(floor(timeSeconds * 1.3), eventKey + 401.0))) : 1.0;
      vec2 blockDimensions = max(vec2(4.0), blockSize * blockScale * max(min(size.x, size.y) / 1080.0, 0.25) * aspectScale);
      vec2 blockGrid = max(size / blockDimensions, vec2(1.0));
      vec2 blockId = floor(uv * blockGrid);
      float blockKey = cinerokPostHash(blockId + vec2(eventKey, eventKey * 0.37));
      float tunedBlockProbability = tuningVersion >= 3.0
          ? clamp(blockProbability * gain, 0.0, 1.0) : blockProbability;
      float blockActive = step(1.0 - tunedBlockProbability, blockKey) * activity;
      float blockCorruption = blockBehavior >= 1.5
          ? blockActive * (cinerokPostHash(blockId + eventKey + 53.0) * 2.0 - 1.0)
          : 0.0;
      float corruptionStrength = tuningVersion >= 3.0 ? min(0.75, 0.22 * gain) : 0.22;
      color.rgb = clamp(color.rgb + colorNoise + vec3(streakNoise)
          + vec3(blockCorruption * corruptionStrength), 0.0, 1.0);
      float quantizeAmount = clamp(quantization * (tuningVersion >= 3.0 ? gain : 1.0), 0.0, 1.0) * activity;
      if (quantizeAmount > 0.0001) {
        float levels = mix(256.0, 8.0, quantizeAmount);
        color.rgb = floor(color.rgb * levels + 0.5) / levels;
      }
      return color;
    }
    """)

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "cinerok/media",
      binaryMessenger: registrar.messenger()
    )
    let instance = CineRokMediaPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
    registrar.register(
      CineRokEffectPreviewFactory(messenger: registrar.messenger()),
      withId: "cinerok/effect_preview"
    )
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "exportTimeline" {
      exportTimeline(call, result: result)
      return
    }
    if call.method == "saveExportToGallery" {
      saveExportToGallery(call, result: result)
      return
    }
    if call.method == "shareExport" {
      shareExport(call, result: result)
      return
    }
    guard call.method == "videoThumbnail" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard
      let args = call.arguments as? [String: Any],
      let sourcePath = args["sourcePath"] as? String,
      let positionMs = args["positionMs"] as? Int,
      let outputPath = args["outputPath"] as? String
    else {
      result(FlutterError(code: "invalid_arguments", message: "Missing video thumbnail arguments", details: nil))
      return
    }

    let maxWidth = min(max(args["maxWidth"] as? Int ?? 640, 64), 2048)
    let maxHeight = min(max(args["maxHeight"] as? Int ?? 640, 64), 2048)
    thumbnailQueue.async {
      let asset = AVURLAsset(url: URL(fileURLWithPath: sourcePath))
      let generator = AVAssetImageGenerator(asset: asset)
      generator.appliesPreferredTrackTransform = true
      generator.maximumSize = CGSize(
        width: CGFloat(maxWidth),
        height: CGFloat(maxHeight)
      )
      do {
        let image = try generator.copyCGImage(
          at: CMTime(value: Int64(positionMs), timescale: 1000),
          actualTime: nil
        )
        let outputURL = URL(fileURLWithPath: outputPath)
        try FileManager.default.createDirectory(
          at: outputURL.deletingLastPathComponent(),
          withIntermediateDirectories: true
        )
        guard let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.80) else {
          DispatchQueue.main.async {
            result(FlutterError(code: "thumbnail_failed", message: "Could not encode video frame", details: nil))
          }
          return
        }
        try data.write(to: outputURL, options: .atomic)
        DispatchQueue.main.async { result(outputURL.path) }
      } catch {
        let message = error.localizedDescription
        DispatchQueue.main.async {
          result(FlutterError(code: "thumbnail_failed", message: message, details: nil))
        }
      }
    }
  }

  private func exportTimeline(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let args = call.arguments as? [String: Any],
      let clips = args["clips"] as? [[String: Any]],
      let trackTypes = args["trackTypes"] as? [String: String]
    else {
      result(FlutterError(code: "invalid_arguments", message: "Missing timeline export data", details: nil))
      return
    }
    let width = args["outputWidth"] as? Int ?? 1920
    let height = args["outputHeight"] as? Int ?? 1080
    let frameRate = args["frameRate"] as? Int ?? 30
    let bitrate = args["videoBitrate"] as? Int ?? 9_000_000
    guard
      (2...4096).contains(width), (2...4096).contains(height),
      width.isMultiple(of: 2), height.isMultiple(of: 2),
      [24, 30, 60].contains(frameRate), (1_000_000...60_000_000).contains(bitrate)
    else {
      result(FlutterError(code: "invalid_export_profile", message: "Unsupported export settings", details: nil))
      return
    }
    guard clips.contains(where: { ["video", "image"].contains($0["type"] as? String ?? "") }) else {
      result(FlutterError(code: "empty_timeline", message: "Add a video or photo before exporting", details: nil))
      return
    }

    exportQueue.async {
      do {
        let outputURL = try self.renderTimeline(
          clips: clips,
          timelineEffects: args["timelineEffects"] as? [[String: Any]] ?? [],
          trackTypes: trackTypes,
          width: width,
          height: height,
          frameRate: frameRate,
          bitrate: bitrate
        )
        DispatchQueue.main.async { result(outputURL.path) }
      } catch {
        let message = error.localizedDescription
        DispatchQueue.main.async {
          result(FlutterError(code: "export_failed", message: message, details: nil))
        }
      }
    }
  }

  private func renderTimeline(
    clips: [[String: Any]],
    timelineEffects: [[String: Any]],
    trackTypes: [String: String],
    width: Int,
    height: Int,
    frameRate: Int,
    bitrate: Int
  ) throws -> URL {
    let composition = AVMutableComposition()
    let videoClips = clips.filter { clip in
      let type = clip["type"] as? String ?? ""
      let trackID = clip["trackId"] as? String ?? ""
      return trackTypes[trackID] == "video" && ["video", "image"].contains(type)
    }
    let audioClips = clips.filter { clip in
      let type = clip["type"] as? String ?? ""
      let trackID = clip["trackId"] as? String ?? ""
      return trackTypes[trackID] == "audio" && type == "audio"
    }
    guard !videoClips.isEmpty else {
      throw NSError(domain: "CineRokExport", code: 1, userInfo: [NSLocalizedDescriptionKey: "Add a video or photo to a visible video track."])
    }

    var trackOrders: [String: Int] = [:]
    for clip in clips {
      guard let trackID = clip["trackId"] as? String else { continue }
      trackOrders[trackID] = clip["trackOrder"] as? Int ?? 0
    }
    var renderClips: [[String: Any]] = []
    var temporaryStillURLs: [URL] = []
    defer {
      for url in temporaryStillURLs { try? FileManager.default.removeItem(at: url) }
    }
    var audioMixParameters: [AVMutableAudioMixInputParameters] = []
    var totalDurationUs: Int64 = 0

    for clip in videoClips {
      let type = clip["type"] as? String ?? ""
      guard let sourcePath = clip["path"] as? String, FileManager.default.fileExists(atPath: sourcePath) else {
        throw NSError(domain: "CineRokExport", code: 2, userInfo: [NSLocalizedDescriptionKey: "A video or photo used by this project is missing."])
      }
      let startUs = (clip["timelineStartUs"] as? NSNumber)?.int64Value ?? 0
      let sourceInUs = (clip["sourceInUs"] as? NSNumber)?.int64Value ?? 0
      let sourceOutUs = (clip["sourceOutUs"] as? NSNumber)?.int64Value ?? 0
      let speed = max(0.25, min(4, (clip["speed"] as? NSNumber)?.doubleValue ?? 1))
      let sourceDurationUs = sourceOutUs - sourceInUs
      guard sourceDurationUs > 0 else { continue }
      let timelineDurationUs = Int64((Double(sourceDurationUs) / speed).rounded())
      guard timelineDurationUs > 0 else { continue }
      let sourceURL: URL
      let rangeStartUs: Int64

      if type == "image" {
        sourceURL = try makeStillVideo(
          imagePath: sourcePath,
          durationUs: sourceDurationUs,
          width: width,
          height: height,
          frameRate: frameRate,
          bitrate: bitrate
        )
        temporaryStillURLs.append(sourceURL)
        rangeStartUs = 0
      } else {
        sourceURL = URL(fileURLWithPath: sourcePath)
        rangeStartUs = sourceInUs
      }

      let asset = AVURLAsset(url: sourceURL)
      guard let sourceTrack = asset.tracks(withMediaType: .video).first else {
        throw NSError(domain: "CineRokExport", code: 3, userInfo: [NSLocalizedDescriptionKey: "A video clip could not be read."])
      }
      let compositionTrack = composition.addMutableTrack(
        withMediaType: .video,
        preferredTrackID: kCMPersistentTrackID_Invalid
      )!
      let start = CMTime(value: startUs, timescale: 1_000_000)
      let sourceDuration = CMTime(value: sourceDurationUs, timescale: 1_000_000)
      let targetDuration = CMTime(value: timelineDurationUs, timescale: 1_000_000)
      try compositionTrack.insertTimeRange(
        CMTimeRange(start: CMTime(value: rangeStartUs, timescale: 1_000_000), duration: sourceDuration),
        of: sourceTrack,
        at: start
      )
      if abs(speed - 1) > 0.0001 {
        compositionTrack.scaleTimeRange(
          CMTimeRange(start: start, duration: sourceDuration),
          toDuration: targetDuration
        )
      }
      let endUs = startUs + timelineDurationUs
      totalDurationUs = max(totalDurationUs, endUs)
      var renderClip = clip
      renderClip["_compositionTrackID"] = compositionTrack.trackID
      renderClip["_assetPath"] = sourceURL.path
      renderClip["_startUs"] = startUs
      renderClip["_endUs"] = endUs
      renderClip["_trackOrder"] = trackOrders[clip["trackId"] as? String ?? ""] ?? 0
      renderClips.append(renderClip)

      if type == "video", let sourceAudio = asset.tracks(withMediaType: .audio).first {
        let audioTrack = composition.addMutableTrack(
          withMediaType: .audio,
          preferredTrackID: kCMPersistentTrackID_Invalid
        )!
        do {
          try audioTrack.insertTimeRange(
            CMTimeRange(start: CMTime(value: sourceInUs, timescale: 1_000_000), duration: sourceDuration),
            of: sourceAudio,
            at: start
          )
          if abs(speed - 1) > 0.0001 {
            audioTrack.scaleTimeRange(CMTimeRange(start: start, duration: sourceDuration), toDuration: targetDuration)
          }
          let parameters = AVMutableAudioMixInputParameters(track: audioTrack)
          parameters.setVolume(Float(max(0, min(1, (clip["volume"] as? NSNumber)?.doubleValue ?? 1))), at: start)
          audioMixParameters.append(parameters)
        } catch {
          // A video can still export if its optional embedded audio is unreadable.
        }
      }
    }

    for clip in audioClips {
      guard let sourcePath = clip["path"] as? String, FileManager.default.fileExists(atPath: sourcePath) else {
        continue
      }
      let asset = AVURLAsset(url: URL(fileURLWithPath: sourcePath))
      guard let sourceTrack = asset.tracks(withMediaType: .audio).first else { continue }
      let startUs = (clip["timelineStartUs"] as? NSNumber)?.int64Value ?? 0
      let sourceInUs = (clip["sourceInUs"] as? NSNumber)?.int64Value ?? 0
      let sourceOutUs = (clip["sourceOutUs"] as? NSNumber)?.int64Value ?? 0
      let speed = max(0.25, min(4, (clip["speed"] as? NSNumber)?.doubleValue ?? 1))
      let sourceDurationUs = sourceOutUs - sourceInUs
      guard sourceDurationUs > 0 else { continue }
      let targetDurationUs = Int64((Double(sourceDurationUs) / speed).rounded())
      let start = CMTime(value: startUs, timescale: 1_000_000)
      let sourceDuration = CMTime(value: sourceDurationUs, timescale: 1_000_000)
      let targetDuration = CMTime(value: targetDurationUs, timescale: 1_000_000)
      let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
      try audioTrack.insertTimeRange(
        CMTimeRange(start: CMTime(value: sourceInUs, timescale: 1_000_000), duration: sourceDuration),
        of: sourceTrack,
        at: start
      )
      if abs(speed - 1) > 0.0001 {
        audioTrack.scaleTimeRange(CMTimeRange(start: start, duration: sourceDuration), toDuration: targetDuration)
      }
      let parameters = AVMutableAudioMixInputParameters(track: audioTrack)
      parameters.setVolume(Float(max(0, min(1, (clip["volume"] as? NSNumber)?.doubleValue ?? 1))), at: start)
      audioMixParameters.append(parameters)
      totalDurationUs = max(totalDurationUs, startUs + targetDurationUs)
    }

    guard totalDurationUs > 0 else {
      throw NSError(domain: "CineRokExport", code: 4, userInfo: [NSLocalizedDescriptionKey: "This project has no clips to export."])
    }
    let canvas = CGSize(width: width, height: height)
    let textOverlays: [(clip: [String: Any], image: CIImage)] = clips.compactMap { clip in
      guard
        clip["type"] as? String == "text",
        let text = clip["textContent"] as? String, !text.isEmpty,
        let overlay = self.makeTextOverlay(
          text,
          style: clip["textStyle"] as? [String: Any] ?? [:],
          canvas: canvas
        )
      else { return nil }
      return (clip, overlay)
    }
    let breakpoints = Set(renderClips.flatMap { [($0["_startUs"] as? Int64 ?? 0), ($0["_endUs"] as? Int64 ?? 0)] })
      .union([0, totalDurationUs])
      .sorted()
    var instructions: [AVMutableVideoCompositionInstruction] = []
    if breakpoints.count > 1 {
      for index in 0..<(breakpoints.count - 1) {
        let startUs = breakpoints[index]
        let endUs = breakpoints[index + 1]
        guard endUs > startUs else { continue }
        let active = renderClips.filter {
          ($0["_startUs"] as? Int64 ?? 0) <= startUs && ($0["_endUs"] as? Int64 ?? 0) >= endUs
        }.sorted {
          ($0["_trackOrder"] as? Int ?? 0) > ($1["_trackOrder"] as? Int ?? 0)
        }
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(
          start: CMTime(value: startUs, timescale: 1_000_000),
          duration: CMTime(value: endUs - startUs, timescale: 1_000_000)
        )
        instruction.backgroundColor = UIColor.black.cgColor
        instruction.layerInstructions = active.compactMap { clip in
          guard let trackID = clip["_compositionTrackID"] as? CMPersistentTrackID,
            let track = composition.track(withTrackID: trackID) else { return nil }
          let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
          let asset = AVURLAsset(url: URL(fileURLWithPath: clip["_assetPath"] as? String ?? ""))
          let sourceTrack = asset.tracks(withMediaType: .video).first
          if let sourceTrack {
            layer.setTransform(
              fittedTransform(
                sourceTrack: sourceTrack,
                canvas: canvas,
                cropScale: (clip["cropScale"] as? NSNumber)?.doubleValue ?? 1,
                rotationDegrees: (clip["rotationDegrees"] as? NSNumber)?.doubleValue ?? 0
              ),
              at: CMTime(value: clip["_startUs"] as? Int64 ?? startUs, timescale: 1_000_000)
            )
          }
          let opacity = Float(max(0, min(1, (clip["opacity"] as? NSNumber)?.doubleValue ?? 1)))
          layer.setOpacity(opacity, at: CMTime(value: startUs, timescale: 1_000_000))
          layer.setOpacity(0, at: CMTime(value: endUs, timescale: 1_000_000))
          return layer
        }
        instructions.append(instruction)
      }
    }

    let videoComposition = AVMutableVideoComposition(asset: composition) { request in
      do {
        var image = request.sourceImage
        let timeUs = Int64(CMTimeGetSeconds(request.compositionTime) * 1_000_000)
        let activeClip = renderClips
          .filter {
            ($0["_startUs"] as? Int64 ?? 0) <= timeUs &&
            ($0["_endUs"] as? Int64 ?? 0) > timeUs
          }
          .sorted { ($0["_trackOrder"] as? Int ?? 0) > ($1["_trackOrder"] as? Int ?? 0) }
          .first
        let clipStartUs = activeClip?["_startUs"] as? Int64 ?? timeUs
        let clipTimeSeconds = Double(max(0, timeUs - clipStartUs)) / 1_000_000
        if let activeClip {
          let localUs = max(0, timeUs - clipStartUs)
          let clipDurationUs = (activeClip["_endUs"] as? Int64 ?? timeUs) - clipStartUs
          image = self.applyClipAnimation(
            image,
            clip: activeClip,
            localUs: localUs,
            clipDurationUs: clipDurationUs,
            canvas: canvas
          )
        }
        let effectStack = activeClip?["effects"] as? [[String: Any]] ?? []
        image = try self.applyEffectStack(
          image,
          effects: effectStack,
          timeSeconds: clipTimeSeconds
        )
      let activeEffect = activeClip?["effect"] as? String ?? "none"
      switch activeEffect {
      case "noir":
        if let filter = CIFilter(name: "CIColorControls") {
          filter.setValue(image, forKey: kCIInputImageKey)
          filter.setValue(0, forKey: kCIInputSaturationKey)
          image = filter.outputImage ?? image
        }
      case "negative":
        if let filter = CIFilter(name: "CIColorInvert") {
          filter.setValue(image, forKey: kCIInputImageKey)
          image = filter.outputImage ?? image
        }
      case "vintage":
        image = self.applyColorMatrix(image, values: [
          0.55, 0.35, 0.10, 0, 12.0 / 255,
          0.18, 0.70, 0.12, 0, 8.0 / 255,
          0.10, 0.28, 0.62, 0, 0,
          0, 0, 0, 1, 0
        ])
      case "vivid":
        image = self.applyColorMatrix(image, values: [
          1.18, -0.08, -0.08, 0, 0,
          -0.08, 1.18, -0.08, 0, 0,
          -0.08, -0.08, 1.18, 0, 0,
          0, 0, 0, 1, 0
        ])
      default:
        break
      }

      for textOverlay in textOverlays {
        let clip = textOverlay.clip
        let startUs = (clip["timelineStartUs"] as? NSNumber)?.int64Value ?? 0
        let sourceInUs = (clip["sourceInUs"] as? NSNumber)?.int64Value ?? 0
        let sourceOutUs = (clip["sourceOutUs"] as? NSNumber)?.int64Value ?? 0
        let speed = max(0.25, min(4, (clip["speed"] as? NSNumber)?.doubleValue ?? 1))
        let endUs = startUs + Int64((Double(sourceOutUs - sourceInUs) / speed).rounded())
        guard timeUs >= startUs && timeUs < endUs else { continue }
        let localSeconds = Double(timeUs - startUs) / 1_000_000
        let effects = clip["effects"] as? [[String: Any]] ?? []
        let effectedText = try self.applyEffectStack(
          textOverlay.image,
          effects: effects,
          timeSeconds: localSeconds
        )
        let animatedText = self.applyClipAnimation(
          effectedText,
          clip: clip,
          localUs: timeUs - startUs,
          clipDurationUs: endUs - startUs,
          canvas: canvas
        )
        image = animatedText.composited(over: image).cropped(to: image.extent)
      }

      for effectClip in timelineEffects {
        let startUs = (effectClip["timelineStartUs"] as? NSNumber)?.int64Value ?? 0
        let endUs = (effectClip["timelineEndUs"] as? NSNumber)?.int64Value ?? 0
        guard timeUs >= startUs && timeUs < endUs else { continue }
        let effects = effectClip["effects"] as? [[String: Any]] ?? []
        image = try self.applyEffectStack(
          image,
          effects: effects,
          timeSeconds: Double(timeUs - startUs) / 1_000_000
        )
      }
        request.finish(with: image, context: nil)
      } catch {
        request.finish(with: error)
      }
    }
    videoComposition.renderSize = canvas
    videoComposition.frameDuration = CMTime(value: 1, timescale: Int32(frameRate))
    videoComposition.instructions = instructions
    videoComposition.renderScale = 1
    let preset: String
    switch max(width, height) {
    case 3840...: preset = AVAssetExportPreset3840x2160
    case 1920...: preset = AVAssetExportPreset1920x1080
    default: preset = AVAssetExportPreset1280x720
    }
    guard AVAssetExportSession.exportPresets(compatibleWith: composition).contains(preset),
      let session = AVAssetExportSession(asset: composition, presetName: preset) else {
      throw NSError(domain: "CineRokExport", code: 5, userInfo: [NSLocalizedDescriptionKey: "This device can't export at the selected resolution. Choose a lower resolution."])
    }
    session.videoComposition = videoComposition
    if !audioMixParameters.isEmpty {
      let mix = AVMutableAudioMix()
      mix.inputParameters = audioMixParameters
      session.audioMix = mix
    }
    session.outputFileType = .mp4
    session.shouldOptimizeForNetworkUse = true
    let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("CineRokExports", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let outputURL = directory.appendingPathComponent("CineRok-\(Int(Date().timeIntervalSince1970 * 1000)).mp4")
    try? FileManager.default.removeItem(at: outputURL)
    session.outputURL = outputURL
    let semaphore = DispatchSemaphore(value: 0)
    session.exportAsynchronously { semaphore.signal() }
    semaphore.wait()
    guard session.status == .completed else {
      try? FileManager.default.removeItem(at: outputURL)
      throw session.error ?? NSError(domain: "CineRokExport", code: 6, userInfo: [NSLocalizedDescriptionKey: "Video export did not complete."])
    }
    return outputURL
  }

  fileprivate func applyEffectStack(
    _ source: CIImage,
    effects: [[String: Any]],
    timeSeconds: Double
  ) throws -> CIImage {
    var image = source
    let extent = source.extent
    let width = Double(extent.width)
    let height = Double(extent.height)
    let outputScale = min(width, height) / 1080

    for effect in effects.sorted(by: {
      (($0["position"] as? NSNumber)?.intValue ?? 0) <
        (($1["position"] as? NSNumber)?.intValue ?? 0)
    }) {
      if (effect["enabled"] as? Bool) == false { continue }
      let parameters = effect["parameters"] as? [String: Any] ?? [:]
      let runtimeOffsetUs = (effect["runtimeTimeOffsetUs"] as? NSNumber)?.doubleValue ?? 0
      let effectTimeSeconds = max(0, timeSeconds - runtimeOffsetUs / 1_000_000)
      func value(_ key: String, _ fallback: Double) -> Double {
        (parameters[key] as? NSNumber)?.doubleValue ?? fallback
      }
      func animatedValue(_ key: String, _ fallback: Double) -> Double {
        let frames = ((effect["parameterKeyframes"] as? [[String: Any]]) ?? [])
          .filter { ($0["parameter"] as? String) == key &&
            ($0["timeUs"] as? NSNumber) != nil && ($0["value"] as? NSNumber) != nil }
          .sorted { ($0["timeUs"] as! NSNumber).int64Value < ($1["timeUs"] as! NSNumber).int64Value }
        guard let first = frames.first, let last = frames.last else { return value(key, fallback) }
        let localTimeUs = Int64(effectTimeSeconds * 1_000_000)
        let firstTime = (first["timeUs"] as! NSNumber).int64Value
        let lastTime = (last["timeUs"] as! NSNumber).int64Value
        if localTimeUs <= firstTime { return (first["value"] as! NSNumber).doubleValue }
        if localTimeUs >= lastTime { return (last["value"] as! NSNumber).doubleValue }
        for index in 1..<frames.count {
          let before = frames[index - 1]
          let after = frames[index]
          let beforeTime = (before["timeUs"] as! NSNumber).int64Value
          let afterTime = (after["timeUs"] as! NSNumber).int64Value
          if localTimeUs > afterTime { continue }
          let beforeValue = (before["value"] as! NSNumber).doubleValue
          let afterValue = (after["value"] as! NSNumber).doubleValue
          let amount = Double(localTimeUs - beforeTime) / Double(max(1, afterTime - beforeTime))
          return beforeValue + (afterValue - beforeValue) * max(0, min(1, amount))
        }
        return value(key, fallback)
      }
      let mixAmount = max(0, min(1, (effect["mix"] as? NSNumber)?.doubleValue ?? 1))
      guard mixAmount > 0 else { continue }

      switch effect["effectId"] as? String {
      case "FX013":
        let preset = Int(max(0, min(7, value("preset", 0))).rounded())
        if preset == 7 {
          guard let kernel = Self.cinematicFlareKernel else {
            throw NSError(domain: "CineRokFX013", code: 14,
              userInfo: [NSLocalizedDescriptionKey: "Cinematic Flare could not initialize its video renderer."])
          }
          let speed = max(0.2, min(2, value("flareSpeed", 0.8)))
          let frequency = max(0.1, min(1.5, value("flareFrequency", 0.45)))
          let cycle = speed * frequency
          let phase = (effectTimeSeconds * cycle).truncatingRemainder(dividingBy: 1)
          let eventIndex = Int64(effectTimeSeconds * cycle)
          var seedBits = UInt32(truncatingIfNeeded: eventIndex) ^ 0x9e3779b9
          seedBits = (seedBits ^ (seedBits >> 16)) &* 0x85ebca6b
          seedBits = (seedBits ^ (seedBits >> 13)) &* 0xc2b2ae35
          seedBits ^= seedBits >> 16
          let seed = Double(seedBits >> 8) / 16_777_216
          let intensity = max(0, min(100, value("flareIntensity", 58))) / 100
          guard let output = kernel.apply(
            extent: extent,
            roiCallback: { _, rect in rect },
            arguments: [
              image,
              CIVector(x: value("flareAnimation", 5), y: intensity,
                z: value("flareColor", 0), w: seed),
              CIVector(x: phase, y: value("cinematicFlareStyle", 0), z: 0, w: 0),
              CIVector(x: Double(extent.origin.x), y: Double(extent.origin.y),
                z: width, w: height),
              NSNumber(value: mixAmount),
            ]
          ) else {
            throw NSError(domain: "CineRokFX013", code: 15,
              userInfo: [NSLocalizedDescriptionKey: "Cinematic Flare could not render a video frame."])
          }
          image = output.cropped(to: extent)
          continue
        }
        if preset == 6 {
          guard let kernel = Self.lightGlitchBurstKernel else {
            throw NSError(domain: "CineRokFX013", code: 12,
              userInfo: [NSLocalizedDescriptionKey: "Light Glitch Burst could not initialize its video renderer."])
          }
          let intensity = max(0, min(100, animatedValue("glitchBurstIntensity", 68))) / 100
          let speed = max(0.2, min(2, animatedValue("glitchBurstSpeed", 1)))
          let frequency = Double(Float(max(0.15, min(3, animatedValue("glitchBurstFrequency", 0.8)))))
          let intervalUs = Int64(Float(1_000_000) / Float(frequency))
          let localTimeUs = Int64(effectTimeSeconds * 1_000_000)
          let eventIndex = localTimeUs / max(1, intervalUs)
          let eventPhase = Double(localTimeUs % max(1, intervalUs)) / Double(max(1, intervalUs))
          var seedBits = UInt32(truncatingIfNeeded: eventIndex) ^ 0x9e3779b9
          seedBits = (seedBits ^ (seedBits >> 16)) &* 0x85ebca6b
          seedBits = (seedBits ^ (seedBits >> 13)) &* 0xc2b2ae35
          seedBits ^= seedBits >> 16
          let eventSeed = Double(seedBits >> 8) / 16_777_216
          guard let output = kernel.apply(
            extent: extent,
            roiCallback: { _, rect in rect },
            arguments: [
              image,
              CIVector(x: value("glitchBurstAnimation", 6), y: intensity,
                z: speed, w: frequency),
              CIVector(x: value("glitchBurstColor", 0), y: eventSeed,
                z: eventPhase, w: 0),
              CIVector(x: Double(extent.origin.x), y: Double(extent.origin.y),
                z: width, w: height),
              NSNumber(value: mixAmount),
            ]
          ) else {
            throw NSError(domain: "CineRokFX013", code: 13,
              userInfo: [NSLocalizedDescriptionKey: "Light Glitch Burst could not render a video frame."])
          }
          image = output.cropped(to: extent)
          continue
        }
        if preset == 5 {
          guard let kernel = Self.waveLoopKernel else {
            throw NSError(domain: "CineRokFX013", code: 10,
              userInfo: [NSLocalizedDescriptionKey: "Wave Loop could not initialize its video renderer."])
          }
          let speed = max(0.05, min(1.5, value("waveSpeed", 0.35)))
          let gradient = max(0, min(2, value("waveColorGradient", 0))).rounded()
          let turbulence = max(0, min(100, value("waveTurbulence", 8))) / 100
          guard let output = kernel.apply(
            extent: extent,
            roiCallback: { _, rect in rect },
            arguments: [
              image,
              CIVector(x: value("wavePositionX", 50), y: value("wavePositionY", 50),
                z: value("waveAmplitude", 18), w: value("waveFrequency", 2)),
              CIVector(x: value("waveLength", 90), y: value("waveCount", 1),
                z: value("waveSpacing", 5), w: value("waveRotation", 0)),
              CIVector(x: value("waveDirection", 0) < 0.5 ? 1 : -1,
                y: value("waveLoopMode", 0), z: value("waveCoreColor", 0),
                w: value("waveGlowColor", 0)),
              CIVector(x: value("waveTrailLength", 32), y: value("waveTrailDecay", 62),
                z: value("waveThickness", 0.65), w: gradient + turbulence),
              CIVector(x: value("waveIntensity", 90) / 100,
                y: value("waveOpacity", 88) / 100,
                z: value("waveGlowRadius", 2.4),
                w: value("waveSoftness", 70) / 100),
              NSNumber(value: mixAmount), NSNumber(value: effectTimeSeconds),
              NSNumber(value: speed), NSNumber(value: value("wavePhaseOffset", 0)),
              NSNumber(value: max(0, min(1, value("wavePulse", 18) / 100))),
              NSNumber(value: max(0, min(2, value("waveBlendMode", 2)))),
              NSNumber(value: Double(extent.origin.x)), NSNumber(value: Double(extent.origin.y)),
              NSNumber(value: width), NSNumber(value: height),
            ]
          ) else {
            throw NSError(domain: "CineRokFX013", code: 11,
              userInfo: [NSLocalizedDescriptionKey: "Wave Loop could not render a video frame."])
          }
          image = output.cropped(to: extent)
          continue
        }
        if preset == 4 {
          guard let kernel = Self.orbitLoopKernel else {
            throw NSError(domain: "CineRokFX013", code: 8,
              userInfo: [NSLocalizedDescriptionKey: "Orbit Loop could not initialize its video renderer."])
          }
          let speed = max(0.05, min(1.5, value("orbitRotationSpeed", 0.16)))
          let direction = value("orbitDirection", 0) < 0.5 ? 1.0 : -1.0
          guard let output = kernel.apply(
            extent: extent,
            roiCallback: { _, rect in rect },
            arguments: [
              image,
              CIVector(x: value("orbitCenterX", 50), y: value("orbitCenterY", 50),
                z: value("orbitRadiusX", 34), w: value("orbitRadiusY", 17)),
              CIVector(x: value("orbitCount", 3), y: value("orbitSpacing", 4),
                z: value("orbitRotationX", 32), w: value("orbitRotationY", 8)),
              CIVector(x: value("orbitRotationZ", -12), y: value("orbitPhaseOffset", 0),
                z: direction, w: value("orbitGlowColor", 0)),
              CIVector(x: value("orbitTrailLength", 32), y: value("orbitTrailThickness", 0.6),
                z: value("orbitTrailDecay", 65), w: value("orbitGlowIntensity", 62)),
              CIVector(x: value("orbitCoreIntensity", 88), y: value("orbitGlowRadius", 2.4),
                z: value("orbitPulseAmount", 18), w: speed),
              CIVector(x: value("orbitCoreColor", 0), y: value("orbitDepthPerspective", 32),
                z: value("orbitTurbulence", 8), w: value("orbitBlendMode", 1)),
              NSNumber(value: mixAmount), NSNumber(value: effectTimeSeconds),
              NSNumber(value: max(0, min(8, value("orbitPulseSpeed", 2)))),
              NSNumber(value: Double(extent.origin.x)), NSNumber(value: Double(extent.origin.y)),
              NSNumber(value: width), NSNumber(value: height),
            ]
          ) else {
            throw NSError(domain: "CineRokFX013", code: 9,
              userInfo: [NSLocalizedDescriptionKey: "Orbit Loop could not render a video frame."])
          }
          image = output.cropped(to: extent)
          continue
        }
        if preset == 3 {
          guard let kernel = Self.lightSweepKernel else {
            throw NSError(
              domain: "CineRokFX013",
              code: 6,
              userInfo: [NSLocalizedDescriptionKey: "Light Sweep could not initialize its video renderer."]
            )
          }
          let directions: [(Double, Double)] = [
            (1, 0), (-1, 0), (0, 1), (0, -1),
            (1, 1), (-1, -1), (-1, 1), (1, -1),
          ]
          let directionIndex = Int(max(0, min(7, value("sweepDirection", 0))).rounded())
          let direction = directions[directionIndex]
          let start = max(0, min(30, value("sweepStartSeconds", 0)))
          let duration = max(0.2, min(5, value("sweepDurationMs", 600) / 1000))
          let progress = (effectTimeSeconds - start) / duration
          guard let output = kernel.apply(
            extent: extent,
            roiCallback: { _, rect in rect },
            arguments: [
              image,
              NSNumber(value: direction.0),
              NSNumber(value: direction.1),
              NSNumber(value: progress),
              NSNumber(value: max(2, min(100, value("sweepWidth", 20)))),
              NSNumber(value: max(0, min(2, value("sweepShape", 1)))),
              NSNumber(value: max(0, min(100, value("sweepIntensity", 28))) * mixAmount),
              NSNumber(value: max(0, min(100, value("sweepEdgeIntensity", 20))) * mixAmount),
              NSNumber(value: max(0.1, min(1.2, value("sweepEdgeThickness", 0.4))) * 10),
              NSNumber(value: max(0, min(3, value("sweepColor", 0)))),
              NSNumber(value: max(0, min(1, value("sweepReception", 0)))),
              NSNumber(value: Double(extent.origin.x)),
              NSNumber(value: Double(extent.origin.y)),
              NSNumber(value: width),
              NSNumber(value: height),
            ]
          ) else {
            throw NSError(
              domain: "CineRokFX013",
              code: 7,
              userInfo: [NSLocalizedDescriptionKey: "Light Sweep could not render a video frame."]
            )
          }
          image = output.cropped(to: extent)
          continue
        }
        if preset == 2 {
          guard let kernel = Self.lightRaysKernel else {
            throw NSError(
              domain: "CineRokFX013",
              code: 4,
              userInfo: [NSLocalizedDescriptionKey: "Light Rays could not initialize its video renderer."]
            )
          }
          let raySpeed = max(0.02, min(0.25, value("raySpeed", 0.1)))
          let phaseCycles = (effectTimeSeconds * raySpeed).truncatingRemainder(dividingBy: 1)
          guard let output = kernel.apply(
            extent: extent,
            roiCallback: { _, rect in rect },
            arguments: [
              image,
              NSNumber(value: max(0, min(100, value("rayIntensity", 68))) * mixAmount),
              NSNumber(value: max(0, min(100, value("raySourceX", 28)))),
              NSNumber(value: max(0, min(100, value("raySourceY", 18)))),
              NSNumber(value: max(-180, min(180, value("rayAngle", 45)))),
              NSNumber(value: max(20, min(160, value("raySpread", 100)))),
              NSNumber(value: max(3, min(20, value("rayCount", 10)))),
              NSNumber(value: max(20, min(100, value("rayLength", 95)))),
              NSNumber(value: max(10, min(100, value("raySoftness", 75)))),
              NSNumber(value: max(0, min(3, value("rayColor", 1)))),
              NSNumber(value: phaseCycles),
              NSNumber(value: max(0, min(100, value("rayMotion", 30)))),
              NSNumber(value: max(0, min(100, value("rayThreshold", 58)))),
              NSNumber(value: max(0, min(100, value("rayBlur", 30)))),
              NSNumber(value: max(0, min(100, value("rayAtmosphere", 18)))),
              NSNumber(value: Double(extent.origin.x)),
              NSNumber(value: Double(extent.origin.y)),
              NSNumber(value: width),
              NSNumber(value: height),
            ]
          ) else {
            throw NSError(
              domain: "CineRokFX013",
              code: 5,
              userInfo: [NSLocalizedDescriptionKey: "Light Rays could not render a video frame."]
            )
          }
          image = output.cropped(to: extent)
          continue
        }
        if preset == 1 {
          let intensity = max(0, min(1, value("leakIntensity", 52) / 100 * mixAmount))
          guard intensity > 0 else { continue }
          guard let kernel = Self.lightLeakKernel else {
            throw NSError(
              domain: "CineRokFX013",
              code: 2,
              userInfo: [NSLocalizedDescriptionKey: "Light Leak could not initialize its video renderer."]
            )
          }
          let speed = max(0.05, min(0.5, value("leakSpeed", 0.18)))
          let phaseCycles = (effectTimeSeconds * speed).truncatingRemainder(dividingBy: 1)
          guard let output = kernel.apply(
            extent: extent,
            roiCallback: { _, rect in rect },
            arguments: [
              image,
              NSNumber(value: intensity),
              NSNumber(value: max(0.1, min(1, value("leakSpread", 65) / 100))),
              NSNumber(value: max(0.1, min(1, value("leakWidth", 65) / 100))),
              NSNumber(value: max(0, min(1, value("leakMovement", 42) / 100))),
              NSNumber(value: max(0.1, min(1, value("leakSoftness", 68) / 100))),
              NSNumber(value: phaseCycles),
              NSNumber(value: max(0, min(4, value("leakPosition", 0)))),
              NSNumber(value: max(0, min(3, value("leakColor", 0)))),
              NSNumber(value: max(0, min(3, value("leakDirection", 0)))),
              NSNumber(value: Double(extent.origin.x)),
              NSNumber(value: Double(extent.origin.y)),
              NSNumber(value: width),
              NSNumber(value: height),
            ]
          ) else {
            throw NSError(
              domain: "CineRokFX013",
              code: 3,
              userInfo: [NSLocalizedDescriptionKey: "Light Leak could not render a video frame."]
            )
          }
          image = output.cropped(to: extent)
          continue
        }
        let flashAt = max(0, min(30, value("flashAtSeconds", 0)))
        let elapsed = effectTimeSeconds - flashAt
        let duration = max(0.04, min(1, value("durationMs", 180) / 1000))
        let attack = max(
          0,
          min(duration - 0.001, value("attackMs", 0) / 1000)
        )
        let hold = max(
          0,
          min(duration - attack - 0.001, value("holdMs", 0) / 1000)
        )
        let release = max(0, duration - attack - hold)
        let envelope: Double
        if elapsed < 0 || elapsed >= duration {
          envelope = 0
        } else if attack > 0 && elapsed < attack {
          let x = max(0, min(1, elapsed / attack))
          envelope = x * x * (3 - 2 * x)
        } else if elapsed < attack + hold {
          envelope = 1
        } else if release > 0 {
          let x = max(0, min(1, (elapsed - attack - hold) / release))
          envelope = 1 - x * x * (3 - 2 * x)
        } else {
          envelope = 0
        }
        let amount = max(
          0,
          min(1, envelope * value("intensity", 90) / 100 * mixAmount)
        )
        guard amount > 0 else { continue }
        guard let filter = CIFilter(name: "CIColorMatrix") else {
          throw NSError(
            domain: "CineRokFX013",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "White Flash could not initialize its video renderer."]
          )
        }
        let sourceAmount = 1 - amount
        filter.setValue(image, forKey: kCIInputImageKey)
        filter.setValue(CIVector(x: sourceAmount, y: 0, z: 0, w: 0), forKey: "inputRVector")
        filter.setValue(
          CIVector(x: 0, y: sourceAmount, z: 0, w: 0), forKey: "inputGVector"
        )
        filter.setValue(
          CIVector(x: 0, y: 0, z: sourceAmount, w: 0), forKey: "inputBVector"
        )
        filter.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
        filter.setValue(
          CIVector(x: amount, y: amount, z: amount, w: 0), forKey: "inputBiasVector"
        )
        image = (filter.outputImage ?? image).cropped(to: extent)

      case "FX001":
        guard let kernel = Self.rgbSplitKernel else {
          throw NSError(
            domain: "CineRokFX001",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "RGB Split could not initialize its video renderer."]
          )
        }
        let mode = Int(max(0, min(7, value("mode", 0))))
        let intensity = Float(max(0, min(1, value("intensity", 65) / 100)))
        let speed = Float(max(0, min(1, value("speed", 0.5))))
        let direction = Float(value("direction", 0))
        let seed = UInt32(max(0, min(9999, value("seed", 1))))
        let algorithmVersion = (effect["algorithmVersion"] as? NSNumber)?.intValue ?? 1
        let presetVersion = (effect["presetVersion"] as? NSNumber)?.intValue ?? 1
        let motion = evaluateRGBMotion(
          mode: mode,
          time: effectTimeSeconds,
          intensity: intensity,
          speed: speed,
          direction: direction,
          seed: seed,
          algorithmVersion: algorithmVersion,
          presetVersion: presetVersion,
          parameters: parameters
        )
        let redShift = width * max(0, min(5, value("redOffset", 1.5))) * 0.01
        let blueShift = width * max(0, min(5, value("blueOffset", 1.5))) * 0.01
        let maximumDisplacementRatio = max(0.005, min(0.08, value("maxDisplacementRatio", 0.04)))
        let redScaleX = max(-2, min(2, value("redOffsetX", 100) / 100))
        let redScaleY = max(-2, min(2, value("redOffsetY", 0) / 100))
        let greenScaleX = max(-2, min(2, value("greenOffsetX", 0) / 100))
        let greenScaleY = max(-2, min(2, value("greenOffsetY", 0) / 100))
        let blueScaleX = max(-2, min(2, value("blueOffsetX", -100) / 100))
        let blueScaleY = max(-2, min(2, value("blueOffsetY", 0) / 100))
        let maxChannelScale = min(1, max(
          hypot(redScaleX, redScaleY),
          max(hypot(greenScaleX, greenScaleY), hypot(blueScaleX, blueScaleY))
        ))
        let motionMagnitude = max(1, abs(Double(motion.x)) + abs(Double(motion.y)) + abs(Double(motion.radial)))
        let roi = presetVersion >= 2
          ? maximumDisplacementRatio * min(width, height) * maxChannelScale * motionMagnitude
          : max(redShift, blueShift) * motionMagnitude
        let centerX = max(0, min(100, value("radialCenterX", 50))) / 100
        let centerY = max(0, min(100, value("radialCenterY", 50))) / 100
        let farthestX = max(centerX, 1 - centerX)
        let aspect = width / max(height, 1)
        let farthestY = max(centerY, 1 - centerY)
        let radialReference: Double
        if presetVersion >= 2 {
          let shortSide = max(min(width, height), 1)
          let scaledX = farthestX * width / shortSide
          let scaledY = farthestY * height / shortSide
          radialReference = sqrt(scaledX * scaledX + scaledY * scaledY)
        } else {
          let legacyY = farthestY / max(aspect, 0.00001)
          radialReference = sqrt(farthestX * farthestX + legacyY * legacyY)
        }
        let edgeMode = algorithmVersion >= 2
            ? max(0, min(1, value("edgeMode", 1)))
            : 0
        let hasChannelDisplacement = presetVersion >= 2
          ? maxChannelScale > 0.0001
          : redShift > 0.0001 || blueShift > 0.0001
        guard intensity > 0.0001,
              abs(motion.x) + abs(motion.y) + abs(motion.radial) > 0.0001,
              hasChannelDisplacement else { continue }
        guard let output = kernel.apply(
          extent: extent,
          roiCallback: { _, rect in rect.insetBy(dx: -roi, dy: -roi) },
          arguments: [
            image,
            NSNumber(value: motion.x), NSNumber(value: motion.y), NSNumber(value: motion.radial),
            NSNumber(value: redShift), NSNumber(value: blueShift), NSNumber(value: mixAmount),
            NSNumber(value: Double(extent.origin.x)), NSNumber(value: Double(extent.origin.y)),
            NSNumber(value: width), NSNumber(value: height),
            NSNumber(value: algorithmVersion), NSNumber(value: centerX), NSNumber(value: centerY),
            NSNumber(value: max(0.1, min(4, value("falloff", 1.5)))),
            NSNumber(value: edgeMode), NSNumber(value: radialReference),
            NSNumber(value: presetVersion), NSNumber(value: maximumDisplacementRatio),
            NSNumber(value: redScaleX), NSNumber(value: redScaleY),
            NSNumber(value: greenScaleX), NSNumber(value: greenScaleY),
            NSNumber(value: blueScaleX), NSNumber(value: blueScaleY),
          ]
        ) else {
          throw NSError(
            domain: "CineRokFX001",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "RGB Split could not render a video frame."]
          )
        }
        image = output.cropped(to: extent)

      case "FX002":
        let radius = max(0, min(30, value("radius", 8))) * outputScale * mixAmount
        guard radius > 0.01, let blur = CIFilter(name: "CIGaussianBlur") else { continue }
        blur.setValue(image, forKey: kCIInputImageKey)
        blur.setValue(radius, forKey: kCIInputRadiusKey)
        image = (blur.outputImage ?? image).cropped(to: extent)

      case "FX003":
        let presetVersion = (effect["presetVersion"] as? NSNumber)?.intValue ?? 1
        if presetVersion >= 2 {
          image = try applyCompositeGlitch(
            image,
            timeSeconds: effectTimeSeconds,
            parameters: parameters,
            modules: Set((effect["modules"] as? [String]) ?? []),
            mixAmount: mixAmount,
            algorithmVersion: (effect["algorithmVersion"] as? NSNumber)?.intValue ?? 1
          )
          continue
        }
        guard let kernel = Self.digitalGlitchKernel else { continue }
        let intensity = max(0, min(1, value("intensity", 35) / 100))
        let frequency = max(1, min(30, value("frequency", 8)))
        let sliceSize = max(1, min(25, value("sliceSize", 8)))
        let rgbOffset = max(0, min(5, value("rgbOffset", 1.5)))
        let noise = max(0, min(100, value("noise", 20)))
        let scanlines = max(0, min(100, value("scanlines", 100)))
        let burst = max(0, min(100, value("burst", 0)))
        let seed = max(0, min(9999, value("seed", 1)))
        let maxShift = width * (0.08 * intensity + rgbOffset * 0.01 * intensity)
        if let output = kernel.apply(
          extent: extent,
          roiCallback: { _, rect in rect.insetBy(dx: -maxShift, dy: 0) },
          arguments: [
            image,
            NSNumber(value: effectTimeSeconds), NSNumber(value: intensity), NSNumber(value: frequency),
            NSNumber(value: sliceSize), NSNumber(value: rgbOffset), NSNumber(value: noise),
            NSNumber(value: scanlines / 100), NSNumber(value: burst / 100),
            NSNumber(value: seed), NSNumber(value: mixAmount),
            NSNumber(value: Double(extent.origin.x)), NSNumber(value: Double(extent.origin.y)),
            NSNumber(value: width), NSNumber(value: height),
          ]
        ) {
          image = output.cropped(to: extent)
        }

      case "FX004":
        throw NSError(
          domain: "CineRokFX004",
          code: 1,
          userInfo: [NSLocalizedDescriptionKey: "Motion Blur V1 currently requires the Android video renderer."]
        )

      case "FX008":
        throw NSError(
          domain: "CineRokFX008",
          code: 1,
          userInfo: [NSLocalizedDescriptionKey: "Echo & Motion Trails currently requires the Android video renderer."]
        )

      default:
        continue
      }
    }
    return image
  }

  private func applyCompositeGlitch(
    _ source: CIImage,
    timeSeconds: Double,
    parameters: [String: Any],
    modules: Set<String>,
    mixAmount: Double,
    algorithmVersion: Int
  ) throws -> CIImage {
    guard mixAmount > 0 else { return source }
    guard let distortionKernel = Self.compositeGlitchKernel,
          let rgbKernel = Self.rgbSplitKernel,
          let mixKernel = Self.mixKernel else {
      throw NSError(
        domain: "CineRokFX003",
        code: 1,
        userInfo: [NSLocalizedDescriptionKey: "Composite Glitch could not initialize its video renderer."]
      )
    }
    func value(_ key: String, _ fallback: Double) -> Double {
      guard let number = parameters[key] as? NSNumber else { return fallback }
      let result = number.doubleValue
      return result.isFinite ? result : fallback
    }
    func moduleValue(_ module: String, _ key: String, _ fallback: Double) -> Double {
      modules.isEmpty || modules.contains(module) ? value(key, fallback) : 0
    }
    let extent = source.extent
    let width = Double(extent.width)
    let height = Double(extent.height)
    let intensity = max(0, min(1, value("intensity", 65) / 100))
    let edgeMode = max(0, min(1, value("edgeMode", 1)))
    let renderMode = algorithmVersion >= 4
      ? max(0, min(2, value("renderMode", 0))) : 0
    let proceduralAmount = algorithmVersion >= 4
      ? max(0, min(1, moduleValue("proceduralGraphics", "proceduralAmount", 0) / 100)) : 0
    let proceduralPreset = max(0, min(9, value("preset", 0)))
    let overlayBlendMode = max(0, min(2, value("overlayBlendMode", 1)))
    let eventSpeed = max(0, min(1, value("speed", 0.65)))
    let strengthProfile = max(0, min(3, value("strengthProfile", 1)))
    let eventMode = Int(max(0, min(2, value("animationMode", 1))))
    let seed = Int(max(0, min(9999, value("seed", 1))))
    let frequency = max(0.25, min(30, value("burstFrequency", 4)))
    let probability = max(0, min(1, value("burstProbability", 45) / 100))
    let attack = max(0, min(0.5, value("attack", 15) / 1000))
    let hold = max(0, min(0.5, value("hold", 60) / 1000))
    let recovery = max(0.001, min(1, value("recovery", 100) / 1000))
    let randomness = max(0, min(1, value("randomness", 65) / 100))
    let spatialJitterAmount = max(0, min(1, moduleValue("spatialJitter", "spatialJitterAmount", 0) / 100))
    var event = CineRokGlitchAnimationState(
      envelope: 0, directionX: 1, directionY: 0, eventSeed: 0, eventIndex: 0,
      eventStrength: 1, secondaryEnvelope: 0,
      proceduralEnvelope0: 0, proceduralEnvelope1: 0, proceduralEnvelope2: 0,
      proceduralSeed0: 0, proceduralSeed1: 0, proceduralSeed2: 0
    )
    cinerokEvaluateGlitchAnimation(
      timeSeconds, Float(eventSpeed), Int32(seed), Int32(eventMode), Float(frequency),
      Float(probability), Float(attack), Float(hold), Float(recovery), Float(randomness),
      Int32(algorithmVersion),
      &event
    )
    guard event.envelope.isFinite, event.directionX.isFinite, event.directionY.isFinite,
          event.eventSeed.isFinite, event.eventIndex.isFinite,
          event.eventStrength.isFinite, event.secondaryEnvelope.isFinite,
          event.proceduralEnvelope0.isFinite, event.proceduralEnvelope1.isFinite,
          event.proceduralEnvelope2.isFinite, event.proceduralSeed0.isFinite,
          event.proceduralSeed1.isFinite, event.proceduralSeed2.isFinite else {
      throw NSError(
        domain: "CineRokFX003",
        code: 2,
        userInfo: [NSLocalizedDescriptionKey: "Composite Glitch generated invalid frame timing data."]
      )
    }
    let proceduralActivity = min(1, intensity * max(
      algorithmVersion >= 3
        ? Double(event.envelope * event.eventStrength)
        : Double(event.envelope),
      algorithmVersion >= 3 ? Double(event.secondaryEnvelope) : 0
    )) * mixAmount
    let useProceduralModuleEvents = algorithmVersion >= 5 ? 1.0 : 0.0
    let streakActivity = intensity * Double(event.proceduralEnvelope0) * mixAmount
    let barsActivity = intensity * Double(event.proceduralEnvelope1) * mixAmount
    let fragmentsActivity = intensity * Double(event.proceduralEnvelope2) * mixAmount
    let streakKey = Double(event.proceduralSeed0)
    let barsKey = Double(event.proceduralSeed1)
    let fragmentsKey = Double(event.proceduralSeed2)
    if renderMode > 0.5 && renderMode < 1.5 {
      guard proceduralAmount > 0 else { return source }
      return try applyProceduralGlitch(
        source, timeSeconds: timeSeconds, activity: proceduralActivity,
        eventSeed: Double(event.eventSeed), eventIndex: Double(event.eventIndex),
        useModuleEvents: useProceduralModuleEvents,
        streakActivity: streakActivity, barsActivity: barsActivity,
        fragmentsActivity: fragmentsActivity,
        streakKey: streakKey, barsKey: barsKey, fragmentsKey: fragmentsKey,
        amount: proceduralAmount, preset: proceduralPreset,
        blendMode: overlayBlendMode
      )
    }
    let blockPadding = max(4, min(128, value("blockSize", 32)))
      * max(0.25, min(width, height) / 1080) * 1.8 * intensity
    let blurPadding = min(width, height) * max(0, min(1, value("blurAmount", 0) / 100)) * 0.025
    let xPadding = width * intensity * (0.05 + 0.025 + 0.003 + 0.055)
      + blockPadding + blurPadding
    let yPadding = height * intensity * (0.035 + 0.007 + 0.003 + 0.055)
      + blockPadding + blurPadding
    let roiPadding = max(xPadding, yPadding)
    guard let distorted = distortionKernel.apply(
      extent: extent,
      roiCallback: { _, rect in rect.insetBy(dx: -roiPadding, dy: -roiPadding) },
      arguments: [
        source,
        NSNumber(value: timeSeconds), NSNumber(value: intensity), NSNumber(value: event.envelope),
        NSNumber(value: event.eventStrength), NSNumber(value: event.secondaryEnvelope),
        NSNumber(value: algorithmVersion), NSNumber(value: strengthProfile),
        NSNumber(value: event.eventSeed), NSNumber(value: event.eventIndex),
        NSNumber(value: event.directionX), NSNumber(value: event.directionY),
        NSNumber(value: max(0, min(1, moduleValue("horizontalSlice", "sliceAmount", 55) / 100))),
        NSNumber(value: max(1, min(64, moduleValue("horizontalSlice", "sliceDensity", 24)))),
        NSNumber(value: max(0, min(1, moduleValue("horizontalSlice", "sliceProbability", 40) / 100))),
        NSNumber(value: max(0, min(1, moduleValue("verticalSlice", "verticalSliceAmount", 20) / 100))),
        NSNumber(value: max(0, min(1, moduleValue("stretch", "stretchAmount", 0) / 100))),
        NSNumber(value: max(0, min(1, moduleValue("stretch", "stretchDirection", 0)))),
        CIVector(
          x: CGFloat(max(1, min(6, moduleValue("stretch", "stretchRegionCount", 3)))),
          y: CGFloat(max(0, min(50, moduleValue("stretch", "stretchSoftness", 12))) / 100),
          z: CGFloat(max(0, min(2, moduleValue("stretch", "stretchAnchor", 0))))
        ),
        NSNumber(value: max(4, min(128, moduleValue("block", "blockSize", 32)))),
        NSNumber(value: max(0, min(1, moduleValue("block", "blockProbability", 25) / 100))),
        NSNumber(value: max(0, min(2, moduleValue("block", "blockBehavior", 0)))),
        CIVector(x: 0, y: 0),
        NSNumber(value: 0.0),
        NSNumber(value: max(1, min(1200, moduleValue("scanlines", "scanlineDensity", height * 0.5)))),
        CIVector(
          x: CGFloat(max(1, min(50, moduleValue("scanlines", "scanlineThickness", 18))) / 100),
          y: CGFloat(edgeMode),
          z: CGFloat(max(0, min(2, value("blockAspect", 0)))),
          w: CGFloat(max(0, min(1, moduleValue("noise", "noiseColorMode", 0))))
        ),
        NSNumber(value: 0.0),
        NSNumber(value: max(0, min(1, moduleValue("wave", "waveAmount", 0) / 100))),
        NSNumber(value: max(1, min(40, moduleValue("wave", "waveFrequency", 7)))),
        NSNumber(value: 0.0),
        NSNumber(value: spatialJitterAmount), NSNumber(value: max(0, min(360, value("direction", 0)))),
        NSNumber(value: Double(extent.origin.x)), NSNumber(value: Double(extent.origin.y)),
        NSNumber(value: width), NSNumber(value: height),
      ]
    ) else {
      throw NSError(
        domain: "CineRokFX003",
        code: 3,
        userInfo: [NSLocalizedDescriptionKey: "Composite Glitch could not render a video frame."]
      )
    }

    let rgbAmount = max(0, min(1, moduleValue("rgb", "rgbAmount", 40) / 100))
    var processed = distorted.cropped(to: extent)
    let rgbEnvelope = algorithmVersion >= 3
      ? max(Double(event.envelope * event.eventStrength), Double(event.secondaryEnvelope))
      : Double(event.envelope)
    if rgbAmount > 0.0001, intensity > 0.0001, rgbEnvelope > 0.0001 {
      let strengthGain = strengthProfile < 0.5 ? 0.5 : (strengthProfile < 1.5 ? 1.0
        : (strengthProfile < 2.5 ? 2.0 : 4.0))
      let rgbCoefficient = algorithmVersion >= 3 ? min(0.12, 0.05 * strengthGain) : 0.05
      let displacement = rgbAmount * rgbCoefficient
      let activeEnvelope = min(1.0, rgbEnvelope)
      let roi = displacement * min(width, height) * intensity * activeEnvelope
      guard let rgbOutput = rgbKernel.apply(
        extent: extent,
        roiCallback: { _, rect in rect.insetBy(dx: -roi, dy: -roi) },
        arguments: [
          processed,
          NSNumber(value: Double(event.directionX) * activeEnvelope * intensity),
          NSNumber(value: Double(event.directionY) * activeEnvelope * intensity),
          NSNumber(value: 0.0), NSNumber(value: 0.0), NSNumber(value: 0.0), NSNumber(value: edgeMode),
          NSNumber(value: Double(extent.origin.x)), NSNumber(value: Double(extent.origin.y)),
          NSNumber(value: width), NSNumber(value: height), NSNumber(value: 2.0),
          NSNumber(value: 0.5), NSNumber(value: 0.5), NSNumber(value: 1.5), NSNumber(value: 1.0),
          NSNumber(value: 1.0), NSNumber(value: 2.0), NSNumber(value: displacement),
          NSNumber(value: 1.0), NSNumber(value: 0.0), NSNumber(value: 0.0), NSNumber(value: 0.0),
          NSNumber(value: -1.0), NSNumber(value: 0.0),
        ]
      ) else {
        throw NSError(
          domain: "CineRokFX003",
          code: 4,
          userInfo: [NSLocalizedDescriptionKey: "Composite Glitch RGB module could not render a video frame."]
        )
      }
      processed = rgbOutput.cropped(to: extent)
    }
    let blurAmount = max(0, min(1, moduleValue("blur", "blurAmount", 0) / 100))
    let blurCoefficient = algorithmVersion >= 3
      ? min(0.025, 0.006 * (strengthProfile < 0.5 ? 0.5 : (strengthProfile < 1.5 ? 1.0
        : (strengthProfile < 2.5 ? 2.0 : 4.0)))) : 0.006
    let blurEnvelope = algorithmVersion >= 3
      ? max(Double(event.envelope * event.eventStrength), Double(event.secondaryEnvelope))
      : Double(event.envelope)
    let blurRadius = min(0.025, blurAmount * blurCoefficient * intensity * blurEnvelope)
    let scanlineStrength = max(0, min(1, moduleValue("scanlines", "scanlineStrength", 8) / 100))
    let rawNoiseAmount = max(0, min(1, moduleValue("noise", "noiseAmount", 20) / 100))
    let noiseAmount = rawNoiseAmount
    let noiseStreakAmount = max(0, min(1, moduleValue("noise", "noiseStreakAmount", 0) / 100))
    let quantization = max(0, min(1, moduleValue("quantize", "quantization", 0) / 100))
    let blockColorCorruption = moduleValue("block", "blockBehavior", 0) >= 1.5
        && moduleValue("block", "blockProbability", 25) > 0
    let needsPostProcess = blurRadius > 0.00001 || scanlineStrength > 0
        || noiseAmount > 0 || noiseStreakAmount > 0 || quantization > 0
        || blockColorCorruption
    if needsPostProcess {
      guard let blurKernel = Self.directionalBlurKernel else {
        throw NSError(
          domain: "CineRokFX003",
          code: 5,
          userInfo: [NSLocalizedDescriptionKey: "Directional blur could not initialize its GPU pass."]
        )
      }
      let directionAngle = value("direction", 0) * 0.01745329252
      let directionX = cos(directionAngle) + Double(event.directionX) * 0.25
      let directionY = sin(directionAngle) + Double(event.directionY) * 0.25
      let directionLength = max(0.00001, hypot(directionX, directionY))
      let radiusInPixels = blurRadius * min(width, height)
      guard let blurred = blurKernel.apply(
        extent: extent,
        roiCallback: { _, rect in rect.insetBy(dx: -radiusInPixels, dy: -radiusInPixels) },
        arguments: [
          processed,
          NSNumber(value: blurRadius),
          NSNumber(value: max(0, min(2, value("blurQuality", 1)))),
          NSNumber(value: directionX / directionLength),
          NSNumber(value: directionY / directionLength),
          NSNumber(value: edgeMode),
          NSNumber(value: Double(extent.origin.x)), NSNumber(value: Double(extent.origin.y)),
          NSNumber(value: width), NSNumber(value: height),
          NSNumber(value: scanlineStrength),
          NSNumber(value: max(1, min(1200, value("scanlineDensity", height * 0.5)))),
          NSNumber(value: max(1, min(50, value("scanlineThickness", 18))) / 100),
          NSNumber(value: max(0, min(20, moduleValue("scanlines", "scanlineSpeed", 0)))),
          NSNumber(value: noiseAmount),
          NSNumber(value: noiseStreakAmount),
          NSNumber(value: max(0, min(1, value("noiseColorMode", 0)))),
          NSNumber(value: timeSeconds), NSNumber(value: event.eventSeed),
          NSNumber(value: event.eventIndex),
          NSNumber(value: quantization),
          NSNumber(value: intensity), NSNumber(value: blurEnvelope),
          NSNumber(value: max(4, min(128, moduleValue("block", "blockSize", 32)))),
          NSNumber(value: max(0, min(1, moduleValue("block", "blockProbability", 25) / 100))),
          NSNumber(value: max(0, min(2, moduleValue("block", "blockBehavior", 0)))),
          NSNumber(value: max(0, min(2, moduleValue("block", "blockAspect", 0)))),
          NSNumber(value: Double(algorithmVersion)), NSNumber(value: strengthProfile),
        ]
      ) else {
        throw NSError(
          domain: "CineRokFX003",
          code: 6,
          userInfo: [NSLocalizedDescriptionKey: "Directional blur could not render the processed frame."]
        )
      }
      processed = blurred.cropped(to: extent)
    }
    guard let mixed = mixKernel.apply(
      extent: extent,
      roiCallback: { _, rect in rect },
      arguments: [source, processed, NSNumber(value: mixAmount)]
    ) else {
      throw NSError(
        domain: "CineRokFX003",
        code: 5,
        userInfo: [NSLocalizedDescriptionKey: "Composite Glitch mix could not render a video frame."]
      )
    }
    let mixedFrame = mixed.cropped(to: extent)
    if renderMode >= 1.5 && proceduralAmount > 0 {
      return try applyProceduralGlitch(
        mixedFrame, timeSeconds: timeSeconds, activity: proceduralActivity,
        eventSeed: Double(event.eventSeed), eventIndex: Double(event.eventIndex),
        useModuleEvents: useProceduralModuleEvents,
        streakActivity: streakActivity, barsActivity: barsActivity,
        fragmentsActivity: fragmentsActivity,
        streakKey: streakKey, barsKey: barsKey, fragmentsKey: fragmentsKey,
        amount: proceduralAmount, preset: proceduralPreset,
        blendMode: overlayBlendMode
      )
    }
    return mixedFrame
  }

  private func applyProceduralGlitch(
    _ source: CIImage,
    timeSeconds: Double,
    activity: Double,
    eventSeed: Double,
    eventIndex: Double,
    useModuleEvents: Double,
    streakActivity: Double,
    barsActivity: Double,
    fragmentsActivity: Double,
    streakKey: Double,
    barsKey: Double,
    fragmentsKey: Double,
    amount: Double,
    preset: Double,
    blendMode: Double
  ) throws -> CIImage {
    guard let kernel = Self.proceduralGlitchKernel else {
      throw NSError(
        domain: "CineRokFX003",
        code: 7,
        userInfo: [NSLocalizedDescriptionKey: "Procedural Glitch could not initialize its GPU compositor."]
      )
    }
    let extent = source.extent
    guard let output = kernel.apply(
      extent: extent,
      roiCallback: { _, rect in rect },
      arguments: [
        source, NSNumber(value: timeSeconds), NSNumber(value: activity),
        NSNumber(value: eventSeed), NSNumber(value: eventIndex),
        NSNumber(value: useModuleEvents), NSNumber(value: streakActivity),
        NSNumber(value: barsActivity), NSNumber(value: fragmentsActivity),
        NSNumber(value: streakKey), NSNumber(value: barsKey), NSNumber(value: fragmentsKey),
        NSNumber(value: amount),
        NSNumber(value: preset), NSNumber(value: blendMode),
        NSNumber(value: Double(extent.origin.x)), NSNumber(value: Double(extent.origin.y)),
        NSNumber(value: Double(extent.width)), NSNumber(value: Double(extent.height)),
      ]
    ) else {
      throw NSError(
        domain: "CineRokFX003",
        code: 8,
        userInfo: [NSLocalizedDescriptionKey: "Procedural Glitch failed to render this frame."]
      )
    }
    return output.cropped(to: extent)
  }

  private func evaluateRGBMotion(
    mode: Int,
    time: Double,
    intensity: Float,
    speed: Float,
    direction: Float,
    seed: UInt32,
    algorithmVersion: Int,
    presetVersion: Int,
    parameters: [String: Any]
  ) -> (x: Float, y: Float, radial: Float) {
    func value(_ key: String, _ fallback: Float) -> Float {
      guard let number = parameters[key] as? NSNumber else { return fallback }
      let result = number.floatValue
      return result.isFinite ? result : fallback
    }
    var output = CineRokRgbMotion(x: 0, y: 0, radial: 0)
    cinerokEvaluateRgbMotion(
      Int32(mode), time, intensity, speed, direction, Int32(seed),
      Int32(algorithmVersion),
      value("randomness", 50) / 100,
      value("burstProbability", 30) / 100,
      value("burstFrequency", 8),
      value("attack", 10) / 1000,
      value("hold", 30) / 1000,
      value("recovery", 80) / 1000,
      value("shakeHorizontal", 70) / 100,
      value("shakeVertical", 60) / 100,
      value("pulseMinimum", 20) / 100,
      value("pulseFrequency", 1.2),
      value("phase", 0),
      value("orbitDirection", 0),
      Int32(presetVersion),
      &output
    )
    return (output.x, output.y, output.radial)
  }

  private func fittedTransform(
    sourceTrack: AVAssetTrack,
    canvas: CGSize,
    cropScale: Double,
    rotationDegrees: Double
  ) -> CGAffineTransform {
    let preferred = sourceTrack.preferredTransform
    let orientedBounds = CGRect(origin: .zero, size: sourceTrack.naturalSize).applying(preferred)
    let normalized = preferred.concatenating(
      CGAffineTransform(translationX: -orientedBounds.minX, y: -orientedBounds.minY)
    )
    let scale = min(canvas.width / max(orientedBounds.width, 1), canvas.height / max(orientedBounds.height, 1))
      * CGFloat(max(1, min(3, cropScale)))
    let fittedWidth = orientedBounds.width * scale
    let fittedHeight = orientedBounds.height * scale
    let center = CGAffineTransform(translationX: (canvas.width - fittedWidth) / 2, y: (canvas.height - fittedHeight) / 2)
    let rotateAroundCenter = CGAffineTransform(translationX: -canvas.width / 2, y: -canvas.height / 2)
      .concatenating(CGAffineTransform(rotationAngle: rotationDegrees * .pi / 180))
      .concatenating(CGAffineTransform(translationX: canvas.width / 2, y: canvas.height / 2))
    return normalized.concatenating(CGAffineTransform(scaleX: scale, y: scale))
      .concatenating(center)
      .concatenating(rotateAroundCenter)
  }

  private func applyClipAnimation(
    _ image: CIImage,
    clip: [String: Any],
    localUs: Int64,
    clipDurationUs: Int64,
    canvas: CGSize
  ) -> CIImage {
    var dx = 0.0
    var dy = 0.0
    var scale = 1.0
    var rotation = 0.0
    var opacity = 1.0

    func smoothstep(_ value: Double) -> Double {
      let p = max(0, min(1, value))
      return p * p * (3 - 2 * p)
    }

    func configuredDuration(_ value: Any?) -> Int64 {
      guard let animation = value as? [String: Any],
        let id = animation["presetId"] as? String,
        ["elastic_impact", "cinematic_drift", "gravity_drop", "magnetic_snap",
         "liquid_motion", "perspective_3d", "rhythmic_pulse", "spiral_motion"].contains(id)
      else { return 0 }
      let duration = (animation["durationUs"] as? NSNumber)?.int64Value ?? 600_000
      return duration > 0 ? duration : 0
    }

    var inDurationUs = configuredDuration(clip["animationIn"])
    var outDurationUs = configuredDuration(clip["animationOut"])
    let requestedDurationUs = inDurationUs + outDurationUs
    if requestedDurationUs > clipDurationUs && requestedDurationUs > 0 {
      inDurationUs = Int64(
        (Double(inDurationUs) * Double(clipDurationUs) / Double(requestedDurationUs)).rounded()
      )
      inDurationUs = max(0, min(clipDurationUs, inDurationUs))
      outDurationUs = clipDurationUs - inDurationUs
    }

    func applyEntranceExit(_ animation: Any?, isIn: Bool, durationUs: Int64) {
      guard let animation = animation as? [String: Any],
        let id = animation["presetId"] as? String,
        ["elastic_impact", "cinematic_drift", "gravity_drop", "magnetic_snap",
         "liquid_motion", "perspective_3d", "rhythmic_pulse", "spiral_motion"].contains(id),
        durationUs > 0
      else { return }
      let elapsedUs = isIn ? localUs : localUs - (clipDurationUs - durationUs)
      guard elapsedUs >= 0 && elapsedUs <= durationUs else { return }
      let p = max(0, min(1, Double(elapsedUs) / Double(durationUs)))
      let eased = smoothstep(p)
      var nextScale = 1.0
      var nextDx = 0.0
      var nextDy = 0.0
      var nextRotation = 0.0
      var nextOpacity = 1.0
      switch id {
      case "elastic_impact":
        let bounce = exp(-7 * p) * sin(p * .pi * 5)
        nextScale = isIn
          ? 0.88 + 0.12 * eased + 0.045 * bounce
          : 1 - 0.12 * eased + 0.025 * bounce
        nextOpacity = isIn ? eased : 1 - eased
      case "cinematic_drift":
        nextDx = isIn ? (1 - eased) * 0.075 : -eased * 0.075
        nextScale = isIn ? 1.04 - 0.04 * eased : 1 + 0.025 * eased
        nextRotation = isIn ? (1 - eased) * 0.025 : -eased * 0.025
        nextOpacity = isIn ? eased : 1 - eased
      case "gravity_drop":
        nextDy = isIn ? -(1 - eased) * 0.12 : eased * 0.12
        nextScale = isIn
          ? 1 - 0.025 * sin(p * .pi)
          : 1 + 0.015 * sin(p * .pi)
        nextOpacity = isIn ? eased : 1 - eased
      case "magnetic_snap":
        let overshoot = exp(-8 * p) * sin(p * .pi * 3)
        nextDx = isIn
          ? (1 - eased) * 0.09 + overshoot * 0.018
          : -eased * 0.09 - overshoot * 0.018
        nextScale = isIn
          ? 0.94 + 0.06 * eased + overshoot * 0.025
          : 1 - 0.06 * eased + overshoot * 0.02
        nextOpacity = isIn ? eased : 1 - eased
      case "liquid_motion":
        let wave = sin(p * .pi * 2) * sin(p * .pi)
        nextScale = 1 + wave * 0.035
        nextDx = wave * 0.018
        nextDy = -wave * 0.014
        nextOpacity = isIn ? eased : 1 - eased
      case "perspective_3d":
        nextRotation = isIn ? -(1 - eased) * 0.12 : eased * 0.12
        nextScale = isIn ? 0.92 + 0.08 * eased : 1 - 0.08 * eased
        nextOpacity = isIn ? eased : 1 - eased
      case "rhythmic_pulse":
        nextScale = 1 + 0.025 * sin(p * .pi * 2) * sin(p * .pi)
        nextOpacity = isIn ? eased : 1 - eased
      case "spiral_motion":
        nextRotation = isIn ? -(1 - eased) * .pi * 0.5 : eased * .pi * 0.5
        nextScale = isIn ? 0.88 + 0.12 * eased : 1 - 0.12 * eased
        nextDx = isIn
          ? (1 - eased) * 0.065 * cos(p * .pi * 2)
          : -eased * 0.065 * cos(p * .pi * 2)
        nextDy = isIn
          ? (1 - eased) * 0.065 * sin(p * .pi * 2)
          : eased * 0.065 * sin(p * .pi * 2)
        nextOpacity = isIn ? eased : 1 - eased
      default:
        break
      }
      dx += nextDx
      dy += nextDy
      scale *= nextScale
      rotation += nextRotation
      opacity *= nextOpacity
    }

    applyEntranceExit(clip["animationIn"], isIn: true, durationUs: inDurationUs)
    applyEntranceExit(clip["animationOut"], isIn: false, durationUs: outDurationUs)

    if let loop = clip["animationLoop"] as? [String: Any],
      let loopId = loop["presetId"] as? String,
      let cycleUs = (loop["durationUs"] as? NSNumber)?.int64Value,
      cycleUs > 0 {
      let p = Double(localUs % cycleUs) / Double(cycleUs)
      let wave = sin(p * .pi * 2)
      switch loopId {
      case "cinematic_drift":
        dx += wave * 0.06
        scale *= 1.04 + wave * 0.025
        rotation += wave * 0.015
      case "liquid_motion":
        dx += wave * 0.025
        dy += cos(p * .pi * 2) * 0.02
        scale *= 1 + wave * 0.06
      case "rhythmic_pulse":
        scale *= 1 + pow(max(0, wave), 3) * 0.09
      case "elastic_impact":
        scale *= 1 + exp(-5 * p) * sin(p * .pi * 4) * 0.08
      case "gravity_drop":
        dy += wave * 0.06
        scale *= 1 + cos(p * .pi * 2) * 0.025
      case "magnetic_snap":
        dx += wave * 0.035
        scale *= 1 + (1 - cos(p * .pi * 2)) * 0.04
      case "perspective_3d":
        rotation += wave * 0.12
        scale *= 1.02 + cos(p * .pi * 2) * 0.02
      case "spiral_motion":
        dx += wave * 0.04
        dy += cos(p * .pi * 2) * 0.04
        rotation += p * .pi * 2
      default:
        break
      }
    }

    let center = CGPoint(x: canvas.width / 2, y: canvas.height / 2)
    var transform = CGAffineTransform(translationX: -center.x, y: -center.y)
      .concatenating(CGAffineTransform(rotationAngle: rotation))
      .concatenating(CGAffineTransform(scaleX: scale, y: scale))
      .concatenating(CGAffineTransform(
        translationX: center.x + dx * canvas.width,
        y: center.y + dy * canvas.height
      ))
    var result = image.transformed(by: transform)
    if opacity < 1 {
      if let filter = CIFilter(name: "CIColorMatrix") {
        filter.setValue(result, forKey: kCIInputImageKey)
        filter.setValue(CIVector(x: 0, y: 0, z: 0, w: CGFloat(opacity)), forKey: "inputAVector")
        result = filter.outputImage?.cropped(to: result.extent) ?? result
      }
    }
    return result
  }

  private func applyColorMatrix(_ image: CIImage, values: [Double]) -> CIImage {
    guard values.count == 20, let filter = CIFilter(name: "CIColorMatrix") else { return image }
    filter.setValue(image, forKey: kCIInputImageKey)
    filter.setValue(CIVector(x: CGFloat(values[0]), y: CGFloat(values[1]), z: CGFloat(values[2]), w: CGFloat(values[3])), forKey: "inputRVector")
    filter.setValue(CIVector(x: CGFloat(values[5]), y: CGFloat(values[6]), z: CGFloat(values[7]), w: CGFloat(values[8])), forKey: "inputGVector")
    filter.setValue(CIVector(x: CGFloat(values[10]), y: CGFloat(values[11]), z: CGFloat(values[12]), w: CGFloat(values[13])), forKey: "inputBVector")
    filter.setValue(CIVector(x: CGFloat(values[15]), y: CGFloat(values[16]), z: CGFloat(values[17]), w: CGFloat(values[18])), forKey: "inputAVector")
    filter.setValue(CIVector(x: CGFloat(values[4]), y: CGFloat(values[9]), z: CGFloat(values[14]), w: CGFloat(values[19])), forKey: "inputBiasVector")
    return filter.outputImage ?? image
  }

  private func makeTextOverlay(
    _ text: String,
    style: [String: Any],
    canvas: CGSize
  ) -> CIImage? {
    let format = UIGraphicsImageRendererFormat()
    format.opaque = false
    format.scale = 1
    let renderer = UIGraphicsImageRenderer(size: canvas, format: format)
    let image = renderer.image { context in
      let fontSize = CGFloat(max(12, min(88, (style["fontSize"] as? NSNumber)?.doubleValue ?? 32)))
        * canvas.width / 360
      let family = style["fontFamily"] as? String ?? "sansSerif"
      let fontName = family == "serif" ? "Georgia" : (family == "monospace" ? "Menlo" : "HelveticaNeue")
      let isBold = style["isBold"] as? Bool ?? true
      let isItalic = style["isItalic"] as? Bool ?? false
      var traits: UIFontDescriptor.SymbolicTraits = []
      if isBold { traits.insert(.traitBold) }
      if isItalic { traits.insert(.traitItalic) }
      let baseFont = UIFont(name: fontName, size: fontSize) ?? UIFont.systemFont(ofSize: fontSize)
      let font = baseFont.fontDescriptor.withSymbolicTraits(traits)
        .map { UIFont(descriptor: $0, size: fontSize) } ?? baseFont
      let colorValue = (style["colorValue"] as? NSNumber)?.uint32Value ?? 0xFFFFFFFF
      let backgroundValue = (style["backgroundColorValue"] as? NSNumber)?.uint32Value ?? 0xB0000000
      func color(_ value: UInt32) -> UIColor {
        UIColor(
          red: CGFloat((value >> 16) & 0xFF) / 255,
          green: CGFloat((value >> 8) & 0xFF) / 255,
          blue: CGFloat(value & 0xFF) / 255,
          alpha: CGFloat((value >> 24) & 0xFF) / 255
        )
      }
      let paragraph = NSMutableParagraphStyle()
      paragraph.alignment = (style["alignment"] as? String) == "left"
        ? .left
        : ((style["alignment"] as? String) == "right" ? .right : .center)
      paragraph.lineBreakMode = .byWordWrapping
      let attributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: color(colorValue),
        .paragraphStyle: paragraph,
        .shadow: NSShadow(),
      ]
      let attributed = NSAttributedString(string: text, attributes: attributes)
      let horizontalMargin = canvas.width * 0.06
      let contentWidth = canvas.width * 0.88
      let measured = attributed.boundingRect(
        with: CGSize(width: contentWidth, height: canvas.height * 0.8),
        options: [.usesLineFragmentOrigin, .usesFontLeading],
        context: nil
      ).integral
      let paddingX = fontSize * 0.32
      let paddingY = fontSize * 0.18
      let contentHeight = max(fontSize, measured.height)
      let vertical = style["verticalPosition"] as? String ?? "bottom"
      let top: CGFloat = vertical == "top"
        ? canvas.height * 0.08
        : (vertical == "center" ? (canvas.height - contentHeight) / 2 : canvas.height * 0.92 - contentHeight)
      let textRect = CGRect(
        x: horizontalMargin,
        y: top,
        width: contentWidth,
        height: contentHeight
      )
      let backgroundRect = textRect.insetBy(dx: -paddingX, dy: -paddingY)
      context.cgContext.setFillColor(color(backgroundValue).cgColor)
      context.cgContext.addPath(UIBezierPath(roundedRect: backgroundRect, cornerRadius: fontSize * 0.18).cgPath)
      context.cgContext.fillPath()
      attributed.draw(in: textRect)
    }
    guard let cgImage = image.cgImage else { return nil }
    return CIImage(cgImage: cgImage)
  }

  private func addTextLayer(
    _ text: String,
    style: [String: Any],
    startSeconds: Double,
    durationSeconds: Double,
    totalSeconds: Double,
    canvas: CGSize,
    parent: CALayer
  ) {
    let fontSize = CGFloat(max(12, min(88, (style["fontSize"] as? NSNumber)?.doubleValue ?? 32)))
    let family = style["fontFamily"] as? String ?? "sansSerif"
    let fontName = family == "serif" ? "Georgia" : (family == "monospace" ? "Menlo" : "HelveticaNeue")
    let isBold = style["isBold"] as? Bool ?? true
    let isItalic = style["isItalic"] as? Bool ?? false
    var traits: UIFontDescriptor.SymbolicTraits = []
    if isBold { traits.insert(.traitBold) }
    if isItalic { traits.insert(.traitItalic) }
    let baseFont = UIFont(name: fontName, size: fontSize) ?? UIFont.systemFont(ofSize: fontSize)
    let font = baseFont.fontDescriptor.withSymbolicTraits(traits).map { UIFont(descriptor: $0, size: fontSize) } ?? baseFont
    let colorValue = (style["colorValue"] as? NSNumber)?.uint32Value ?? 0xFFFFFFFF
    let backgroundValue = (style["backgroundColorValue"] as? NSNumber)?.uint32Value ?? 0xB0000000
    let textColor = UIColor(
      red: CGFloat((colorValue >> 16) & 0xFF) / 255,
      green: CGFloat((colorValue >> 8) & 0xFF) / 255,
      blue: CGFloat(colorValue & 0xFF) / 255,
      alpha: CGFloat((colorValue >> 24) & 0xFF) / 255
    )
    let backgroundColor = UIColor(
      red: CGFloat((backgroundValue >> 16) & 0xFF) / 255,
      green: CGFloat((backgroundValue >> 8) & 0xFF) / 255,
      blue: CGFloat(backgroundValue & 0xFF) / 255,
      alpha: CGFloat((backgroundValue >> 24) & 0xFF) / 255
    )
    let layer = CATextLayer()
    layer.string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: textColor])
    layer.alignmentMode = (style["alignment"] as? String) == "left" ? .left : ((style["alignment"] as? String) == "right" ? .right : .center)
    layer.isWrapped = true
    layer.contentsScale = 2
    layer.backgroundColor = backgroundColor.cgColor
    let layerHeight = fontSize * 2.6
    let vertical = style["verticalPosition"] as? String ?? "bottom"
    let y: CGFloat = vertical == "top" ? canvas.height * 0.82 : (vertical == "center" ? canvas.height * 0.5 : canvas.height * 0.18)
    layer.frame = CGRect(x: canvas.width * 0.05, y: y - layerHeight / 2, width: canvas.width * 0.9, height: layerHeight)
    layer.opacity = 0
    parent.addSublayer(layer)
    let start = max(0, startSeconds)
    let end = min(totalSeconds, start + max(0, durationSeconds))
    guard end > start else { return }
    let fadeIn = CABasicAnimation(keyPath: "opacity")
    fadeIn.fromValue = 0
    fadeIn.toValue = 1
    fadeIn.beginTime = AVCoreAnimationBeginTimeAtZero + start
    fadeIn.duration = 0.01
    fadeIn.fillMode = .both
    fadeIn.isRemovedOnCompletion = false
    layer.add(fadeIn, forKey: "text-in")
    let fadeOut = CABasicAnimation(keyPath: "opacity")
    fadeOut.fromValue = 1
    fadeOut.toValue = 0
    fadeOut.beginTime = AVCoreAnimationBeginTimeAtZero + end
    fadeOut.duration = 0.01
    fadeOut.fillMode = .both
    fadeOut.isRemovedOnCompletion = false
    layer.add(fadeOut, forKey: "text-out")
  }

  private func makeStillVideo(
    imagePath: String,
    durationUs: Int64,
    width: Int,
    height: Int,
    frameRate: Int,
    bitrate: Int
  ) throws -> URL {
    guard let image = UIImage(contentsOfFile: imagePath)?.cgImage else {
      throw NSError(domain: "CineRokExport", code: 7, userInfo: [NSLocalizedDescriptionKey: "A photo in this project could not be opened."])
    }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("cinerok-still-\(UUID().uuidString).mp4")
    var keepTemporaryFile = false
    defer {
      if !keepTemporaryFile { try? FileManager.default.removeItem(at: url) }
    }
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let settings: [String: Any] = [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: width,
      AVVideoHeightKey: height,
      AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitrate]
    ]
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
        kCVPixelBufferCGImageCompatibilityKey as String: true,
        kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
      ]
    )
    guard writer.canAdd(input) else {
      throw NSError(domain: "CineRokExport", code: 8, userInfo: [NSLocalizedDescriptionKey: "This device can't prepare the selected photo for export."])
    }
    writer.add(input)
    guard writer.startWriting() else {
      throw writer.error ?? NSError(domain: "CineRokExport", code: 9, userInfo: nil)
    }
    writer.startSession(atSourceTime: .zero)
    let frameCount = max(1, Int(ceil(Double(durationUs) / 1_000_000 * Double(frameRate))))
    let sourceSize = CGSize(width: image.width, height: image.height)
    let scale = min(CGFloat(width) / sourceSize.width, CGFloat(height) / sourceSize.height)
    let drawSize = CGSize(width: sourceSize.width * scale, height: sourceSize.height * scale)
    let drawRect = CGRect(x: (CGFloat(width) - drawSize.width) / 2, y: (CGFloat(height) - drawSize.height) / 2, width: drawSize.width, height: drawSize.height)
    guard let pool = adaptor.pixelBufferPool else {
      throw NSError(domain: "CineRokExport", code: 10, userInfo: [NSLocalizedDescriptionKey: "Could not allocate video frames for this photo."])
    }
    for frame in 0..<frameCount {
      while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
      var pixelBuffer: CVPixelBuffer?
      guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer) == kCVReturnSuccess,
        let buffer = pixelBuffer else {
        throw NSError(domain: "CineRokExport", code: 11, userInfo: [NSLocalizedDescriptionKey: "Could not render a photo frame."])
      }
      CVPixelBufferLockBaseAddress(buffer, [])
      if let context = CGContext(
        data: CVPixelBufferGetBaseAddress(buffer),
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
      ) {
        context.setFillColor(UIColor.black.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: drawRect)
      }
      CVPixelBufferUnlockBaseAddress(buffer, [])
      let presentationTime = CMTime(value: Int64(frame), timescale: Int32(frameRate))
      guard adaptor.append(buffer, withPresentationTime: presentationTime) else {
        throw writer.error ?? NSError(domain: "CineRokExport", code: 12, userInfo: [NSLocalizedDescriptionKey: "Could not encode a photo frame."])
      }
    }
    input.markAsFinished()
    let semaphore = DispatchSemaphore(value: 0)
    writer.finishWriting { semaphore.signal() }
    semaphore.wait()
    guard writer.status == .completed else {
      throw writer.error ?? NSError(domain: "CineRokExport", code: 13, userInfo: [NSLocalizedDescriptionKey: "Could not prepare the photo for export."])
    }
    keepTemporaryFile = true
    return url
  }

  private func saveExportToGallery(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let args = call.arguments as? [String: Any],
      let path = args["path"] as? String,
      FileManager.default.fileExists(atPath: path)
    else {
      result(FlutterError(code: "export_missing", message: "The exported video is no longer available.", details: nil))
      return
    }
    let url = URL(fileURLWithPath: path)
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized else {
        DispatchQueue.main.async {
          result(FlutterError(code: "photos_permission_denied", message: "Allow CineRok to add videos to Photos, then try again.", details: nil))
        }
        return
      }
      PHPhotoLibrary.shared().performChanges({
        PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
      }) { success, error in
        if success {
          DispatchQueue.main.async { result(url.path) }
        } else {
          DispatchQueue.main.async {
            result(FlutterError(code: "gallery_save_failed", message: error?.localizedDescription ?? "Could not save the video to Photos.", details: nil))
          }
        }
      }
    }
  }

  private func shareExport(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let args = call.arguments as? [String: Any],
      let path = args["uriOrPath"] as? String,
      FileManager.default.fileExists(atPath: path)
    else {
      result(FlutterError(code: "export_missing", message: "The exported video is no longer available.", details: nil))
      return
    }
    DispatchQueue.main.async {
      guard let root = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .flatMap({ $0.windows })
        .first(where: \.isKeyWindow)?.rootViewController else {
        result(FlutterError(code: "share_unavailable", message: "Could not open the share menu.", details: nil))
        return
      }
      var presenter = root
      while let presented = presenter.presentedViewController { presenter = presented }
      let shareSheet = UIActivityViewController(activityItems: [URL(fileURLWithPath: path)], applicationActivities: nil)
      if let popover = shareSheet.popoverPresentationController {
        popover.sourceView = presenter.view
        popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 0, height: 0)
        popover.permittedArrowDirections = []
      }
      presenter.present(shareSheet, animated: true)
      result(nil)
    }
  }
}

private final class CineRokEffectPreviewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    let arguments = args as? [String: Any] ?? [:]
    if arguments["type"] as? String == "image" {
      return CineRokEffectImagePreviewPlatformView(
        frame: frame,
        viewId: viewId,
        arguments: arguments,
        messenger: messenger
      )
    }
    return CineRokEffectPreviewPlatformView(
      frame: frame,
      viewId: viewId,
      arguments: arguments,
      messenger: messenger
    )
  }
}

private final class CineRokEffectImagePreviewPlatformView: NSObject, FlutterPlatformView {
  private let imageView: UIImageView
  private let channel: FlutterMethodChannel
  private let renderer = CineRokMediaPlugin()
  private let context = CIContext()
  private let renderQueue = DispatchQueue(label: "com.cinerok.effect-image-preview", qos: .userInitiated)
  private var originalImage: CIImage?
  private var effects: [[String: Any]] = []
  private var sourceInUs: Int64 = 0
  private var speed: Double = 1
  private var lastRenderedTime: Double?
  private var lastScheduledTime: Double?
  private var renderGeneration = 0
  private var renderToken: CineRokRenderCancellation?

  init(
    frame: CGRect,
    viewId: Int64,
    arguments: [String: Any],
    messenger: FlutterBinaryMessenger
  ) {
    imageView = UIImageView(frame: frame)
    channel = FlutterMethodChannel(
      name: "cinerok/effect_preview/\(viewId)",
      binaryMessenger: messenger
    )
    super.init()
    imageView.backgroundColor = .black
    imageView.contentMode = .scaleAspectFit
    effects = arguments["effects"] as? [[String: Any]] ?? []
    sourceInUs = (arguments["sourceInUs"] as? NSNumber)?.int64Value ?? 0
    speed = ((arguments["speed"] as? NSNumber)?.doubleValue ?? 1).clamped(to: 0.25...4)
    if let path = arguments["path"] as? String {
      originalImage = CIImage(contentsOf: URL(fileURLWithPath: path), options: [.applyOrientationProperty: true])
    }
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(FlutterError(code: "preview_disposed", message: "Preview is unavailable.", details: nil)); return }
      switch call.method {
      case "sync":
        self.sync(call.arguments as? [String: Any] ?? [:])
        result(nil)
      case "updateEffects":
        self.effects = (call.arguments as? [String: Any])?["effects"] as? [[String: Any]] ?? []
        self.lastRenderedTime = nil
        self.lastScheduledTime = nil
        self.render(timeSeconds: 0)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    render(timeSeconds: 0)
  }

  func view() -> UIView { imageView }

  private func sync(_ args: [String: Any]) {
    if let sourceIn = (args["sourceInUs"] as? NSNumber)?.int64Value {
      sourceInUs = max(0, sourceIn)
    }
    if let nextSpeed = (args["speed"] as? NSNumber)?.doubleValue {
      speed = nextSpeed.clamped(to: 0.25...4)
    }
    let positionUs = (args["sourcePositionUs"] as? NSNumber)?.int64Value ?? sourceInUs
    let timeSeconds = Double(max(0, positionUs - sourceInUs)) / 1_000_000 / speed
    guard shouldAnimate,
          lastRenderedTime != timeSeconds,
          lastScheduledTime != timeSeconds else { return }
    render(timeSeconds: timeSeconds)
  }

  private var shouldAnimate: Bool {
    effects.contains { effect in
      guard (effect["enabled"] as? Bool) != false else { return false }
      switch effect["effectId"] as? String {
      case "FX013": return true
      case "FX003": return true
      case "FX001":
        let parameters = effect["parameters"] as? [String: Any] ?? [:]
        let mode = (parameters["mode"] as? NSNumber)?.intValue ?? 0
        return [1, 4, 5, 7].contains(mode)
      default: return false
      }
    }
  }

  private func render(timeSeconds: Double) {
    guard let source = originalImage else { return }
    renderGeneration += 1
    let generation = renderGeneration
    let effectSnapshot = effects
    let renderer = self.renderer
    let context = self.context
    renderToken?.cancel()
    let token = CineRokRenderCancellation()
    renderToken = token
    lastScheduledTime = timeSeconds
    renderQueue.async { [weak self] in
      guard !token.isCancelled else { return }
      var image = source
      let maxDimension = max(image.extent.width, image.extent.height)
      if maxDimension > 1280 {
        let scale = 1280 / maxDimension
        image = image.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
      }
      guard !token.isCancelled else { return }
      let output: CIImage
      do {
        output = try renderer.applyEffectStack(
          image,
          effects: effectSnapshot,
          timeSeconds: timeSeconds
        )
      } catch {
        DispatchQueue.main.async { [weak self] in
          guard let self, self.renderGeneration == generation, !token.isCancelled else { return }
          self.channel.invokeMethod("previewError", arguments: error.localizedDescription)
        }
        return
      }
      guard let cgImage = context.createCGImage(output, from: output.extent) else { return }
      DispatchQueue.main.async { [weak self] in
        guard let self, self.renderGeneration == generation, !token.isCancelled else { return }
        self.lastRenderedTime = timeSeconds
        self.imageView.image = UIImage(cgImage: cgImage)
      }
    }
  }

  deinit {
    renderToken?.cancel()
    channel.setMethodCallHandler(nil)
  }
}

private final class CineRokRenderCancellation {
  private let lock = NSLock()
  private var cancelled = false

  var isCancelled: Bool {
    lock.lock()
    defer { lock.unlock() }
    return cancelled
  }

  func cancel() {
    lock.lock()
    cancelled = true
    lock.unlock()
  }
}

private final class CineRokEffectPreviewPlatformView: NSObject, FlutterPlatformView {
  private let previewView: CineRokPlayerLayerView
  private let player = AVPlayer()
  private let channel: FlutterMethodChannel
  private let renderer = CineRokMediaPlugin()
  private var sourcePath: String?
  private var effects: [[String: Any]] = []
  private var desiredTimeUs: Int64 = 0
  private var sourceInUs: Int64 = 0
  private var desiredPlaying = false
  private var isActive = true
  private var hasSynced = false
  private var playbackVolume: Float = 1
  private var playbackSpeed: Float = 1
  private var previewResolutionDivisor: Int = 1
  private var hasRenderedFirstFrame = false
  private var previewError: String?
  private var firstFrameObservation: NSKeyValueObservation?
  private var itemStatusObservation: NSKeyValueObservation?
  private var pendingCompositionUpdate: DispatchWorkItem?
  private var compositionSignature: String?
  private let compositionConfig = CineRokCompositionConfig()

  init(
    frame: CGRect,
    viewId: Int64,
    arguments: [String: Any],
    messenger: FlutterBinaryMessenger
  ) {
    previewView = CineRokPlayerLayerView(frame: frame)
    channel = FlutterMethodChannel(
      name: "cinerok/effect_preview/\(viewId)",
      binaryMessenger: messenger
    )
    super.init()
    previewView.playerLayer.player = player
    previewView.playerLayer.videoGravity = .resizeAspect
    firstFrameObservation = previewView.playerLayer.observe(
      \.isReadyForDisplay,
      options: [.new]
    ) { [weak self] layer, _ in
      guard layer.isReadyForDisplay else { return }
      self?.hasRenderedFirstFrame = true
      self?.previewError = nil
      self?.channel.invokeMethod("firstFrameRendered", arguments: nil)
    }
    player.isMuted = false
    player.actionAtItemEnd = .pause
    sourcePath = arguments["path"] as? String
    effects = arguments["effects"] as? [[String: Any]] ?? []
    desiredTimeUs = (arguments["sourcePositionUs"] as? NSNumber)?.int64Value ?? 0
    sourceInUs = (arguments["sourceInUs"] as? NSNumber)?.int64Value ?? 0
    desiredPlaying = arguments["isPlaying"] as? Bool ?? false
    isActive = arguments["isActive"] as? Bool ?? true
    let initialPreviewDivisor =
      (arguments["previewResolutionDivisor"] as? NSNumber)?.intValue ?? 1
    previewResolutionDivisor = min(max(initialPreviewDivisor, 1), 16)
    playbackVolume = Float((arguments["volume"] as? NSNumber)?.doubleValue ?? 1)
      .clamped(to: 0...1)
    player.volume = playbackVolume
    playbackSpeed = Float((arguments["speed"] as? NSNumber)?.doubleValue ?? 1)
      .clamped(to: 0.25...4)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(FlutterError(code: "preview_disposed", message: "Preview is unavailable.", details: nil)); return }
      switch call.method {
      case "getPreviewState":
        result([
          "ready": self.hasRenderedFirstFrame,
          "error": self.previewError as Any? ?? NSNull()
        ])
      case "sync":
        result(self.sync(call.arguments as? [String: Any] ?? [:]))
      case "updateEffects":
        let nextEffects = (call.arguments as? [String: Any])?["effects"] as? [[String: Any]] ?? []
        let nextSignature = Self.effectPipelineSignature(nextEffects)
        self.effects = nextEffects
        self.compositionConfig.update(
          effects: nextEffects,
          sourceInUs: self.sourceInUs,
          speed: self.playbackSpeed
        )
        if nextSignature != self.compositionSignature {
          self.scheduleVideoCompositionUpdate()
        }
        result(nil)
      case "updatePreviewResolution":
        let divisor = (call.arguments as? [String: Any])?["divisor"] as? NSNumber
        self.previewResolutionDivisor = min(max(divisor?.intValue ?? 1, 1), 16)
        self.scheduleVideoCompositionUpdate()
        result(nil)
      case "refreshLayout":
        DispatchQueue.main.async {
          self.previewView.setNeedsLayout()
          self.previewView.layoutIfNeeded()
          self.previewView.playerLayer.frame = self.previewView.bounds
        }
        result(nil)
      case "setActive":
        self.isActive = (call.arguments as? [String: Any])?["active"] as? Bool ?? true
        self.applyPlaybackState()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    reloadItem()
  }

  func view() -> UIView { previewView }

  private func sync(_ args: [String: Any]) -> Int64 {
    let forceSeek = args["forceSeek"] as? Bool ?? false
    if let position = (args["sourcePositionUs"] as? NSNumber)?.int64Value {
      desiredTimeUs = max(0, position)
    }
    if let playing = args["isPlaying"] as? Bool { desiredPlaying = playing }
    if let volume = (args["volume"] as? NSNumber)?.doubleValue {
      playbackVolume = Float(volume).clamped(to: 0...1)
      player.volume = playbackVolume
    }
    if let sourceIn = (args["sourceInUs"] as? NSNumber)?.int64Value {
      sourceInUs = max(0, sourceIn)
    }
    if let speed = (args["speed"] as? NSNumber)?.doubleValue {
      let nextSpeed = Float(speed).clamped(to: 0.25...4)
      if nextSpeed != playbackSpeed {
        playbackSpeed = nextSpeed
        compositionConfig.update(
          effects: effects,
          sourceInUs: sourceInUs,
          speed: playbackSpeed
        )
      }
    }
    let currentUs = CMTimeGetSeconds(player.currentTime()) * 1_000_000
    let shouldSeek = !desiredPlaying || !hasSynced || forceSeek
    hasSynced = true
    if shouldSeek || !currentUs.isFinite {
      let targetUs = desiredTimeUs
      player.seek(to: CMTime(value: desiredTimeUs, timescale: 1_000_000),
                  toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
        self?.applyPlaybackState()
      }
      return targetUs
    } else {
      applyPlaybackState()
      return max(0, Int64(currentUs))
    }
  }

  private func applyPlaybackState() {
    if desiredPlaying && isActive {
      player.playImmediately(atRate: playbackSpeed)
    } else {
      player.pause()
    }
  }

  private func reloadItem() {
    guard let sourcePath, FileManager.default.fileExists(atPath: sourcePath) else {
      player.replaceCurrentItem(with: nil)
      return
    }
    let asset = AVURLAsset(url: URL(fileURLWithPath: sourcePath))
    let item = AVPlayerItem(asset: asset)
    itemStatusObservation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
      guard item.status == .failed else { return }
      let message = item.error?.localizedDescription ?? "Could not render this video preview."
      self?.previewError = message
      self?.channel.invokeMethod(
        "previewError",
        arguments: message
      )
    }
    player.replaceCurrentItem(with: item)
    compositionSignature = Self.effectPipelineSignature(effects)
    compositionConfig.update(
      effects: effects,
      sourceInUs: sourceInUs,
      speed: playbackSpeed
    )
    applyVideoComposition()
    player.seek(to: CMTime(value: desiredTimeUs, timescale: 1_000_000),
                toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
      self?.applyPlaybackState()
    }
  }

  private func applyVideoComposition() {
    guard let item = player.currentItem,
          let asset = item.asset as? AVURLAsset else { return }
    compositionSignature = Self.effectPipelineSignature(effects)
    guard !effects.isEmpty || previewResolutionDivisor > 1 else {
      item.videoComposition = nil
      return
    }
    let renderer = self.renderer
    let config = self.compositionConfig
    let composition = AVMutableVideoComposition(asset: asset) { request in
      let (effects, sourceInUs, speed) = config.snapshot()
      let sourceTimeUs = Int64(CMTimeGetSeconds(request.compositionTime) * 1_000_000)
      let clipTimeSeconds = Double(max(0, sourceTimeUs - sourceInUs))
        / 1_000_000 / max(speed, 0.25)
      do {
        let image = try renderer.applyEffectStack(
          request.sourceImage,
          effects: effects,
          timeSeconds: clipTimeSeconds
        )
        request.finish(with: image, context: nil)
      } catch {
        request.finish(with: error)
      }
    }
    composition.renderScale = 1.0 / Float(previewResolutionDivisor)
    item.videoComposition = composition
    compositionSignature = Self.effectPipelineSignature(effects)
  }

  private static func effectPipelineSignature(_ effects: [[String: Any]]) -> String {
    effects
      .filter { ($0["enabled"] as? Bool) != false }
      .sorted { ($0["position"] as? Int ?? 0) < ($1["position"] as? Int ?? 0) }
      .map {
        "\($0["instanceId"] ?? ""):\($0["effectId"] ?? ""):\($0["position"] ?? 0)"
      }
      .joined(separator: "|")
  }

  private func scheduleVideoCompositionUpdate() {
    pendingCompositionUpdate?.cancel()
    let update = DispatchWorkItem { [weak self] in
      self?.applyVideoComposition()
    }
    pendingCompositionUpdate = update
    DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(50), execute: update)
  }

  deinit {
    pendingCompositionUpdate?.cancel()
    firstFrameObservation?.invalidate()
    itemStatusObservation?.invalidate()
    channel.setMethodCallHandler(nil)
    player.pause()
    player.replaceCurrentItem(with: nil)
  }
}

private final class CineRokCompositionConfig {
  private let lock = NSLock()
  private var effects: [[String: Any]] = []
  private var sourceInUs: Int64 = 0
  private var speed: Float = 1

  func update(effects: [[String: Any]], sourceInUs: Int64, speed: Float) {
    lock.lock()
    self.effects = effects
    self.sourceInUs = sourceInUs
    self.speed = speed
    lock.unlock()
  }

  func snapshot() -> ([[String: Any]], Int64, Double) {
    lock.lock()
    defer { lock.unlock() }
    return (effects, sourceInUs, Double(speed))
  }
}

private final class CineRokPlayerLayerView: UIView {
  override class var layerClass: AnyClass { AVPlayerLayer.self }
  var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

private extension Comparable {
  func clamped(to range: ClosedRange<Self>) -> Self {
    min(max(self, range.lowerBound), range.upperBound)
  }
}
