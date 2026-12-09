import 'dart:math' as math;

/// Deterministic Flutter-side transform for text previews.
///
/// The same equations live in the native FX007 evaluator used by Media3 video
/// preview and export. This keeps Flutter-rendered text layers moving with the
/// same clip-local clock and controls without asking the platform channel for
/// a value on every UI frame.
class CameraShakeTransform {
  const CameraShakeTransform({
    required this.x,
    required this.y,
    required this.rotationRadians,
    required this.scale,
    this.artisticScale = 1,
    this.coverageScale = 1,
    this.anchorX = 0.5,
    this.anchorY = 0.5,
    this.edgeMode = 1,
    this.effectLocalTimeUs = 0,
    this.transformMatrix = const [1, 0, 0, 0, 1, 0, 0, 0, 1],
  });

  final double x;
  final double y;
  final double rotationRadians;
  final double scale;
  final double artisticScale;
  final double coverageScale;
  final double anchorX;
  final double anchorY;
  final int edgeMode;
  final int effectLocalTimeUs;
  final List<double> transformMatrix;

  static const _twoPi = math.pi * 2;
  static const _mask = 0xFFFFFFFF;

  static CameraShakeTransform evaluate({
    required Map<String, double> parameters,
    required double timeSeconds,
    required int width,
    required int height,
    required double mix,
    int algorithmVersion = 1,
  }) {
    if (algorithmVersion >= 2) {
      return _evaluateV2(
        parameters: parameters,
        timeSeconds: timeSeconds,
        width: width,
        height: height,
        mix: mix,
      );
    }
    double read(String key, double fallback, double min, double max) {
      final raw = parameters[key] ?? fallback;
      return (raw.isFinite ? raw : fallback).clamp(min, max).toDouble();
    }

    final preset = read('preset', 0, 0, 9).round();
    final intensity = read('intensity', 65, 0, 100) / 100;
    final safeMix = (mix.isFinite ? mix : 1).clamp(0, 1).toDouble();
    final speed = read('speed', 1, 0, 2);
    final horizontal = read('horizontalAmount', 0.8, 0, 15) / 100;
    final vertical = read('verticalAmount', 0.6, 0, 15) / 100;
    final rotationAmount = read('rotationAmount', 0.6, 0, 20) * math.pi / 180;
    final zoom = read('zoomAmount', 0, 0, 40) / 100;
    final frequency = read('frequency', 1.5, 0.1, 20);
    final randomness = read('randomness', 50, 0, 100) / 100;
    final smoothnessValue = read('smoothness', 50, 0, 100) / 100;
    final attack = read('attack', 15, 0, 500) / 1000;
    final hold = read('hold', 60, 0, 2000) / 1000;
    final decay = read('decay', 220, 20, 2000) / 1000;
    final seed = read('seed', 17, 0, 9999).round();
    final animationMode = read('animationMode', 0, 0, 2).round();
    final burstProbability = read('burstProbability', 72, 0, 100) / 100;
    final autoZoom = read('autoZoom', 1, 0, 2).round();
    if (width <= 0 ||
        height <= 0 ||
        intensity <= 0 ||
        safeMix <= 0 ||
        !timeSeconds.isFinite) {
      return const CameraShakeTransform(
        x: 0,
        y: 0,
        rotationRadians: 0,
        scale: 1,
      );
    }

    final safeTime = timeSeconds.clamp(0, 1.0e9).toDouble();
    final frozen = speed <= 0.00001;
    final time = frozen ? 0.371234567 : safeTime * speed;
    const noiseBias = [
      0.92,
      0.42,
      0.18,
      0.18,
      0.24,
      0.32,
      0.20,
      0.22,
      0.88,
      0.62,
    ];
    const highBias = [
      0.18,
      0.95,
      0.75,
      0.75,
      0.68,
      0.82,
      0.54,
      0.16,
      0.08,
      1.0,
    ];
    final presetNoise = noiseBias[preset];
    final presetHigh = highBias[preset];
    final noiseMix = randomness * (0.35 + 0.65 * presetNoise);
    final smoothness = (smoothnessValue * (1 - 0.30 * presetHigh))
        .clamp(0, 1)
        .toDouble();
    final phaseX = _random01(seed ^ 0x7f4a7c15) * _twoPi;
    final phaseY = _random01(seed ^ 0x632be59b) * _twoPi;
    final phaseR = _random01(seed ^ 0x243f6a88) * _twoPi;
    final phaseZ = _random01(seed ^ 0xb7e15162) * _twoPi;

    double signal(int salt, double phase) {
      final noise = _fractalNoise(time, frequency, seed ^ salt);
      final rhythm = _multiOscillation(
        time,
        frequency * (0.65 + 0.75 * presetHigh),
        phase,
        smoothness,
      );
      return (noise * noiseMix + rhythm * (1 - noiseMix)).clamp(-1, 1);
    }

    var eventEnvelope = 1.0;
    var event = const _ShakeEvent();
    if (!frozen && animationMode == 1) {
      event = _eventAt(
        time,
        frequency,
        burstProbability,
        attack,
        hold,
        decay,
        seed ^ 0x51ed270b,
        impact: false,
      );
      eventEnvelope = event.envelope;
    } else if (!frozen && animationMode == 2) {
      event = _eventAt(
        time,
        frequency,
        1,
        attack,
        hold,
        decay,
        seed ^ 0x68bc21eb,
        impact: true,
      );
      eventEnvelope = event.envelope;
    }

    var motionX = signal(0x9e3779b9, phaseX);
    var motionY = signal(0x85ebca6b, phaseY);
    var motionR = signal(0xc2b2ae35, phaseR);
    var motionZ = signal(0x27d4eb2f, phaseZ);
    if (animationMode == 2 && !frozen) {
      final age = event.age;
      final damping = 4 + 8 * smoothnessValue;
      final ring =
          math.exp(-damping * math.max(0, age)) *
          math.sin(_twoPi * frequency * math.max(0, age));
      final directionX = _randomSigned(event.seed, seed ^ 0x7f4a7c15);
      final directionY = _randomSigned(event.seed, seed ^ 0x632be59b);
      final directionR = _randomSigned(event.seed, seed ^ 0x243f6a88);
      motionX = directionX * (0.76 + 0.24 * ring);
      motionY = directionY * (0.76 + 0.24 * ring);
      motionR = directionR * (0.82 + 0.18 * ring);
      motionZ = ring;
    }

    // Match native seeded event strength for Burst/Impact. Continuous mode
    // has no event sample, and speed zero deliberately freezes one stable pose.
    final eventStrength = !frozen && animationMode != 0 ? event.strength : 1.0;
    final amount = intensity * safeMix * eventEnvelope * eventStrength;
    var tx = motionX * horizontal * amount;
    var ty = motionY * vertical * amount;
    var rotation = motionR * rotationAmount * amount;
    final artisticScale =
        (1 + motionZ * zoom * intensity * eventEnvelope * eventStrength)
            .clamp(0.1, 2)
            .toDouble();
    final effectiveScale = 1 + (artisticScale - 1) * safeMix;
    if (preset == 6) {
      tx *= 0.35;
      ty *= 0.35;
    } else if (preset == 7) {
      tx *= 0.40;
      ty *= 0.40;
      rotation *= 0.35;
    } else if (preset == 8) {
      rotation *= 0.7;
    } else if (preset == 9) {
      rotation *= 1.15;
    }
    rotation = rotation
        .clamp(-20 * math.pi / 180, 20 * math.pi / 180)
        .toDouble();

    var finalScale = effectiveScale;
    if (amount > 0 && autoZoom == 1) {
      finalScale *= _coverageScale(
        width.toDouble(),
        height.toDouble(),
        tx * width,
        ty * height,
        rotation,
        effectiveScale,
      );
    } else if (intensity * safeMix > 0 && autoZoom == 2) {
      final rotationWeight = switch (preset) {
        9 => 1.15,
        6 || 7 => 0.35,
        8 => 0.7,
        _ => 1.0,
      };
      final stable = _stableCoverageScale(
        width.toDouble(),
        height.toDouble(),
        horizontal * intensity * safeMix,
        vertical * intensity * safeMix,
        rotationAmount * intensity * safeMix * rotationWeight,
        1 - zoom * intensity * safeMix,
      );
      finalScale = math.max(effectiveScale, stable);
    }
    if (![tx, ty, rotation, finalScale].every((value) => value.isFinite) ||
        finalScale <= 0) {
      return const CameraShakeTransform(
        x: 0,
        y: 0,
        rotationRadians: 0,
        scale: 1,
      );
    }
    return CameraShakeTransform(
      x: tx,
      y: ty,
      rotationRadians: rotation,
      scale: finalScale.clamp(0.1, 8).toDouble(),
    );
  }

