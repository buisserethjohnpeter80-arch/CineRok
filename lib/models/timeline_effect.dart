import 'dart:convert';
import 'dart:math' as math;

enum EffectParameterKind { number, integer, choice }

enum EffectMotionClass { staticEffect, dynamicEffect }

class RGBModePreset {
  const RGBModePreset({
    required this.id,
    required this.name,
    required this.motionClass,
    required this.maximumDisplacementRatio,
    this.defaults = const {},
    this.mix = 1,
  });

  final String id;
  final String name;
  final EffectMotionClass motionClass;
  final double maximumDisplacementRatio;
  final Map<String, double> defaults;
  final double mix;

  static const all = [
    RGBModePreset(
      id: 'rgb_classic',
      name: 'Classic',
      motionClass: EffectMotionClass.staticEffect,
      maximumDisplacementRatio: 0.04,
      defaults: {'intensity': 25, 'direction': 0, 'speed': 0},
    ),
    RGBModePreset(
      id: 'rgb_glitch',
      name: 'Glitch',
      motionClass: EffectMotionClass.dynamicEffect,
      maximumDisplacementRatio: 0.08,
      defaults: {
        'intensity': 65,
        'speed': 0.7,
        'burstProbability': 45,
        'attack': 15,
        'hold': 60,
        'recovery': 100,
      },
    ),
    RGBModePreset(
      id: 'rgb_radial',
      name: 'Radial',
      motionClass: EffectMotionClass.staticEffect,
      maximumDisplacementRatio: 0.06,
      defaults: {'intensity': 40, 'speed': 0, 'falloff': 1.5},
    ),
    RGBModePreset(
      id: 'rgb_vertical',
      name: 'Vertical',
      motionClass: EffectMotionClass.staticEffect,
      maximumDisplacementRatio: 0.04,
      defaults: {'intensity': 30, 'direction': 90, 'speed': 0},
    ),
    RGBModePreset(
      id: 'rgb_shake',
      name: 'Shake',
      motionClass: EffectMotionClass.dynamicEffect,
      maximumDisplacementRatio: 0.06,
      defaults: {'intensity': 45, 'speed': 0.65},
    ),
    RGBModePreset(
      id: 'rgb_pulse',
      name: 'Pulse',
      motionClass: EffectMotionClass.dynamicEffect,
      maximumDisplacementRatio: 0.06,
      defaults: {'intensity': 50, 'speed': 0.3, 'pulseMinimum': 20},
    ),
    RGBModePreset(
      id: 'rgb_cinema',
      name: 'Cinema',
      motionClass: EffectMotionClass.staticEffect,
      maximumDisplacementRatio: 0.015,
      mix: 0.8,
      defaults: {'intensity': 10, 'speed': 0, 'falloff': 2.5},
    ),
    RGBModePreset(
      id: 'rgb_orbit',
      name: 'Orbit',
      motionClass: EffectMotionClass.dynamicEffect,
      maximumDisplacementRatio: 0.05,
      defaults: {'intensity': 40, 'speed': 0.2, 'direction': 0},
    ),
  ];

  static RGBModePreset fromIndex(double? value) {
    final index = (value ?? 0).round().clamp(0, all.length - 1);
    return all[index];
  }

  static RGBModePreset fromId(String? id) =>
      all.firstWhere((preset) => preset.id == id, orElse: () => all.first);
}

class DigitalGlitchPreset {
  const DigitalGlitchPreset({
    required this.id,
    required this.name,
    required this.animationMode,
    required this.modules,
    required this.defaults,
  });

  final String id;
  final String name;
  final int animationMode; // 0 continuous, 1 burst, 2 impact
  final Set<String> modules;
  final Map<String, double> defaults;

  /// Module sets used by saved FX003 V1/V2 projects. Keep them stable when
  /// preset defaults evolve so old projects render with their original stack.
  static const legacyModulesById = <String, Set<String>>{
    'cyber_glitch': {
      'horizontalSlice',
      'verticalSlice',
      'block',
      'rgb',
      'noise',
      'blur',
    },
    'vertical_tear': {'verticalSlice', 'stretch', 'rgb', 'blur'},
    'vhs_signal': {'wave', 'scanlines', 'noise', 'rgb', 'horizontalSlice'},
    'digital_blocks': {'block', 'quantize', 'rgb'},
    'glitch_impact': {
      'horizontalSlice',
      'verticalSlice',
      'stretch',
      'block',
      'rgb',
      'blur',
    },
    'signal_failure': {
      'wave',
      'horizontalSlice',
      'verticalSlice',
      'scanlines',
      'noise',
    },
    'rgb_chaos': {'rgb', 'horizontalSlice', 'spatialJitter', 'blur'},
    'data_error': {'block', 'quantize', 'rgb'},
    'screen_break': {
      'horizontalSlice',
      'verticalSlice',
      'stretch',
      'block',
      'rgb',
    },
    'cinematic_glitch': {'horizontalSlice', 'rgb', 'blur', 'noise'},
  };

  /// FX003 V3's distortion-only module sets. Keep them stable after adding
  /// the independent procedural-graphics module in V4.
  static const version3ModulesById = <String, Set<String>>{
    'cyber_glitch': {
      'horizontalSlice',
      'verticalSlice',
      'block',
      'rgb',
      'noise',
      'blur',
      'spatialJitter',
    },
    'vertical_tear': {'verticalSlice', 'stretch', 'block', 'rgb', 'blur'},
    'vhs_signal': {'wave', 'scanlines', 'noise', 'rgb', 'horizontalSlice'},
    'digital_blocks': {'block', 'quantize', 'rgb', 'noise'},
    'glitch_impact': {
      'horizontalSlice',
      'verticalSlice',
      'stretch',
      'block',
      'rgb',
      'blur',
    },
    'signal_failure': {
      'wave',
      'horizontalSlice',
      'verticalSlice',
      'scanlines',
      'noise',
      'spatialJitter',
    },
    'rgb_chaos': {
      'rgb',
      'horizontalSlice',
      'verticalSlice',
      'spatialJitter',
      'wave',
      'blur',
    },
    'data_error': {'block', 'quantize', 'rgb', 'noise'},
    'screen_break': {
      'horizontalSlice',
      'verticalSlice',
      'stretch',
      'block',
      'rgb',
    },
    'cinematic_glitch': {'horizontalSlice', 'rgb', 'blur', 'noise'},
  };

  /// Exact V4 module sets. Keep this snapshot so projects saved before V5
  /// continue to serialize and render with the same preset composition.
  static const version4ModulesById = <String, Set<String>>{
    'cyber_glitch': {
      'horizontalSlice',
      'verticalSlice',
      'block',
      'rgb',
      'noise',
      'blur',
      'spatialJitter',
      'proceduralGraphics',
    },
    'vertical_tear': {'verticalSlice', 'stretch', 'block', 'rgb', 'blur'},
    'vhs_signal': {
      'wave',
      'scanlines',
      'noise',
      'rgb',
      'horizontalSlice',
      'proceduralGraphics',
    },
    'digital_blocks': {'block', 'quantize', 'rgb', 'noise'},
    'glitch_impact': {
      'horizontalSlice',
      'verticalSlice',
      'stretch',
      'block',
      'rgb',
      'blur',
    },
    'signal_failure': {
      'wave',
      'horizontalSlice',
      'verticalSlice',
      'scanlines',
      'noise',
      'spatialJitter',
      'proceduralGraphics',
    },
    'rgb_chaos': {
      'rgb',
      'horizontalSlice',
      'verticalSlice',
      'spatialJitter',
      'wave',
      'blur',
    },
    'data_error': {'block', 'quantize', 'rgb', 'noise'},
    'screen_break': {
      'horizontalSlice',
      'verticalSlice',
      'stretch',
      'block',
      'rgb',
    },
    'cinematic_glitch': {'horizontalSlice', 'rgb', 'blur', 'noise'},
  };

  /// V5 initially upgrades Cyber Glitch and Glitch Impact. Other presets keep
  /// their V4 composition until their own visual tuning phase is validated.
  static const version5ModulesById = <String, Set<String>>{
    'cyber_glitch': {
      'horizontalSlice',
      'verticalSlice',
      'block',
      'rgb',
      'noise',
      'blur',
      'spatialJitter',
      'proceduralGraphics',
    },
    'vertical_tear': {'verticalSlice', 'stretch', 'block', 'rgb', 'blur'},
    'vhs_signal': {
      'wave',
      'scanlines',
      'noise',
      'rgb',
      'horizontalSlice',
      'proceduralGraphics',
    },
    'digital_blocks': {'block', 'quantize', 'rgb', 'noise'},
    'glitch_impact': {
      'horizontalSlice',
      'verticalSlice',
      'stretch',
      'block',
      'rgb',
      'blur',
      'proceduralGraphics',
    },
    'signal_failure': {
      'wave',
      'horizontalSlice',
      'verticalSlice',
      'scanlines',
      'noise',
      'spatialJitter',
      'proceduralGraphics',
    },
    'rgb_chaos': {
      'rgb',
      'horizontalSlice',
      'verticalSlice',
      'spatialJitter',
      'wave',
      'blur',
    },
    'data_error': {'block', 'quantize', 'rgb', 'noise'},
    'screen_break': {
      'horizontalSlice',
      'verticalSlice',
      'stretch',
      'block',
      'rgb',
    },
    'cinematic_glitch': {'horizontalSlice', 'rgb', 'blur', 'noise'},
  };

  static const all = <DigitalGlitchPreset>[
    DigitalGlitchPreset(
      id: 'cyber_glitch',
      name: 'Cyber Glitch',
      animationMode: 1,
      modules: {
        'horizontalSlice',
        'verticalSlice',
        'block',
        'rgb',
        'noise',
        'blur',
        'spatialJitter',
        'proceduralGraphics',
      },
      defaults: {
        'intensity': 76,
        'speed': 0.68,
        'sliceAmount': 72,
        'sliceDensity': 34,
        'sliceProbability': 58,
        'verticalSliceAmount': 30,
        'blockSize': 22,
        'blockProbability': 32,
        'blockBehavior': 1,
        'rgbAmount': 68,
        'noiseAmount': 20,
        'noiseStreakAmount': 24,
        'blurAmount': 16,
        'spatialJitterAmount': 24,
        'scanlineStrength': 0,
        'waveAmount': 0,
        'renderMode': 2,
        'overlayBlendMode': 1,
        'proceduralAmount': 72,
      },
    ),
    DigitalGlitchPreset(
      id: 'vertical_tear',
      name: 'Vertical Tear',
      animationMode: 2,
      modules: {'verticalSlice', 'stretch', 'block', 'rgb', 'blur'},
      defaults: {
        'intensity': 72,
        'speed': 0.62,
        'sliceAmount': 0,
        'sliceDensity': 10,
        'sliceProbability': 0,
        'verticalSliceAmount': 82,
        'stretchAmount': 78,
        'stretchDirection': 1,
        'stretchRegionCount': 5,
        'stretchSoftness': 5,
        'blockSize': 12,
        'blockProbability': 28,
        'blockBehavior': 1,
        'blockAspect': 2,
        'rgbAmount': 38,
        'noiseAmount': 0,
        'blurAmount': 20,
        'scanlineStrength': 0,
        'waveAmount': 0,
      },
    ),
    DigitalGlitchPreset(
      id: 'vhs_signal',
      name: 'VHS Signal',
      animationMode: 0,
      modules: {
        'wave',
        'scanlines',
        'noise',
        'rgb',
        'horizontalSlice',
        'proceduralGraphics',
      },
      defaults: {
        'intensity': 42,
        'speed': 0.28,
        'sliceAmount': 24,
        'sliceDensity': 16,
        'sliceProbability': 30,
        'verticalSliceAmount': 0,
        'blockProbability': 0,
        'rgbAmount': 14,
        'noiseAmount': 34,
        'noiseStreakAmount': 62,
        'blurAmount': 0,
        'scanlineStrength': 34,
        'scanlineThickness': 12,
        'scanlineDensity': 420,
        'scanlineSpeed': 1.6,
        'waveAmount': 34,
        'waveFrequency': 5,
        'renderMode': 2,
        'overlayBlendMode': 1,
        'proceduralAmount': 48,
      },
    ),
    DigitalGlitchPreset(
      id: 'digital_blocks',
      name: 'Digital Blocks',
      animationMode: 1,
      modules: {'block', 'quantize', 'rgb', 'noise'},
      defaults: {
        'intensity': 70,
        'speed': 0.5,
        'sliceAmount': 0,
        'sliceDensity': 20,
        'sliceProbability': 0,
        'verticalSliceAmount': 0,
        'blockSize': 18,
        'blockProbability': 64,
        'blockBehavior': 1,
        'blockAspect': 1,
        'rgbAmount': 28,
        'noiseAmount': 14,
        'noiseColorMode': 1,
        'blurAmount': 0,
        'scanlineStrength': 0,
        'waveAmount': 0,
        'quantization': 44,
      },
    ),
    DigitalGlitchPreset(
      id: 'glitch_impact',
      name: 'Glitch Impact',
      animationMode: 2,
      modules: {
        'horizontalSlice',
        'verticalSlice',
        'stretch',
        'block',
        'rgb',
        'blur',
        'proceduralGraphics',
      },
      defaults: {
        'intensity': 88,
        'speed': 0.82,
        'sliceAmount': 88,
        'sliceDensity': 22,
        'sliceProbability': 64,
        'verticalSliceAmount': 66,
        'stretchAmount': 64,
        'stretchDirection': 0,
        'stretchRegionCount': 4,
        'blockSize': 20,
        'blockProbability': 42,
        'blockBehavior': 1,
        'rgbAmount': 86,
        'noiseAmount': 0,
        'blurAmount': 36,
        'scanlineStrength': 0,
        'waveAmount': 0,
        'renderMode': 2,
        'overlayBlendMode': 1,
        'proceduralAmount': 66,
      },
    ),
    DigitalGlitchPreset(
      id: 'signal_failure',
      name: 'Signal Failure',
      animationMode: 1,
      modules: {
        'wave',
        'horizontalSlice',
        'verticalSlice',
        'scanlines',
        'noise',
        'spatialJitter',
        'proceduralGraphics',
      },
      defaults: {
        'intensity': 58,
        'speed': 0.42,
        'sliceAmount': 48,
        'sliceDensity': 14,
        'sliceProbability': 50,
        'verticalSliceAmount': 32,
        'blockProbability': 0,
        'rgbAmount': 0,
        'noiseAmount': 46,
        'noiseStreakAmount': 72,
        'blurAmount': 0,
        'scanlineStrength': 44,
        'scanlineThickness': 30,
        'scanlineSpeed': 5.5,
        'waveAmount': 56,
        'waveFrequency': 11,
        'spatialJitterAmount': 16,
        'renderMode': 2,
        'overlayBlendMode': 2,
        'proceduralAmount': 68,
      },
    ),
    DigitalGlitchPreset(
      id: 'rgb_chaos',
      name: 'RGB Chaos',
      animationMode: 0,
      modules: {
        'rgb',
        'horizontalSlice',
        'verticalSlice',
        'spatialJitter',
        'wave',
        'blur',
      },
      defaults: {
        'intensity': 76,
        'speed': 0.74,
        'sliceAmount': 48,
        'sliceDensity': 30,
        'sliceProbability': 52,
        'verticalSliceAmount': 24,
        'blockProbability': 0,
        'rgbAmount': 90,
        'noiseAmount': 0,
        'blurAmount': 18,
        'scanlineStrength': 0,
        'spatialJitterAmount': 46,
        'waveAmount': 18,
        'waveFrequency': 13,
      },
    ),
    DigitalGlitchPreset(
      id: 'data_error',
      name: 'Data Error',
      animationMode: 1,
      modules: {'block', 'quantize', 'rgb', 'noise'},
      defaults: {
        'intensity': 62,
        'speed': 0.52,
        'sliceAmount': 0,
        'sliceDensity': 18,
        'sliceProbability': 0,
        'verticalSliceAmount': 0,
        'blockSize': 10,
        'blockProbability': 56,
        'blockBehavior': 2,
        'rgbAmount': 32,
        'noiseAmount': 28,
        'noiseColorMode': 1,
        'blurAmount': 0,
        'scanlineStrength': 0,
        'waveAmount': 0,
        'quantization': 72,
      },
    ),
    DigitalGlitchPreset(
      id: 'screen_break',
      name: 'Screen Break',
      animationMode: 1,
      modules: {'horizontalSlice', 'verticalSlice', 'stretch', 'block', 'rgb'},
      defaults: {
        'intensity': 70,
        'speed': 0.56,
        'sliceAmount': 64,
        'sliceDensity': 20,
        'sliceProbability': 62,
        'verticalSliceAmount': 62,
        'stretchAmount': 58,
        'stretchDirection': 0,
        'stretchRegionCount': 6,
        'stretchSoftness': 8,
        'blockSize': 36,
        'blockProbability': 36,
        'blockBehavior': 1,
        'blockAspect': 1,
        'rgbAmount': 46,
        'noiseAmount': 0,
        'blurAmount': 0,
        'scanlineStrength': 0,
        'waveAmount': 0,
      },
    ),
    DigitalGlitchPreset(
      id: 'cinematic_glitch',
      name: 'Cinematic Glitch',
      animationMode: 0,
      modules: {'horizontalSlice', 'rgb', 'blur', 'noise'},
      defaults: {
        'intensity': 30,
        'speed': 0.2,
        'sliceAmount': 18,
        'sliceDensity': 12,
        'sliceProbability': 20,
        'verticalSliceAmount': 0,
        'blockProbability': 0,
        'rgbAmount': 22,
        'noiseAmount': 9,
        'noiseStreakAmount': 14,
        'blurAmount': 12,
        'scanlineStrength': 0,
        'waveAmount': 0,
      },
    ),
  ];

