import 'package:flutter_test/flutter_test.dart';
import 'package:cinerok/features/playback/camera_shake_motion.dart';
import 'package:cinerok/models/timeline_effect.dart';

void main() {
  group('FX007 Flutter text preview transform', () {
    test(
      'uses V1 for legacy versionless projects and V2 for explicit new ones',
      () {
        final parameters = {
          ...CameraShakePreset.all.first.defaults,
          'intensity': 80.0,
          'autoZoom': 0.0,
        };
        final legacy = CameraShakeTransform.evaluate(
          parameters: parameters,
          timeSeconds: 1.234,
          width: 1920,
          height: 1080,
          mix: 1,
        );
        final explicitLegacy = CameraShakeTransform.evaluate(
          parameters: parameters,
          algorithmVersion: 1,
          timeSeconds: 1.234,
          width: 1920,
          height: 1080,
          mix: 1,
        );
        final v2 = CameraShakeTransform.evaluate(
          parameters: parameters,
          algorithmVersion: 2,
          timeSeconds: 1.234,
          width: 1920,
          height: 1080,
          mix: 1,
        );
        expect(legacy.x, explicitLegacy.x);
        expect(legacy.y, explicitLegacy.y);
        expect(legacy.rotationRadians, explicitLegacy.rotationRadians);
        expect(legacy.scale, explicitLegacy.scale);
        expect(v2.transformMatrix, hasLength(9));
        expect(v2.transformMatrix.last, 1);
        expect(v2.effectLocalTimeUs, 1234000);
        expect(v2.artisticScale, greaterThan(0));
        expect(v2.coverageScale, greaterThanOrEqualTo(1));
      },
    );

    test(
      'preserves the horizontal and vertical preset axis constraints in V2',
      () {
        final common = {
          ...CameraShakePreset.all.first.defaults,
          'intensity': 100.0,
          'horizontalAmount': 10.0,
          'verticalAmount': 10.0,
          'rotationAmount': 0.0,
          'zoomAmount': 0.0,
          'autoZoom': 0.0,
          'motionPath': 4.0,
          'channelVariation': 0.0,
        };
        final horizontal = CameraShakeTransform.evaluate(
          parameters: {...common, 'preset': 2.0},
          algorithmVersion: 2,
          timeSeconds: 0.733,
          width: 1920,
          height: 1080,
          mix: 1,
        );
        final vertical = CameraShakeTransform.evaluate(
          parameters: {...common, 'preset': 3.0},
          algorithmVersion: 2,
          timeSeconds: 0.733,
          width: 1920,
          height: 1080,
          mix: 1,
        );
        expect(horizontal.y, 0);
        expect(vertical.x, 0);
      },
    );

    test('V2 can be evaluated out of order and remains within safe bounds', () {
      final parameters = {
        ...CameraShakePreset.all[9].defaults,
        'intensity': 100.0,
        'strengthProfile': 3.0,
        'frequencyVariation': 95.0,
        'amplitudeVariation': 100.0,
        'directionVariation': 100.0,
        'autoZoom': 3.0,
      };
      CameraShakeTransform at(double time) => CameraShakeTransform.evaluate(
        parameters: parameters,
        algorithmVersion: 2,
        timeSeconds: time,
        width: 3840,
        height: 1080,
        mix: 1,
      );
      final later = at(8.765);
      final earlier = at(0.237);
      final earlierAgain = at(0.237);
      expect(earlier.x, earlierAgain.x);
      expect(earlier.y, earlierAgain.y);
      expect(earlier.rotationRadians, earlierAgain.rotationRadians);
      expect(earlier.scale, earlierAgain.scale);
      expect(later.x.abs(), lessThanOrEqualTo(0.35));
      expect(later.y.abs(), lessThanOrEqualTo(0.35));
      expect(
        later.rotationRadians.abs(),
        lessThanOrEqualTo(20 * 3.141592653589793 / 180),
      );
      expect(later.scale, greaterThanOrEqualTo(later.artisticScale));
    });

    test('V2 stable crop covers dynamic motion on portrait circular paths', () {
      final base = {
        ...CameraShakePreset.all[4].defaults,
        'intensity': 100.0,
        'strengthProfile': 3.0,
        'animationMode': 2.0,
        'motionPath': 4.0,
        'horizontalAmount': 15.0,
        'verticalAmount': 15.0,
        'rotationAmount': 20.0,
        'zoomAmount': 40.0,
        'frequency': 6.0,
        'burstProbability': 100.0,
        'amplitudeVariation': 100.0,
        'channelVariation': 100.0,
        'impactRebound': 100.0,
      };

      for (var frame = 0; frame <= 600; frame += 1) {
        final time = frame / 60;
        CameraShakeTransform evaluate(int autoZoom) =>
            CameraShakeTransform.evaluate(
              parameters: {...base, 'autoZoom': autoZoom.toDouble()},
              algorithmVersion: 2,
              timeSeconds: time,
              width: 1080,
              height: 1920,
              mix: 1,
            );
        final dynamic = evaluate(1);
        final stable = evaluate(2);
        expect(
          stable.scale,
          greaterThanOrEqualTo(dynamic.scale - 1e-6),
          reason: 'Stable Crop clipped an edge at $time seconds',
        );
      }
    });

    test(
      'V2 speed zero freezes deterministically and zero mix is identity',
      () {
        final parameters = {
          ...CameraShakePreset.all[4].defaults,
          'speed': 0.0,
          'autoZoom': 0.0,
        };
        CameraShakeTransform at(double time, double mix) =>
            CameraShakeTransform.evaluate(
              parameters: parameters,
              algorithmVersion: 2,
              timeSeconds: time,
              width: 1080,
              height: 1920,
              mix: mix,
            );
        final frozenA = at(0, 1);
        final frozenB = at(100, 1);
        expect(frozenA.x, frozenB.x);
        expect(frozenA.y, frozenB.y);
        expect(frozenA.rotationRadians, frozenB.rotationRadians);
        final identity = at(2, 0);
        expect(identity.x, 0);
        expect(identity.y, 0);
        expect(identity.rotationRadians, 0);
        expect(identity.scale, 1);
      },
    );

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