  static CameraShakeTransform _evaluateV2({
    required Map<String, double> parameters,
    required double timeSeconds,
    required int width,
    required int height,
    required double mix,
  }) {
    double read(String key, double fallback, double min, double max) {
      final raw = parameters[key] ?? fallback;
      return (raw.isFinite ? raw : fallback).clamp(min, max).toDouble();
    }

    final preset = read('preset', 0, 0, 9).round();
    final intensity = read('intensity', 65, 0, 100) / 100;
    final safeMix = (mix.isFinite ? mix : 1).clamp(0, 1).toDouble();
    final speed = read('speed', 1, 0, 2);
    final horizontal = read('horizontalAmount', 0.8, 0, 15) / 100;
    final vertical = read('verticalAmount', 0.6, 0, 15) / 100;
    final rotationAmount = read('rotationAmount', 0.6, 0, 20) * math.pi / 180;
    final zoom = read('zoomAmount', 0, 0, 40) / 100;
    final frequency = read('frequency', 1.5, 0.1, 20);
    final randomness = read('randomness', 50, 0, 100) / 100;
    final smoothness = read('smoothness', 50, 0, 100) / 100;
    final attack = read('attack', 15, 0, 500) / 1000;
    final hold = read('hold', 60, 0, 2000) / 1000;
    final decay = read('decay', 220, 20, 2000) / 1000;
    final seed = read('seed', 17, 0, 9999).round();
    final animationMode = read('animationMode', 0, 0, 2).round();
    final burstProbability = read('burstProbability', 72, 0, 100) / 100;
    final autoZoom = read('autoZoom', 1, 0, 3).round();
    final strengthProfile = read('strengthProfile', 1, 0, 3).round();
    final frequencyVariation = read('frequencyVariation', 35, 0, 100) / 100;
    final amplitudeVariation = read('amplitudeVariation', 25, 0, 100) / 100;
    final directionVariation = read('directionVariation', 30, 0, 100) / 100;
    final motionPath = read('motionPath', 0, 0, 6).round();
    final driftAmount = read('driftAmount', 30, 0, 100) / 100;
    final vibrationAmount = read('vibrationAmount', 25, 0, 100) / 100;
    final channelVariation = read('channelVariation', 25, 0, 100) / 100;
    final impactRebound = read('impactRebound', 30, 0, 100) / 100;
    final damping = read('damping', 7, 0.5, 20);
    final animationCurve = read('animationCurve', 4, 0, 6).round();
    if (width <= 0 ||
        height <= 0 ||
        intensity <= 0 ||
        safeMix <= 0 ||
        !timeSeconds.isFinite) {
      return const CameraShakeTransform(
        x: 0,
        y: 0,
        rotationRadians: 0,
        scale: 1,
      );
    }

    final timestampSeconds = timeSeconds.clamp(0, 1.0e9).toDouble();
    final localTimeUs = (timestampSeconds * 1000000).toInt();
    final frozen = speed <= 0.00001;
    final time = frozen
        ? 0.371234567
        : (localTimeUs / 1000000 * speed).clamp(0, 1.0e9).toDouble();
    final profile = _profiles[preset];
    final modulationDepth =
        (frequencyVariation * (0.45 + profile.vibrationWeight * 0.42))
            .clamp(0, 0.95)
            .toDouble();
    final basePhase = _modulatedPhase(
      time,
      frequency,
      profile.frequencyModulationRate,
      modulationDepth,
      _random01(seed ^ 0x7f4a7c15) * _twoPi,
    );
    const frameRate = 30.0;
    final nyquistSafeFrequency = math.max(1.0, frameRate) * 0.40;
    final highFrequency = math.min(
      frequency * (2 + profile.vibrationWeight * 2.4),
      nyquistSafeFrequency,
    );
    final highPhase = _modulatedPhase(
      time,
      highFrequency,
      profile.frequencyModulationRate * 1.31,
      modulationDepth * 0.55,
      _random01(seed ^ 0x85ebca6b) * _twoPi,
    );

    var event = const _ShakeV2Event();
    var eventEnvelope = 1.0;
    if (!frozen && animationMode != 0) {
      event = _eventAtV2(
        time,
        frequency,
        burstProbability,
        attack,
        hold,
        decay,
        animationCurve,
        seed ^ (animationMode == 1 ? 0x51ed270b : 0x68bc21eb),
        impact: animationMode == 2,
      );
      eventEnvelope = event.envelope;
    }

    final amplitudeNoise = _fractalNoise(
      time,
      profile.amplitudeModulationRate,
      seed ^ 0xc2b2ae35,
    );
    final curvedAmplitudeNoise =
        2 * _curveValue(animationCurve, 0.5 + 0.5 * amplitudeNoise) - 1;
    final amplitudeModulation =
        (1 + amplitudeVariation * 0.72 * curvedAmplitudeNoise)
            .clamp(0.12, 1.88)
            .toDouble();
    final lowNoiseX = _fractalNoise(
      time,
      profile.driftWeight + 0.12,
      seed ^ 0x9e3779b9,
    );
    final lowNoiseY = _fractalNoise(
      time,
      profile.driftWeight + 0.12,
      seed ^ 0x632be59b,
    );
    final driftWeight = profile.driftWeight * driftAmount;
    final vibrationWeight = profile.vibrationWeight * vibrationAmount;
    final sumWeights = math.max(0.0001, driftWeight + 1 + vibrationWeight);

    double channelMotion(int salt, double lowNoise, double phaseOffset) {
      final body = math.sin(basePhase + phaseOffset);
      final vibration = math.sin(highPhase + phaseOffset * 1.37 + 0.8);
      final procedural =
          (driftWeight * lowNoise + body + vibrationWeight * vibration) /
          sumWeights;
      final noise = _fractalNoise(time, frequency, seed ^ salt);
      final noiseWeight = (randomness * (0.35 + 0.65 * profile.noiseBias))
          .clamp(0, 1)
          .toDouble();
      return (procedural * (1 - noiseWeight) + noise * noiseWeight)
          .clamp(-1, 1)
          .toDouble();
    }

    var motionX = channelMotion(0x9e3779b9, lowNoiseX, 0);
    var motionY = channelMotion(0x85ebca6b, lowNoiseY, 1.61);
    var motionR = channelMotion(
      0xc2b2ae35,
      _fractalNoise(time, profile.driftWeight + 0.12, seed ^ 0x243f6a88),
      2.37,
    );
    var motionZ = channelMotion(
      0x27d4eb2f,
      _fractalNoise(time, profile.driftWeight + 0.12, seed ^ 0xb7e15162),
      0.91,
    );
    if (animationMode == 2 && !frozen) {
      final age = math.max(0, event.age);
      final impactFrequency = math.min(frequency, nyquistSafeFrequency);
      final primary =
          math.exp(-damping * age) *
          math.sin(
            _twoPi * impactFrequency * age +
                _random01(event.seed ^ 0x243f6a88) * 0.35,
          );
      final reboundAge = math.max(0, age - 0.035);
      final reboundFrequency = math.min(
        impactFrequency * 1.7,
        nyquistSafeFrequency,
      );
      final secondary = age < 0.035
          ? 0.0
          : math.exp(-damping * 1.65 * reboundAge) *
                math.sin(_twoPi * reboundFrequency * reboundAge + 1.2);
      final directionX = _randomSigned(event.seed, seed ^ 0x7f4a7c15);
      final directionY = _randomSigned(event.seed, seed ^ 0x632be59b);
      final directionR = _randomSigned(event.seed, seed ^ 0x243f6a88);
      motionX =
          directionX * (0.72 + 0.28 * primary + impactRebound * secondary);
      motionY =
          directionY *
          (0.72 + 0.28 * primary - impactRebound * secondary * 0.72);
      motionR =
          directionR *
          (0.78 + 0.22 * primary + impactRebound * secondary * 0.45);
      motionZ = primary + impactRebound * secondary;
    }

    var selectedPath = motionPath == 0 ? profile.path : motionPath;
    if (preset == 2) selectedPath = 1;
    if (preset == 3) selectedPath = 2;
    final directionPhase = _random01(seed ^ 0xa511e9b3) * _twoPi;
    final directionModulation = math.sin(
      _modulatedPhase(
        time,
        0.16 + profile.frequencyModulationRate * 0.28,
        0.09 + profile.frequencyModulationRate * 0.2,
        frequencyVariation * 0.25,
        directionPhase,
      ),
    );
    final directionNoise = _fractalNoise(time, 0.22, seed ^ 0x94d049bb);
    final angle =
        directionPhase +
        directionVariation *
            (1.05 * directionModulation + 0.25 * directionNoise);
    var pathX = motionX;
    var pathY = motionY;
    switch (selectedPath) {
      case 0:
      case 6:
        pathX = motionX + directionVariation * 0.12 * math.sin(angle) * motionY;
        pathY = motionY + directionVariation * 0.12 * math.cos(angle) * motionX;
        break;
      case 1:
        pathY = 0;
        break;
      case 2:
        pathX = 0;
        break;
      case 3:
        final along = 0.5 * (motionX + motionY);
        pathX = along * math.cos(angle);
        pathY = along * math.sin(angle);
        break;
      case 4:
        final radius = math.max(horizontal * width, vertical * height);
        final pathPhase =
            basePhase + directionVariation * 0.35 * directionModulation;
        pathX =
            radius * math.cos(pathPhase) / width / math.max(0.0001, horizontal);
        pathY =
            radius * math.sin(pathPhase) / height / math.max(0.0001, vertical);
        break;
      case 5:
        final pathPhase =
            basePhase + directionVariation * 0.35 * directionModulation;
        pathX = math.sin(pathPhase);
        pathY = math.sin(pathPhase + math.pi / 2);
        break;
      default:
        break;
    }

    const strengthMultipliers = [0.5, 1.0, 1.6, 2.3];
    final eventStrength = !frozen && animationMode != 0 ? event.strength : 1.0;
    final amount =
        intensity *
        safeMix *
        strengthMultipliers[strengthProfile] *
        amplitudeModulation *
        eventEnvelope *
        eventStrength *
        profile.amplitudeGain;
    double channelEnvelope(double rate, int channelSeed) =>
        (1 +
                channelVariation *
                    0.55 *
                    _fractalNoise(time, rate, seed ^ channelSeed))
            .clamp(0.20, 1.80)
            .toDouble();
    final channelX = channelEnvelope(0.43, 0x243f6a88);
    final channelY = channelEnvelope(0.39, 0x85ebca6b);
    final channelR = channelEnvelope(0.31, 0xc2b2ae35);
    final channelZ = channelEnvelope(0.27, 0x27d4eb2f);
    var tx = pathX * horizontal * amount * channelX;
    var ty = pathY * vertical * amount * channelY;
    var rotation =
        motionR * rotationAmount * amount * channelR * profile.rotationBias;
    final zoomPulse =
        motionZ *
        zoom *
        profile.zoomBias *
        intensity *
        safeMix *
        strengthMultipliers[strengthProfile] *
        profile.amplitudeGain *
        amplitudeModulation *
        eventEnvelope *
        eventStrength *
        channelZ;
    final artisticScale = (1 + zoomPulse).clamp(0.1, 2).toDouble();
    tx = tx.clamp(-0.35, 0.35).toDouble();
    ty = ty.clamp(-0.35, 0.35).toDouble();
    rotation = rotation
        .clamp(-20 * math.pi / 180, 20 * math.pi / 180)
        .toDouble();

    var coverageScale = 1.0;
    var finalScale = artisticScale;
    if (eventEnvelope > 0 && autoZoom == 1) {
      coverageScale = _coverageScale(
        width.toDouble(),
        height.toDouble(),
        tx * width,
        ty * height,
        rotation,
        artisticScale,
      );
      finalScale = artisticScale * coverageScale;
    } else if (eventEnvelope > 0 && (autoZoom == 2 || autoZoom == 3)) {
      // Bound the active path itself. Circular motion is defined in physical
      // pixels, so its normalized X/Y extent differs on portrait footage.
      // Include the upper channel/amplitude/event gains or Stable Crop can
      // leave uncovered edges during strong impacts.
      final baseAmountBound =
          intensity *
          safeMix *
          strengthMultipliers[strengthProfile] *
          profile.amplitudeGain *
          1.72 *
          1.35;
      final impactMotionBound = animationMode == 2 ? 2.0 : 1.0;
      var pathBoundX = 1.12;
      var pathBoundY = 1.12;
      if (selectedPath == 1) {
        pathBoundY = 0;
      } else if (selectedPath == 2) {
        pathBoundX = 0;
      } else if (selectedPath == 3 || selectedPath == 5) {
        pathBoundX = 1;
        pathBoundY = 1;
      } else if (selectedPath == 4) {
        final radiusPixels = math.max(horizontal * width, vertical * height);
        pathBoundX = horizontal > 0
            ? radiusPixels / (width * math.max(0.0001, horizontal))
            : 0;
        pathBoundY = vertical > 0
            ? radiusPixels / (height * math.max(0.0001, vertical))
            : 0;
      }
      final translationBound = baseAmountBound * 1.8 * impactMotionBound;
      final maxTx = math.min(0.35, horizontal * pathBoundX * translationBound);
      final maxTy = math.min(0.35, vertical * pathBoundY * translationBound);
      final rotationMotionBound = animationMode == 2 ? 1.45 : 1.0;
      final maxRotation = math.min(
        20 * math.pi / 180,
        rotationAmount *
            math.pi /
            180 *
            baseAmountBound *
            1.8 *
            rotationMotionBound *
            profile.rotationBias,
      );
      final zoomMotionBound = animationMode == 2 ? 2.0 : 1.0;
      final minimumArtisticScale = math.max(
        0.1,
        1 - zoom * profile.zoomBias * baseAmountBound * 1.8 * zoomMotionBound,
      );
      final stable = _stableCoverageScaleV2(
        width.toDouble(),
        height.toDouble(),
        maxTx,
        maxTy,
        maxRotation,
        minimumArtisticScale,
      );
      final current = _coverageScale(
        width.toDouble(),
        height.toDouble(),
        tx * width,
        ty * height,
        rotation,
        artisticScale,
      );
      if (autoZoom == 2) {
        coverageScale = stable;
        finalScale = math.max(artisticScale, stable * artisticScale);
      } else {
        final adapt = 0.35 + 0.55 * smoothness;
        coverageScale = math.max(current, 1 + (stable - 1) * adapt);
        finalScale = artisticScale * coverageScale;
      }
    }
    if (![tx, ty, rotation, finalScale].every((value) => value.isFinite) ||
        finalScale <= 0) {
      return const CameraShakeTransform(
        x: 0,
        y: 0,
        rotationRadians: 0,
        scale: 1,
      );
    }

    final safeScale = finalScale.clamp(0.1, 8).toDouble();
    final c = math.cos(rotation);
    final s = math.sin(rotation);
    final yToX = height / width;
    final xToY = width / height;
    final matrix = <double>[
      safeScale * c,
      -safeScale * s * yToX,
      0.5 + tx - safeScale * c * 0.5 + safeScale * s * yToX * 0.5,
      safeScale * s * xToY,
      safeScale * c,
      0.5 + ty - safeScale * s * xToY * 0.5 - safeScale * c * 0.5,
      0,
      0,
      1,
    ];
    return CameraShakeTransform(
      x: tx,
      y: ty,
      rotationRadians: rotation,
      scale: safeScale,
      artisticScale: artisticScale,
      coverageScale: coverageScale,
      edgeMode: read('edgeMode', 1, 0, 2).round(),
      effectLocalTimeUs: localTimeUs,
      transformMatrix: matrix,
    );
  }

