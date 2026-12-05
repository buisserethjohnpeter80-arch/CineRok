import 'package:flutter_test/flutter_test.dart';
import 'package:cinerok/models/timeline_effect.dart';

void main() {
  group('CineRok effect registry', () {
    test('contains the first three stable effect IDs', () {
      expect(CineRokEffectRegistry.all.map((effect) => effect.id), [
        'FX001',
        'FX002',
        'FX003',
      ]);
    });

    test('classifies RGB presets as static or time-driven', () {
      expect(
        RGBModePreset.all
            .where((mode) => mode.motionClass == EffectMotionClass.staticEffect)
            .map((mode) => mode.name),
        ['Classic', 'Radial', 'Vertical', 'Cinema'],
      );
      expect(
        RGBModePreset.all
            .where(
              (mode) => mode.motionClass == EffectMotionClass.dynamicEffect,
            )
            .map((mode) => mode.name),
        ['Glitch', 'Shake', 'Pulse', 'Orbit'],
      );
    });

    test('stores a configurable ordered stack and restores it', () {
      final rgb =
          CineRokEffectInstance.create(
            CineRokEffectRegistry.rgbSplit,
            0,
          ).copyWith(
            parameters: {
              ...CineRokEffectRegistry.rgbSplit.defaultParameters,
              'redOffset': 3.25,
            },
            mix: 0.72,
          );
      final blur = CineRokEffectInstance.create(
        CineRokEffectRegistry.gaussianBlur,
        1,
      );

      final restored = CineRokEffectStack.decode(
        CineRokEffectStack.encode([rgb, blur]),
      );

      expect(restored.map((effect) => effect.effectId), ['FX001', 'FX002']);
      expect(restored.first.parameters['redOffset'], 3.25);
      expect(restored.first.mix, 0.72);
      expect(restored.last.position, 1);
    });

    test('creates FX001 using the v2 schema with contextual controls', () {
      final effect = CineRokEffectInstance.create(
        CineRokEffectRegistry.rgbSplit,
        0,
      );

      expect(effect.algorithmVersion, 2);
      expect(effect.parameters['falloff'], 1.5);
      expect(effect.parameters['edgeMode'], 1);
      expect(effect.parameters['pulseMinimum'], 20);
      expect(effect.parameters['burstFrequency'], 8);
    });

    test('preserves legacy FX001 v1 parameters and version on load', () {
      final effect = CineRokEffectInstance.fromMap({
        'instanceId': 'legacy-rgb',
        'effectId': 'FX001',
        'algorithmVersion': 1,
        'parameters': {'mode': 2, 'intensity': 44, 'redOffset': 2},
      });

      expect(effect.algorithmVersion, 1);
      expect(effect.parameters['mode'], 2);
      expect(effect.parameters['intensity'], 44);
      expect(effect.parameters['falloff'], 1.5);
      expect(effect.parameters['edgeMode'], 1);
    });

    test('round-trips a transient FX-track animation offset', () {
      final effect = CineRokEffectInstance.create(
        CineRokEffectRegistry.rgbSplit,
        0,
      ).copyWith(runtimeTimeOffsetUs: 1250000);

      final restored = CineRokEffectInstance.fromMap(effect.toMap());

      expect(restored.runtimeTimeOffsetUs, 1250000);
    });

    test('clamps saved values to the registered parameter range', () {
      final effect = CineRokEffectInstance.fromMap({
        'instanceId': 'test',
        'effectId': 'FX002',
        'algorithmVersion': 1,
        'parameters': {'radius': 90},
        'mix': 3,
        'enabled': true,
        'position': 0,
      });

      expect(effect.parameters['radius'], 30);
      expect(effect.mix, 1);
    });

    test('keeps existing single-preset values readable', () {
      expect(CineRokEffectStack.legacyLabel('noir'), 'Noir');
      expect(CineRokEffectStack.decode('vintage'), isEmpty);
    });

    test('skips malformed effects without discarding valid stack entries', () {
      final decoded = CineRokEffectStack.decode('''
        {"schemaVersion":1,"effects":[
          {"instanceId":"valid","effectId":"FX002","parameters":{"radius":12}},
          {"instanceId":"valid","effectId":"FX002","parameters":{"radius":9}},
          {"effectId":"FX001","parameters":{"intensity":"bad"}},
          {"effectId":"unknown","parameters":{}}
        ]}
      ''');

      expect(decoded, hasLength(3));
      expect(decoded.first.parameters['radius'], 12);
      expect(decoded[1].instanceId, isNot(decoded.first.instanceId));
      expect(decoded[1].parameters['radius'], 9);
      expect(decoded[2].parameters['intensity'], 65);
    });
  });
}
