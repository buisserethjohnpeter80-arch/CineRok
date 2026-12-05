import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:cinerok/models/timeline_effect.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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
      expect(effect.presetId, 'rgb_classic');
      expect(effect.presetVersion, 2);
      expect(effect.parameters['intensity'], 25);
      expect(effect.parameters['speed'], 0);
      expect(effect.parameters['redOffsetY'], 0);
      expect(effect.parameters['blueOffsetY'], 0);
    });

    test(
      'contains the requested defaults and displacement caps for all modes',
      () {
        expect(RGBModePreset.all.map((preset) => preset.id), [
          'rgb_classic',
          'rgb_glitch',
          'rgb_radial',
          'rgb_vertical',
          'rgb_shake',
          'rgb_pulse',
          'rgb_cinema',
          'rgb_orbit',
        ]);
        expect(
          RGBModePreset.all.map((preset) => preset.maximumDisplacementRatio),
          [0.04, 0.08, 0.06, 0.04, 0.06, 0.06, 0.015, 0.05],
        );
        expect(RGBModePreset.all.map((preset) => preset.defaults), [
          {'intensity': 25, 'direction': 0, 'speed': 0},
          {
            'intensity': 65,
            'speed': 0.7,
            'burstProbability': 45,
            'attack': 15,
            'hold': 60,
            'recovery': 100,
          },
          {'intensity': 40, 'speed': 0, 'falloff': 1.5},
          {'intensity': 30, 'direction': 90, 'speed': 0},
          {'intensity': 45, 'speed': 0.65},
          {'intensity': 50, 'speed': 0.3, 'pulseMinimum': 20},
          {'intensity': 10, 'speed': 0, 'falloff': 2.5},
          {'intensity': 40, 'speed': 0.2, 'direction': 0},
        ]);
        expect(
          RGBModePreset.fromId('rgb_glitch').defaults,
          containsPair('intensity', 65),
        );
        expect(
          RGBModePreset.fromId('rgb_glitch').defaults,
          containsPair('speed', 0.7),
        );
        expect(
          RGBModePreset.fromId('rgb_glitch').defaults,
          containsPair('burstProbability', 45),
        );
        expect(
          RGBModePreset.fromId('rgb_glitch').defaults,
          containsPair('attack', 15),
        );
        expect(
          RGBModePreset.fromId('rgb_glitch').defaults,
          containsPair('hold', 60),
        );
        expect(
          RGBModePreset.fromId('rgb_glitch').defaults,
          containsPair('recovery', 100),
        );
        expect(RGBModePreset.fromId('rgb_cinema').mix, 0.8);
      },
    );

    test(
      'keeps the bundled manifest aligned with the Dart preset registry',
      () async {
        final manifest = jsonDecode(
          await rootBundle.loadString('assets/effects/default_presets.json'),
        ) as Map<String, dynamic>;
        final rgb = (manifest['presets'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .singleWhere((preset) => preset['id'] == 'FX001');
        final modes = (rgb['modes'] as List<dynamic>)
            .cast<Map<String, dynamic>>();

        expect(
          modes.map((mode) => mode['id']),
          RGBModePreset.all.map((preset) => preset.id),
        );
        for (var index = 0; index < modes.length; index++) {
          final mode = modes[index];
          final preset = RGBModePreset.all[index];
          expect(mode['maxDisplacementRatio'], preset.maximumDisplacementRatio);
          expect(mode['mix'], preset.mix);
          expect(mode['defaults'], preset.defaults);
        }
      },
    );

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
      expect(effect.presetVersion, 1);
      expect(effect.presetId, 'rgb_radial');
    });

    test('persists preset version and independent channel offsets', () {
      final effect =
          CineRokEffectInstance.create(
            CineRokEffectRegistry.rgbSplit,
            0,
          ).copyWith(
            presetId: 'rgb_orbit',
            presetVersion: 2,
            parameters: {
              ...CineRokEffectRegistry.rgbSplit.defaultParameters,
              'mode': 7,
              'redOffsetX': 80,
              'greenOffsetY': 20,
              'blueOffsetX': -70,
              'maxDisplacementRatio': 0.05,
            },
          );
      final restored = CineRokEffectInstance.fromMap(effect.toMap());
      expect(restored.presetId, 'rgb_orbit');
      expect(restored.presetVersion, 2);
      expect(restored.parameters['redOffsetX'], 80);
      expect(restored.parameters['greenOffsetY'], 20);
      expect(restored.parameters['blueOffsetX'], -70);
      expect(restored.parameters['maxDisplacementRatio'], 0.05);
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
      expect(decoded[2].parameters['intensity'], 25);
    });
  });
}