  static const _profiles = <_CameraShakeV2Profile>[
    _CameraShakeV2Profile(0.78, 0.18, 0.86, 0.18, 0.42, 0.92, 0.72, 0.25, 6),
    _CameraShakeV2Profile(0.08, 0.94, 0.44, 0.52, 0.83, 1.12, 1.12, 0.80, 3),
    _CameraShakeV2Profile(0.12, 0.45, 0.24, 0.38, 0.57, 1.00, 0.30, 0.00, 1),
    _CameraShakeV2Profile(0.15, 0.42, 0.24, 0.35, 0.58, 1.00, 0.30, 0.00, 2),
    _CameraShakeV2Profile(0.42, 0.35, 0.40, 0.28, 0.78, 1.00, 0.62, 1.00, 5),
    _CameraShakeV2Profile(0.04, 0.82, 0.40, 0.62, 0.72, 1.08, 1.00, 0.78, 3),
    _CameraShakeV2Profile(0.34, 0.40, 0.22, 0.30, 0.62, 1.00, 1.30, 0.12, 6),
    _CameraShakeV2Profile(0.46, 0.14, 0.28, 0.22, 0.68, 1.00, 0.18, 1.45, 5),
    _CameraShakeV2Profile(0.92, 0.05, 0.82, 0.10, 0.32, 0.72, 0.45, 0.00, 6),
    _CameraShakeV2Profile(0.18, 0.96, 0.66, 0.75, 0.90, 1.18, 1.20, 1.00, 3),
  ];

