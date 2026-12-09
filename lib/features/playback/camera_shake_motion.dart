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
  });

  final double x;
  final double y;
  final double rotationRadians;
  final double scale;

  static const _twoPi = math.pi * 2;
  static const _mask = 0xFFFFFFFF;

  static CameraShakeTransform evaluate({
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
