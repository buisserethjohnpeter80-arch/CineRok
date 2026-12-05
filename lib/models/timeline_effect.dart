import 'dart:convert';
import 'dart:math' as math;

enum EffectParameterKind { number, integer, choice }

enum EffectMotionClass { staticEffect, dynamicEffect }

class RGBModePreset {
  const RGBModePreset(this.name, this.motionClass);

  final String name;
  final EffectMotionClass motionClass;

  static const all = [
    RGBModePreset('Classic', EffectMotionClass.staticEffect),
    RGBModePreset('Glitch', EffectMotionClass.dynamicEffect),
    RGBModePreset('Radial', EffectMotionClass.staticEffect),
    RGBModePreset('Vertical', EffectMotionClass.staticEffect),
    RGBModePreset('Shake', EffectMotionClass.dynamicEffect),
    RGBModePreset('Pulse', EffectMotionClass.dynamicEffect),
    RGBModePreset('Cinema', EffectMotionClass.staticEffect),
    RGBModePreset('Orbit', EffectMotionClass.dynamicEffect),
  ];

  static RGBModePreset fromIndex(double? value) {
    final index = (value ?? 0).round().clamp(0, all.length - 1);
    return all[index];
  }
}

class EffectParameterDefinition {
  const EffectParameterDefinition({
    required this.key,
    required this.label,
    required this.minimum,
    required this.maximum,
    required this.defaultValue,
    this.kind = EffectParameterKind.number,
    this.unit = '',
    this.choices = const [],
  });

  final String key;
  final String label;
  final double minimum;
  final double maximum;
  final double defaultValue;
  final EffectParameterKind kind;
  final String unit;
  final List<String> choices;
}

class EffectDefinition {
  const EffectDefinition({
    required this.id,
    required this.name,
    required this.category,
    required this.algorithmVersion,
    required this.parameters,
  });

  final String id;
  final String name;
  final String category;
  final int algorithmVersion;
  final List<EffectParameterDefinition> parameters;

  Map<String, double> get defaultParameters => {
    for (final parameter in parameters) parameter.key: parameter.defaultValue,
  };
}

class CineRokEffectRegistry {
  CineRokEffectRegistry._();

  static const rgbSplit = EffectDefinition(
    id: 'FX001',
    name: 'RGB Split',
    category: 'Distortion',
    algorithmVersion: 1,
    parameters: [
      EffectParameterDefinition(
        key: 'mode',
        label: 'Preset',
        minimum: 0,
        maximum: 7,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: [
          'Classic',
          'Glitch',
          'Radial',
          'Vertical',
          'Shake',
          'Pulse',
          'Cinema',
          'Orbit',
        ],
      ),
      EffectParameterDefinition(
        key: 'intensity',
        label: 'Intensity',
        minimum: 0,
        maximum: 100,
        defaultValue: 65,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'redOffset',
        label: 'Red Offset',
        minimum: 0,
        maximum: 5,
        defaultValue: 1.5,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'blueOffset',
        label: 'Blue Offset',
        minimum: 0,
        maximum: 5,
        defaultValue: 1.5,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'direction',
        label: 'Direction',
        minimum: 0,
        maximum: 360,
        defaultValue: 0,
        unit: '°',
      ),
      EffectParameterDefinition(
        key: 'speed',
        label: 'Speed',
        minimum: 0,
        maximum: 1,
        defaultValue: 0.5,
      ),
      EffectParameterDefinition(
        key: 'seed',
        label: 'Seed',
        minimum: 0,
        maximum: 9999,
        defaultValue: 1,
        kind: EffectParameterKind.integer,
      ),
    ],
  );

  static const gaussianBlur = EffectDefinition(
    id: 'FX002',
    name: 'Gaussian Blur',
    category: 'Basic',
    algorithmVersion: 1,
    parameters: [
      EffectParameterDefinition(
        key: 'radius',
        label: 'Radius',
        minimum: 0,
        maximum: 30,
        defaultValue: 8,
        unit: ' px',
      ),
    ],
  );