  static double _modulatedPhase(
    double time,
    double baseFrequency,
    double modulationFrequency,
    double modulationDepth,
    double initialPhase,
  ) {
    final t = time.isFinite ? time.clamp(0, 1.0e9).toDouble() : 0;
    final frequency = math.max(0, baseFrequency);
    final modulationHz = math.max(0.000001, modulationFrequency);
    final depth = modulationDepth.clamp(0, 0.95).toDouble();
    final integrated =
        _twoPi * frequency * t +
        frequency *
            depth /
            modulationHz *
            (1 - math.cos(_twoPi * modulationHz * t));
    return (initialPhase + integrated).remainder(_twoPi);
  }

  static double _curveValue(int curve, double value) {
    final x = value.clamp(0, 1).toDouble();
    switch (curve.clamp(0, 6)) {
      case 0:
        return x;
      case 1:
        return x * x;
      case 2:
        return 1 - (1 - x) * (1 - x);
      case 3:
        return (x < 0.5 ? 2 * x * x : 1 - math.pow(-2 * x + 2, 2) * 0.5)
            .toDouble();
      case 4:
        return _smoothStep(x);
      case 5:
        const decay = 6.0;
        return (1 - math.exp(-decay * x)) / (1 - math.exp(-decay));
      case 6:
        return (1 - math.exp(-7 * x) * math.cos(_twoPi * 2 * x))
            .clamp(0, 1)
            .toDouble();
      default:
        return x;
    }
  }