  static DigitalGlitchPreset fromId(String? id) =>
      all.firstWhere((preset) => preset.id == id, orElse: () => all.first);

  static DigitalGlitchPreset fromIndex(double? value) =>
      all[(value ?? 0).round().clamp(0, all.length - 1)];
}

/// The independent FX012 preset catalog. Only presets with shader modes are
/// exposed to the editor; reserved IDs remain stable for project compatibility.
class LensDistortionPreset {
  const LensDistortionPreset({
    required this.id,
    required this.name,
    required this.motionClass,
    this.shaderMode,
    this.defaults = const {},
  });

  final String id;
  final String name;
  final EffectMotionClass motionClass;
  final int? shaderMode;
  final Map<String, double> defaults;

  bool get isImplemented => shaderMode != null;

  static const all = <LensDistortionPreset>[
    LensDistortionPreset(
      id: 'LD001',
      name: 'Fisheye',
      motionClass: EffectMotionClass.staticEffect,
    ),
    LensDistortionPreset(
      id: 'LD002',
      name: 'Bulge',
      motionClass: EffectMotionClass.staticEffect,
      shaderMode: 0,
      defaults: {'mode': 0, 'intensity': 60, 'radius': 75, 'falloff': 2},
    ),
    LensDistortionPreset(
      id: 'LD003',
      name: 'Pinch',
      motionClass: EffectMotionClass.staticEffect,
      shaderMode: 1,
      defaults: {'mode': 1, 'intensity': 60, 'radius': 75, 'falloff': 2},
    ),
    LensDistortionPreset(
      id: 'LD004',
      name: 'Vortex',
      motionClass: EffectMotionClass.staticEffect,
    ),
    LensDistortionPreset(
      id: 'LD005',
      name: 'Barrel',
      motionClass: EffectMotionClass.staticEffect,
    ),
    LensDistortionPreset(
      id: 'LD006',
      name: 'Pincushion',
      motionClass: EffectMotionClass.staticEffect,
    ),
    LensDistortionPreset(
      id: 'LD007',
      name: 'Sphere',
      motionClass: EffectMotionClass.staticEffect,
    ),
    LensDistortionPreset(
      id: 'LD008',
      name: 'Anamorphic',
      motionClass: EffectMotionClass.staticEffect,
    ),
    LensDistortionPreset(
      id: 'LD009',
      name: 'Breathing Lens',
      motionClass: EffectMotionClass.dynamicEffect,
    ),
    LensDistortionPreset(
      id: 'LD010',
      name: 'Fisheye Pulse',
      motionClass: EffectMotionClass.dynamicEffect,
      shaderMode: 2,
      defaults: {
        'mode': 2,
        'intensity': 80,
        'radius': 100,
        'frequency': 1.2,
        'speed': 1,
        'pulseMode': 0,
        'maxLensAngle': 1.1,
        'pulseSharpness': 2,
        'minimumDistortion': 0,
        'doublePulseStrength': 60,
        'attack': 0.15,
        'hold': 0.08,
        'recovery': 0.65,
        'damping': 3,
      },
    ),
    LensDistortionPreset(
      id: 'LD011',
      name: 'Vortex Spin',
      motionClass: EffectMotionClass.dynamicEffect,
      shaderMode: 3,
      defaults: {
        'mode': 3,
        'intensity': 70,
        'radius': 80,
        'twistAngle': 360,
        'frequency': 0.8,
        'speed': 1,
        'vortexMode': 0,
        'damping': 3,
        'attack': 0.15,
        'hold': 0.08,
        'recovery': 0.65,
      },
    ),
    LensDistortionPreset(
      id: 'LD012',
      name: 'Elastic Lens',
      motionClass: EffectMotionClass.dynamicEffect,
    ),
    LensDistortionPreset(
      id: 'LD013',
      name: 'Bulge Impact',
      motionClass: EffectMotionClass.dynamicEffect,
    ),
  ];

  static List<LensDistortionPreset> get implemented =>
      all.where((preset) => preset.isImplemented).toList(growable: false);

  static LensDistortionPreset fromId(String? id) => all.firstWhere(
    (preset) => preset.id == id,
    orElse: () => implemented.first,
  );

  static LensDistortionPreset fromMode(double? value) {
    final mode = (value ?? 0).round();
    return implemented.firstWhere(
      (preset) => preset.shaderMode == mode,
      orElse: () => implemented.first,
    );
  }
}

/// FX008 presets define editable temporal after-image starting points.
class EchoMotionPreset {
  const EchoMotionPreset({
    required this.id,
    required this.name,
    required this.description,
    required this.defaults,
    required this.visibleParameterKeys,
    required this.legacyVisibleParameterKeys,
  });

  final String id;
  final String name;
  final String description;
  final Map<String, double> defaults;
  final List<String> visibleParameterKeys;
  final List<String> legacyVisibleParameterKeys;

  static const legacyParameterKeys = [
    'echoCount',
    'echoSpacingMs',
    'startingIntensity',
    'decay',
    'blendMode',
  ];
  static const commonParameterKeys = [
    ...legacyParameterKeys,
    'trailDurationMs',
    'fadeCurve',
    'syncToBpm',
    'bpm',
    'beatDivision',
    'beatOffset',
    'copyScale',
    'offsetX',
    'offsetY',
    'motionIsolation',
  ];
  static const animatedParameterKeys = [
    ...commonParameterKeys,
    'motionPath',
    'motionAmount',
    'animationCycle',
    'trailBlur',
  ];
  static const popArtParameterKeys = [
    ...animatedParameterKeys,
    'halftoneSize',
    'posterizeLevels',
  ];

  static const symmetricEchoKeys = [
    'leftEnabled',
    'rightEnabled',
    'leftCopies',
    'rightCopies',
    'spacingX',
    'spacingY',
    'startOpacity',
    'opacityDecay',
    'scaleDecay',
    'rotationStep',
    'directionAngle',
    'symmetry',
    'showOriginal',
    'blendMode',
  ];