  static const digitalGlitch = EffectDefinition(
    id: 'FX003',
    name: 'Digital Glitch',
    category: 'Distortion',
    algorithmVersion: 2,
    parameters: [
      EffectParameterDefinition(
        key: 'intensity',
        label: 'Intensity',
        minimum: 0,
        maximum: 100,
        defaultValue: 35,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'frequency',
        label: 'Frequency',
        minimum: 1,
        maximum: 30,
        defaultValue: 8,
        unit: ' Hz',
        kind: EffectParameterKind.integer,
      ),
      EffectParameterDefinition(
        key: 'sliceSize',
        label: 'Slice Size',
        minimum: 1,
        maximum: 25,
        defaultValue: 8,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'rgbOffset',
        label: 'RGB Offset',
        minimum: 0,
        maximum: 5,
        defaultValue: 1.5,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'noise',
        label: 'Noise',
        minimum: 0,
        maximum: 100,
        defaultValue: 20,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'scanlines',
        label: 'Scanlines',
        minimum: 0,
        maximum: 100,
        defaultValue: 100,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'burst',
        label: 'Burst',
        minimum: 0,
        maximum: 100,
        defaultValue: 0,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'seed',
        label: 'Seed',
        minimum: 0,
        maximum: 9999,
        defaultValue: 1,
        kind: EffectParameterKind.integer,
      ),
    ],
  );

  static const neonGlitchParameters = <String, double>{
    'intensity': 82,
    'frequency': 10,
    'sliceSize': 12,
    'rgbOffset': 3.2,
    'noise': 52,
    'scanlines': 72,
    'burst': 88,
    'seed': 27,
  };

  static const all = [rgbSplit, gaussianBlur, digitalGlitch];

  static EffectDefinition? byId(String id) =>
      all.where((effect) => effect.id == id).firstOrNull;
}

class CineRokEffectInstance {
  const CineRokEffectInstance({
    required this.instanceId,
    required this.effectId,
    required this.algorithmVersion,
    required this.parameters,
    this.mix = 1,
    this.enabled = true,
    this.position = 0,
  });

  final String instanceId;
  final String effectId;
  final int algorithmVersion;
  final Map<String, double> parameters;
  final double mix;
  final bool enabled;
  final int position;

  EffectDefinition? get definition => CineRokEffectRegistry.byId(effectId);

  CineRokEffectInstance copyWith({
    String? instanceId,
    int? algorithmVersion,
    Map<String, double>? parameters,
    double? mix,
    bool? enabled,
    int? position,
  }) => CineRokEffectInstance(
    instanceId: instanceId ?? this.instanceId,
    effectId: effectId,
    algorithmVersion: algorithmVersion ?? this.algorithmVersion,
    parameters: parameters ?? this.parameters,
    mix: (mix ?? this.mix).clamp(0, 1),
    enabled: enabled ?? this.enabled,
    position: position ?? this.position,
  );

  Map<String, Object?> toMap() => {
    'instanceId': instanceId,
    'effectId': effectId,
    'algorithmVersion': algorithmVersion,
    'parameters': parameters,
    'mix': mix,
    'enabled': enabled,
    'position': position,
  };

  factory CineRokEffectInstance.create(
    EffectDefinition definition,
    int position,
  ) => CineRokEffectInstance(
    instanceId: '${definition.id}_${DateTime.now().microsecondsSinceEpoch}',
    effectId: definition.id,
    algorithmVersion: definition.algorithmVersion,
    parameters: definition.defaultParameters,
    position: position,
  );