  static _ShakeV2Event _eventAtV2(
    double time,
    double frequency,
    double probability,
    double attack,
    double hold,
    double decay,
    int curve,
    int seed, {
    required bool impact,
  }) {
    if (!time.isFinite || time < 0) return const _ShakeV2Event();
    final period = 1 / math.max(0.1, frequency);
    final slotNow = (time / period).floor();
    var best = const _ShakeV2Event();
    var bestScore = 0.0;
    for (var back = 0; back < 5; back++) {
      final slot = slotNow - back;
      final key = _hash32((seed ^ ((slot & _mask) * 0x9e3779b9)) & _mask);
      if (!impact && _random01(key ^ 0x68bc21eb) >= probability) continue;
      final durationJitter = _random01(key ^ 0x3c6ef372);
      final requested = math.max(0.04, attack + hold + decay);
      final duration = math.max(
        0.025,
        math.min(
          period * (0.32 + durationJitter * 0.60),
          requested * (0.72 + durationJitter * 0.70),
        ),
      );
      final offset = impact ? 0.0 : _random01(key ^ 0xa511e9b3) * period * 0.18;
      final age = time - (slot * period + offset);
      final eventAttack = math.min(
        attack * (0.65 + _random01(key ^ 0x243f6a88) * 0.7),
        duration * 0.28,
      );
      final eventHold = math.min(
        hold * (0.55 + _random01(key ^ 0x85ebca6b) * 0.75),
        duration * 0.34,
      );
      final eventDecay = math.max(0, duration - eventAttack - eventHold);
      var envelope = 0.0;
      if (age >= 0 && age < eventAttack && eventAttack > 0.0001) {
        envelope = _curveValue(curve, age / eventAttack);
      } else if (age >= eventAttack && age < eventAttack + eventHold) {
        envelope = 1;
      } else if (age >= eventAttack + eventHold &&
          age < duration &&
          eventDecay > 0.0001) {
        envelope =
            1 -
            _curveValue(curve, (age - eventAttack - eventHold) / eventDecay);
      }
      final strength = 0.68 + 0.67 * _random01(key ^ 0x94d049bb);
      final score = envelope * strength;
      if (score > bestScore) {
        bestScore = score;
        best = _ShakeV2Event(
          envelope: envelope,
          age: age,
          strength: strength,
          duration: duration,
          seed: key,
        );
      }
    }
    return best;
  }

