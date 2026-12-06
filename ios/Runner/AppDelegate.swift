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
        float intensity, float envelope, float eventSeed, float eventIndex,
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
      float eventKey = eventSeed + eventIndex * 17.0;
      float row = floor(uv.y * max(sliceDensity, 1.0));
      float rowRandom = cinerokCompositeHash(vec2(row + eventKey, floor(timeSeconds * 30.0)));
      float rowActive = step(1.0 - clamp(sliceProbability, 0.0, 1.0), rowRandom);
      float xShift = (rowRandom * 2.0 - 1.0) * sliceAmount * 0.05 * activity * rowActive;
      float column = floor(uv.x * max(sliceDensity * 0.6, 1.0));
      float colRandom = cinerokCompositeHash(vec2(column + eventKey * 1.7, floor(timeSeconds * 24.0)));
      float yShift = (colRandom * 2.0 - 1.0) * verticalAmount * 0.035 * activity
          * step(1.0 - sliceProbability * 0.65, colRandom);
      uv += vec2(xShift, yShift);
      float angle = directionDegrees * 0.01745329252;
      vec2 direction = normalize(vec2(cos(angle), sin(angle)) + vec2(directionX, directionY) * 0.25);
      float wave = sin(uv.y * max(waveFrequency, 1.0) * 6.2831853 + timeSeconds * 4.0 + eventKey)
          * waveAmount * 0.025 * activity;
      uv += vec2(wave, wave * direction.y * 0.25);
      float stretchFactor = 1.0 + clamp(stretchAmount, 0.0, 1.0) * 5.0;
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
      vec2 blockDimensions = max(vec2(4.0), blockSize * max(referenceScale, 0.25) * aspectScale);
      vec2 blockGrid = max(size / blockDimensions, vec2(1.0));
      vec2 blockId = floor(uv * blockGrid);
      float blockKey = cinerokCompositeHash(blockId + vec2(eventKey, eventKey * 0.37));
      float blockActive = step(1.0 - blockProbability, blockKey) * activity;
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
          * spatialJitterAmount * 0.003 * activity;
      vec2 sampleUV = scanlineOptions.y < 0.5 ? clamp(uv, 0.0, 1.0)
          : 1.0 - abs(mod(uv, 2.0) - 1.0);
      vec2 samplePoint = vec2(originX, originY) + sampleUV * size;
      vec2 lo = vec2(originX, originY) + vec2(0.5);
      vec2 hi = vec2(originX, originY) + size - vec2(0.5);
      samplePoint = clamp(samplePoint, lo, hi);
      vec4 color = sample(source, samplerTransform(source, samplePoint));
      float blur = clamp(blurAmount * 0.006 * activity, 0.0, 0.025);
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
      color.rgb *= 1.0 - line * scanlineStrength * 0.16 * activity;
      vec2 noiseCell = floor(uv * size * 0.35) + vec2(eventKey, floor(timeSeconds * 30.0));
      float noiseAmount = clamp(noiseOptions.x, 0.0, 1.0) * 0.12 * activity;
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
          * clamp(noiseOptions.y, 0.0, 1.0) * 0.42 * streakMask * activity;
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
        float blockSize, float blockProbability, float blockBehavior, float blockAspect) {
      vec2 p = destCoord();
      vec2 size = vec2(max(imageWidth, 1.0), max(imageHeight, 1.0));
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
      float monoNoise = (cinerokPostHash(noiseCell) - 0.5) * noiseAmount * 0.12 * activity;
      vec3 colorNoise = noiseColorMode < 0.5 ? vec3(monoNoise)
          : (vec3(cinerokPostHash(noiseCell + 17.0), cinerokPostHash(noiseCell + 43.0),
              cinerokPostHash(noiseCell + 89.0)) - 0.5) * noiseAmount * 0.12 * activity;
      float streakRow = floor(uv.y * size.y / 3.0);
      float streakKey = cinerokPostHash(vec2(streakRow + eventKey * 2.7, floor(timeSeconds * 18.0)));
      float streakStart = cinerokPostHash(vec2(streakRow, eventKey + 211.0));
      float streakLength = 0.03 + cinerokPostHash(vec2(streakRow, eventKey + 239.0)) * 0.4;
      float streakMask = step(0.94, streakKey) * step(streakStart, uv.x)
          * step(uv.x, streakStart + streakLength);
      float streakNoise = (cinerokPostHash(vec2(streakRow, eventKey + 271.0)) - 0.5)
          * noiseStreakAmount * 0.42 * streakMask * activity;
      vec2 aspectScale = blockAspect < 0.5 ? vec2(1.0)
          : (blockAspect < 1.5 ? vec2(1.8, 1.0) : vec2(1.0, 1.8));
      vec2 blockDimensions = max(vec2(4.0), blockSize * max(min(size.x, size.y) / 1080.0, 0.25) * aspectScale);
      vec2 blockGrid = max(size / blockDimensions, vec2(1.0));
      vec2 blockId = floor(uv * blockGrid);
      float blockKey = cinerokPostHash(blockId + vec2(eventKey, eventKey * 0.37));
      float blockActive = step(1.0 - blockProbability, blockKey) * activity;
      float blockCorruption = blockBehavior >= 1.5
          ? blockActive * (cinerokPostHash(blockId + eventKey + 53.0) * 2.0 - 1.0)
          : 0.0;
      color.rgb = clamp(color.rgb + colorNoise + vec3(streakNoise)
          + vec3(blockCorruption * 0.22), 0.0, 1.0);
      float quantizeAmount = quantization * activity;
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
        image = effectedText.composited(over: image).cropped(to: image.extent)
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
      let mixAmount = max(0, min(1, (effect["mix"] as? NSNumber)?.doubleValue ?? 1))
      guard mixAmount > 0 else { continue }

      switch effect["effectId"] as? String {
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
            mixAmount: mixAmount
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
    mixAmount: Double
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
    let eventSpeed = max(0, min(1, value("speed", 0.65)))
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
      envelope: 0, directionX: 1, directionY: 0, eventSeed: 0, eventIndex: 0
    )
    cinerokEvaluateGlitchAnimation(
      timeSeconds, Float(eventSpeed), Int32(seed), Int32(eventMode), Float(frequency),
      Float(probability), Float(attack), Float(hold), Float(recovery), Float(randomness),
      &event
    )
    guard event.envelope.isFinite, event.directionX.isFinite, event.directionY.isFinite,
          event.eventSeed.isFinite, event.eventIndex.isFinite else {
      throw NSError(
        domain: "CineRokFX003",
        code: 2,
        userInfo: [NSLocalizedDescriptionKey: "Composite Glitch generated invalid frame timing data."]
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
    if rgbAmount > 0.0001, intensity > 0.0001, event.envelope > 0.0001 {
      let displacement = rgbAmount * 0.05
      let roi = displacement * min(width, height) * intensity * Double(event.envelope)
      guard let rgbOutput = rgbKernel.apply(
        extent: extent,
        roiCallback: { _, rect in rect.insetBy(dx: -roi, dy: -roi) },
        arguments: [
          processed,
          NSNumber(value: Double(event.directionX) * Double(event.envelope) * intensity),
          NSNumber(value: Double(event.directionY) * Double(event.envelope) * intensity),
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
    let blurRadius = min(0.025, blurAmount * 0.006 * intensity * Double(event.envelope))
    let scanlineStrength = max(0, min(1, moduleValue("scanlines", "scanlineStrength", 8) / 100))
    let noiseAmount = max(0, min(1, moduleValue("noise", "noiseAmount", 20) / 100))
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
          NSNumber(value: intensity), NSNumber(value: event.envelope),
          NSNumber(value: max(4, min(128, moduleValue("block", "blockSize", 32)))),
          NSNumber(value: max(0, min(1, moduleValue("block", "blockProbability", 25) / 100))),
          NSNumber(value: max(0, min(2, moduleValue("block", "blockBehavior", 0)))),
          NSNumber(value: max(0, min(2, moduleValue("block", "blockAspect", 0)))),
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
    return mixed.cropped(to: extent)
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
