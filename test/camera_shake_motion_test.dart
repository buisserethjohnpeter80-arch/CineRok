import 'package:flutter_test/flutter_test.dart';
import 'package:cinerok/features/playback/camera_shake_motion.dart';
import 'package:cinerok/models/timeline_effect.dart';

void main() {
  group('FX007 Flutter text preview transform', () {
    test('matches identity when intensity or mix is zero', () {
      final parameters = {
        ...CameraShakePreset.all.first.defaults,
        'intensity': 0.0,
        'zoomAmount': 40.0,
        'autoZoom': 2.0,
      };
      final zeroIntensity = CameraShakeTransform.evaluate(
        parameters: parameters,
        timeSeconds: 1.2,
        width: 1080,
        height: 1920,
        mix: 1,
      );
      final zeroMix = CameraShakeTransform.evaluate(
        parameters: {...parameters, 'intensity': 85.0},
        timeSeconds: 1.2,
        width: 1080,
        height: 1920,
        mix: 0,
      );
      for (final transform in [zeroIntensity, zeroMix]) {
        expect(transform.x, 0);
        expect(transform.y, 0);
        expect(transform.rotationRadians, 0);
        expect(transform.scale, 1);
      }
    });

    test('is deterministic, time driven, and freezes at zero speed', () {
      final parameters = {
        ...CameraShakePreset.all.first.defaults,
        'intensity': 80.0,
        'autoZoom': 0.0,
      };
      CameraShakeTransform at(double time) => CameraShakeTransform.evaluate(
        parameters: parameters,
        timeSeconds: time,
        width: 1920,
        height: 1080,
        mix: 1,
      );
      final first = at(1.234);
      final repeat = at(1.234);
      final later = at(1.734);
      expect(first.x, repeat.x);
      expect(first.y, repeat.y);
      expect(first.rotationRadians, repeat.rotationRadians);
      expect(first.scale, repeat.scale);
      expect(
        [
          first.x,
          first.y,
          first.rotationRadians,
          first.scale,
        ].any((value) => !value.isFinite),
        isFalse,
      );
      expect(
        first.x != later.x ||
            first.y != later.y ||
            first.rotationRadians != later.rotationRadians,
        isTrue,
      );

      final frozenParameters = {...parameters, 'speed': 0.0};
      final frozenA = CameraShakeTransform.evaluate(
        parameters: frozenParameters,
        timeSeconds: 0,
        width: 1920,
        height: 1080,
        mix: 1,
      );
      final frozenB = CameraShakeTransform.evaluate(
        parameters: frozenParameters,
        timeSeconds: 800,
        width: 1920,
        height: 1080,
        mix: 1,
      );
      expect(frozenA.x, frozenB.x);
      expect(frozenA.y, frozenB.y);
      expect(frozenA.rotationRadians, frozenB.rotationRadians);
      expect(frozenA.scale, frozenB.scale);
    });

    test('burst probability zero also disables zoom and crop compensation', () {
      final parameters = {
        ...CameraShakePreset.all.first.defaults,
        'animationMode': 1.0,
        'burstProbability': 0.0,
        'zoomAmount': 40.0,
        'autoZoom': 1.0,
      };
      final transform = CameraShakeTransform.evaluate(
        parameters: parameters,
        timeSeconds: 0.127,
        width: 1920,
        height: 1080,
        mix: 1,
      );
      expect(transform.x, 0);
      expect(transform.y, 0);
      expect(transform.rotationRadians, 0);
      expect(transform.scale, 1);
    });
  });
}