  static double _trigMaximum(
    double cosineWeight,
    double sineWeight,
    double angle,
  ) {
    double value(double theta) =>
        cosineWeight * math.cos(theta) + sineWeight * math.sin(theta);
    var maximum = math.max(value(0), value(angle));
    final stationary = math.atan2(sineWeight, cosineWeight);
    if (stationary > 0 && stationary < angle) {
      maximum = math.max(maximum, value(stationary));
    }
    return maximum;
  }

  static double _stableCoverageScaleV2(
    double width,
    double height,
    double maxTx,
    double maxTy,
    double maxRotation,
    double minimumArtisticScale,
  ) {
    if (!width.isFinite || !height.isFinite || width <= 0 || height <= 0) {
      return 1;
    }
    final aspect = height / width;
    final inverseAspect = width / height;
    final tx = maxTx.abs();
    final ty = maxTy.abs();
    final angle = maxRotation.abs().clamp(0, 20 * math.pi / 180).toDouble();
    final widthMaximum = _trigMaximum(1 + 2 * tx, aspect * (1 + 2 * ty), angle);
    final heightMaximum = _trigMaximum(
      1 + 2 * ty,
      inverseAspect * (1 + 2 * tx),
      angle,
    );
    final required = math.max(1, math.max(widthMaximum, heightMaximum));
    return math.max(1, required / math.max(0.1, minimumArtisticScale));
  }