  factory CineRokEffectInstance.fromMap(Map<String, dynamic> map) {
    final id = map['effectId'] is String ? map['effectId']! as String : '';
    final definition = CineRokEffectRegistry.byId(id);
    final rawParameters = map['parameters'];
    final savedParameters = <String, double>{};
    if (rawParameters is Map) {
      for (final entry in rawParameters.entries) {
        final rawValue = entry.value;
        if (rawValue is num && rawValue.toDouble().isFinite) {
          savedParameters[entry.key.toString()] = rawValue.toDouble();
        }
      }
    }
    final parameters = <String, double>{
      ...?definition?.defaultParameters,
      ...savedParameters,
    };
    if (definition != null) {
      for (final parameter in definition.parameters) {
        parameters[parameter.key] =
            (parameters[parameter.key] ?? parameter.defaultValue)
                .clamp(parameter.minimum, parameter.maximum)
                .toDouble();
      }
    }
    final storedAlgorithmVersion = map['algorithmVersion'] is num
        ? math.max(1, (map['algorithmVersion']! as num).toInt()).toInt()
        : 1;
    return CineRokEffectInstance(
      instanceId: map['instanceId'] is String
          ? map['instanceId']! as String
          : '${id}_legacy',
      effectId: id,
      algorithmVersion: math
          .max(storedAlgorithmVersion, definition?.algorithmVersion ?? 1)
          .toInt(),
      parameters: parameters,
      mix: (map['mix'] is num ? (map['mix']! as num).toDouble() : 1.0)
          .clamp(0, 1)
          .toDouble(),
      enabled: map['enabled'] is bool ? map['enabled']! as bool : true,
      position: map['position'] is num
          ? math.max(0, (map['position']! as num).toInt()).toInt()
          : 0,
    );
  }
}

class CineRokEffectStack {
  const CineRokEffectStack._();

  static String encode(List<CineRokEffectInstance> instances) => jsonEncode({
    'schemaVersion': 1,
    'effects': [
      for (var i = 0; i < instances.length; i++)
        instances[i].copyWith(position: i).toMap(),
    ],
  });

  static List<CineRokEffectInstance> decode(String? value) {
    if (value == null || value.isEmpty || value == 'none') return const [];
    try {
      final decoded = jsonDecode(value);
      if (decoded is Map && decoded['effects'] is List) {
        final ordered = <(int, CineRokEffectInstance)>[];
        final usedIds = <String>{};
        final entries = decoded['effects'] as List;
        for (var index = 0; index < entries.length; index++) {
          final entry = entries[index];
          if (entry is! Map || !entry.keys.every((key) => key is String)) {
            continue;
          }
          try {
            final map = Map<String, dynamic>.from(entry);
            var effect = CineRokEffectInstance.fromMap(map);
            if (effect.definition == null) continue;
            if (effect.instanceId.isEmpty ||
                usedIds.contains(effect.instanceId)) {
              var uniqueId = '${effect.effectId}_legacy_$index';
              while (usedIds.contains(uniqueId)) {
                uniqueId = '${uniqueId}_copy';
              }
              effect = effect.copyWith(instanceId: uniqueId);
            }
            usedIds.add(effect.instanceId);
            ordered.add((index, effect));
          } catch (_) {
            // Skip one malformed effect while keeping the rest of the stack.
          }
        }
        ordered.sort((a, b) {
          final byPosition = a.$2.position.compareTo(b.$2.position);
          return byPosition != 0 ? byPosition : a.$1.compareTo(b.$1);
        });
        return ordered.map((entry) => entry.$2).toList(growable: false);
      }
    } catch (_) {
      // Older versions stored a single preset name instead of a stack.
    }
    return const [];
  }

  static String legacyLabel(String? value) {
    final instances = decode(value).where((effect) => effect.enabled).toList();
    if (instances.isNotEmpty) {
      return instances.map((e) => e.definition!.name).join(' · ');
    }
    return switch (value) {
      'noir' => 'Noir',
      'vintage' => 'Vintage',
      'vivid' => 'Vivid',
      'negative' => 'Negative',
      _ => 'None',
    };
  }
}
