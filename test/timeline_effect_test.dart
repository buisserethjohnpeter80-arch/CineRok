import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:cinerok/models/timeline_effect.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CineRok effect registry', () {
    test('preserves existing IDs and registers current effects', () {
      expect(CineRokEffectRegistry.all.map((effect) => effect.id), [
        'FX001',
        'FX002',
        'FX003',
        'FX012',
        'FX007',
        'FX004',
        'FX008',
        'FX013',
      ]);
    });

    test('registers Wave Loop as an editable FX013 preset', () {
      final definition = CineRokEffectRegistry.light;
      final preset = definition.parameters.singleWhere(
        (parameter) => parameter.key == 'preset',
      );
      expect(preset.choices[5], 'Wave Loop');
      expect(preset.choices[6], 'Light Glitch Burst');
      expect(preset.choices.last, 'Cinematic Flare');
      expect(preset.maximum, 7);

      final waveKeys = definition.parameters
          .where((parameter) => parameter.key.startsWith('wave'))
          .map((parameter) => parameter.key)
          .toSet();
      expect(
        waveKeys,
        containsAll([
          'waveAmplitude',
          'waveFrequency',
          'waveLength',
          'wavePositionX',
          'wavePositionY',
          'waveRotation',
          'waveThickness',
          'waveCount',
          'waveSpacing',
          'wavePhaseOffset',
          'waveSpeed',
          'waveDirection',
          'waveTrailLength',
          'waveTrailDecay',
          'waveTurbulence',
          'wavePulse',
          'waveLoopMode',
          'waveCoreColor',
          'waveGlowColor',
          'waveIntensity',
          'waveGlowRadius',
          'waveSoftness',
          'waveColorGradient',
          'waveOpacity',
          'waveBlendMode',
        ]),
      );

      final effect = CineRokEffectInstance.create(
        definition,
        0,
      ).copyWith(parameters: {...definition.defaultParameters, 'preset': 5});
      final restored = CineRokEffectInstance.fromMap(effect.toMap());
      expect(restored.parameters['preset'], 5);
      expect(restored.parameters['waveSpeed'], 0.35);
      expect(restored.parameters['waveCount'], 1);
      expect(restored.parameters['waveLoopMode'], 0);
    });

    test('registers all Light Glitch Burst animation and color modes', () {
      final definition = CineRokEffectRegistry.light;
      final animation = definition.parameters.singleWhere(
        (parameter) => parameter.key == 'glitchBurstAnimation',
      );
      final color = definition.parameters.singleWhere(
        (parameter) => parameter.key == 'glitchBurstColor',
      );
      expect(animation.choices, [
        'Horizontal',
        'Vertical',
        'Diagonal',
        'Curved',
        'Edge Burst',
        'Cross Burst',
        'Random Burst',
        'Chaos',
      ]);
      expect(color.choices, [
        'Original',
        'Warm',
        'Cold',
        'Neon',
        'White',
        'Rainbow',
      ]);
      final parameters = {
        ...definition.defaultParameters,
        'preset': 6.0,
        'glitchBurstAnimation': 7.0,
        'glitchBurstIntensity': 83.0,
        'glitchBurstSpeed': 1.4,
        'glitchBurstFrequency': 1.2,
        'glitchBurstColor': 5.0,
      };
      final effect = CineRokEffectInstance.create(
        definition,
        0,
      ).copyWith(parameters: parameters);
      final restored = CineRokEffectInstance.fromMap(effect.toMap());
      expect(restored.parameters, parameters);
    });

    test('interpolates and persists Light Glitch Burst numeric keyframes', () {
      final definition = CineRokEffectRegistry.light;
      final effect = CineRokEffectInstance.create(definition, 0).copyWith(
        parameters: {
          ...definition.defaultParameters,
          'preset': 6,
          'glitchBurstIntensity': 40,
          'glitchBurstSpeed': 0.6,
          'glitchBurstFrequency': 0.5,
        },
        parameterKeyframes: [
          {'parameter': 'glitchBurstIntensity', 'timeUs': 0, 'value': 20.0},
          {
            'parameter': 'glitchBurstIntensity',
            'timeUs': 1000000,
            'value': 80.0,
          },
        ],
      );
      expect(effect.parameterValueAt('glitchBurstIntensity', 0), 20);
      expect(effect.parameterValueAt('glitchBurstIntensity', 500000), 50);
      expect(effect.parameterValueAt('glitchBurstIntensity', 1000000), 80);

      final restored = CineRokEffectInstance.fromMap(effect.toMap());
      expect(restored.parameterKeyframes, effect.parameterKeyframes);
      expect(restored.parameterValueAt('glitchBurstIntensity', 500000), 50);
    });

    test(
      'registers Cinematic Flare with the requested six animations/colors',
      () {
        final definition = CineRokEffectRegistry.light;
        final animation = definition.parameters.singleWhere(
          (parameter) => parameter.key == 'flareAnimation',
        );
        final color = definition.parameters.singleWhere(
          (parameter) => parameter.key == 'flareColor',
        );
        expect(animation.choices, [
          'Horizontal Sweep',
          'Vertical Sweep',
          'Diagonal Sweep',
          'Edge Flare',
          'Flare Pulse',
          'Dynamic Flare',
        ]);
        expect(color.choices, ['Golden', 'Blue', 'White', 'Multicolor']);

        final parameters = {
          ...definition.defaultParameters,
          'preset': 7.0,
          'flareAnimation': 5.0,
          'flareIntensity': 76.0,
          'flareSpeed': 1.2,
          'flareFrequency': 0.7,
          'flareColor': 3.0,
          'cinematicFlareStyle': 1.0,
        };
        final effect = CineRokEffectInstance.create(
          definition,
          0,
        ).copyWith(parameters: parameters);
        final restored = CineRokEffectInstance.fromMap(effect.toMap());
        expect(restored.parameters, parameters);
      },
    );

    test('registers stable FX008 presets and persists their controls', () {
      const expectedIds = [
        'ghost_echo',
        'rgb_echo',
        'spiral_echo',
        'extreme_echo',
        'soft_echo',
        'liquid_echo',
        'pop_art_echo',
        'symmetric_echo',
      ];
      final definition = CineRokEffectRegistry.echoMotionTrails;
      expect(definition.algorithmVersion, 11);
      expect(EchoMotionPreset.all.map((preset) => preset.id), expectedIds);
      expect(
        definition.parameters
            .singleWhere((parameter) => parameter.key == 'preset')
            .choices,
        [
          'Ghost Echo',
          'RGB Echo',
          'Spiral Echo',
          'Extreme Echo',
          'Soft Echo',
          'Liquid Echo',
          'Pop Art Echo',
          'Symmetric Echo',
        ],
      );
      final parametersByKey = {
        for (final parameter in definition.parameters) parameter.key: parameter,
      };
      expect(parametersByKey['leftCopies']!.maximum, 10);
      expect(parametersByKey['rightCopies']!.maximum, 10);
      expect(parametersByKey['spacingX']!.maximum, 30);
      expect(parametersByKey['spacingY']!.minimum, -30);
      expect(parametersByKey['timeDelayMs']!.defaultValue, 0);
      expect(parametersByKey['timeDelayMs']!.maximum, 500);
      expect(parametersByKey['blendMode']!.choices, [
        'Normal',
        'Screen',
        'Additive',
        'Lighten',
      ]);

      final initial = CineRokEffectInstance.create(definition, 2);
      expect(initial.algorithmVersion, 11);
      for (var index = 0; index < EchoMotionPreset.all.length; index++) {
        final preset = EchoMotionPreset.all[index];
        final configured = initial.copyWith(
          algorithmVersion: 11,
          presetId: preset.id,
          parameters: {...definition.defaultParameters, ...preset.defaults},
        );
        final restored = CineRokEffectInstance.fromMap(configured.toMap());
        expect(restored.presetId, preset.id);
        expect(restored.parameters['preset'], index);
        if (preset.defaults.containsKey('motionPath')) {
          expect(
            restored.parameters['motionPath'],
            preset.defaults['motionPath'],
          );
        }
        if (preset.defaults.containsKey('animationCycle')) {
          expect(
            restored.parameters['animationCycle'],
            preset.defaults['animationCycle'],
          );
        }
        expect(restored.algorithmVersion, 11);
        expect(restored.position, 2);
      }
    });

    test('Symmetric Echo defaults and individual copy overrides persist', () {
      final preset = EchoMotionPreset.fromId('symmetric_echo');
      expect(preset.defaults['leftCopies'], 5);
      expect(preset.defaults['rightCopies'], 5);
      expect(preset.defaults['spacingX'], 8);
      expect(preset.defaults['startOpacity'], 80);
      expect(preset.defaults['opacityDecay'], 75);
      expect(preset.defaults['timeDelayMs'] ?? 0, 0);

      final effect =
          CineRokEffectInstance.create(
            CineRokEffectRegistry.echoMotionTrails,
            0,
          ).copyWith(
            presetId: preset.id,
            algorithmVersion: 11,
            parameters: {
              ...CineRokEffectRegistry.echoMotionTrails.defaultParameters,
              ...preset.defaults,
              'leftCopy2Override': 1,
              'leftCopy2Enabled': 0,
              'leftCopy2Opacity': 42,
              'rightCopy5PositionX': -7,
            },
          );
      final restored = CineRokEffectInstance.fromMap(effect.toMap());
      expect(restored.parameters['leftCopy2Override'], 1);
      expect(restored.parameters['leftCopy2Enabled'], 0);
      expect(restored.parameters['leftCopy2Opacity'], 42);
      expect(restored.parameters['rightCopy5PositionX'], -7);
    });

    test('keeps saved FX008 V1 to V3 renderer versions on load and save', () {
      for (final version in [1, 2, 3]) {
        final legacy = CineRokEffectInstance.fromMap({
          'instanceId': 'legacy-fx008-v$version',
          'effectId': 'FX008',
          'algorithmVersion': version,
          'presetId': 'spiral_echo',
          'parameters': {
            'preset': 2,
            'echoCount': 4,
            'echoSpacingMs': 90,
            'startingIntensity': 58,
            'decay': 68,
            'blendMode': 1,
            'spiralRotation': 16,
          },
          'position': 0,
        });
        expect(legacy.algorithmVersion, version);
        expect(legacy.presetId, 'spiral_echo');

        final restored = CineRokEffectInstance.fromMap(legacy.toMap());
        expect(restored.algorithmVersion, version);
        expect(restored.parameters['preset'], 2);
        expect(restored.parameters['echoCount'], 4);
        expect(restored.parameters['spiralRotation'], 16);
      }
    });

    test('registers FX004 V2 and round-trips its controls', () {
      final motionBlur =
          CineRokEffectInstance.create(
            CineRokEffectRegistry.motionBlur,
            0,
          ).copyWith(
            parameters: {
              ...CineRokEffectRegistry.motionBlur.defaultParameters,
              'strength': 145,
              'shutterAngle': 270,
              'quality': 2,
              'shutterPhase': 0,
              'maximumBlur': 12,
              'adaptiveSampling': 1,
              'edgeMode': 3,
            },
            mix: 0.8,
          );
      final restored = CineRokEffectStack.decode(
        CineRokEffectStack.encode([motionBlur]),
      ).single;

      expect(restored.effectId, 'FX004');
      expect(restored.algorithmVersion, 2);
      expect(restored.parameters['motionSource'], 0);
      expect(restored.parameters['strength'], 145);
      expect(restored.parameters['shutterAngle'], 270);
      expect(restored.parameters['quality'], 2);
      expect(restored.parameters['shutterPhase'], 0);
      expect(restored.parameters['maximumBlur'], 12);
      expect(restored.parameters['adaptiveSampling'], 1);
      expect(restored.parameters['edgeMode'], 3);
      expect(restored.mix, 0.8);
      expect(restored.enabled, isTrue);

      final oldEffect = CineRokEffectStack.decode(
        '{"schemaVersion":1,"effects":[{"instanceId":"legacy","effectId":"FX002","algorithmVersion":1,"parameters":{"radius":6},"position":0}]}',
      ).single;
      expect(oldEffect.effectId, 'FX002');
      expect(oldEffect.parameters['radius'], 6);
    });

    test(
      'keeps existing FX004 V1 projects on the legacy camera-shake renderer',
      () {
        final oldEffect = CineRokEffectStack.decode(
          '{"schemaVersion":1,"effects":[{"instanceId":"legacy-fx004","effectId":"FX004","algorithmVersion":1,"parameters":{"strength":100,"shutterAngle":180},"position":0}]}',
        ).single;

        expect(oldEffect.algorithmVersion, 1);
        expect(oldEffect.parameters['motionSource'], 0);

        final restored = CineRokEffectStack.decode(
          CineRokEffectStack.encode([oldEffect]),
        ).single;
        expect(restored.algorithmVersion, 1);
      },
    );

    test('registers ten FX007 profiles and persists each preset selection', () {
      expect(CameraShakePreset.all, hasLength(10));
      expect(CineRokEffectRegistry.cameraShake.algorithmVersion, 2);
      expect(CameraShakePreset.all.map((preset) => preset.name), [
        'Handheld',
        'Earthquake',
        'Horizontal Shake',
        'Vertical Shake',
        'Bass Shake',
        'Impact Shake',
        'Rotational Shake',
        'Zoom Shake',
        'Cinematic Shake',
        'Chaos Shake',
      ]);
      for (final preset in CameraShakePreset.all) {
        final initial = CineRokEffectInstance.create(
          CineRokEffectRegistry.cameraShake,
          3,
        );
        final configured = initial.copyWith(
          presetId: preset.id,
          presetVersion: 1,
          parameters: {
            ...CineRokEffectRegistry.cameraShake.defaultParameters,
            ...preset.defaults,
          },
        );
        final restored = CineRokEffectInstance.fromMap(configured.toMap());
        expect(restored.effectId, 'FX007');
        expect(restored.presetId, preset.id);
        expect(restored.parameters['preset'], preset.defaults['preset']);
        expect(restored.parameters['animationMode'], preset.animationMode);
        expect(restored.parameters['intensity'], preset.defaults['intensity']);
        expect(restored.position, 3);
      }
    });

    test('keeps legacy FX007 projects on V1 and new effects on V2', () {
      final created = CineRokEffectInstance.create(
        CineRokEffectRegistry.cameraShake,
        0,
      );
      expect(created.algorithmVersion, 2);
      final legacy = CineRokEffectInstance.fromMap({
        'effectId': 'FX007',
        'presetId': 'handheld',
        'parameters': {'preset': 0},
      });
      expect(legacy.algorithmVersion, 1);
      final upgraded = CineRokEffectInstance.fromMap({
        ...created.toMap(),
        'algorithmVersion': 2,
      });
      expect(upgraded.algorithmVersion, 2);
      expect(upgraded.parameters['frequencyVariation'], 35);
      expect(upgraded.parameters['animationCurve'], 4);
    });

    test(
      'reconciles FX007 preset identity with the persisted preset index',
      () {
        final restored = CineRokEffectInstance.fromMap({
          'effectId': 'FX007',
          'presetId': 'handheld',
          'parameters': {'preset': 1},
        });
        expect(restored.presetId, 'earthquake');
        expect(restored.parameters['intensity'], 78);
        expect(restored.parameters['horizontalAmount'], 4);
      },
    );

    test('defines the independent 13-preset lens collection by stable IDs', () {
      expect(LensDistortionPreset.all, hasLength(13));
      expect(LensDistortionPreset.all.map((preset) => preset.id), [
        for (var id = 1; id <= 13; id++) 'LD${id.toString().padLeft(3, '0')}',
      ]);
      expect(LensDistortionPreset.implemented.map((preset) => preset.name), [
        'Bulge',
        'Pinch',
        'Fisheye Pulse',
        'Vortex Spin',
      ]);
      expect(
        LensDistortionPreset.all
            .where(
              (preset) => preset.motionClass == EffectMotionClass.dynamicEffect,
            )
            .map((preset) => preset.id),
        ['LD009', 'LD010', 'LD011', 'LD012', 'LD013'],
      );
    });

    test('creates and round-trips FX012 with clamped finite parameters', () {
      final created = CineRokEffectInstance.create(
        CineRokEffectRegistry.lensDistortion,
        2,
      );
      expect(created.effectId, 'FX012');
      expect(created.algorithmVersion, 3);
      expect(created.presetId, 'LD002');
      expect(created.parameters['mode'], 0);
      expect(created.parameters['radius'], 75);
      expect(created.parameters['edgeMode'], 1);
      expect(created.parameters['zoomCompensation'], 1);

      final edited = created.copyWith(
        presetId: 'LD003',
        parameters: {
          ...created.parameters,
          'mode': 1,
          'intensity': 125,
          'radius': 2,
          'centerX': 37.5,
          'falloff': 8,
          'zoomCompensation': 9,
          'edgeMode': 9,
        },
        mix: 0.35,
      );
      final restored = CineRokEffectInstance.fromMap(edited.toMap());
      expect(restored.presetId, 'LD003');
      expect(restored.parameters['mode'], 1);
      expect(restored.parameters['intensity'], 100);
      expect(restored.parameters['radius'], 5);
      expect(restored.parameters['centerX'], 37.5);
      expect(restored.parameters['falloff'], 5);
      expect(restored.parameters['zoomCompensation'], 3);
      expect(restored.parameters['edgeMode'], 3);
      expect(restored.mix, 0.35);
      expect(restored.position, 2);
    });

    test('registers separate dynamic lens presets with bounded defaults', () {
      final fisheye = LensDistortionPreset.fromId('LD010');
      final vortex = LensDistortionPreset.fromId('LD011');
      expect(fisheye.shaderMode, 2);
      expect(vortex.shaderMode, 3);
      expect(fisheye.motionClass, EffectMotionClass.dynamicEffect);
      expect(vortex.motionClass, EffectMotionClass.dynamicEffect);
      expect(fisheye.defaults['maxLensAngle'], 1.1);
      expect(fisheye.defaults['pulseMode'], 0);
      expect(vortex.defaults['twistAngle'], 360);
      expect(vortex.defaults['vortexMode'], 0);

      final definition = CineRokEffectRegistry.lensDistortion;
      expect(definition.parameters.first.maximum, 3);
      expect(
        definition.parameters.map((item) => item.key),
        containsAll([
          'frequency',
          'speed',
          'pulseMode',
          'vortexMode',
          'maxLensAngle',
          'twistAngle',
          'attack',
          'hold',
          'recovery',
        ]),
      );
    });

    test(
      'persists LD010 and LD011 modes and animation controls independently',
      () {
        for (final preset in [
          LensDistortionPreset.fromId('LD010'),
          LensDistortionPreset.fromId('LD011'),
        ]) {
          final effect =
              CineRokEffectInstance.create(
                CineRokEffectRegistry.lensDistortion,
                4,
              ).copyWith(
                presetId: preset.id,
                presetVersion: 2,
                parameters: {
                  ...CineRokEffectRegistry.lensDistortion.defaultParameters,
                  ...preset.defaults,
                  'frequency': 2.4,
                  'speed': 0,
                  'centerX': 28,
                  'centerY': 67,
                },
                mix: 0.42,
              );
          final restored = CineRokEffectInstance.fromMap(effect.toMap());
          expect(restored.presetId, preset.id);
          expect(restored.parameters['mode'], preset.shaderMode);
          expect(restored.parameters['frequency'], 2.4);
          expect(restored.parameters['speed'], 0);
          expect(restored.parameters['centerX'], 28);
          expect(restored.parameters['centerY'], 67);
          expect(restored.mix, 0.42);
          expect(restored.position, 4);
        }
      },
    );

    test('fills missing dynamic lens values from the selected preset', () {
      for (final presetId in ['LD010', 'LD011']) {
        final preset = LensDistortionPreset.fromId(presetId);
        final restored = CineRokEffectInstance.fromMap({
          'effectId': 'FX012',
          'parameters': {'mode': preset.shaderMode},
        });
        expect(restored.presetId, presetId);
        for (final entry in preset.defaults.entries) {
          expect(restored.parameters[entry.key], entry.value);
        }
      }
    });

    test('replaces non-finite FX012 values with safe defaults', () {
      final effect = CineRokEffectInstance.fromMap({
        'effectId': 'FX012',
        'parameters': {
          'mode': double.nan,
          'intensity': double.infinity,
          'radius': double.negativeInfinity,
          'centerX': double.nan,
          'falloff': double.infinity,
          'zoomCompensation': double.nan,
          'edgeMode': double.infinity,
          'maxLensAngle': double.infinity,
          'twistAngle': double.nan,
          'speed': double.infinity,
        },
      });
      expect(effect.presetId, 'LD002');
      expect(effect.parameters['mode'], 0);
      expect(effect.parameters['intensity'], 60);
      expect(effect.parameters['radius'], 75);
      expect(effect.parameters['centerX'], 50);
      expect(effect.parameters['falloff'], 2);
      expect(effect.parameters['zoomCompensation'], 1);
      expect(effect.parameters['edgeMode'], 1);
      expect(effect.parameters['maxLensAngle'], 1.1);
      expect(effect.parameters['twistAngle'], 360);
      expect(effect.parameters['speed'], 1);
    });

    test('keeps preset identity consistent with the serialized lens mode', () {
      final pinch = CineRokEffectInstance.fromMap({
        'effectId': 'FX012',
        'algorithmVersion': 1,
        'presetId': 'LD002',
        'parameters': {'mode': 1},
      });
      expect(pinch.presetId, 'LD003');
      expect(pinch.parameters['mode'], 1);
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

    test('creates FX001 using the v3 schema with contextual controls', () {
      final effect = CineRokEffectInstance.create(
        CineRokEffectRegistry.rgbSplit,
        0,
      );

      expect(effect.algorithmVersion, 3);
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

    test('creates FX003 V5 with ten distinct factory presets', () {
      final effect = CineRokEffectInstance.create(
        CineRokEffectRegistry.digitalGlitch,
        0,
      );
      expect(effect.algorithmVersion, 5);
      expect(effect.presetVersion, 4);
      expect(effect.presetId, 'cyber_glitch');
      expect(DigitalGlitchPreset.all, hasLength(10));
      expect(
        DigitalGlitchPreset.all.map((preset) => preset.id).toSet(),
        hasLength(10),
      );
      expect(
        DigitalGlitchPreset.all.map((preset) => preset.modules).toSet(),
        hasLength(greaterThan(1)),
      );
      expect(
        effect.toMap()['modules'],
        DigitalGlitchPreset.fromId(effect.presetId).modules.toList()..sort(),
      );
    });

    test('round-trips FX003 preset metadata', () {
      final current =
          CineRokEffectInstance.create(
            CineRokEffectRegistry.digitalGlitch,
            0,
          ).copyWith(
            presetId: 'vertical_tear',
            presetVersion: 2,
            parameters: {
              ...CineRokEffectRegistry.digitalGlitch.defaultParameters,
              'preset': 1,
              'stretchAmount': 68,
              'seed': 42,
            },
          );
      final restored = CineRokEffectInstance.fromMap(current.toMap());
      expect(restored.presetId, 'vertical_tear');
      expect(
        current.toMap()['modules'],
        DigitalGlitchPreset.fromId('vertical_tear').modules.toList()..sort(),
      );
      expect(restored.presetVersion, 2);
      expect(restored.parameters['stretchAmount'], 68);
      expect(restored.parameters['seed'], 42);

      final legacy = CineRokEffectInstance.fromMap({
        'effectId': 'FX003',
        'algorithmVersion': 1,
        'parameters': {'intensity': 42, 'frequency': 9},
      });
      expect(legacy.algorithmVersion, 1);
      expect(legacy.presetVersion, 1);
      expect(legacy.presetId, isNull);
      expect(legacy.parameters['intensity'], 42);
    });

    test('keeps old FX003 V2 stacks on the legacy renderer', () {
      final legacy = CineRokEffectInstance.fromMap({
        'effectId': 'FX003',
        'algorithmVersion': 2,
        'presetVersion': 2,
        'parameters': {'intensity': 54},
      });

      expect(legacy.algorithmVersion, 2);
      expect(legacy.parameters['strengthProfile'], 1);
      expect(
        legacy.toMap()['modules'],
        unorderedEquals(DigitalGlitchPreset.legacyModulesById['cyber_glitch']!),
      );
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

        final glitch = (manifest['presets'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .singleWhere((preset) => preset['id'] == 'FX003');
        final profiles = (glitch['profiles'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        final parameters = glitch['parameters'] as Map<String, dynamic>;
        expect(
          parameters.keys,
          containsAll([
            'blockBehavior',
            'blockAspect',
            'stretchRegionCount',
            'stretchAnchor',
            'stretchSoftness',
            'noiseColorMode',
            'noiseStreakAmount',
            'scanlineThickness',
            'edgeMode',
            'blurQuality',
            'spatialJitterAmount',
            'scanlineSpeed',
            'renderMode',
            'overlayBlendMode',
            'proceduralAmount',
            'digitalStreakEnabled',
            'digitalStreakAmount',
            'digitalStreakDensity',
            'digitalStreakLength',
            'digitalStreakThickness',
            'digitalStreakLifetime',
            'digitalStreakGlow',
            'digitalStreakPalette',
            'digitalStreakDirectionVariation',
          ]),
        );
        expect(
          profiles.map((profile) => profile['id']),
          DigitalGlitchPreset.all.map((preset) => preset.id),
        );
        expect(glitch['algorithmVersion'], 5);
        for (var index = 0; index < profiles.length; index++) {
          expect(profiles[index]['name'], DigitalGlitchPreset.all[index].name);
          expect(
            profiles[index]['animationMode'],
            DigitalGlitchPreset.all[index].animationMode,
          );
          expect(
            profiles[index]['modules'],
            unorderedEquals(DigitalGlitchPreset.all[index].modules),
          );
          expect(
            profiles[index]['defaults'],
            DigitalGlitchPreset.all[index].defaults,
          );
        }

        final lens = (manifest['presets'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .singleWhere((preset) => preset['id'] == 'FX012');
        final lensPresets = (lens['presetCollection'] as List<dynamic>)
            .cast<Map<String, dynamic>>();
        expect(
          lensPresets.map((preset) => preset['id']),
          LensDistortionPreset.all.map((preset) => preset.id),
        );
        expect(
          lensPresets
              .where((preset) => preset['implemented'] == true)
              .map((preset) => preset['id']),
          ['LD002', 'LD003', 'LD010', 'LD011'],
        );
        for (final presetId in ['LD010', 'LD011']) {
          final catalogEntry = lensPresets.singleWhere(
            (preset) => preset['id'] == presetId,
          );
          final preset = LensDistortionPreset.fromId(presetId);
          expect(catalogEntry['mode'], preset.shaderMode);
          expect(
            catalogEntry['defaults'],
            Map.fromEntries(
              preset.defaults.entries.where((entry) => entry.key != 'mode'),
            ),
          );
        }
        expect(lens['algorithmVersion'], 3);
        final lensParameters = lens['parameters'] as Map<String, dynamic>;
        expect(lensParameters['mode']['max'], 3);
        expect(lensParameters['mode']['options'], [
          'Bulge',
          'Pinch',
          'Fisheye Pulse',
          'Vortex Spin',
        ]);
        expect(
          lensParameters.keys,
          containsAll([
            'mode',
            'intensity',
            'radius',
            'centerX',
            'centerY',
            'falloff',
            'zoomCompensation',
            'edgeMode',
            'frequency',
            'speed',
            'pulseMode',
            'vortexMode',
            'maxLensAngle',
            'twistAngle',
            'attack',
            'hold',
            'recovery',
          ]),
        );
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

    test(
      'FX003 V5 enables module events for Cyber Glitch and Glitch Impact',
      () {
        final effect = CineRokEffectInstance.create(
          CineRokEffectRegistry.digitalGlitch,
          0,
        );

        expect(effect.algorithmVersion, 5);
        expect(effect.parameters['renderMode'], 2);
        expect(effect.parameters['proceduralAmount'], 72);
        expect(effect.toMap()['modules'], contains('proceduralGraphics'));
        expect(
          DigitalGlitchPreset.all
              .where((preset) => preset.modules.contains('proceduralGraphics'))
              .map((preset) => preset.id),
          ['cyber_glitch', 'vhs_signal', 'glitch_impact', 'signal_failure'],
        );
      },
    );

    test('Digital Streak stays opt-in and its version persists', () {
      final existingProject = CineRokEffectInstance.fromMap({
        'instanceId': 'pre-streak-project',
        'effectId': 'FX003',
        'algorithmVersion': 5,
        'presetVersion': 4,
        'presetId': 'cyber_glitch',
        'parameters': {'preset': 0, 'renderMode': 2, 'proceduralAmount': 72},
      });

      expect(existingProject.parameters['digitalStreakEnabled'], 0);
      expect(existingProject.parameters['digitalStreakAmount'], 55);
      expect(existingProject.parameters['proceduralAmount'], 72);
      expect(
        existingProject.parameters.containsKey('digitalStreakVersion'),
        isFalse,
      );

      final enabled = existingProject.copyWith(
        parameters: {
          ...existingProject.parameters,
          'digitalStreakEnabled': 1.0,
          'digitalStreakVersion': 1.0,
        },
      );
      final restored = CineRokEffectInstance.fromMap(enabled.toMap());

      expect(restored.parameters['digitalStreakEnabled'], 1);
      expect(restored.parameters['digitalStreakVersion'], 1);
      expect(restored.parameters['digitalStreakAmount'], 55);
      expect(restored.parameters['proceduralAmount'], 72);
    });

    test('keeps an existing FX003 V4 project on its original modules', () {
      final legacyV4 = CineRokEffectInstance.fromMap({
        'instanceId': 'legacy-glitch-v4',
        'effectId': 'FX003',
        'algorithmVersion': 4,
        'presetVersion': 3,
        'presetId': 'glitch_impact',
        'parameters': {'preset': 4, 'intensity': 88},
      });

      expect(legacyV4.algorithmVersion, 4);
      expect(
        legacyV4.toMap()['modules'],
        isNot(contains('proceduralGraphics')),
      );
      expect(
        DigitalGlitchPreset.version5ModulesById['glitch_impact'],
        contains('proceduralGraphics'),
      );
    });

    test('FX003 V3 serialization keeps its original distortion module set', () {
      final effect = CineRokEffectInstance.fromMap({
        'instanceId': 'legacy-glitch-v3',
        'effectId': 'FX003',
        'algorithmVersion': 3,
        'presetVersion': 2,
        'presetId': 'cyber_glitch',
        'parameters': {'preset': 0, 'intensity': 76},
      });

      final modules = (effect.toMap()['modules'] as List).cast<String>();
      expect(effect.algorithmVersion, 3);
      expect(
        modules,
        unorderedEquals(
          DigitalGlitchPreset.version3ModulesById['cyber_glitch']!,
        ),
      );
      expect(modules, isNot(contains('proceduralGraphics')));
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