  static int _hash32(int x) {
    var value = x & _mask;
    value = ((value ^ (value >> 16)) * 0x7feb352d) & _mask;
    value = ((value ^ (value >> 15)) * 0x846ca68b) & _mask;
    return (value ^ (value >> 16)) & _mask;
  }

  static double _random01(int key) => (_hash32(key) >> 8) / 16777216;

  static double _randomSigned(int index, int seed) =>
      _random01(_hash32((index & _mask) ^ seed)) * 2 - 1;

  static double _smoothNoise(double position, int seed) {
    if (!position.isFinite) return 0;
    final safe = position.clamp(-1.0e12, 1.0e12);
    final base = safe.floor();
    final f = safe - base;
    final u = f * f * f * (f * (f * 6 - 15) + 10);
    final a = _randomSigned(base, seed);
    final b = _randomSigned(base + 1, seed);
    return a + (b - a) * u;
  }

  static double _fractalNoise(double time, double frequency, int seed) =>
      0.60 * _smoothNoise(time * frequency, seed) +
      0.28 * _smoothNoise(time * frequency * 2, seed + 17) +
      0.12 * _smoothNoise(time * frequency * 4, seed + 43);

  static double _multiOscillation(
    double time,
    double frequency,
    double phase,
    double smoothness,
  ) {
    double oscillator(double hz, double p) =>
        math.sin((_twoPi * hz * time + p) % _twoPi);
    final high = 1 - smoothness;
    return 0.64 * oscillator(frequency, phase) +
        0.25 * high * oscillator(frequency * 1.73, phase + 1.4) +
        0.11 * high * high * oscillator(frequency * 2.31, phase + 3.1);
  }

  static double _envelope(
    double age,
    double attack,
    double hold,
    double decay,
  ) {
    if (!age.isFinite || age < 0) return 0;
    if (attack > 0.0001 && age < attack) return _smoothStep(age / attack);
    var remaining = age - attack;
    if (remaining < hold) return 1;
    remaining -= hold;
    if (decay > 0.0001 && remaining < decay) {
      return 1 - _smoothStep(remaining / decay);
    }
    return 0;
  }