  static const all = <EchoMotionPreset>[
    EchoMotionPreset(
      id: 'ghost_echo',
      name: 'Ghost Echo',
      description: 'A clean monochrome trail for portraits and smooth motion.',
      visibleParameterKeys: animatedParameterKeys,
      legacyVisibleParameterKeys: legacyParameterKeys,
      defaults: {
        'preset': 0,
        'echoCount': 5,
        'echoSpacingMs': 90,
        'trailDurationMs': 450,
        'fadeCurve': 1,
        'syncToBpm': 0,
        'bpm': 120,
        'beatDivision': 2,
        'beatOffset': 0,
        'startingIntensity': 68,
        'decay': 74,
        'motionIsolation': 68,
        'blendMode': 0,
        'rgbOffset': 0,
        'copyScale': 100,
        'offsetX': 0,
        'offsetY': 0,
        'motionPath': 2,
        'motionAmount': 20,
        'animationCycle': 2.8,
        'trailBlur': 0,
      },
    ),
    EchoMotionPreset(
      id: 'rgb_echo',
      name: 'RGB Echo',
      description:
          'Bold red, green and blue separation for energetic movement.',
      visibleParameterKeys: [...animatedParameterKeys, 'rgbOffset'],
      legacyVisibleParameterKeys: [...legacyParameterKeys, 'rgbOffset'],
      defaults: {
        'preset': 1,
        'echoCount': 5,
        'echoSpacingMs': 65,
        'trailDurationMs': 325,
        'fadeCurve': 1,
        'syncToBpm': 0,
        'bpm': 120,
        'beatDivision': 2,
        'beatOffset': 0,
        'startingIntensity': 82,
        'decay': 70,
        'motionIsolation': 55,
        'blendMode': 0,
        'rgbOffset': 4,
        'spiralRotation': 0,
        'copyScale': 100,
        'offsetX': 0,
        'offsetY': 0,
        'motionPath': 2,
        'motionAmount': 38,
        'animationCycle': 1.8,
        'trailBlur': 0,
      },
    ),
    EchoMotionPreset(
      id: 'spiral_echo',
      name: 'Spiral Echo',
      description:
          'Rotated, expanding copies create a controlled circular trail.',
      visibleParameterKeys: [...animatedParameterKeys, 'spiralRotation'],
      legacyVisibleParameterKeys: [...legacyParameterKeys, 'spiralRotation'],
      defaults: {
        'preset': 2,
        'echoCount': 4,
        'echoSpacingMs': 90,
        'trailDurationMs': 360,
        'fadeCurve': 1,
        'syncToBpm': 0,
        'bpm': 120,
        'beatDivision': 2,
        'beatOffset': 0,
        'startingIntensity': 58,
        'decay': 68,
        'motionIsolation': 42,
        'blendMode': 1,
        'rgbOffset': 0,
        'spiralRotation': 16,
        'copyScale': 128,
        'offsetX': 0,
        'offsetY': 0,
        'motionPath': 4,
        'motionAmount': 38,
        'animationCycle': 2.2,
        'trailBlur': 0,
      },
    ),
    EchoMotionPreset(
      id: 'extreme_echo',
      name: 'Extreme Echo',
      description:
          'Dense, bright trails for fast action and high-impact moments.',
      visibleParameterKeys: animatedParameterKeys,
      legacyVisibleParameterKeys: legacyParameterKeys,
      defaults: {
        'preset': 3,
        'echoCount': 5,
        'echoSpacingMs': 55,
        'trailDurationMs': 275,
        'fadeCurve': 0,
        'syncToBpm': 0,
        'bpm': 120,
        'beatDivision': 2,
        'beatOffset': 0,
        'startingIntensity': 82,
        'decay': 82,
        'motionIsolation': 20,
        'blendMode': 1,
        'rgbOffset': 0,
        'spiralRotation': 0,
        'copyScale': 100,
        'offsetX': 0,
        'offsetY': 0,
        'motionPath': 5,
        'motionAmount': 88,
        'animationCycle': 0.9,
        'trailBlur': 0,
      },
    ),
    EchoMotionPreset(
      id: 'soft_echo',
      name: 'Soft Echo',
      description:
          'A restrained, softened trail for subtle cinematic movement.',
      visibleParameterKeys: animatedParameterKeys,
      legacyVisibleParameterKeys: legacyParameterKeys,
      defaults: {
        'preset': 4,
        'echoCount': 3,
        'echoSpacingMs': 110,
        'trailDurationMs': 330,
        'fadeCurve': 1,
        'syncToBpm': 0,
        'bpm': 120,
        'beatDivision': 2,
        'beatOffset': 0,
        'startingIntensity': 38,
        'decay': 58,
        'motionIsolation': 68,
        'blendMode': 0,
        'rgbOffset': 0,
        'copyScale': 100,
        'offsetX': 0,
        'offsetY': 0,
        'motionPath': 0,
        'motionAmount': 12,
        'animationCycle': 3.8,
        'trailBlur': 22,
      },
    ),
    EchoMotionPreset(
      id: 'liquid_echo',
      name: 'Liquid Echo',
      description:
          'Fluid ripples bend each copy for a liquid motion treatment.',
      visibleParameterKeys: [...animatedParameterKeys, 'liquidFlow'],
      legacyVisibleParameterKeys: legacyParameterKeys,
      defaults: {
        'preset': 5,
        'echoCount': 4,
        'echoSpacingMs': 85,
        'trailDurationMs': 340,
        'fadeCurve': 1,
        'syncToBpm': 0,
        'bpm': 120,
        'beatDivision': 2,
        'beatOffset': 0,
        'startingIntensity': 54,
        'decay': 72,
        'motionIsolation': 48,
        'blendMode': 0,
        'rgbOffset': 0,
        'copyScale': 112,
        'offsetX': 0,
        'offsetY': 0,
        'motionPath': 3,
        'motionAmount': 44,
        'animationCycle': 2.6,
        'trailBlur': 24,
        'liquidFlow': 62,
      },
    ),
    EchoMotionPreset(
      id: 'pop_art_echo',
      name: 'Pop Art Echo',
      description: 'Bold posterized color with a printed halftone dot pattern.',
      visibleParameterKeys: popArtParameterKeys,
      legacyVisibleParameterKeys: legacyParameterKeys,
      defaults: {
        'preset': 6,
        'echoCount': 5,
        'echoSpacingMs': 65,
        'trailDurationMs': 325,
        'fadeCurve': 1,
        'syncToBpm': 0,
        'bpm': 120,
        'beatDivision': 2,
        'beatOffset': 0,
        'startingIntensity': 78,
        'decay': 70,
        'motionIsolation': 32,
        'blendMode': 1,
        'rgbOffset': 2.5,
        'spiralRotation': 0,
        'copyScale': 100,
        'offsetX': 0,
        'offsetY': 0,
        'motionPath': 2,
        'motionAmount': 34,
        'animationCycle': 1.8,
        'trailBlur': 0,
        'liquidFlow': 0,
        'halftoneSize': 9,
        'posterizeLevels': 4,
      },
    ),
    EchoMotionPreset(
      id: 'symmetric_echo',
      name: 'Symmetric Echo',
      description: 'Synchronized spatial copies fan out on both sides and fade with distance.',
      visibleParameterKeys: symmetricEchoKeys,
      legacyVisibleParameterKeys: symmetricEchoKeys,
      defaults: {
        'preset': 7,
        'leftEnabled': 1,
        'rightEnabled': 1,
        'leftCopies': 5,
        'rightCopies': 5,
        'spacingX': 8,
        'spacingY': 0,
        'startOpacity': 80,
        'opacityDecay': 75,
        'scaleDecay': 0,
        'rotationStep': 0,
        'directionAngle': 0,
        'timeDelayMs': 0,
        'symmetry': 1,
        'showOriginal': 1,
        'blendMode': 1,
      },
    ),
  ];

  static EchoMotionPreset fromIndex(double? value) =>
      all[(value ?? 0).round().clamp(0, all.length - 1)];

  static EchoMotionPreset fromId(String? id) =>
      all.firstWhere((preset) => preset.id == id, orElse: () => all.first);
}

/// FX007 profiles share one deterministic camera-transform renderer. Preset
/// changes seed the controls with distinct starting values; users can still
/// tune every exposed motion channel afterward.
class CameraShakePreset {
  const CameraShakePreset({
    required this.id,
    required this.name,
    required this.animationMode,
    required this.defaults,
  });

  final String id;
  final String name;
  final int animationMode; // 0 continuous, 1 burst, 2 impact
  final Map<String, double> defaults;

  static const all = <CameraShakePreset>[
    CameraShakePreset(
      id: 'handheld',
      name: 'Handheld',
      animationMode: 0,
      defaults: {
        'preset': 0,
        'intensity': 65,
        'speed': 1,
        'horizontalAmount': 0.8,
        'verticalAmount': 0.6,
        'rotationAmount': 0.6,
        'zoomAmount': 0,
        'frequency': 1.5,
        'randomness': 88,
        'smoothness': 88,
        'attack': 15,
        'hold': 60,
        'decay': 220,
        'burstProbability': 72,
        'seed': 17,
        'autoZoom': 1,
        'edgeMode': 1,
        'animationMode': 0,
      },
    ),
    CameraShakePreset(
      id: 'earthquake',
      name: 'Earthquake',
      animationMode: 1,
      defaults: {
        'preset': 1,
        'intensity': 78,
        'speed': 1,
        'horizontalAmount': 4,
        'verticalAmount': 3,
        'rotationAmount': 2.5,
        'zoomAmount': 2,
        'frequency': 8,
        'randomness': 42,
        'smoothness': 24,
        'attack': 18,
        'hold': 70,
        'decay': 260,
        'burstProbability': 88,
        'seed': 29,
        'autoZoom': 1,
        'edgeMode': 1,
        'animationMode': 1,
      },
    ),
    CameraShakePreset(
      id: 'horizontal_shake',
      name: 'Horizontal Shake',
      animationMode: 0,
      defaults: {
        'preset': 2,
        'intensity': 68,
        'speed': 1,
        'horizontalAmount': 3,
        'verticalAmount': 0,
        'rotationAmount': 0,
        'zoomAmount': 0,
        'frequency': 6,
        'randomness': 35,
        'smoothness': 42,
        'attack': 15,
        'hold': 60,
        'decay': 180,
        'burstProbability': 72,
        'seed': 41,
        'autoZoom': 1,
        'edgeMode': 1,
        'animationMode': 0,
      },
    ),
    CameraShakePreset(
      id: 'vertical_shake',
      name: 'Vertical Shake',
      animationMode: 0,
      defaults: {
        'preset': 3,
        'intensity': 68,
        'speed': 1,
        'horizontalAmount': 0,
        'verticalAmount': 3,
        'rotationAmount': 0,
        'zoomAmount': 0,
        'frequency': 6,
        'randomness': 35,
        'smoothness': 42,
        'attack': 15,
        'hold': 60,
        'decay': 180,
        'burstProbability': 72,
        'seed': 53,
        'autoZoom': 1,
        'edgeMode': 1,
        'animationMode': 0,
      },
    ),
    CameraShakePreset(
      id: 'bass_shake',
      name: 'Bass Shake',
      animationMode: 2,
      defaults: {
        'preset': 4,
        'intensity': 70,
        'speed': 1,
        'horizontalAmount': 1.5,
        'verticalAmount': 2.5,
        'rotationAmount': 1,
        'zoomAmount': 3,
        'frequency': 2,
        'randomness': 35,
        'smoothness': 70,
        'attack': 15,
        'hold': 45,
        'decay': 260,
        'burstProbability': 100,
        'seed': 67,
        'autoZoom': 1,
        'edgeMode': 1,
        'animationMode': 2,
      },
    ),
    CameraShakePreset(
      id: 'impact_shake',
      name: 'Impact Shake',
      animationMode: 2,
      defaults: {
        'preset': 5,
        'intensity': 82,
        'speed': 1,
        'horizontalAmount': 6,
        'verticalAmount': 4,
        'rotationAmount': 5,
        'zoomAmount': 5,
        'frequency': 9,
        'randomness': 46,
        'smoothness': 42,
        'attack': 10,
        'hold': 25,
        'decay': 340,
        'burstProbability': 100,
        'seed': 79,
        'autoZoom': 1,
        'edgeMode': 1,
        'animationMode': 2,
      },
    ),
    CameraShakePreset(
      id: 'rotational_shake',
      name: 'Rotational Shake',
      animationMode: 0,
      defaults: {
        'preset': 6,
        'intensity': 66,
        'speed': 1,
        'horizontalAmount': 0,
        'verticalAmount': 0,
        'rotationAmount': 5,
        'zoomAmount': 0,
        'frequency': 4,
        'randomness': 28,
        'smoothness': 58,
        'attack': 15,
        'hold': 60,
        'decay': 180,
        'burstProbability': 72,
        'seed': 97,
        'autoZoom': 1,
        'edgeMode': 1,
        'animationMode': 0,
      },
    ),
    CameraShakePreset(
      id: 'zoom_shake',
      name: 'Zoom Shake',
      animationMode: 0,
      defaults: {
        'preset': 7,
        'intensity': 65,
        'speed': 1,
        'horizontalAmount': 0.5,
        'verticalAmount': 0.5,
        'rotationAmount': 0,
        'zoomAmount': 12,
        'frequency': 3,
        'randomness': 30,
        'smoothness': 80,
        'attack': 15,
        'hold': 60,
        'decay': 220,
        'burstProbability': 72,
        'seed': 109,
        'autoZoom': 1,
        'edgeMode': 1,
        'animationMode': 0,
      },
    ),
    CameraShakePreset(
      id: 'cinematic_shake',
      name: 'Cinematic Shake',
      animationMode: 0,
      defaults: {
        'preset': 8,
        'intensity': 55,
        'speed': 1,
        'horizontalAmount': 0.4,
        'verticalAmount': 0.3,
        'rotationAmount': 0.3,
        'zoomAmount': 0,
        'frequency': 0.7,
        'randomness': 82,
        'smoothness': 96,
        'attack': 15,
        'hold': 60,
        'decay': 300,
        'burstProbability': 72,
        'seed': 127,
        'autoZoom': 1,
        'edgeMode': 1,
        'animationMode': 0,
      },
    ),
    CameraShakePreset(
      id: 'chaos_shake',
      name: 'Chaos Shake',
      animationMode: 1,
      defaults: {
        'preset': 9,
        'intensity': 88,
        'speed': 1,
        'horizontalAmount': 7,
        'verticalAmount': 6,
        'rotationAmount': 8,
        'zoomAmount': 8,
        'frequency': 10,
        'randomness': 72,
        'smoothness': 12,
        'attack': 10,
        'hold': 60,
        'decay': 240,
        'burstProbability': 92,
        'seed': 149,
        'autoZoom': 1,
        'edgeMode': 1,
        'animationMode': 1,
      },
    ),
  ];

  static CameraShakePreset fromId(String? id) =>
      all.firstWhere((preset) => preset.id == id, orElse: () => all.first);