  static double _smoothStep(double value) {
    final x = value.clamp(0, 1).toDouble();
    return x * x * (3 - 2 * x);
  }

  static _ShakeEvent _eventAt(
    double time,
    double frequency,
    double probability,
    double attack,
    double hold,
    double decay,
    int seed, {
    required bool impact,
  }) {
    final period = 1 / math.max(0.1, frequency);
    final currentSlot = (time / period).floor();
    var best = const _ShakeEvent();
    var bestScore = 0.0;
    for (var back = 0; back < 3; back++) {
      final slot = currentSlot - back;
      final key = _hash32((seed ^ ((slot & _mask) * 0x9e3779b9)) & _mask);
      if (!impact && _random01(key ^ 0x68bc21eb) >= probability) continue;
      final offset = impact ? 0.0 : _random01(key ^ 0x3c6ef372) * period * 0.12;
      final age = time - (slot * period + offset);
      final eventAttack = math.min(
        attack * (0.65 + _random01(key ^ 0x243f6a88) * 0.7),
        period * 0.30,
      );
      final eventHold = math.min(
        hold,
        math.max(0.0, period * 1.15 - eventAttack),
      );
      final eventDecay = math.min(
        decay * (0.75 + _random01(key ^ 0xb7e15162) * 0.5),
        period * 0.90,
      );
      final eventEnvelope = _envelope(age, eventAttack, eventHold, eventDecay);
      final strength = 0.78 + 0.44 * _random01(key ^ 0x94d049bb);
      final score = eventEnvelope * strength;
      if (score > bestScore) {
        bestScore = score;
        best = _ShakeEvent(
          envelope: eventEnvelope,
          age: age,
          strength: strength,
          seed: key,
        );
      }
    }
    return best;
  }

  static double _coverageScale(
    double width,
    double height,
    double tx,
    double ty,
    double rotation,
    double baseScale,
  ) {
    final halfW = width / 2;
    final halfH = height / 2;
    final c = math.cos(rotation);
    final s = math.sin(rotation);
    var required = 1.0;
    for (final ix in [-1, 1]) {
      for (final iy in [-1, 1]) {
        final x = ix * halfW - tx;
        final y = iy * halfH - ty;
        final rx = c * x + s * y;
        final ry = -s * x + c * y;
        required = math.max(
          required,
          math.max(rx.abs() / halfW, ry.abs() / halfH),
        );
      }
    }
    return math.max(1, required / baseScale);
  }

  static double _stableCoverageScale(
    double width,
    double height,
    double maxTx,
    double maxTy,
    double maxRotation,
    double minimumArtisticScale,
  ) {
    final halfW = width / 2;
    final halfH = height / 2;
    final tx = maxTx.abs() * width;
    final ty = maxTy.abs() * height;
    var required = 1.0;
    for (final theta in [-maxRotation.abs(), 0.0, maxRotation.abs()]) {
      final c = math.cos(theta);
      final s = math.sin(theta);
      for (final ix in [-1, 1]) {
        for (final iy in [-1, 1]) {
          final x = ix * halfW;
          final y = iy * halfH;
          final rx = (c * x + s * y).abs() + c.abs() * tx + s.abs() * ty;
          final ry = (-s * x + c * y).abs() + s.abs() * tx + c.abs() * ty;
          required = math.max(required, math.max(rx / halfW, ry / halfH));
        }
      }
    }
    return math.max(1, required / math.max(0.1, minimumArtisticScale));
  }
}

class _ShakeEvent {
  const _ShakeEvent({
    this.envelope = 0,
    this.age = 0,
    this.strength = 0,
    this.seed = 0,
  });

  final double envelope;
  final double age;
  final double strength;
  final int seed;
}

class _ShakeV2Event {
  const _ShakeV2Event({
    this.envelope = 0,
    this.age = 0,
    this.strength = 0,
    this.duration = 0,
    this.seed = 0,
  });

  final double envelope;
  final double age;
  final double strength;
  final double duration;
  final int seed;
}

class _CameraShakeV2Profile {
  const _CameraShakeV2Profile(
    this.driftWeight,
    this.vibrationWeight,
    this.noiseBias,
    this.frequencyModulationRate,
    this.amplitudeModulationRate,
    this.amplitudeGain,
    this.rotationBias,
    this.zoomBias,
    this.path,
  );

  final double driftWeight;
  final double vibrationWeight;
  final double noiseBias;
  final double frequencyModulationRate;
  final double amplitudeModulationRate;
  final double amplitudeGain;
  final double rotationBias;
  final double zoomBias;
  final int path;
}