  static CameraShakePreset fromIndex(double? value) =>
      all[(value ?? 0).round().clamp(0, all.length - 1)];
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
    this.description,
  });

  final String key;
  final String label;
  final double minimum;
  final double maximum;
  final double defaultValue;
  final EffectParameterKind kind;
  final String unit;
  final List<String> choices;
  final String? description;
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
    algorithmVersion: 3,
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
        defaultValue: 25,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'redOffsetX',
        label: 'Red X Offset',
        minimum: -200,
        maximum: 200,
        defaultValue: 100,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'redOffsetY',
        label: 'Red Y Offset',
        minimum: -200,
        maximum: 200,
        defaultValue: 0,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'greenOffsetX',
        label: 'Green X Offset',
        minimum: -200,
        maximum: 200,
        defaultValue: 0,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'greenOffsetY',
        label: 'Green Y Offset',
        minimum: -200,
        maximum: 200,
        defaultValue: 0,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'blueOffsetX',
        label: 'Blue X Offset',
        minimum: -200,
        maximum: 200,
        defaultValue: -100,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'blueOffsetY',
        label: 'Blue Y Offset',
        minimum: -200,
        maximum: 200,
        defaultValue: 0,
        unit: '%',
      ),
      // Internal normalization cap, resolved from the selected preset.
      EffectParameterDefinition(
        key: 'maxDisplacementRatio',
        label: 'Maximum Displacement Ratio',
        minimum: 0.005,
        maximum: 0.08,
        defaultValue: 0.04,
        unit: 'ratio',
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
        defaultValue: 0,
      ),
      EffectParameterDefinition(
        key: 'seed',
        label: 'Seed',
        minimum: 0,
        maximum: 9999,
        defaultValue: 1,
        kind: EffectParameterKind.integer,
      ),
      EffectParameterDefinition(
        key: 'radialCenterX',
        label: 'Center X',
        minimum: 0,
        maximum: 100,
        defaultValue: 50,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'radialCenterY',
        label: 'Center Y',
        minimum: 0,
        maximum: 100,
        defaultValue: 50,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'falloff',
        label: 'Falloff',
        minimum: 0.1,
        maximum: 4,
        defaultValue: 1.5,
      ),
      EffectParameterDefinition(
        key: 'randomness',
        label: 'Randomness',
        minimum: 0,
        maximum: 100,
        defaultValue: 50,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'burstProbability',
        label: 'Burst Probability',
        minimum: 0,
        maximum: 100,
        defaultValue: 30,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'burstFrequency',
        label: 'Burst Frequency',
        minimum: 1,
        maximum: 30,
        defaultValue: 8,
        unit: ' Hz',
      ),
      EffectParameterDefinition(
        key: 'attack',
        label: 'Attack',
        minimum: 0,
        maximum: 100,
        defaultValue: 10,
        unit: ' ms',
      ),
      EffectParameterDefinition(
        key: 'hold',
        label: 'Hold',
        minimum: 0,
        maximum: 250,
        defaultValue: 30,
        unit: ' ms',
      ),
      EffectParameterDefinition(
        key: 'recovery',
        label: 'Recovery',
        minimum: 1,
        maximum: 500,
        defaultValue: 80,
        unit: ' ms',
      ),
      EffectParameterDefinition(
        key: 'shakeHorizontal',
        label: 'Horizontal Motion',
        minimum: 0,
        maximum: 100,
        defaultValue: 70,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'shakeVertical',
        label: 'Vertical Motion',
        minimum: 0,
        maximum: 100,
        defaultValue: 60,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'pulseMinimum',
        label: 'Minimum Pulse',
        minimum: 0,
        maximum: 100,
        defaultValue: 20,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'pulseFrequency',
        label: 'Pulse Frequency',
        minimum: 0.1,
        maximum: 8,
        defaultValue: 1.2,
        unit: ' Hz',
      ),
      EffectParameterDefinition(
        key: 'phase',
        label: 'Phase',
        minimum: 0,
        maximum: 360,
        defaultValue: 0,
        unit: '°',
      ),
      EffectParameterDefinition(
        key: 'orbitDirection',
        label: 'Orbit Direction',
        minimum: 0,
        maximum: 1,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Clockwise', 'Counterclockwise'],
      ),
      EffectParameterDefinition(
        key: 'edgeMode',
        label: 'Edge Mode',
        minimum: 0,
        maximum: 1,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Clamp', 'Mirror'],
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
    algorithmVersion: 5,
    parameters: [
      EffectParameterDefinition(
        key: 'preset',
        label: 'Preset',
        minimum: 0,
        maximum: 9,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: [
          'Cyber Glitch',
          'Vertical Tear',
          'VHS Signal',
          'Digital Blocks',
          'Glitch Impact',
          'Signal Failure',
          'RGB Chaos',
          'Data Error',
          'Screen Break',
          'Cinematic Glitch',
        ],
      ),
      EffectParameterDefinition(
        key: 'intensity',
        label: 'Intensity',
        minimum: 0,
        maximum: 100,
        defaultValue: 35,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'strengthProfile',
        label: 'Strength Profile',
        minimum: 0,
        maximum: 3,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Soft', 'Normal', 'Hard', 'Extreme'],
      ),
      EffectParameterDefinition(
        key: 'renderMode',
        label: 'Rendering Mode',
        minimum: 0,
        maximum: 3,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Distortion Only', 'Graphic Overlay', 'Composite'],
      ),
      EffectParameterDefinition(
        key: 'overlayBlendMode',
        label: 'Overlay Blend',
        minimum: 0,
        maximum: 2,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Normal', 'Screen', 'Additive'],
      ),
      EffectParameterDefinition(
        key: 'proceduralAmount',
        label: 'Experimental Graphic Amount',
        minimum: 0,
        maximum: 100,
        defaultValue: 0,
        unit: '%',
      ),
      // Independent FX003 V2 streak-module controls. The module is opt-in;
      // projects saved before this key was introduced remain unchanged.
      EffectParameterDefinition(
        key: 'digitalStreakEnabled',
        label: 'Digital Streak Generator',
        minimum: 0,
        maximum: 1,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Off', 'On'],
      ),
      EffectParameterDefinition(
        key: 'digitalStreakDensity',
        label: 'Digital Streak Density',
        minimum: 0,
        maximum: 4,
        defaultValue: 2,
        kind: EffectParameterKind.integer,
      ),
      EffectParameterDefinition(
        key: 'digitalStreakAmount',
        label: 'Digital Streak Amount',
        minimum: 0,
        maximum: 100,
        defaultValue: 55,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'digitalStreakLength',
        label: 'Digital Streak Length',
        minimum: 3,
        maximum: 65,
        defaultValue: 34,
        unit: '% frame width',
      ),
      EffectParameterDefinition(
        key: 'digitalStreakThickness',
        label: 'Digital Streak Thickness',
        minimum: 1,
        maximum: 8,
        defaultValue: 2,
        unit: ' px @1080p',
      ),
      EffectParameterDefinition(
        key: 'digitalStreakLifetime',
        label: 'Digital Streak Lifetime',
        minimum: 80,
        maximum: 900,
        defaultValue: 420,
        kind: EffectParameterKind.integer,
        unit: ' ms',
      ),
      EffectParameterDefinition(
        key: 'digitalStreakGlow',
        label: 'Digital Streak Glow',
        minimum: 0,
        maximum: 100,
        defaultValue: 35,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'digitalStreakPalette',
        label: 'Digital Streak Palette',
        minimum: 0,
        maximum: 3,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Neon', 'Cool', 'Warm', 'Monochrome'],
      ),
      EffectParameterDefinition(
        key: 'digitalStreakDirectionVariation',
        label: 'Streak Direction Variation',
        minimum: 0,
        maximum: 100,
        defaultValue: 15,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'speed',
        label: 'Speed',
        minimum: 0,
        maximum: 1,
        defaultValue: 0.65,
      ),
      EffectParameterDefinition(
        key: 'animationMode',
        label: 'Animation',
        minimum: 0,
        maximum: 2,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Continuous', 'Burst', 'Impact'],
      ),
      EffectParameterDefinition(
        key: 'sliceAmount',
        label: 'Slice Amount',
        minimum: 0,
        maximum: 100,
        defaultValue: 55,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'sliceDensity',
        label: 'Slice Density',
        minimum: 1,
        maximum: 64,
        defaultValue: 28,
        kind: EffectParameterKind.integer,
      ),
      EffectParameterDefinition(
        key: 'sliceProbability',
        label: 'Slice Probability',
        minimum: 0,
        maximum: 100,
        defaultValue: 48,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'verticalSliceAmount',
        label: 'Vertical Slice',
        minimum: 0,
        maximum: 100,
        defaultValue: 18,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'stretchAmount',
        label: 'Stretch Amount',
        minimum: 0,
        maximum: 100,
        defaultValue: 0,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'stretchDirection',
        label: 'Stretch Direction',
        minimum: 0,
        maximum: 1,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Horizontal', 'Vertical'],
      ),
      EffectParameterDefinition(
        key: 'stretchRegionCount',
        label: 'Stretch Regions',
        minimum: 1,
        maximum: 6,
        defaultValue: 3,
        kind: EffectParameterKind.integer,
      ),
      EffectParameterDefinition(
        key: 'stretchAnchor',
        label: 'Stretch Anchor',
        minimum: 0,
        maximum: 2,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Center', 'Leading Edge', 'Trailing Edge'],
      ),
      EffectParameterDefinition(
        key: 'stretchSoftness',
        label: 'Stretch Edge Softness',
        minimum: 0,
        maximum: 50,
        defaultValue: 0,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'noiseColorMode',
        label: 'Noise Color',
        minimum: 0,
        maximum: 1,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Monochrome', 'Colored'],
      ),
      EffectParameterDefinition(
        key: 'blockSize',
        label: 'Block Size (1080p)',
        minimum: 4,
        maximum: 128,
        defaultValue: 32,
        kind: EffectParameterKind.integer,
        unit: ' px @1080p',
      ),
      EffectParameterDefinition(
        key: 'blockProbability',
        label: 'Block Probability',
        minimum: 0,
        maximum: 100,
        defaultValue: 24,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'blockBehavior',
        label: 'Block Behavior',
        minimum: 0,
        maximum: 2,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Displace', 'Repeat Fragments', 'Color Corruption'],
      ),
      EffectParameterDefinition(
        key: 'blockAspect',
        label: 'Block Shape',
        minimum: 0,
        maximum: 2,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Square', 'Wide', 'Tall'],
      ),
      EffectParameterDefinition(
        key: 'rgbAmount',
        label: 'RGB Amount',
        minimum: 0,
        maximum: 100,
        defaultValue: 55,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'blurAmount',
        label: 'Directional Blur',
        minimum: 0,
        maximum: 100,
        defaultValue: 18,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'blurQuality',
        label: 'Blur Quality',
        minimum: 0,
        maximum: 2,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Performance', 'Balanced', 'High Quality'],
      ),
      EffectParameterDefinition(
        key: 'scanlineStrength',
        label: 'Scanline Strength',
        minimum: 0,
        maximum: 100,
        defaultValue: 4,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'scanlineDensity',
        label: 'Scanline Density',
        minimum: 1,
        maximum: 600,
        defaultValue: 240,
        kind: EffectParameterKind.integer,
      ),
      EffectParameterDefinition(
        key: 'scanlineThickness',
        label: 'Scanline Thickness',
        minimum: 1,
        maximum: 50,
        defaultValue: 18,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'scanlineSpeed',
        label: 'Scanline Scroll Speed',
        minimum: 0,
        maximum: 20,
        defaultValue: 0,
        unit: ' lines/s',
      ),
      EffectParameterDefinition(
        key: 'noiseStreakAmount',
        label: 'Signal Streaks',
        minimum: 0,
        maximum: 100,
        defaultValue: 0,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'edgeMode',
        label: 'Edge Mode',
        minimum: 0,
        maximum: 1,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Clamp', 'Mirror'],
      ),
      EffectParameterDefinition(
        key: 'waveAmount',
        label: 'Wave Amount',
        minimum: 0,
        maximum: 100,
        defaultValue: 0,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'waveFrequency',
        label: 'Wave Frequency',
        minimum: 1,
        maximum: 40,
        defaultValue: 7,
        kind: EffectParameterKind.integer,
      ),
      EffectParameterDefinition(
        key: 'quantization',
        label: 'Color Quantization',
        minimum: 0,
        maximum: 100,
        defaultValue: 0,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'direction',
        label: 'Direction',
        minimum: 0,
        maximum: 360,
        defaultValue: 0,
        unit: 'Â°',
      ),
      EffectParameterDefinition(
        key: 'randomness',
        label: 'Randomness',
        minimum: 0,
        maximum: 100,
        defaultValue: 65,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'spatialJitterAmount',
        label: 'Spatial Jitter',
        minimum: 0,
        maximum: 100,
        defaultValue: 0,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'burstProbability',
        label: 'Event Probability',
        minimum: 0,
        maximum: 100,
        defaultValue: 45,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'burstFrequency',
        label: 'Event Frequency',
        minimum: 0.25,
        maximum: 30,
        defaultValue: 4,
        unit: ' Hz',
      ),
      EffectParameterDefinition(
        key: 'attack',
        label: 'Attack',
        minimum: 0,
        maximum: 500,
        defaultValue: 15,
        unit: ' ms',
      ),
      EffectParameterDefinition(
        key: 'hold',
        label: 'Hold',
        minimum: 0,
        maximum: 500,
        defaultValue: 60,
        unit: ' ms',
      ),
      EffectParameterDefinition(
        key: 'recovery',
        label: 'Recovery',
        minimum: 1,
        maximum: 1000,
        defaultValue: 100,
        unit: ' ms',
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

  static const lensDistortion = EffectDefinition(
    id: 'FX012',
    name: 'Lens Distortion',
    category: 'Distortion',
    algorithmVersion: 3,
    parameters: [
      EffectParameterDefinition(
        key: 'mode',
        label: 'Preset',
        minimum: 0,
        maximum: 3,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Bulge', 'Pinch', 'Fisheye Pulse', 'Vortex Spin'],
      ),
      EffectParameterDefinition(
        key: 'intensity',
        label: 'Intensity',
        minimum: 0,
        maximum: 100,
        defaultValue: 60,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'radius',
        label: 'Radius',
        minimum: 5,
        maximum: 200,
        defaultValue: 75,
        unit: '% of short side',
      ),
      EffectParameterDefinition(
        key: 'centerX',
        label: 'Center X',
        minimum: 0,
        maximum: 100,
        defaultValue: 50,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'centerY',
        label: 'Center Y',
        minimum: 0,
        maximum: 100,
        defaultValue: 50,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'falloff',
        label: 'Falloff',
        minimum: 0.5,
        maximum: 5,
        defaultValue: 2,
      ),
      EffectParameterDefinition(
        key: 'zoomCompensation',
        label: 'Zoom Compensation',
        minimum: 0.5,
        maximum: 3,
        defaultValue: 1,
      ),
      EffectParameterDefinition(
        key: 'edgeMode',
        label: 'Edge Mode',
        minimum: 0,
        maximum: 3,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Clamp', 'Mirror', 'Repeat', 'Transparent'],
      ),
      EffectParameterDefinition(
        key: 'frequency',
        label: 'Frequency',
        minimum: 0.1,
        maximum: 6,
        defaultValue: 1,
        unit: ' Hz',
      ),
      EffectParameterDefinition(
        key: 'speed',
        label: 'Speed',
        minimum: 0,
        maximum: 4,
        defaultValue: 1,
        unit: 'x',
      ),
      EffectParameterDefinition(
        key: 'vortexMode',
        label: 'Spin Mode',
        minimum: 0,
        maximum: 4,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: [
          'Oscillating Spin',
          'Clockwise Pulse',
          'Counterclockwise Pulse',
          'Elastic Spin',
          'Spin Impact',
        ],
      ),
      EffectParameterDefinition(
        key: 'pulseMode',
        label: 'Pulse Mode',
        minimum: 0,
        maximum: 4,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: [
          'Smooth Pulse',
          'Hard Pulse',
          'Double Pulse',
          'Elastic Pulse',
          'Impact Pulse',
        ],
      ),
      EffectParameterDefinition(
        key: 'twistAngle',
        label: 'Twist Angle',
        minimum: 0,
        maximum: 1080,
        defaultValue: 360,
        unit: '°',
      ),
      EffectParameterDefinition(
        key: 'maxLensAngle',
        label: 'Maximum Lens Angle',
        minimum: 0,
        maximum: 1.35,
        defaultValue: 1.1,
        unit: ' rad',
      ),
      EffectParameterDefinition(
        key: 'pulseSharpness',
        label: 'Pulse Sharpness',
        minimum: 1,
        maximum: 8,
        defaultValue: 2,
      ),
      EffectParameterDefinition(
        key: 'minimumDistortion',
        label: 'Minimum Distortion',
        minimum: 0,
        maximum: 100,
        defaultValue: 0,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'doublePulseStrength',
        label: 'Second Pulse Strength',
        minimum: 0,
        maximum: 100,
        defaultValue: 60,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'damping',
        label: 'Damping',
        minimum: 0.5,
        maximum: 10,
        defaultValue: 3,
      ),
      EffectParameterDefinition(
        key: 'attack',
        label: 'Attack',
        minimum: 0.02,
        maximum: 1,
        defaultValue: 0.15,
        unit: ' s',
      ),
      EffectParameterDefinition(
        key: 'hold',
        label: 'Hold',
        minimum: 0,
        maximum: 0.5,
        defaultValue: 0.08,
        unit: ' s',
      ),
      EffectParameterDefinition(
        key: 'recovery',
        label: 'Recovery',
        minimum: 0.05,
        maximum: 2,
        defaultValue: 0.65,
        unit: ' s',
      ),
      EffectParameterDefinition(
        key: 'direction',
        label: 'Direction',
        minimum: 0,
        maximum: 1,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Clockwise', 'Counterclockwise'],
      ),
      EffectParameterDefinition(
        key: 'easing',
        label: 'Easing',
        minimum: 0,
        maximum: 4,
        defaultValue: 4,
        kind: EffectParameterKind.choice,
        choices: ['Linear', 'Ease In', 'Ease Out', 'Ease In-Out', 'Smooth'],
      ),
    ],
  );

  static const cameraShake = EffectDefinition(
    id: 'FX007',
    name: 'Camera Shake',
    category: 'Motion',
    algorithmVersion: 2,
    parameters: [
      EffectParameterDefinition(
        key: 'preset',
        label: 'Preset',
        minimum: 0,
        maximum: 9,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: [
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
        key: 'speed',
        label: 'Speed',
        minimum: 0,
        maximum: 2,
        defaultValue: 1,
        unit: 'x',
      ),
      EffectParameterDefinition(
        key: 'animationMode',
        label: 'Animation Mode',
        minimum: 0,
        maximum: 2,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Continuous', 'Burst', 'Impact'],
      ),
      EffectParameterDefinition(
        key: 'autoZoom',
        label: 'Auto Zoom',
        minimum: 0,
        maximum: 3,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Off', 'Dynamic Coverage', 'Stable Crop', 'Smooth Adaptive'],
      ),
      EffectParameterDefinition(
        key: 'horizontalAmount',
        label: 'Horizontal Amount',
        minimum: 0,
        maximum: 15,
        defaultValue: 0.8,
        unit: '% frame width',
      ),
      EffectParameterDefinition(
        key: 'verticalAmount',
        label: 'Vertical Amount',
        minimum: 0,
        maximum: 15,
        defaultValue: 0.6,
        unit: '% frame height',
      ),
      EffectParameterDefinition(
        key: 'rotationAmount',
        label: 'Rotation',
        minimum: 0,
        maximum: 20,
        defaultValue: 0.6,
        unit: '°',
      ),
      EffectParameterDefinition(
        key: 'zoomAmount',
        label: 'Zoom Amount',
        minimum: 0,
        maximum: 40,
        defaultValue: 0,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'frequency',
        label: 'Frequency',
        minimum: 0.1,
        maximum: 20,
        defaultValue: 1.5,
        unit: ' Hz',
      ),
      EffectParameterDefinition(
        key: 'randomness',
        label: 'Randomness',
        minimum: 0,
        maximum: 100,
        defaultValue: 88,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'smoothness',
        label: 'Smoothness',
        minimum: 0,
        maximum: 100,
        defaultValue: 88,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'attack',
        label: 'Attack',
        minimum: 0,
        maximum: 500,
        defaultValue: 15,
        unit: ' ms',
      ),
      EffectParameterDefinition(
        key: 'hold',
        label: 'Hold',
        minimum: 0,
        maximum: 2000,
        defaultValue: 60,
        unit: ' ms',
      ),
      EffectParameterDefinition(
        key: 'decay',
        label: 'Decay',
        minimum: 20,
        maximum: 2000,
        defaultValue: 220,
        unit: ' ms',
      ),
      EffectParameterDefinition(
        key: 'burstProbability',
        label: 'Burst Probability',
        minimum: 0,
        maximum: 100,
        defaultValue: 72,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'seed',
        label: 'Seed',
        minimum: 0,
        maximum: 9999,
        defaultValue: 17,
        kind: EffectParameterKind.integer,
      ),
      EffectParameterDefinition(
        key: 'edgeMode',
        label: 'Edge Mode',
        minimum: 0,
        maximum: 2,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Clamp', 'Mirror', 'Transparent'],
      ),
      EffectParameterDefinition(
        key: 'strengthProfile',
        label: 'Strength Profile',
        minimum: 0,
        maximum: 3,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Soft', 'Normal', 'Hard', 'Extreme'],
      ),
      EffectParameterDefinition(
        key: 'frequencyVariation',
        label: 'Frequency Variation',
        minimum: 0,
        maximum: 100,
        defaultValue: 35,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'amplitudeVariation',
        label: 'Amplitude Variation',
        minimum: 0,
        maximum: 100,
        defaultValue: 25,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'directionVariation',
        label: 'Direction Variation',
        minimum: 0,
        maximum: 100,
        defaultValue: 30,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'motionPath',
        label: 'Motion Path',
        minimum: 0,
        maximum: 6,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: [
          'Preset',
          'Horizontal',
          'Vertical',
          'Diagonal',
          'Circular',
          'Elliptical',
          'Organic',
        ],
      ),
      EffectParameterDefinition(
        key: 'driftAmount',
        label: 'Drift Amount',
        minimum: 0,
        maximum: 100,
        defaultValue: 30,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'vibrationAmount',
        label: 'Vibration Amount',
        minimum: 0,
        maximum: 100,
        defaultValue: 25,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'channelVariation',
        label: 'Channel Variation',
        minimum: 0,
        maximum: 100,
        defaultValue: 25,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'impactRebound',
        label: 'Impact Rebound',
        minimum: 0,
        maximum: 100,
        defaultValue: 30,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'damping',
        label: 'Damping',
        minimum: 0.5,
        maximum: 20,
        defaultValue: 7,
      ),
      EffectParameterDefinition(
        key: 'animationCurve',
        label: 'Animation Curve',
        minimum: 0,
        maximum: 6,
        defaultValue: 4,
        kind: EffectParameterKind.choice,
        choices: [
          'Linear',
          'Ease In',
          'Ease Out',
          'Ease In-Out',
          'Smoothstep',
          'Exponential Decay',
          'Damped Bounce',
        ],
      ),
    ],
  );

  static const motionBlur = EffectDefinition(
    id: 'FX004',
    name: 'Motion Blur',
    category: 'Motion',
    // V2 adds a clip-motion source so FX004 no longer needs FX007.
    // fromMap keeps stored V1 projects on their original renderer.
    algorithmVersion: 2,
    parameters: [
      EffectParameterDefinition(
        key: 'motionSource',
        label: 'Motion Source',
        minimum: 0,
        maximum: 2,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Automatic', 'Transform', 'Optical Flow'],
      ),
      EffectParameterDefinition(
        key: 'strength',
        label: 'Blur Strength',
        minimum: 0,
        maximum: 200,
        defaultValue: 100,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'shutterAngle',
        label: 'Shutter Angle',
        minimum: 0,
        maximum: 360,
        defaultValue: 180,
        unit: '°',
      ),
      EffectParameterDefinition(
        key: 'quality',
        label: 'Quality',
        minimum: 0,
        maximum: 3,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Performance', 'Balanced', 'High', 'Ultra'],
      ),
      EffectParameterDefinition(
        key: 'shutterPhase',
        label: 'Shutter Phase',
        minimum: 0,
        maximum: 2,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Leading', 'Centered', 'Trailing'],
      ),
      EffectParameterDefinition(
        key: 'maximumBlur',
        label: 'Maximum Blur',
        minimum: 0,
        maximum: 20,
        defaultValue: 10,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'adaptiveSampling',
        label: 'Adaptive Sampling',
        minimum: 0,
        maximum: 1,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Off', 'On'],
      ),
      EffectParameterDefinition(
        key: 'edgeMode',
        label: 'Edge Mode',
        minimum: 0,
        maximum: 3,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Auto', 'Mirror', 'Clamp', 'Transparent'],
      ),
    ],
  );

  static const echoMotionTrails = EffectDefinition(
    id: 'FX008',
    name: 'Echo & Motion Trails',
    category: 'Motion',
    algorithmVersion: 11,
    parameters: [
      EffectParameterDefinition(
        key: 'preset',
        label: 'Look',
        minimum: 0,
        maximum: 7,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: [
          'Ghost Echo',
          'RGB Echo',
          'Spiral Echo',
          'Extreme Echo',
          'Soft Echo',
          'Liquid Echo',
          'Pop Art Echo',
          'Symmetric Echo',
        ],
      ),
      EffectParameterDefinition(
        key: 'echoCount',
        label: 'Trail Copies',
        minimum: 1,
        maximum: 5,
        defaultValue: 4,
        kind: EffectParameterKind.integer,
        description: 'How many earlier frames appear behind the current frame.',
      ),
      EffectParameterDefinition(
        key: 'echoSpacingMs',
        label: 'Time Between Copies',
        minimum: 20,
        maximum: 500,
        defaultValue: 80,
        unit: 'ms',
        kind: EffectParameterKind.integer,
        description:
            'Larger delays spread the trail farther across the motion.',
      ),
      EffectParameterDefinition(
        key: 'trailDurationMs',
        label: 'Trail Duration',
        minimum: 100,
        maximum: 2500,
        defaultValue: 400,
        unit: ' ms',
        kind: EffectParameterKind.integer,
        description: 'Total time covered by all trail copies.',
      ),
      EffectParameterDefinition(
        key: 'startingIntensity',
        label: 'First Copy Strength',
        minimum: 0,
        maximum: 100,
        defaultValue: 55,
        unit: '%',
        description: 'Strength of the nearest earlier frame in the trail.',
      ),
      EffectParameterDefinition(
        key: 'decay',
        label: 'Trail Persistence',
        minimum: 0,
        maximum: 100,
        defaultValue: 65,
        unit: '%',
        description: 'Higher values keep older copies visible for longer.',
      ),
      EffectParameterDefinition(
        key: 'fadeCurve',
        label: 'Fade Profile',
        minimum: 0,
        maximum: 2,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Linear', 'Smooth', 'Quick Fade'],
        description: 'Controls how trail strength drops from copy to copy.',
      ),
      EffectParameterDefinition(
        key: 'syncToBpm',
        label: 'Sync to BPM',
        minimum: 0,
        maximum: 1,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Off', 'On'],
        description: 'Locks one motion cycle to each music beat.',
      ),
      EffectParameterDefinition(
        key: 'bpm',
        label: 'BPM',
        minimum: 40,
        maximum: 240,
        defaultValue: 120,
        kind: EffectParameterKind.integer,
        description: 'Set the music tempo manually.',
      ),
      EffectParameterDefinition(
        key: 'beatDivision',
        label: 'Beat Division',
        minimum: 0,
        maximum: 4,
        defaultValue: 2,
        kind: EffectParameterKind.choice,
        choices: ['1/4 Beat', '1/2 Beat', '1 Beat', '2 Beats', '4 Beats'],
        description: 'Set how many beats each animation cycle spans.',
      ),
      EffectParameterDefinition(
        key: 'beatOffset',
        label: 'Beat Offset',
        minimum: 0,
        maximum: 100,
        defaultValue: 0,
        unit: '%',
        kind: EffectParameterKind.integer,
        description: 'Shift the cycle to line it up with the music.',
      ),
      EffectParameterDefinition(
        key: 'motionIsolation',
        label: 'Motion Isolation',
        minimum: 0,
        maximum: 100,
        defaultValue: 55,
        unit: '%',
        description: 'Reduces trail opacity in areas that changed very little between frames.',
      ),
      EffectParameterDefinition(
        key: 'blendMode',
        label: 'Blend Mode',
        minimum: 0,
        maximum: 3,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Normal', 'Screen', 'Additive', 'Lighten'],
        description:
            'Blend averages colors; Screen brightens; Add boosts highlights.',
      ),
      EffectParameterDefinition(
        key: 'rgbOffset',
        label: 'Color Separation',
        minimum: 0,
        maximum: 5,
        defaultValue: 0,
        unit: '%',
        description: 'Moves RGB trail copies apart horizontally for stronger color edges.',
      ),
      EffectParameterDefinition(
        key: 'copyScale',
        label: 'Oldest Copy Scale',
        minimum: 50,
        maximum: 200,
        defaultValue: 100,
        unit: '%',
        description:
            'Scales the oldest copy; newer copies step gradually toward 100%.',
      ),
      EffectParameterDefinition(
        key: 'offsetX',
        label: 'Trail Position X',
        minimum: -100,
        maximum: 100,
        defaultValue: 0,
        unit: '%',
        description: 'Moves older copies horizontally; 0% keeps them aligned.',
      ),
      EffectParameterDefinition(
        key: 'offsetY',
        label: 'Trail Position Y',
        minimum: -100,
        maximum: 100,
        defaultValue: 0,
        unit: '%',
        description: 'Moves older copies vertically; 0% keeps them aligned.',
      ),
      EffectParameterDefinition(
        key: 'spiralRotation',
        label: 'Rotation per Copy',
        minimum: -45,
        maximum: 45,
        defaultValue: 0,
        unit: '\u00B0',
        description: 'Adds this much rotation to each successive trail copy.',
      ),
      EffectParameterDefinition(
        key: 'motionPath',
        label: 'Motion Path',
        minimum: 0,
        maximum: 5,
        defaultValue: 2,
        kind: EffectParameterKind.choice,
        choices: [
          'Horizontal',
          'Vertical',
          'Diagonal',
          'Radial',
          'Spiral',
          'Multidirectional',
        ],
        description: 'Choose the direction the echo copies travel.',
      ),
      EffectParameterDefinition(
        key: 'motionAmount',
        label: 'Motion Amount',
        minimum: 0,
        maximum: 100,
        defaultValue: 20,
        unit: '%',
        description: 'Sets how far copies drift from the original image.',
      ),
      EffectParameterDefinition(
        key: 'animationCycle',
        label: 'Animation Cycle',
        minimum: 0.5,
        maximum: 8,
        defaultValue: 2.8,
        unit: 's',
        description:
            'Controls the time for a smooth movement and return cycle.',
      ),
      EffectParameterDefinition(
        key: 'trailBlur',
        label: 'Trail Blur',
        minimum: 0,
        maximum: 100,
        defaultValue: 12,
        unit: '%',
        description: 'Adds a short directional smear to each moving copy.',
      ),
      EffectParameterDefinition(
        key: 'liquidFlow',
        label: 'Liquid Flow',
        minimum: 0,
        maximum: 100,
        defaultValue: 62,
        unit: '%',
        description:
            'Controls the smooth ripple applied to Liquid Echo copies.',
      ),
      EffectParameterDefinition(
        key: 'halftoneSize',
        label: 'Dot Size',
        minimum: 3,
        maximum: 24,
        defaultValue: 9,
        unit: 'px',
        kind: EffectParameterKind.integer,
        description: 'Sets the size of the printed halftone dots.',
      ),
      EffectParameterDefinition(
        key: 'posterizeLevels',
        label: 'Color Levels',
        minimum: 2,
        maximum: 8,
        defaultValue: 4,
        kind: EffectParameterKind.integer,
        description: 'Fewer levels create flatter, bolder pop-art colors.',
      ),
      EffectParameterDefinition(
        key: 'timeDelayMs',
        label: 'Time Delay',
        minimum: 0,
        maximum: 500,
        defaultValue: 0,
        unit: 'ms',
        kind: EffectParameterKind.integer,
        description: 'Disabled until same-clip temporal sampling is supported.',
      ),
      EffectParameterDefinition(
        key: 'leftEnabled',
        label: 'Left Enabled',
        minimum: 0,
        maximum: 1,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Off', 'On'],
      ),
      EffectParameterDefinition(
        key: 'rightEnabled',
        label: 'Right Enabled',
        minimum: 0,
        maximum: 1,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Off', 'On'],
      ),
      EffectParameterDefinition(
        key: 'leftCopies',
        label: 'Left Copies',
        minimum: 0,
        maximum: 10,
        defaultValue: 5,
        kind: EffectParameterKind.integer,
      ),
      EffectParameterDefinition(
        key: 'rightCopies',
        label: 'Right Copies',
        minimum: 0,
        maximum: 10,
        defaultValue: 5,
        kind: EffectParameterKind.integer,
      ),
      EffectParameterDefinition(
        key: 'spacingX',
        label: 'Horizontal Spacing',
        minimum: 0,
        maximum: 30,
        defaultValue: 8,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'spacingY',
        label: 'Vertical Spacing',
        minimum: -30,
        maximum: 30,
        defaultValue: 0,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'startOpacity',
        label: 'Start Opacity',
        minimum: 0,
        maximum: 100,
        defaultValue: 80,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'opacityDecay',
        label: 'Opacity Decay',
        minimum: 0,
        maximum: 100,
        defaultValue: 75,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'scaleDecay',
        label: 'Scale Decay',
        minimum: 0,
        maximum: 20,
        defaultValue: 0,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'rotationStep',
        label: 'Rotation Step',
        minimum: -45,
        maximum: 45,
        defaultValue: 0,
        unit: '°',
      ),
      EffectParameterDefinition(
        key: 'directionAngle',
        label: 'Direction Angle',
        minimum: 0,
        maximum: 360,
        defaultValue: 0,
        unit: '°',
      ),
      EffectParameterDefinition(
        key: 'symmetry',
        label: 'Symmetry',
        minimum: 0,
        maximum: 1,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Off', 'On'],
      ),
      EffectParameterDefinition(
        key: 'showOriginal',
        label: 'Show Original',
        minimum: 0,
        maximum: 1,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Off', 'On'],
      ),
    ],
  );

  static const light = EffectDefinition(
    id: 'FX013',
    name: 'Light',
    category: 'Light',
    algorithmVersion: 7,
    parameters: [
      EffectParameterDefinition(
        key: 'preset',
        label: 'Preset',
        minimum: 0,
        maximum: 7,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: [
          'White Flash',
          'Light Leak',
          'Light Rays',
          'Light Sweep',
          'Orbit Loop',
          'Wave Loop',
          'Light Glitch Burst',
          'Cinematic Flare',
        ],
      ),
      EffectParameterDefinition(
        key: 'flashAtSeconds',
        label: 'Flash Position',
        minimum: 0,
        maximum: 30,
        defaultValue: 0,
        unit: ' s',
        description: 'Time from the beginning of the clip to the flash.',
      ),
      EffectParameterDefinition(
        key: 'intensity',
        label: 'Intensity',
        minimum: 0,
        maximum: 100,
        defaultValue: 90,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'durationMs',
        label: 'Duration',
        minimum: 40,
        maximum: 1000,
        defaultValue: 180,
        unit: ' ms',
        kind: EffectParameterKind.integer,
      ),
      EffectParameterDefinition(
        key: 'attackMs',
        label: 'Fade In',
        minimum: 0,
        maximum: 300,
        defaultValue: 0,
        unit: ' ms',
        kind: EffectParameterKind.integer,
      ),
      EffectParameterDefinition(
        key: 'holdMs',
        label: 'Hold',
        minimum: 0,
        maximum: 300,
        defaultValue: 0,
        unit: ' ms',
        kind: EffectParameterKind.integer,
      ),
      EffectParameterDefinition(
        key: 'leakPosition',
        label: 'Source Edge',
        minimum: 0,
        maximum: 4,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Left', 'Right', 'Top', 'Bottom', 'All Edges'],
        description: 'Choose the frame edge where the colored glow begins.',
      ),
      EffectParameterDefinition(
        key: 'leakDirection',
        label: 'Travel Direction',
        minimum: 0,
        maximum: 3,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: [
          'Left to Right',
          'Right to Left',
          'Top to Bottom',
          'Bottom to Top',
        ],
        description: 'Choose the direction the bright light sweep travels.',
      ),
      EffectParameterDefinition(
        key: 'leakColor',
        label: 'Color',
        minimum: 0,
        maximum: 3,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Warm', 'Golden', 'Red', 'Blue'],
      ),
      EffectParameterDefinition(
        key: 'leakIntensity',
        label: 'Leak Intensity',
        minimum: 0,
        maximum: 100,
        defaultValue: 52,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'leakSpread',
        label: 'Spread',
        minimum: 10,
        maximum: 100,
        defaultValue: 65,
        unit: '%',
        description:
            'Set how far the soft colored glow spreads across the frame.',
      ),
      EffectParameterDefinition(
        key: 'leakWidth',
        label: 'Travel Width',
        minimum: 10,
        maximum: 100,
        defaultValue: 65,
        unit: '%',
        description: 'Widen the animated light band as it crosses the image.',
      ),
      EffectParameterDefinition(
        key: 'leakMovement',
        label: 'Organic Drift',
        minimum: 0,
        maximum: 100,
        defaultValue: 42,
        unit: '%',
        description: 'Add subtle irregular motion to the glow edge.',
      ),
      EffectParameterDefinition(
        key: 'leakSpeed',
        label: 'Movement Speed',
        minimum: 0.05,
        maximum: 0.5,
        defaultValue: 0.18,
        unit: ' cycles/s',
        description: 'Control how quickly the light completes each sweep.',
      ),
      EffectParameterDefinition(
        key: 'leakSoftness',
        label: 'Edge Softness',
        minimum: 10,
        maximum: 100,
        defaultValue: 68,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'rayDirectionPreset',
        label: 'Light Direction',
        minimum: 0,
        maximum: 6,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: [
          'Current (Backlight)',
          'From Camera',
          'From Above',
          'From Below',
          'From Left',
          'From Right',
          'Custom',
        ],
        description:
            'Choose a light direction or use Custom to adjust it manually.',
      ),
      EffectParameterDefinition(
        key: 'raySourceX',
        label: 'Source X',
        minimum: 0,
        maximum: 100,
        defaultValue: 28,
        unit: '%',
        description: 'Place the light source horizontally in the frame.',
      ),
      EffectParameterDefinition(
        key: 'raySourceY',
        label: 'Source Y',
        minimum: 0,
        maximum: 100,
        defaultValue: 18,
        unit: '%',
        description: 'Place the light source vertically in the frame.',
      ),
      EffectParameterDefinition(
        key: 'rayAngle',
        label: 'Rotation',
        minimum: -180,
        maximum: 180,
        defaultValue: 45,
        unit: '°',
        description: 'Rotate the ray fan around its light source.',
      ),
      EffectParameterDefinition(
        key: 'raySpread',
        label: 'Spread',
        minimum: 20,
        maximum: 160,
        defaultValue: 100,
        unit: '°',
        description: 'Set the angular width of the ray fan.',
      ),
      EffectParameterDefinition(
        key: 'rayCount',
        label: 'Ray Count',
        minimum: 3,
        maximum: 20,
        defaultValue: 10,
        kind: EffectParameterKind.integer,
        description: 'Choose how many distinct beams appear in the fan.',
      ),
      EffectParameterDefinition(
        key: 'rayLength',
        label: 'Ray Length',
        minimum: 20,
        maximum: 100,
        defaultValue: 95,
        unit: '%',
        description: 'Set how far the rays reach across the frame.',
      ),
      EffectParameterDefinition(
        key: 'raySoftness',
        label: 'Ray Softness',
        minimum: 10,
        maximum: 100,
        defaultValue: 75,
        unit: '%',
        description: 'Soften the edges between individual beams.',
      ),
      EffectParameterDefinition(
        key: 'rayBlur',
        label: 'Ray Blur',
        minimum: 0,
        maximum: 100,
        defaultValue: 30,
        unit: '%',
        description: 'Blur the light beams without blurring the source image.',
      ),
      EffectParameterDefinition(
        key: 'rayIntensity',
        label: 'Brightness',
        minimum: 0,
        maximum: 100,
        defaultValue: 68,
        unit: '%',
        description: 'Set the brightness of the rays and source glow.',
      ),
      EffectParameterDefinition(
        key: 'rayColor',
        label: 'Ray Color',
        minimum: 0,
        maximum: 3,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Warm', 'Golden', 'White', 'Blue'],
        description: 'Choose the tint of the light rays.',
      ),
      EffectParameterDefinition(
        key: 'rayThreshold',
        label: 'Source Threshold',
        minimum: 0,
        maximum: 100,
        defaultValue: 58,
        unit: '%',
        description: 'Only brighter image areas emit strong light rays.',
      ),
      EffectParameterDefinition(
        key: 'rayAtmosphere',
        label: 'Atmosphere',
        minimum: 0,
        maximum: 100,
        defaultValue: 18,
        unit: '%',
        description: 'Add a subtle moving haze to the beams.',
      ),
      EffectParameterDefinition(
        key: 'raySpeed',
        label: 'Animation Speed',
        minimum: 0.02,
        maximum: 0.25,
        defaultValue: 0.1,
        unit: ' cycles/s',
        description: 'Set the speed of the subtle animation.',
      ),
      EffectParameterDefinition(
        key: 'rayMotion',
        label: 'Motion Amount',
        minimum: 0,
        maximum: 100,
        defaultValue: 30,
        unit: '%',
        description: 'Control the gentle source drift and angle shimmer.',
      ),
      EffectParameterDefinition(
        key: 'sweepDirection',
        label: 'Travel Direction',
        minimum: 0,
        maximum: 7,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: [
          'Left to Right',
          'Right to Left',
          'Top to Bottom',
          'Bottom to Top',
          'Top Left to Bottom Right',
          'Bottom Right to Top Left',
          'Top Right to Bottom Left',
          'Bottom Left to Top Right',
        ],
        description: 'Choose the direction of the moving light band.',
      ),
      EffectParameterDefinition(
        key: 'orbitCenterX',
        label: 'Position X',
        minimum: 0,
        maximum: 100,
        defaultValue: 50,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'orbitCenterY',
        label: 'Position Y',
        minimum: 0,
        maximum: 100,
        defaultValue: 50,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'orbitRadiusX',
        label: 'Radius X',
        minimum: 4,
        maximum: 70,
        defaultValue: 34,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'orbitRadiusY',
        label: 'Radius Y',
        minimum: 3,
        maximum: 45,
        defaultValue: 17,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'orbitCount',
        label: 'Orbit Count',
        minimum: 1,
        maximum: 5,
        defaultValue: 3,
        kind: EffectParameterKind.integer,
      ),
      EffectParameterDefinition(
        key: 'orbitSpacing',
        label: 'Orbit Spacing',
        minimum: 0,
        maximum: 10,
        defaultValue: 4,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'orbitRotationX',
        label: 'Rotation X',
        minimum: -75,
        maximum: 75,
        defaultValue: 32,
        unit: '°',
      ),
      EffectParameterDefinition(
        key: 'orbitRotationY',
        label: 'Rotation Y',
        minimum: -75,
        maximum: 75,
        defaultValue: 8,
        unit: '°',
      ),
      EffectParameterDefinition(
        key: 'orbitRotationZ',
        label: 'Rotation Z',
        minimum: -180,
        maximum: 180,
        defaultValue: -12,
        unit: '°',
      ),
      EffectParameterDefinition(
        key: 'orbitRotationSpeed',
        label: 'Rotation Speed',
        minimum: 0.05,
        maximum: 1.5,
        defaultValue: 0.16,
        unit: ' rev/s',
      ),
      EffectParameterDefinition(
        key: 'orbitDirection',
        label: 'Direction',
        minimum: 0,
        maximum: 1,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Clockwise', 'Counterclockwise'],
      ),
      EffectParameterDefinition(
        key: 'orbitPhaseOffset',
        label: 'Phase Offset',
        minimum: 0,
        maximum: 360,
        defaultValue: 0,
        unit: '°',
      ),
      EffectParameterDefinition(
        key: 'orbitTrailLength',
        label: 'Trail Length',
        minimum: 8,
        maximum: 95,
        defaultValue: 32,
        unit: '% orbit',
      ),
      EffectParameterDefinition(
        key: 'orbitTrailThickness',
        label: 'Trail Thickness',
        minimum: 0.1,
        maximum: 3,
        defaultValue: 0.6,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'orbitTrailDecay',
        label: 'Trail Decay',
        minimum: 0,
        maximum: 100,
        defaultValue: 65,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'orbitCoreIntensity',
        label: 'Core Intensity',
        minimum: 0,
        maximum: 100,
        defaultValue: 88,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'orbitGlowIntensity',
        label: 'Glow Intensity',
        minimum: 0,
        maximum: 100,
        defaultValue: 62,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'orbitGlowRadius',
        label: 'Glow Radius',
        minimum: 0.1,
        maximum: 8,
        defaultValue: 2.4,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'orbitCoreColor',
        label: 'Core Color',
        minimum: 0,
        maximum: 4,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Warm White', 'White', 'Gold', 'Cyan', 'Blue'],
      ),
      EffectParameterDefinition(
        key: 'orbitGlowColor',
        label: 'Glow Color',
        minimum: 0,
        maximum: 4,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Gold', 'Amber', 'Cyan', 'Blue', 'Magenta'],
      ),
      EffectParameterDefinition(
        key: 'orbitPulseAmount',
        label: 'Pulse Amount',
        minimum: 0,
        maximum: 100,
        defaultValue: 18,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'orbitPulseSpeed',
        label: 'Pulse Speed',
        minimum: 0,
        maximum: 8,
        defaultValue: 2,
        unit: ' cycles/orbit',
        kind: EffectParameterKind.integer,
        description: 'Whole-cycle pulses keep each orbit loop seamless.',
      ),
      EffectParameterDefinition(
        key: 'orbitTurbulence',
        label: 'Turbulence',
        minimum: 0,
        maximum: 100,
        defaultValue: 8,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'orbitDepthPerspective',
        label: 'Depth Perspective',
        minimum: 0,
        maximum: 100,
        defaultValue: 32,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'orbitBlendMode',
        label: 'Blend Mode',
        minimum: 0,
        maximum: 2,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Add', 'Screen', 'Normal'],
      ),
      EffectParameterDefinition(
        key: 'waveAmplitude',
        label: 'Amplitude',
        minimum: 2,
        maximum: 40,
        defaultValue: 18,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'waveFrequency',
        label: 'Frequency',
        minimum: 1,
        maximum: 8,
        defaultValue: 2,
        kind: EffectParameterKind.integer,
        description: 'Whole wave cycles keep the path seamless at its edges.',
      ),
      EffectParameterDefinition(
        key: 'waveLength',
        label: 'Length',
        minimum: 20,
        maximum: 120,
        defaultValue: 90,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'wavePositionX',
        label: 'Position X',
        minimum: 0,
        maximum: 100,
        defaultValue: 50,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'wavePositionY',
        label: 'Position Y',
        minimum: 0,
        maximum: 100,
        defaultValue: 50,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'waveRotation',
        label: 'Rotation',
        minimum: -180,
        maximum: 180,
        defaultValue: 0,
        unit: '°',
      ),
      EffectParameterDefinition(
        key: 'waveThickness',
        label: 'Thickness',
        minimum: 0.1,
        maximum: 3,
        defaultValue: 0.65,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'waveCount',
        label: 'Wave Count',
        minimum: 1,
        maximum: 5,
        defaultValue: 1,
        kind: EffectParameterKind.integer,
      ),
      EffectParameterDefinition(
        key: 'waveSpacing',
        label: 'Wave Spacing',
        minimum: 0,
        maximum: 20,
        defaultValue: 5,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'wavePhaseOffset',
        label: 'Phase Offset',
        minimum: 0,
        maximum: 360,
        defaultValue: 0,
        unit: '°',
      ),
      EffectParameterDefinition(
        key: 'waveSpeed',
        label: 'Speed',
        minimum: 0.05,
        maximum: 1.5,
        defaultValue: 0.35,
        unit: ' cycles/s',
      ),
      EffectParameterDefinition(
        key: 'waveDirection',
        label: 'Direction',
        minimum: 0,
        maximum: 1,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Forward', 'Reverse'],
      ),
      EffectParameterDefinition(
        key: 'waveTrailLength',
        label: 'Trail Length',
        minimum: 5,
        maximum: 90,
        defaultValue: 32,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'waveTrailDecay',
        label: 'Trail Decay',
        minimum: 0,
        maximum: 100,
        defaultValue: 62,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'waveTurbulence',
        label: 'Turbulence',
        minimum: 0,
        maximum: 100,
        defaultValue: 8,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'wavePulse',
        label: 'Pulse',
        minimum: 0,
        maximum: 100,
        defaultValue: 18,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'waveLoopMode',
        label: 'Loop Mode',
        minimum: 0,
        maximum: 2,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Continuous', 'Ping-Pong', 'Static'],
      ),
      EffectParameterDefinition(
        key: 'waveCoreColor',
        label: 'Core Color',
        minimum: 0,
        maximum: 4,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Cyan', 'White', 'Gold', 'Blue', 'Magenta'],
      ),
      EffectParameterDefinition(
        key: 'waveGlowColor',
        label: 'Glow Color',
        minimum: 0,
        maximum: 4,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Cyan', 'Blue', 'Gold', 'Purple', 'Magenta'],
      ),
      EffectParameterDefinition(
        key: 'waveIntensity',
        label: 'Intensity',
        minimum: 0,
        maximum: 100,
        defaultValue: 90,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'waveGlowRadius',
        label: 'Glow Radius',
        minimum: 0.2,
        maximum: 8,
        defaultValue: 2.4,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'waveSoftness',
        label: 'Softness',
        minimum: 0,
        maximum: 100,
        defaultValue: 70,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'waveColorGradient',
        label: 'Color Gradient',
        minimum: 0,
        maximum: 2,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Core to Glow', 'Along Trail', 'Rainbow'],
      ),
      EffectParameterDefinition(
        key: 'waveOpacity',
        label: 'Opacity',
        minimum: 0,
        maximum: 100,
        defaultValue: 88,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'waveBlendMode',
        label: 'Blend Mode',
        minimum: 0,
        maximum: 2,
        defaultValue: 2,
        kind: EffectParameterKind.choice,
        choices: ['Normal', 'Add', 'Screen'],
      ),
      EffectParameterDefinition(
        key: 'glitchBurstAnimation',
        label: 'Animation',
        minimum: 0,
        maximum: 7,
        defaultValue: 6,
        kind: EffectParameterKind.choice,
        choices: [
          'Horizontal',
          'Vertical',
          'Diagonal',
          'Curved',
          'Edge Burst',
          'Cross Burst',
          'Random Burst',
          'Chaos',
        ],
      ),
      EffectParameterDefinition(
        key: 'glitchBurstIntensity',
        label: 'Intensity',
        minimum: 0,
        maximum: 100,
        defaultValue: 68,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'glitchBurstSpeed',
        label: 'Speed',
        minimum: 0.2,
        maximum: 2,
        defaultValue: 1,
        unit: '×',
      ),
      EffectParameterDefinition(
        key: 'glitchBurstFrequency',
        label: 'Frequency',
        minimum: 0.15,
        maximum: 3,
        defaultValue: 0.8,
        unit: ' bursts/s',
      ),
      EffectParameterDefinition(
        key: 'glitchBurstColor',
        label: 'Color',
        minimum: 0,
        maximum: 5,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Original', 'Warm', 'Cold', 'Neon', 'White', 'Rainbow'],
      ),
      EffectParameterDefinition(
        key: 'flareAnimation',
        label: 'Animation',
        minimum: 0,
        maximum: 5,
        defaultValue: 5,
        kind: EffectParameterKind.choice,
        choices: [
          'Horizontal Sweep',
          'Vertical Sweep',
          'Diagonal Sweep',
          'Edge Flare',
          'Flare Pulse',
          'Dynamic Flare',
        ],
      ),
      EffectParameterDefinition(
        key: 'flareIntensity',
        label: 'Intensity',
        minimum: 0,
        maximum: 100,
        defaultValue: 58,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'flareSpeed',
        label: 'Speed',
        minimum: 0.2,
        maximum: 2,
        defaultValue: 0.8,
        unit: '×',
      ),
      EffectParameterDefinition(
        key: 'flareFrequency',
        label: 'Frequency',
        minimum: 0.1,
        maximum: 1.5,
        defaultValue: 0.45,
        unit: ' cycles/s',
      ),
      EffectParameterDefinition(
        key: 'flareColor',
        label: 'Color',
        minimum: 0,
        maximum: 3,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Golden', 'Blue', 'White', 'Multicolor'],
      ),
      EffectParameterDefinition(
        key: 'cinematicFlareStyle',
        label: 'Internal Flare Style',
        minimum: 0,
        maximum: 1,
        defaultValue: 0,
      ),
      EffectParameterDefinition(
        key: 'sweepStartSeconds',
        label: 'Start Time',
        minimum: 0,
        maximum: 30,
        defaultValue: 0,
        unit: ' s',
        description: 'Set when the light sweep begins in the clip.',
      ),
      EffectParameterDefinition(
        key: 'sweepDurationMs',
        label: 'Sweep Duration',
        minimum: 200,
        maximum: 5000,
        defaultValue: 600,
        unit: ' ms',
        kind: EffectParameterKind.integer,
        description: 'Set how long the light takes to cross the frame.',
      ),
      EffectParameterDefinition(
        key: 'sweepWidth',
        label: 'Width',
        minimum: 2,
        maximum: 100,
        defaultValue: 20,
        unit: '%',
        description: 'Set the width of the moving light band.',
      ),
      EffectParameterDefinition(
        key: 'sweepShape',
        label: 'Shape',
        minimum: 0,
        maximum: 2,
        defaultValue: 1,
        kind: EffectParameterKind.choice,
        choices: ['Linear', 'Smooth', 'Sharp'],
        description: 'Choose how softly the light fades at its edges.',
      ),
      EffectParameterDefinition(
        key: 'sweepIntensity',
        label: 'Sweep Intensity',
        minimum: 0,
        maximum: 100,
        defaultValue: 28,
        unit: '%',
      ),
      EffectParameterDefinition(
        key: 'sweepEdgeIntensity',
        label: 'Edge Intensity',
        minimum: 0,
        maximum: 100,
        defaultValue: 20,
        unit: '%',
        description: 'Add directional highlights to image edges.',
      ),
      EffectParameterDefinition(
        key: 'sweepEdgeThickness',
        label: 'Edge Width',
        minimum: 0.1,
        maximum: 1.2,
        defaultValue: 0.4,
        unit: '%',
        description: 'Set the edge sampling width relative to the frame size.',
      ),
      EffectParameterDefinition(
        key: 'sweepColor',
        label: 'Light Color',
        minimum: 0,
        maximum: 3,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['White', 'Warm', 'Cool', 'Gold'],
      ),
      EffectParameterDefinition(
        key: 'sweepReception',
        label: 'Light Reception',
        minimum: 0,
        maximum: 1,
        defaultValue: 0,
        kind: EffectParameterKind.choice,
        choices: ['Screen', 'Add'],
        description: 'Choose how the light blends with the original image.',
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

  static const all = [
    rgbSplit,
    gaussianBlur,
    digitalGlitch,
    lensDistortion,
    cameraShake,
    motionBlur,
    echoMotionTrails,
    light,
  ];

  static EffectDefinition? byId(String id) =>
      all.where((effect) => effect.id == id).firstOrNull;
}

class CineRokEffectInstance {
  const CineRokEffectInstance({
    required this.instanceId,
    required this.effectId,
    required this.algorithmVersion,
    required this.parameters,
    this.presetId,
    this.presetVersion = 1,
    this.mix = 1,
    this.enabled = true,
    this.position = 0,
    this.runtimeTimeOffsetUs,
    this.mask,
    this.parameterKeyframes = const [],
  });

  final String instanceId;
  final String effectId;
  final int algorithmVersion;
  final Map<String, double> parameters;
  final String? presetId;
  final int presetVersion;
  final double mix;
  final bool enabled;
  final int position;
  final int? runtimeTimeOffsetUs;
  final Map<String, Object?>? mask;
  final List<Map<String, Object?>> parameterKeyframes;

  double parameterValueAt(String key, int localTimeUs) {
    final baseValue =
        parameters[key] ?? definition?.defaultParameters[key] ?? 0;
    final frames =
        parameterKeyframes
            .where(
              (frame) =>
                  frame['parameter'] == key &&
                  frame['timeUs'] is num &&
                  frame['value'] is num &&
                  (frame['value'] as num).toDouble().isFinite,
            )
            .toList()
          ..sort(
            (first, second) =>
                (first['timeUs'] as num).compareTo(second['timeUs'] as num),
          );
    if (frames.isEmpty) return baseValue;
    if (localTimeUs <= (frames.first['timeUs'] as num).toInt()) {
      return (frames.first['value'] as num).toDouble();
    }
    if (localTimeUs >= (frames.last['timeUs'] as num).toInt()) {
      return (frames.last['value'] as num).toDouble();
    }
    for (var index = 1; index < frames.length; index++) {
      final after = frames[index];
      final afterTime = (after['timeUs'] as num).toInt();
      if (localTimeUs > afterTime) continue;
      final before = frames[index - 1];
      final beforeTime = (before['timeUs'] as num).toInt();
      final span = math.max(1, afterTime - beforeTime);
      final amount = ((localTimeUs - beforeTime) / span)
          .clamp(0.0, 1.0)
          .toDouble();
      final beforeValue = (before['value'] as num).toDouble();
      final afterValue = (after['value'] as num).toDouble();
      return beforeValue + (afterValue - beforeValue) * amount;
    }
    return baseValue;
  }

  EffectDefinition? get definition => CineRokEffectRegistry.byId(effectId);

  CineRokEffectInstance copyWith({
    String? instanceId,
    int? algorithmVersion,
    Map<String, double>? parameters,
    String? presetId,
    int? presetVersion,
    double? mix,
    bool? enabled,
    int? position,
    int? runtimeTimeOffsetUs,
    Map<String, Object?>? mask,
    List<Map<String, Object?>>? parameterKeyframes,
    bool clearMask = false,
  }) => CineRokEffectInstance(
    instanceId: instanceId ?? this.instanceId,
    effectId: effectId,
    algorithmVersion: algorithmVersion ?? this.algorithmVersion,
    parameters: parameters ?? this.parameters,
    presetId: presetId ?? this.presetId,
    presetVersion: presetVersion ?? this.presetVersion,
    mix: (mix ?? this.mix).clamp(0, 1),
    enabled: enabled ?? this.enabled,
    position: position ?? this.position,
    runtimeTimeOffsetUs: runtimeTimeOffsetUs ?? this.runtimeTimeOffsetUs,
    mask: clearMask ? null : (mask ?? this.mask),
    parameterKeyframes: parameterKeyframes ?? this.parameterKeyframes,
  );

  Map<String, Object?> toMap() => {
    'instanceId': instanceId,
    'effectId': effectId,
    'algorithmVersion': algorithmVersion,
    if (presetId != null) 'presetId': presetId,
    'presetVersion': presetVersion,
    if (effectId == 'FX003' && presetVersion >= 2)
      'modules':
          (algorithmVersion >= 5
                  ? DigitalGlitchPreset.version5ModulesById[presetId ?? ''] ??
                        DigitalGlitchPreset.fromId(presetId).modules
                  : algorithmVersion >= 4
                  ? DigitalGlitchPreset.version4ModulesById[presetId ?? ''] ??
                        DigitalGlitchPreset.fromId(presetId).modules
                  : algorithmVersion >= 3
                  ? DigitalGlitchPreset.version3ModulesById[presetId ?? ''] ??
                        DigitalGlitchPreset.fromId(presetId).modules
                  : DigitalGlitchPreset.legacyModulesById[presetId ?? ''] ??
                        DigitalGlitchPreset.fromId(presetId).modules)
              .toList()
            ..sort(),
    'parameters': parameters,
    'mix': mix,
    'enabled': enabled,
    'position': position,
    if (runtimeTimeOffsetUs != null) 'runtimeTimeOffsetUs': runtimeTimeOffsetUs,
    if (mask != null) 'mask': mask,
    if (parameterKeyframes.isNotEmpty) 'parameterKeyframes': parameterKeyframes,
  };

  factory CineRokEffectInstance.create(
    EffectDefinition definition,
    int position,
  ) {
    if (definition.id == 'FX001') {
      final preset = RGBModePreset.all.first;
      return CineRokEffectInstance(
        instanceId: '${definition.id}_${DateTime.now().microsecondsSinceEpoch}',
        effectId: definition.id,
        algorithmVersion: definition.algorithmVersion,
        presetId: preset.id,
        presetVersion: 2,
        parameters: {
          ...definition.defaultParameters,
          ...preset.defaults,
          'mode': 0,
          'maxDisplacementRatio': preset.maximumDisplacementRatio,
        },
        mix: preset.mix,
        position: position,
      );
    }
    if (definition.id == 'FX003') {
      final preset = DigitalGlitchPreset.all.first;
      return CineRokEffectInstance(
        instanceId: '${definition.id}_${DateTime.now().microsecondsSinceEpoch}',
        effectId: definition.id,
        algorithmVersion: definition.algorithmVersion,
        presetId: preset.id,
        presetVersion: 4,
        parameters: {
          ...definition.defaultParameters,
          ...preset.defaults,
          'preset': 0,
          'animationMode': preset.animationMode.toDouble(),
        },
        position: position,
      );
    }
    if (definition.id == 'FX012') {
      final preset = LensDistortionPreset.implemented.first;
      return CineRokEffectInstance(
        instanceId: '${definition.id}_${DateTime.now().microsecondsSinceEpoch}',
        effectId: definition.id,
        algorithmVersion: definition.algorithmVersion,
        presetId: preset.id,
        presetVersion: 1,
        parameters: {...definition.defaultParameters, ...preset.defaults},
        position: position,
      );
    }
    if (definition.id == 'FX007') {
      final preset = CameraShakePreset.all.first;
      return CineRokEffectInstance(
        instanceId: '${definition.id}_${DateTime.now().microsecondsSinceEpoch}',
        effectId: definition.id,
        algorithmVersion: definition.algorithmVersion,
        presetId: preset.id,
        presetVersion: 1,
        parameters: {...definition.defaultParameters, ...preset.defaults},
        position: position,
      );
    }
    if (definition.id == 'FX008') {
      final preset = EchoMotionPreset.all.first;
      return CineRokEffectInstance(
        instanceId: '${definition.id}_${DateTime.now().microsecondsSinceEpoch}',
        effectId: definition.id,
        algorithmVersion: definition.algorithmVersion,
        presetId: preset.id,
        presetVersion: 1,
        parameters: {...definition.defaultParameters, ...preset.defaults},
        position: position,
      );
    }
    return CineRokEffectInstance(
      instanceId: '${definition.id}_${DateTime.now().microsecondsSinceEpoch}',
      effectId: definition.id,
      algorithmVersion: definition.algorithmVersion,
      parameters: definition.defaultParameters,
      position: position,
    );
  }

  factory CineRokEffectInstance.fromMap(Map<String, dynamic> map) {
    final id = map['effectId'] is String ? map['effectId']! as String : '';
    final storedAlgorithmVersion = map['algorithmVersion'] is num
        ? math.max(1, (map['algorithmVersion']! as num).toInt()).toInt()
        : 1;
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
    final parameterKeyframes = <Map<String, Object?>>[];
    if (map['parameterKeyframes'] is List) {
      for (final rawFrame in map['parameterKeyframes']! as List) {
        if (rawFrame is! Map ||
            rawFrame['parameter'] is! String ||
            rawFrame['timeUs'] is! num ||
            rawFrame['value'] is! num ||
            !(rawFrame['value'] as num).toDouble().isFinite) {
          continue;
        }
        final parameterName = rawFrame['parameter'] as String;
        final parameterDefinition = definition?.parameters
            .where((parameter) => parameter.key == parameterName)
            .firstOrNull;
        if (parameterDefinition == null ||
            parameterDefinition.kind == EffectParameterKind.choice) {
          continue;
        }
        final frameValue = (rawFrame['value'] as num)
            .toDouble()
            .clamp(parameterDefinition.minimum, parameterDefinition.maximum)
            .toDouble();
        parameterKeyframes.add({
          'parameter': parameterName,
          'timeUs': math.max(0, (rawFrame['timeUs'] as num).toInt()),
          'value': frameValue,
        });
      }
    }
    final lensMode = ((savedParameters['mode'] ?? 0).round()).clamp(0, 3);
    final lensPreset = id == 'FX012'
        ? LensDistortionPreset.fromMode(lensMode.toDouble())
        : null;
    final cameraPreset = id == 'FX007'
        ? savedParameters.containsKey('preset')
              ? CameraShakePreset.fromIndex(savedParameters['preset'])
              : CameraShakePreset.fromId(
                  map['presetId'] is String ? map['presetId']! as String : null,
                )
        : null;
    final echoPreset = id == 'FX008'
        ? savedParameters.containsKey('preset')
              ? EchoMotionPreset.fromIndex(savedParameters['preset'])
              : EchoMotionPreset.fromId(
                  map['presetId'] is String ? map['presetId']! as String : null,
                )
        : null;
    final parameters = <String, double>{
      ...?definition?.defaultParameters,
      if (lensPreset != null) ...lensPreset.defaults,
      if (cameraPreset != null) ...cameraPreset.defaults,
      if (echoPreset != null) ...echoPreset.defaults,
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
    if (id == 'FX013' &&
        (parameters['preset'] ?? 0).round() == 2 &&
        !savedParameters.containsKey('rayDirectionPreset')) {
      final hasSavedRayPosition =
          savedParameters.containsKey('raySourceX') ||
          savedParameters.containsKey('raySourceY') ||
          savedParameters.containsKey('rayAngle');
      final hasCustomRayPosition =
          (parameters['raySourceX'] ?? 28) != 28 ||
          (parameters['raySourceY'] ?? 18) != 18 ||
          (parameters['rayAngle'] ?? 45) != 45;
      if (hasSavedRayPosition && hasCustomRayPosition) {
        // Keep older manually positioned rays visible in the Custom controls.
        parameters['rayDirectionPreset'] = 6;
      }
    }
    if (id == 'FX001' &&
        !savedParameters.containsKey('falloff') &&
        (parameters['mode'] ?? 0).round() == 6) {
      parameters['falloff'] = 2.5;
    }
    if (id == 'FX013' &&
        storedAlgorithmVersion < 2 &&
        (parameters['preset'] ?? 0).round() == 1 &&
        !savedParameters.containsKey('leakDirection') &&
        ((parameters['leakSpeed'] ?? 0.18) - 0.08).abs() < 0.001) {
      // Old Light Leak projects used a barely perceptible edge drift at 0.08.
      // Upgrade that untouched default to a visible full-frame sweep.
      parameters['leakSpeed'] = 0.18;
    }
    final mode = (parameters['mode'] ?? 0).round();
    final inferredPreset = id == 'FX001'
        ? RGBModePreset.all[mode.clamp(0, RGBModePreset.all.length - 1)]
        : null;
    final glitchPreset = id == 'FX003'
        ? DigitalGlitchPreset.fromIndex(parameters['preset'])
        : null;
    return CineRokEffectInstance(
      instanceId: map['instanceId'] is String
          ? map['instanceId']! as String
          : '${id}_legacy',
      effectId: id,
      presetId: id == 'FX012'
          ? lensPreset?.id
          : id == 'FX007'
          ? cameraPreset?.id
          : id == 'FX008'
          ? echoPreset?.id
          : map['presetId'] is String
          ? map['presetId']! as String
          : inferredPreset?.id ??
                (presetVersionFor(map) >= 2 ? glitchPreset?.id : null),
      // Existing projects keep their recorded renderer version. Choosing or
      // resetting a preset explicitly upgrades the effect to the current one.
      presetVersion: presetVersionFor(map),
      // Versioned renderers keep the appearance recorded by existing projects.
      // FX007 and FX008 preserve old versions until the user selects a preset.
      algorithmVersion:
          id == 'FX001' ||
              id == 'FX003' ||
              id == 'FX004' ||
              id == 'FX012' ||
              id == 'FX007' ||
              id == 'FX008'
          ? storedAlgorithmVersion
          : math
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
      runtimeTimeOffsetUs: map['runtimeTimeOffsetUs'] is num
          ? (map['runtimeTimeOffsetUs']! as num).toInt()
          : null,
      mask: map['mask'] is Map
          ? Map<String, Object?>.from(map['mask']! as Map)
          : null,
      parameterKeyframes: parameterKeyframes,
    );
  }
}

int presetVersionFor(Map<String, dynamic> map) {
  if (map['presetVersion'] is num) {
    return math.max(1, (map['presetVersion']! as num).toInt()).toInt();
  }
  // Existing FX001 and FX003 stacks use their legacy render path until a user
  // explicitly selects a V2 preset. New instances are stamped by create().
  return 1;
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
