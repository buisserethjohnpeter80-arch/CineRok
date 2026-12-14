import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';

import '../../models/timeline_effect.dart';
import '../../services/user_effect_preset_repository.dart';
import '../../theme/app_theme.dart';
import '../playback/playback_controller.dart';
import 'effect_mask_editor_controller.dart';
import 'mask_shape_picker.dart';

class EffectStackEditorSheet extends StatefulWidget {
  const EffectStackEditorSheet({
    required this.initialEffects,
    required this.onPreviewChanged,
    required this.playbackController,
    required this.onClose,
    required this.maskEditorController,
    required this.maskKeyframeTimeUs,
    super.key,
  });

  final List<CineRokEffectInstance> initialEffects;
  final ValueChanged<List<CineRokEffectInstance>> onPreviewChanged;
  final CineRokPlaybackController playbackController;
  final Future<void> Function() onClose;
  final EffectMaskEditorController maskEditorController;
  final int Function() maskKeyframeTimeUs;

  @override
  State<EffectStackEditorSheet> createState() => _EffectStackEditorSheetState();
}

class _EffectStackEditorSheetState extends State<EffectStackEditorSheet> {
  final _userEffectPresets = UserEffectPresetRepository();
  static const _randomRayLookNames = [
    'Golden Hour',
    'Studio Beam',
    'Blue Edge',
    'Soft Window',
    'Wide Sunrise',
  ];
  static const List<Map<String, double>> _randomRayLooks = [
    {
      'raySourceX': 18,
      'raySourceY': 4,
      'rayAngle': 48,
      'raySpread': 112,
      'rayCount': 13,
      'rayLength': 100,
      'raySoftness': 82,
      'rayBlur': 48,
      'rayIntensity': 88,
      'rayColor': 1,
      'rayThreshold': 42,
      'rayAtmosphere': 38,
      'raySpeed': 0.08,
      'rayMotion': 18,
    },
    {
      'raySourceX': 50,
      'raySourceY': 0,
      'rayAngle': 90,
      'raySpread': 68,
      'rayCount': 7,
      'rayLength': 82,
      'raySoftness': 46,
      'rayBlur': 22,
      'rayIntensity': 94,
      'rayColor': 2,
      'rayThreshold': 32,
      'rayAtmosphere': 16,
      'raySpeed': 0.06,
      'rayMotion': 10,
    },
    {
      'raySourceX': 96,
      'raySourceY': 16,
      'rayAngle': 135,
      'raySpread': 116,
      'rayCount': 15,
      'rayLength': 100,
      'raySoftness': 64,
      'rayBlur': 38,
      'rayIntensity': 82,
      'rayColor': 3,
      'rayThreshold': 54,
      'rayAtmosphere': 32,
      'raySpeed': 0.12,
      'rayMotion': 32,
    },
    {
      'raySourceX': 0,
      'raySourceY': 50,
      'rayAngle': 0,
      'raySpread': 82,
      'rayCount': 9,
      'rayLength': 72,
      'raySoftness': 92,
      'rayBlur': 62,
      'rayIntensity': 74,
      'rayColor': 0,
      'rayThreshold': 68,
      'rayAtmosphere': 55,
      'raySpeed': 0.05,
      'rayMotion': 12,
    },
    {
      'raySourceX': 24,
      'raySourceY': 12,
      'rayAngle': 42,
      'raySpread': 152,
      'rayCount': 18,
      'rayLength': 96,
      'raySoftness': 78,
      'rayBlur': 52,
      'rayIntensity': 90,
      'rayColor': 1,
      'rayThreshold': 40,
      'rayAtmosphere': 46,
      'raySpeed': 0.1,
      'rayMotion': 28,
    },
  ];
  static const _randomFlareLookNames = [
    'Golden Hour Sweep',
    'Blue Anamorphic',
    'Vertical Ice Flare',
    'Prism Pulse',
    'Dynamic Ember',
    'Dual Spectrum Halo',
  ];
  static const List<Map<String, double>> _randomFlareLooks = [
    {
      'flareAnimation': 0,
      'flareIntensity': 60,
      'flareSpeed': 0.75,
      'flareFrequency': 0.38,
      'flareColor': 0,
      'cinematicFlareStyle': 0,
    },
    {
      'flareAnimation': 2,
      'flareIntensity': 54,
      'flareSpeed': 1.0,
      'flareFrequency': 0.42,
      'flareColor': 1,
      'cinematicFlareStyle': 0,
    },
    {
      'flareAnimation': 1,
      'flareIntensity': 48,
      'flareSpeed': 0.65,
      'flareFrequency': 0.3,
      'flareColor': 2,
      'cinematicFlareStyle': 0,
    },
    {
      'flareAnimation': 4,
      'flareIntensity': 68,
      'flareSpeed': 1.15,
      'flareFrequency': 0.58,
      'flareColor': 3,
      'cinematicFlareStyle': 0,
    },
    {
      'flareAnimation': 5,
      'flareIntensity': 63,
      'flareSpeed': 0.85,
      'flareFrequency': 0.46,
      'flareColor': 0,
      'cinematicFlareStyle': 0,
    },
    {
      'flareAnimation': 4,
      'flareIntensity': 72,
      'flareSpeed': 0.7,
      'flareFrequency': 0.34,
      'flareColor': 1,
      'cinematicFlareStyle': 1,
    },
  ];
  static const _randomWaveLookNames = [
    'Cyan Flow',
    'Blue Sweep',
    'Golden Silk',
    'Aurora Ribbon',
    'Soft White Pulse',
    'Magenta Energy',
  ];
  static const List<Map<String, double>> _randomWaveLooks = [
    {
      'waveAmplitude': 15,
      'waveFrequency': 2,
      'waveLength': 94,
      'wavePositionX': 50,
      'wavePositionY': 50,
      'waveRotation': 0,
      'waveThickness': 0.58,
      'waveCount': 1,
      'waveSpacing': 4,
      'wavePhaseOffset': 0,
      'waveSpeed': 0.30,
      'waveDirection': 0,
      'waveTrailLength': 42,
      'waveTrailDecay': 38,
      'waveTurbulence': 3,
      'wavePulse': 10,
      'waveLoopMode': 0,
      'waveCoreColor': 1,
      'waveGlowColor': 0,
      'waveIntensity': 72,
      'waveGlowRadius': 2.4,
      'waveSoftness': 82,
      'waveColorGradient': 0,
      'waveOpacity': 78,
      'waveBlendMode': 2,
    },
    {
      'waveAmplitude': 20,
      'waveFrequency': 2,
      'waveLength': 100,
      'wavePositionX': 50,
      'wavePositionY': 50,
      'waveRotation': -8,
      'waveThickness': 0.68,
      'waveCount': 1,
      'waveSpacing': 5,
      'wavePhaseOffset': 90,
      'waveSpeed': 0.42,
      'waveDirection': 1,
      'waveTrailLength': 36,
      'waveTrailDecay': 48,
      'waveTurbulence': 4,
      'wavePulse': 14,
      'waveLoopMode': 0,
      'waveCoreColor': 1,
      'waveGlowColor': 1,
      'waveIntensity': 70,
      'waveGlowRadius': 2.8,
      'waveSoftness': 76,
      'waveColorGradient': 1,
      'waveOpacity': 76,
      'waveBlendMode': 2,
    },
    {
      'waveAmplitude': 12,
      'waveFrequency': 1,
      'waveLength': 88,
      'wavePositionX': 50,
      'wavePositionY': 52,
      'waveRotation': 0,
      'waveThickness': 0.62,
      'waveCount': 1,
      'waveSpacing': 3,
      'wavePhaseOffset': 30,
      'waveSpeed': 0.24,
      'waveDirection': 0,
      'waveTrailLength': 56,
      'waveTrailDecay': 32,
      'waveTurbulence': 2,
      'wavePulse': 8,
      'waveLoopMode': 0,
      'waveCoreColor': 2,
      'waveGlowColor': 2,
      'waveIntensity': 64,
      'waveGlowRadius': 2.2,
      'waveSoftness': 88,
      'waveColorGradient': 0,
      'waveOpacity': 72,
      'waveBlendMode': 2,
    },
    {
      'waveAmplitude': 18,
      'waveFrequency': 2,
      'waveLength': 96,
      'wavePositionX': 50,
      'wavePositionY': 49,
      'waveRotation': 4,
      'waveThickness': 0.72,
      'waveCount': 1,
      'waveSpacing': 5,
      'wavePhaseOffset': 0,
      'waveSpeed': 0.28,
      'waveDirection': 0,
      'waveTrailLength': 44,
      'waveTrailDecay': 42,
      'waveTurbulence': 6,
      'wavePulse': 12,
      'waveLoopMode': 0,
      'waveCoreColor': 0,
      'waveGlowColor': 3,
      'waveIntensity': 62,
      'waveGlowRadius': 3.0,
      'waveSoftness': 84,
      'waveColorGradient': 2,
      'waveOpacity': 72,
      'waveBlendMode': 2,
    },
    {
      'waveAmplitude': 9,
      'waveFrequency': 1,
      'waveLength': 92,
      'wavePositionX': 50,
      'wavePositionY': 50,
      'waveRotation': 0,
      'waveThickness': 0.48,
      'waveCount': 1,
      'waveSpacing': 3,
      'wavePhaseOffset': 180,
      'waveSpeed': 0.22,
      'waveDirection': 0,
      'waveTrailLength': 48,
      'waveTrailDecay': 34,
      'waveTurbulence': 1,
      'wavePulse': 18,
      'waveLoopMode': 0,
      'waveCoreColor': 1,
      'waveGlowColor': 1,
      'waveIntensity': 60,
      'waveGlowRadius': 2.0,
      'waveSoftness': 90,
      'waveColorGradient': 0,
      'waveOpacity': 70,
      'waveBlendMode': 2,
    },
    {
      'waveAmplitude': 13,
      'waveFrequency': 3,
      'waveLength': 90,
      'wavePositionX': 50,
      'wavePositionY': 50,
      'waveRotation': 10,
      'waveThickness': 0.60,
      'waveCount': 1,
      'waveSpacing': 4,
      'wavePhaseOffset': 45,
      'waveSpeed': 0.46,
      'waveDirection': 1,
      'waveTrailLength': 34,
      'waveTrailDecay': 50,
      'waveTurbulence': 5,
      'wavePulse': 16,
      'waveLoopMode': 0,
      'waveCoreColor': 4,
      'waveGlowColor': 4,
      'waveIntensity': 66,
      'waveGlowRadius': 2.6,
      'waveSoftness': 78,
      'waveColorGradient': 1,
      'waveOpacity': 76,
      'waveBlendMode': 2,
    },
  ];

  late List<CineRokEffectInstance> _effects;
  int? _selectedIndex;
  bool _isAdjusting = false;
  bool _advancedRgb = false;
  bool _advancedGlitch = false;
  bool _advancedLens = false;
  bool _advancedCameraShake = false;
  bool _advancedMotionBlur = false;
  String? _lastRandomRayLookName;
  String? _lastRandomFlareLookName;

  @override
  void initState() {
    super.initState();
    _effects = [...widget.initialEffects];
    if (_effects.isNotEmpty) _selectedIndex = 0;
    widget.maskEditorController.onAddKeyframe = _addMaskKeyframe;
    widget.maskEditorController.addListener(_maskEditorChanged);
    _syncMaskEditorController();
  }

  @override
  void dispose() {
    widget.maskEditorController.removeListener(_maskEditorChanged);
    widget.maskEditorController.onAddKeyframe = null;
    widget.maskEditorController.setCanEdit(false);
    super.dispose();
  }

  CineRokEffectInstance? get _selectedEffect =>
      _selectedIndex != null && _selectedIndex! < _effects.length
      ? _effects[_selectedIndex!]
      : null;

  void _applyRandomLightRay(CineRokEffectInstance effect) {
    final currentLook = _randomRayLooks.indexWhere(
      (look) => look.entries.every(
        (entry) => (effect.parameters[entry.key] ?? double.nan) == entry.value,
      ),
    );
    final availableLooks = [
      for (var index = 0; index < _randomRayLooks.length; index++)
        if (index != currentLook) index,
    ];
    final selectedIndex =
        availableLooks[math.Random().nextInt(availableLooks.length)];
    _update(
      effect.copyWith(
        parameters: {
          ...effect.parameters,
          ..._randomRayLooks[selectedIndex],
          'rayDirectionPreset': 6,
        },
      ),
    );
    setState(() => _lastRandomRayLookName = _randomRayLookNames[selectedIndex]);
  }

  void _applyRandomCinematicFlare(CineRokEffectInstance effect) {
    final currentLook = _randomFlareLooks.indexWhere(
      (look) => look.entries.every(
        (entry) => effect.parameters[entry.key] == entry.value,
      ),
    );
    final availableLooks = [
      for (var index = 0; index < _randomFlareLooks.length; index++)
        if (index != currentLook) index,
    ];
    final selectedIndex =
        availableLooks[math.Random().nextInt(availableLooks.length)];
    _update(
      effect.copyWith(
        parameters: {...effect.parameters, ..._randomFlareLooks[selectedIndex]},
      ),
    );
    setState(
      () => _lastRandomFlareLookName = _randomFlareLookNames[selectedIndex],
    );
  }

  void _applyRandomWaveLoop(CineRokEffectInstance effect) {
    final currentLook = _randomWaveLooks.indexWhere(
      (look) => look.entries.every(
        (entry) => effect.parameters[entry.key] == entry.value,
      ),
    );
    final availableLooks = [
      for (var index = 0; index < _randomWaveLooks.length; index++)
        if (index != currentLook) index,
    ];
    final selectedIndex =
        availableLooks[math.Random().nextInt(availableLooks.length)];
    _update(
      effect.copyWith(
        parameters: {...effect.parameters, ..._randomWaveLooks[selectedIndex]},
      ),
    );
  }

  void _applyRayDirection(CineRokEffectInstance effect, int direction) {
    final directionSettings = switch (direction) {
      0 => const {'raySourceX': 28.0, 'raySourceY': 18.0, 'rayAngle': 45.0},
      1 => const {'raySourceX': 50.0, 'raySourceY': 50.0, 'rayAngle': 0.0},
      2 => const {'raySourceX': 50.0, 'raySourceY': 0.0, 'rayAngle': 90.0},
      3 => const {'raySourceX': 50.0, 'raySourceY': 100.0, 'rayAngle': -90.0},
      4 => const {'raySourceX': 0.0, 'raySourceY': 50.0, 'rayAngle': 0.0},
      5 => const {'raySourceX': 100.0, 'raySourceY': 50.0, 'rayAngle': 180.0},
      _ => const <String, double>{},
    };
    _update(
      effect.copyWith(
        parameters: {
          ...effect.parameters,
          ...directionSettings,
          'rayDirectionPreset': direction.toDouble(),
        },
      ),
    );
  }

  void _maskEditorChanged() {
    final index = _selectedIndex;
    final mask = widget.maskEditorController.activeMask;
    if (!widget.maskEditorController.canEditMask ||
        index == null ||
        index >= _effects.length ||
        mask == null) {
      return;
    }
    final effect = _effects[index];
    if (effect.effectId != 'FX008' || identical(effect.mask, mask)) return;
    setState(() => _effects[index] = effect.copyWith(mask: mask));
    widget.onPreviewChanged(List.unmodifiable(_effects));
  }

  void _syncMaskEditorController() {
    final effect = _selectedEffect;
    final canEdit = effect?.effectId == 'FX008';
    widget.maskEditorController.setCanEdit(canEdit);
    widget.maskEditorController.updateMask(canEdit ? effect?.mask : null);
  }

  void _addMaskKeyframe() {
    final index = _selectedIndex;
    final point = widget.maskEditorController.selectedPoint;
    if (index == null || index >= _effects.length || point == null) return;
    final effect = _effects[index];
    final oldMask = effect.mask;
    if (effect.effectId != 'FX008' || oldMask == null) return;
    final localTimeUs = widget
        .maskKeyframeTimeUs()
        .clamp(0, 0x7fffffffffffffff)
        .toInt();
    final keyframes = [
      for (final entry in (oldMask['keyframes'] as List?) ?? const [])
        if (entry is Map && entry['timeUs'] != localTimeUs)
          Map<String, Object?>.from(entry),
      <String, Object?>{
        'timeUs': localTimeUs,
        'centerX': point.dx,
        'centerY': point.dy,
      },
    ]..sort((a, b) => (a['timeUs'] as num).compareTo(b['timeUs'] as num));
    _update(
      effect.copyWith(
        algorithmVersion:
            CineRokEffectRegistry.echoMotionTrails.algorithmVersion,
        mask: {...oldMask, 'keyframes': keyframes},
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedIndex != null && _selectedIndex! < _effects.length
        ? _effects[_selectedIndex!]
        : null;
    final definition = selected?.definition;
    return Material(
      color: AppColors.surface,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 8),
                  decoration: BoxDecoration(
                    color: AppColors.secondaryText.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),
              Row(
                children: [
                  const Icon(
                    Icons.auto_awesome,
                    color: AppColors.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 9),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Effects',
                          style: TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Preview updates as you adjust',
                          style: TextStyle(
                            color: AppColors.secondaryText,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AnimatedBuilder(
                    animation: widget.playbackController,
                    builder: (context, _) {
                      final isPlaying = widget.playbackController.isPlaying;
                      return IconButton(
                        tooltip: isPlaying ? 'Pause preview' : 'Play preview',
                        onPressed: () async {
                          if (isPlaying) {
                            await widget.playbackController.pause();
                          } else {
                            await widget.playbackController.play();
                          }
                        },
                        icon: Icon(
                          isPlaying ? Icons.pause : Icons.play_arrow,
                          color: AppColors.primary,
                        ),
                      );
                    },
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              if (!_isAdjusting) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 48,
                  child: _effects.isEmpty
                      ? const Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            'Choose an effect to add it to this clip.',
                            style: TextStyle(color: AppColors.secondaryText),
                          ),
                        )
                      : ReorderableListView(
                          scrollDirection: Axis.horizontal,
                          buildDefaultDragHandles: false,
                          onReorderItem: (oldIndex, newIndex) {
                            setState(() {
                              final item = _effects.removeAt(oldIndex);
                              _effects.insert(newIndex, item);
                              _effects = [
                                for (var i = 0; i < _effects.length; i++)
                                  _effects[i].copyWith(position: i),
                              ];
                              if (_selectedIndex == oldIndex) {
                                _selectedIndex = newIndex;
                              } else if (_selectedIndex != null &&
                                  oldIndex < _selectedIndex! &&
                                  newIndex >= _selectedIndex!) {
                                _selectedIndex = _selectedIndex! - 1;
                              } else if (_selectedIndex != null &&
                                  oldIndex > _selectedIndex! &&
                                  newIndex <= _selectedIndex!) {
                                _selectedIndex = _selectedIndex! + 1;
                              }
                            });
                            _syncMaskEditorController();
                            widget.onPreviewChanged(
                              List.unmodifiable(_effects),
                            );
                          },
                          children: [
                            for (var i = 0; i < _effects.length; i++)
                              ReorderableDragStartListener(
                                key: ValueKey(_effects[i].instanceId),
                                index: i,
                                child: Padding(
                                  padding: const EdgeInsets.only(right: 8),
                                  child: ChoiceChip(
                                    label: Text(
                                      _effects[i].definition?.name ?? 'Effect',
                                    ),
                                    selected: _selectedIndex == i,
                                    onSelected: (_) {
                                      setState(() {
                                        _selectedIndex = i;
                                        _isAdjusting = false;
                                      });
                                      _syncMaskEditorController();
                                    },
                                  ),
                                ),
                              ),
                          ],
                        ),
                ),
                const SizedBox(height: 8),
              ],
              if (_isAdjusting && selected != null && definition != null) ...[
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Back to effects',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => setState(() => _isAdjusting = false),
                      icon: const Icon(Icons.arrow_back),
                    ),
                    Expanded(
                      child: Text(
                        'Adjust ${definition.name}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton(
                      onPressed: () => _resetSelected(definition),
                      child: const Text('Reset'),
                    ),
                  ],
                ),
                const Divider(height: 12),
                Expanded(child: _settings(selected, definition)),
              ] else ...[
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Effects',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: AppColors.secondaryText,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: GridView.builder(
                    padding: EdgeInsets.zero,
                    itemCount: CineRokEffectRegistry.all.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio: 1.05,
                        ),
                    itemBuilder: (context, index) {
                      final effect = CineRokEffectRegistry.all[index];
                      return _effectCard(
                        effect,
                        selected: selected?.effectId == effect.id,
                      );
                    },
                  ),
                ),
              ],
              Row(
                children: [
                  if (!_isAdjusting)
                    TextButton(
                      onPressed: _selectedIndex == null
                          ? null
                          : _removeSelected,
                      child: const Text('Remove effect'),
                    )
                  else
                    TextButton(
                      onPressed: _selectedIndex == null
                          ? null
                          : _removeSelected,
                      child: const Text('Remove'),
                    ),
                  const Spacer(),
                  const Text(
                    'Preview and changes update automatically',
                    style: TextStyle(
                      color: AppColors.secondaryText,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _settings(CineRokEffectInstance effect, EffectDefinition definition) {
    if (effect.effectId == 'FX001') return _rgbSettings(effect, definition);
    if (effect.effectId == 'FX003') {
      return _digitalGlitchSettings(effect, definition);
    }
    if (effect.effectId == 'FX012') {
      return _lensDistortionSettings(effect, definition);
    }
    if (effect.effectId == 'FX007') {
      return _cameraShakeSettings(effect, definition);
    }
    if (effect.effectId == 'FX004') {
      return _motionBlurSettings(effect, definition);
    }
    if (effect.effectId == 'FX008') {
      return _echoMotionSettings(effect, definition);
    }
    if (effect.effectId == 'FX013') {
      return _lightSettings(effect, definition);
    }
    final rgbMode = effect.effectId == 'FX001'
        ? RGBModePreset.fromIndex(effect.parameters['mode'])
        : null;
    return ListView(
      children: [
        if (effect.effectId == 'FX008' &&
            defaultTargetPlatform != TargetPlatform.android)
          Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'Echo & Motion Trails currently renders on Android only.',
              style: TextStyle(color: AppColors.secondaryText, fontSize: 11),
            ),
          ),
        if (effect.effectId == 'FX003') ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Quick look'),
            subtitle: const Text('Apply a vivid glitch starting point'),
            trailing: OutlinedButton.icon(
              onPressed: () => _applyNeonGlitch(effect),
              icon: const Icon(Icons.auto_awesome, size: 16),
              label: const Text('Neon Glitch'),
            ),
          ),
          const Divider(height: 12),
        ],
        for (final parameter in definition.parameters)
          if (!(parameter.key == 'speed' &&
                  rgbMode?.motionClass == EffectMotionClass.staticEffect) &&
              !(parameter.key == 'seed' && rgbMode?.name != 'Glitch') &&
              !(parameter.key == 'direction' &&
                  const {
                    'Radial',
                    'Vertical',
                    'Shake',
                    'Cinema',
                  }.contains(rgbMode?.name)))
            _parameterControl(effect, parameter),
        _slider(
          title: effect.effectId == 'FX002' ? 'Strength' : 'Mix',
          value: effect.mix,
          minimum: 0,
          maximum: 1,
          divisions: 100,
          suffix: '%',
          displayValue: '${(effect.mix * 100).round()}%',
          onChanged: (value) => _update(effect.copyWith(mix: value)),
        ),
        Text(
          'Algorithm v${effect.algorithmVersion}',
          style: const TextStyle(color: AppColors.secondaryText, fontSize: 11),
        ),
      ],
    );
  }

  Widget _lightSettings(
    CineRokEffectInstance effect,
    EffectDefinition definition,
  ) {
    final preset = (effect.parameters['preset'] ?? 0).round();
    final isLeak = preset == 1;
    final isRays = preset == 2;
    final isSweep = preset == 3;
    final isOrbit = preset == 4;
    final isWave = preset == 5;
    final isGlitchBurst = preset == 6;
    final isCinematicFlare = preset == 7;
    final activeRandomWaveIndex = isWave
        ? _randomWaveLooks.indexWhere(
            (look) => look.entries.every(
              (entry) => effect.parameters[entry.key] == entry.value,
            ),
          )
        : -1;
    final isCustomRayDirection =
        (effect.parameters['rayDirectionPreset'] ?? 0).round() == 6;
    return ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.divider),
          ),
          child: Row(
            children: [
              Icon(
                isRays
                    ? Icons.flare
                    : isSweep
                    ? Icons.auto_awesome
                    : isOrbit
                    ? Icons.motion_photos_on_outlined
                    : isWave
                    ? Icons.waves_outlined
                    : isGlitchBurst
                    ? Icons.bolt
                    : isCinematicFlare
                    ? Icons.flare
                    : isLeak
                    ? Icons.wb_sunny_outlined
                    : Icons.flash_on,
                color: AppColors.primary,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isRays
                          ? 'Light Rays'
                          : isSweep
                          ? 'Light Sweep'
                          : isOrbit
                          ? 'Orbit Loop'
                          : isWave
                          ? 'Wave Loop'
                          : isGlitchBurst
                          ? 'Light Glitch Burst'
                          : isCinematicFlare
                          ? 'Cinematic Flare'
                          : isLeak
                          ? 'Light Leak'
                          : 'White Flash',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isLeak
                          ? 'A warm, glowing light sweeps across the frame.'
                          : isRays
                          ? 'Soft animated beams fan out from a light source.'
                          : isSweep
                          ? 'A moving band of light glides across the image.'
                          : isOrbit
                          ? 'A rotating elliptical light trail with a luminous core and fading tail.'
                          : isWave
                          ? 'A continuous light wave with a soft core and a gently moving highlight.'
                          : isGlitchBurst
                          ? 'Procedural light bursts with evolving streaks, color and motion.'
                          : isCinematicFlare
                          ? 'A moving optical source with anamorphic streaks, lens ghosts and bloom.'
                          : 'A timed white pulse with a smooth fade.',
                      style: const TextStyle(
                        color: AppColors.secondaryText,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (isWave) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              onPressed: () => _applyRandomWaveLoop(effect),
              icon: const Icon(Icons.casino_outlined),
              label: const Text('Random Wave'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 2, bottom: 4),
            child: Text(
              activeRandomWaveIndex < 0
                  ? 'Apply one of 6 balanced wave looks.'
                  : 'Applied look: ${_randomWaveLookNames[activeRandomWaveIndex]}',
              style: TextStyle(color: AppColors.secondaryText, fontSize: 11),
            ),
          ),
        ],
        if (isRays) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              onPressed: () => _applyRandomLightRay(effect),
              icon: const Icon(Icons.casino_outlined),
              label: const Text('Random Light Ray'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 2, bottom: 4),
            child: Text(
              _lastRandomRayLookName == null
                  ? 'Randomly applies one of 5 balanced ray looks.'
                  : 'Applied look: $_lastRandomRayLookName',
              style: TextStyle(color: AppColors.secondaryText, fontSize: 11),
            ),
          ),
        ],
        if (isCinematicFlare) ...[
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton.tonalIcon(
              onPressed: () => _applyRandomCinematicFlare(effect),
              icon: const Icon(Icons.casino_outlined),
              label: const Text('Random Flare'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(left: 12, top: 2, bottom: 4),
            child: Text(
              _lastRandomFlareLookName == null
                  ? 'Apply one of 5 cinematic flare looks.'
                  : 'Applied look: $_lastRandomFlareLookName',
              style: TextStyle(color: AppColors.secondaryText, fontSize: 11),
            ),
          ),
        ],
        if (isOrbit || isWave || isGlitchBurst || isCinematicFlare) ...[
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _saveLightPreset(effect),
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: const Text('Save Preset'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _showLightPresets(effect),
                  icon: const Icon(Icons.collections_bookmark_outlined),
                  label: const Text('My Presets'),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        for (final parameter in definition.parameters)
          if (parameter.key == 'preset' ||
              (isLeak && parameter.key.startsWith('leak')) ||
              (isRays &&
                  parameter.key.startsWith('ray') &&
                  (isCustomRayDirection ||
                      (parameter.key != 'raySourceX' &&
                          parameter.key != 'raySourceY'))) ||
              (isSweep && parameter.key.startsWith('sweep')) ||
              (isOrbit && parameter.key.startsWith('orbit')) ||
              (isWave && parameter.key.startsWith('wave')) ||
              (isGlitchBurst && parameter.key.startsWith('glitchBurst')) ||
              (isCinematicFlare && parameter.key.startsWith('flare')) ||
              (isCinematicFlare &&
                  const {
                    'flashAtSeconds',
                    'intensity',
                    'durationMs',
                    'attackMs',
                    'holdMs',
                  }.contains(parameter.key)) ||
              (!isLeak &&
                  !isRays &&
                  !isSweep &&
                  !isOrbit &&
                  !isWave &&
                  !isGlitchBurst &&
                  !isCinematicFlare &&
                  !parameter.key.startsWith('leak') &&
                  !parameter.key.startsWith('ray') &&
                  !parameter.key.startsWith('sweep') &&
                  !parameter.key.startsWith('orbit') &&
                  !parameter.key.startsWith('wave') &&
                  !parameter.key.startsWith('glitchBurst') &&
                  !parameter.key.startsWith('flare') &&
                  (!isCinematicFlare ||
                      !const {
                        'flashAtSeconds',
                        'intensity',
                        'durationMs',
                        'attackMs',
                        'holdMs',
                      }.contains(parameter.key))))
            _parameterControl(effect, parameter),
        _slider(
          title: 'Mix',
          value: effect.mix,
          minimum: 0,
          maximum: 1,
          divisions: 100,
          suffix: '%',
          displayValue: '${(effect.mix * 100).round()}%',
          onChanged: (value) => _update(effect.copyWith(mix: value)),
        ),
      ],
    );
  }

  Future<void> _saveLightPreset(CineRokEffectInstance effect) async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Save Light preset'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Preset name'),
          onSubmitted: (value) => Navigator.pop(dialogContext, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    try {
      await _userEffectPresets.save(
        effectId: 'FX013',
        name: name,
        parameters: effect.parameters,
        mix: effect.mix,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Preset saved to My Presets.')),
        );
      }
    } on DatabaseException catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('A preset with that name already exists.'),
          ),
        );
      }
    }
  }

  Future<void> _showLightPresets(CineRokEffectInstance effect) async {
    final selected = await showDialog<Map<String, Object?>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('My Light presets'),
        content: SizedBox(
          width: 360,
          child: FutureBuilder<List<Map<String, Object?>>>(
            future: _userEffectPresets.list('FX013'),
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final presets = snapshot.data ?? const [];
              if (presets.isEmpty) return const Text('No saved presets yet.');
              return ListView.builder(
                shrinkWrap: true,
                itemCount: presets.length,
                itemBuilder: (context, index) {
                  final preset = presets[index];
                  return ListTile(
                    title: Text(preset['name'] as String? ?? 'Light preset'),
                    onTap: () => Navigator.pop(dialogContext, preset),
                    trailing: IconButton(
                      tooltip: 'Delete preset',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () async {
                        await _userEffectPresets.delete(preset['id'] as String);
                        if (dialogContext.mounted) {
                          Navigator.pop(dialogContext);
                          await _showLightPresets(effect);
                        }
                      },
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
    if (selected == null || !mounted) return;
    final parameters = _userEffectPresets.decodeParameters(
      selected['parameters_json'],
    );
    _update(
      effect.copyWith(
        parameters: parameters,
        mix: (selected['mix'] as num?)?.toDouble() ?? effect.mix,
      ),
    );
  }

  Widget _echoMotionSettings(
    CineRokEffectInstance effect,
    EffectDefinition definition,
  ) {
    final byKey = {
      for (final parameter in definition.parameters) parameter.key: parameter,
    };
    final preset = EchoMotionPreset.fromIndex(effect.parameters['preset']);
    final hasCurrentPreset = effect.algorithmVersion >= 2;
    final visibleParameterKeys = effect.algorithmVersion >= 4
        ? preset.visibleParameterKeys
        : hasCurrentPreset
        ? preset.legacyVisibleParameterKeys
        : EchoMotionPreset.legacyParameterKeys;
    final displayParameterKeys = visibleParameterKeys
        .where(
          (key) =>
              !(effect.algorithmVersion < 6 && key == 'motionIsolation') &&
              !(effect.algorithmVersion < 7 &&
                  (key == 'trailDurationMs' || key == 'fadeCurve')) &&
              !(effect.algorithmVersion < 8 &&
                  (key == 'syncToBpm' || key == 'bpm')) &&
              !(effect.algorithmVersion < 9 &&
                  (key == 'beatDivision' || key == 'beatOffset')) &&
              !(effect.algorithmVersion >= 7 && key == 'echoSpacingMs') &&
              !(effect.algorithmVersion >= 8 &&
                  key == 'bpm' &&
                  (effect.parameters['syncToBpm'] ?? 0) < 0.5) &&
              !(effect.algorithmVersion >= 8 &&
                  key == 'animationCycle' &&
                  (effect.parameters['syncToBpm'] ?? 0) >= 0.5) &&
              !(effect.algorithmVersion >= 9 &&
                  (key == 'beatDivision' || key == 'beatOffset') &&
                  (effect.parameters['syncToBpm'] ?? 0) < 0.5),
        )
        .toList(growable: false);
    const primaryKeys = {
      'echoCount',
      'trailDurationMs',
      'startingIntensity',
      'decay',
      'motionIsolation',
      'fadeCurve',
      'syncToBpm',
      'bpm',
      'beatDivision',
      'beatOffset',
      'offsetX',
      'offsetY',
      'leftCopies',
      'rightCopies',
      'spacingX',
      'startOpacity',
      'opacityDecay',
      'symmetry',
    };
    final advancedKeys = displayParameterKeys
        .where((key) => !primaryKeys.contains(key))
        .toList(growable: false);
    return ListView(
      children: [
        if (defaultTargetPlatform != TargetPlatform.android)
          const Padding(
            padding: EdgeInsets.only(bottom: 8),
            child: Text(
              'Echo & Motion Trails currently renders on Android only.',
              style: TextStyle(color: AppColors.secondaryText, fontSize: 11),
            ),
          ),
        const Text('Presets'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final item in EchoMotionPreset.all)
              ChoiceChip(
                avatar: Icon(switch (item.id) {
                  'rgb_echo' => Icons.color_lens_outlined,
                  'spiral_echo' => Icons.all_inclusive,
                  'extreme_echo' => Icons.flash_on,
                  'soft_echo' => Icons.blur_on,
                  'liquid_echo' => Icons.water_drop,
                  'pop_art_echo' => Icons.grid_on,
                  'symmetric_echo' => Icons.compare_arrows,
                  _ => Icons.blur_on,
                }, size: 17),
                label: Text(item.name),
                selected: hasCurrentPreset && item.id == preset.id,
                onSelected: (_) => _updateEchoMotionPreset(effect, item),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            hasCurrentPreset ? preset.description : 'Original Echo look is preserved. Select a preset to use the new renderer.',
            style: const TextStyle(
              color: AppColors.secondaryText,
              fontSize: 11,
            ),
          ),
        ),
        if (preset.id == 'symmetric_echo')
          const ListTile(
            contentPadding: EdgeInsets.zero,
            enabled: false,
            title: Text('Time Delay'),
            subtitle: Text(
              'Unavailable until the renderer can guarantee frames come from this clip.',
            ),
          ),
        for (final key in primaryKeys)
          if (displayParameterKeys.contains(key) && byKey.containsKey(key))
            _parameterControl(effect, byKey[key]!),
        if (effect.mask != null) _maskSettings(effect),
        if (advancedKeys.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: const Text('Advanced'),
            subtitle: const Text('Fine tune color, motion and trail shape'),
            children: [
              for (final key in advancedKeys)
                if (byKey.containsKey(key))
                  _parameterControl(effect, byKey[key]!),
            ],
          ),
        if (preset.id == 'symmetric_echo') _symmetricEchoCopyControls(effect),
        _slider(
          title: 'Overall Effect Mix',
          value: effect.mix,
          minimum: 0,
          maximum: 1,
          divisions: 100,
          suffix: '%',
          displayValue: '${(effect.mix * 100).round()}%',
          onChanged: (value) => _update(effect.copyWith(mix: value)),
        ),
        const Padding(
          padding: EdgeInsets.only(left: 12, right: 12, bottom: 8),
          child: Text(
            'Balances the complete trail against the original frame.',
            style: TextStyle(color: AppColors.secondaryText, fontSize: 11),
          ),
        ),
      ],
    );
  }

  Widget _symmetricEchoCopyControls(CineRokEffectInstance effect) {
    final parameters = effect.parameters;
    final leftCount = (parameters['leftEnabled'] ?? 1) >= 0.5
        ? (parameters['leftCopies'] ?? 5).round()
        : 0;
    final rightCount = (parameters['rightEnabled'] ?? 1) >= 0.5
        ? (parameters['rightCopies'] ?? 5).round()
        : 0;
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: EdgeInsets.zero,
      title: const Text('Copy Controls'),
      subtitle: const Text('Optional adjustments for individual copies'),
      children: [
        for (final side in const ['Left', 'Right'])
          for (
            var index = 1;
            index <= (side == 'Left' ? leftCount : rightCount);
            index++
          )
            _symmetricEchoCopyControl(effect, side, index),
      ],
    );
  }

  Widget _symmetricEchoCopyControl(
    CineRokEffectInstance effect,
    String side,
    int index,
  ) {
    final prefix = '${side.toLowerCase()}Copy$index';
    final parameters = effect.parameters;
    final overridden = (parameters['${prefix}Override'] ?? 0) >= 0.5;
    return ExpansionTile(
      tilePadding: const EdgeInsets.only(left: 8),
      childrenPadding: const EdgeInsets.only(left: 12),
      title: Row(
        children: [
          Expanded(child: Text('$side Copy $index')),
          Switch(
            value: overridden,
            onChanged: (value) =>
                _setEchoCopyOverride(effect, side, index, value),
          ),
        ],
      ),
      subtitle: Text(overridden ? 'Custom values' : 'Using preset values'),
      children: [
        if (overridden) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Enabled'),
            value: (parameters['${prefix}Enabled'] ?? 1) >= 0.5,
            onChanged: (value) => _updateEffectParameter(
              effect,
              '${prefix}Enabled',
              value ? 1 : 0,
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => _resetEchoCopy(effect, prefix),
              icon: const Icon(Icons.restart_alt, size: 16),
              label: const Text('Reset Copy'),
            ),
          ),
          for (final control in const [
            ('Opacity', 'Opacity', 0.0, 100.0, '%'),
            ('Position X', 'PositionX', -100.0, 100.0, '%'),
            ('Position Y', 'PositionY', -100.0, 100.0, '%'),
            ('Scale', 'Scale', 10.0, 200.0, '%'),
            ('Rotation', 'Rotation', -180.0, 180.0, '°'),
          ])
            _slider(
              title: control.$1,
              value:
                  parameters['$prefix${control.$2}'] ??
                  (control.$2 == 'Opacity'
                      ? (parameters['startOpacity'] ?? 80)
                      : control.$2 == 'Scale'
                      ? 100
                      : 0),
              minimum: control.$3,
              maximum: control.$4,
              divisions: (control.$4 - control.$3).round(),
              suffix: control.$5,
              displayValue:
                  '${(parameters['$prefix${control.$2}'] ?? (control.$2 == 'Opacity'
                          ? (parameters['startOpacity'] ?? 80)
                          : control.$2 == 'Scale'
                          ? 100
                          : 0)).round()}${control.$5}',
              onChanged: (value) =>
                  _updateEffectParameter(effect, '$prefix${control.$2}', value),
            ),
        ],
      ],
    );
  }

  void _resetEchoCopy(CineRokEffectInstance effect, String prefix) {
    final parameters = <String, double>{...effect.parameters}
      ..removeWhere(
        (key, _) => [
          'Override',
          'Enabled',
          'Opacity',
          'PositionX',
          'PositionY',
          'Scale',
          'Rotation',
        ].any((suffix) => key == '$prefix$suffix'),
      );
    _update(effect.copyWith(parameters: parameters));
  }

  void _setEchoCopyOverride(
    CineRokEffectInstance effect,
    String side,
    int index,
    bool enabled,
  ) {
    final prefix = '${side.toLowerCase()}Copy$index';
    final parameters = <String, double>{...effect.parameters};
    if (enabled) {
      final stepX = (parameters['spacingX'] ?? 8) * index / 100;
      final stepY = (parameters['spacingY'] ?? 0) * index / 100;
      final angle = (parameters['directionAngle'] ?? 0) * math.pi / 180;
      final directionX = stepX * math.cos(angle) - stepY * math.sin(angle);
      final directionY = stepX * math.sin(angle) + stepY * math.cos(angle);
      final sideSign = side == 'Left' ? -1.0 : 1.0;
      final symmetry = (parameters['symmetry'] ?? 1) >= 0.5;
      final scale = math.max(
        10.0,
        100 - index * (parameters['scaleDecay'] ?? 0),
      );
      final opacity =
          (parameters['startOpacity'] ?? 80) *
          math.pow((parameters['opacityDecay'] ?? 75) / 100, index - 1);
      parameters.addAll({
        '${prefix}Override': 1,
        '${prefix}Enabled': 1,
        '${prefix}Opacity': opacity.toDouble(),
        '${prefix}PositionX': (directionX * sideSign * 100)
            .clamp(-100, 100)
            .toDouble(),
        '${prefix}PositionY': (directionY * sideSign * 100)
            .clamp(-100, 100)
            .toDouble(),
        '${prefix}Scale': scale.toDouble(),
        '${prefix}Rotation':
            (parameters['rotationStep'] ?? 0) *
            index *
            (symmetry ? sideSign : 1),
      });
    } else {
      parameters.removeWhere(
        (key, _) => [
          'Override',
          'Enabled',
          'Opacity',
          'PositionX',
          'PositionY',
          'Scale',
          'Rotation',
        ].any((suffix) => key == '$prefix$suffix'),
      );
    }
    _update(effect.copyWith(parameters: parameters));
  }

  Widget _maskSettings(CineRokEffectInstance effect) {
    final mask = effect.mask!;
    final type = mask['type']?.toString() ?? 'ellipse';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        Row(
          children: [
            const Expanded(child: Text('Manual mask')),
            TextButton.icon(
              onPressed: () => _update(effect.copyWith(clearMask: true)),
              icon: const Icon(Icons.delete_outline, size: 16),
              label: const Text('Remove'),
            ),
          ],
        ),
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text(
            'Mask shape',
            style: TextStyle(
              color: AppColors.secondaryText,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        MaskShapePicker(
          selectedType: type,
          onSelected: (nextType) =>
              _update(effect.copyWith(mask: {...mask, 'type': nextType})),
        ),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text(
            'Drag to move the mask. Pinch with two fingers to resize it.',
            style: TextStyle(color: AppColors.secondaryText, fontSize: 11),
          ),
        ),
        _slider(
          title: 'Horizontal size',
          value: (mask['radiusX'] as num?)?.toDouble() ?? 0.25,
          minimum: 0.03,
          maximum: 0.5,
          divisions: 47,
          suffix: '%',
          displayValue:
              '${(((mask['radiusX'] as num?)?.toDouble() ?? 0.25) * 100).round()}%',
          onChanged: (value) =>
              _update(effect.copyWith(mask: {...mask, 'radiusX': value})),
        ),
        _slider(
          title: 'Vertical size',
          value: (mask['radiusY'] as num?)?.toDouble() ?? 0.25,
          minimum: 0.03,
          maximum: 0.5,
          divisions: 47,
          displayValue:
              '${(((mask['radiusY'] as num?)?.toDouble() ?? 0.25) * 100).round()}%',
          onChanged: (value) =>
              _update(effect.copyWith(mask: {...mask, 'radiusY': value})),
        ),
        _slider(
          title: 'Edge feather',
          value: (mask['feather'] as num?)?.toDouble() ?? 0.04,
          minimum: 0,
          maximum: 0.25,
          divisions: 50,
          displayValue:
              '${(((mask['feather'] as num?)?.toDouble() ?? 0.04) * 100).round()}%',
          onChanged: (value) =>
              _update(effect.copyWith(mask: {...mask, 'feather': value})),
        ),
      ],
    );
  }

  void _updateEchoMotionPreset(
    CineRokEffectInstance effect,
    EchoMotionPreset preset,
  ) {
    final parameters = <String, double>{
      ...CineRokEffectRegistry.echoMotionTrails.defaultParameters,
      ...preset.defaults,
    };
    _update(
      effect.copyWith(
        algorithmVersion:
            CineRokEffectRegistry.echoMotionTrails.algorithmVersion,
        presetId: preset.id,
        presetVersion: 1,
        parameters: parameters,
        enabled: true,
      ),
    );
  }

  Widget _lensDistortionSettings(
    CineRokEffectInstance effect,
    EffectDefinition definition,
  ) {
    final byKey = {for (final item in definition.parameters) item.key: item};
    final preset = LensDistortionPreset.fromMode(effect.parameters['mode']);
    final fisheyePulse = preset.id == 'LD010';
    final vortexSpin = preset.id == 'LD011';
    final pulseMode = (effect.parameters['pulseMode'] ?? 0).round();
    final vortexMode = (effect.parameters['vortexMode'] ?? 0).round();
    return ListView(
      children: [
        _parameterControl(effect, byKey['mode']!),
        _parameterControl(effect, byKey['intensity']!),
        _parameterControl(effect, byKey['radius']!),
        if (fisheyePulse) ...[
          _parameterControl(effect, byKey['pulseMode']!),
          _parameterControl(effect, byKey['frequency']!),
          _parameterControl(effect, byKey['speed']!),
          _parameterControl(effect, byKey['maxLensAngle']!),
        ],
        if (vortexSpin) ...[
          _parameterControl(effect, byKey['vortexMode']!),
          _parameterControl(effect, byKey['twistAngle']!),
          _parameterControl(effect, byKey['frequency']!),
          _parameterControl(effect, byKey['speed']!),
        ],
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              const Text('Controls'),
              const Spacer(),
              ChoiceChip(
                label: const Text('Basic'),
                selected: !_advancedLens,
                onSelected: (_) => setState(() => _advancedLens = false),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('Advanced'),
                selected: _advancedLens,
                onSelected: (_) => setState(() => _advancedLens = true),
              ),
            ],
          ),
        ),
        if (_advancedLens) ...[
          _parameterControl(effect, byKey['centerX']!),
          _parameterControl(effect, byKey['centerY']!),
          if (!fisheyePulse) _parameterControl(effect, byKey['falloff']!),
          if (fisheyePulse && pulseMode != 3)
            _parameterControl(effect, byKey['minimumDistortion']!),
          if (fisheyePulse &&
              (pulseMode == 0 || pulseMode == 1 || pulseMode == 2))
            _parameterControl(effect, byKey['pulseSharpness']!),
          if (fisheyePulse && pulseMode == 2)
            _parameterControl(effect, byKey['doublePulseStrength']!),
          if (fisheyePulse && pulseMode == 3)
            _parameterControl(effect, byKey['damping']!),
          if (fisheyePulse && pulseMode == 4) ...[
            _parameterControl(effect, byKey['attack']!),
            _parameterControl(effect, byKey['hold']!),
            _parameterControl(effect, byKey['recovery']!),
          ],
          if (vortexSpin) _parameterControl(effect, byKey['easing']!),
          if (vortexSpin &&
              (vortexMode == 0 || vortexMode == 3 || vortexMode == 4))
            _parameterControl(effect, byKey['direction']!),
          if (vortexSpin && vortexMode == 3)
            _parameterControl(effect, byKey['damping']!),
          if (vortexSpin && vortexMode == 4) ...[
            _parameterControl(effect, byKey['attack']!),
            _parameterControl(effect, byKey['hold']!),
            _parameterControl(effect, byKey['recovery']!),
          ],
          _parameterControl(effect, byKey['zoomCompensation']!),
          _parameterControl(effect, byKey['edgeMode']!),
        ],
        _slider(
          title: 'Mix',
          value: effect.mix,
          minimum: 0,
          maximum: 1,
          divisions: 100,
          suffix: '%',
          displayValue: '${(effect.mix * 100).round()}%',
          onChanged: (value) => _update(effect.copyWith(mix: value)),
        ),
        Text(switch (preset.id) {
          'LD010' => 'Fisheye Pulse uses a bounded radial lens map and clip-time animation.',
          'LD011' =>
            'Vortex Spin rotates source sampling around the selected center.',
          _ => 'Bulge and Pinch keep their existing renderer and project appearance.',
        }, style: TextStyle(color: AppColors.secondaryText, fontSize: 11)),
      ],
    );
  }

  Widget _digitalGlitchSettings(
    CineRokEffectInstance effect,
    EffectDefinition definition,
  ) {
    final preset = effect.presetId != null
        ? DigitalGlitchPreset.fromId(effect.presetId)
        : DigitalGlitchPreset.fromIndex(effect.parameters['preset']);
    final byKey = {for (final item in definition.parameters) item.key: item};
    final moduleControls = <String, List<String>>{
      'rgb': ['rgbAmount'],
      'horizontalSlice': ['sliceAmount', 'sliceDensity', 'sliceProbability'],
      'verticalSlice': ['verticalSliceAmount'],
      'stretch': [
        'stretchAmount',
        'stretchDirection',
        'stretchRegionCount',
        'stretchAnchor',
        'stretchSoftness',
      ],
      'block': [
        'blockSize',
        'blockProbability',
        'blockBehavior',
        'blockAspect',
      ],
      'quantize': ['quantization'],
      'noise': ['noiseAmount', 'noiseColorMode', 'noiseStreakAmount'],
      'scanlines': [
        'scanlineStrength',
        'scanlineDensity',
        'scanlineThickness',
        'scanlineSpeed',
      ],
      'blur': ['blurAmount', 'blurQuality'],
      'wave': ['waveAmount', 'waveFrequency'],
      'spatialJitter': ['spatialJitterAmount'],
    };
    final primaryControls = <String, String>{
      'horizontalSlice': 'sliceAmount',
      'verticalSlice': 'verticalSliceAmount',
      'stretch': 'stretchAmount',
      'block': 'blockProbability',
      'rgb': 'rgbAmount',
      'quantize': 'quantization',
      'noise': 'noiseAmount',
      'scanlines': 'scanlineStrength',
      'blur': 'blurAmount',
      'wave': 'waveAmount',
      'spatialJitter': 'spatialJitterAmount',
    };
    final basicKeys = [
      for (final entry in primaryControls.entries)
        if (preset.modules.contains(entry.key)) entry.value,
    ];
    final advancedKeys = <String>{
      for (final module in preset.modules) ...?moduleControls[module],
      'randomness',
      'burstProbability',
      'burstFrequency',
      'attack',
      'hold',
      'recovery',
      'seed',
      'edgeMode',
    };
    return ListView(
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Preset'),
          subtitle: const Text(
            'Each preset combines glitch modules and motion.',
          ),
          trailing: DropdownButton<String>(
            value: preset.id,
            items: [
              for (final option in DigitalGlitchPreset.all)
                DropdownMenuItem(value: option.id, child: Text(option.name)),
            ],
            onChanged: (id) {
              if (id == null) return;
              _updateDigitalGlitchPreset(
                effect,
                DigitalGlitchPreset.fromId(id),
              );
            },
          ),
        ),
        _parameterControl(effect, byKey['intensity']!),
        _parameterControl(effect, byKey['strengthProfile']!),
        _parameterControl(effect, byKey['speed']!),
        _parameterControl(effect, byKey['animationMode']!),
        _parameterControl(effect, byKey['direction']!),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              const Text('Controls'),
              const Spacer(),
              ChoiceChip(
                label: const Text('Basic'),
                selected: !_advancedGlitch,
                onSelected: (_) => setState(() => _advancedGlitch = false),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('Advanced'),
                selected: _advancedGlitch,
                onSelected: (_) => setState(() => _advancedGlitch = true),
              ),
            ],
          ),
        ),
        if (!_advancedGlitch)
          for (final key in basicKeys)
            if (byKey[key] != null) _parameterControl(effect, byKey[key]!),
        if (preset.modules.contains('proceduralGraphics')) ...[
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.science_outlined, size: 18),
            title: Text('Procedural Graphics (Experimental)'),
            subtitle: Text(
              'V5 controls remain inactive. Digital Streak below is a separate opt-in module.',
            ),
          ),
        ],
        if (preset.id == 'cyber_glitch' &&
            effect.algorithmVersion >= 5 &&
            effect.presetVersion >= 2) ...[
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.waves_outlined, size: 18),
            title: Text('Digital Streak Generator'),
            subtitle: Text(
              'Optional GPU overlay. Existing projects stay off until enabled.',
            ),
          ),
          _parameterControl(effect, byKey['digitalStreakEnabled']!),
          if ((effect.parameters['digitalStreakEnabled'] ?? 0) >= 0.5) ...[
            _parameterControl(effect, byKey['renderMode']!),
            if ((effect.parameters['renderMode'] ?? 0) < 0.5)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Digital Streak is hidden in Distortion Only. Choose Graphic Overlay or Composite to see it.',
                  style: TextStyle(
                    color: AppColors.secondaryText,
                    fontSize: 12,
                  ),
                ),
              ),
            for (final key in const [
              'digitalStreakAmount',
              'digitalStreakDensity',
              'digitalStreakGlow',
            ])
              _parameterControl(effect, byKey[key]!),
            if (_advancedGlitch)
              for (final key in const [
                'digitalStreakLength',
                'digitalStreakThickness',
                'digitalStreakLifetime',
                'digitalStreakPalette',
                'digitalStreakDirectionVariation',
                'overlayBlendMode',
              ])
                _parameterControl(effect, byKey[key]!),
          ],
        ],
        if (_advancedGlitch)
          for (final key in advancedKeys)
            if (byKey[key] != null) _parameterControl(effect, byKey[key]!),
        _slider(
          title: 'Mix',
          value: effect.mix,
          minimum: 0,
          maximum: 1,
          divisions: 100,
          suffix: '%',
          displayValue: '${(effect.mix * 100).round()}%',
          onChanged: (value) => _update(effect.copyWith(mix: value)),
        ),
        Text(
          'FX003 renderer: Stable V2 (V5 experimental)',
          style: const TextStyle(color: AppColors.secondaryText, fontSize: 11),
        ),
      ],
    );
  }

  Widget _cameraShakeSettings(
    CineRokEffectInstance effect,
    EffectDefinition definition,
  ) {
    final byKey = {for (final item in definition.parameters) item.key: item};
    final version2 = effect.algorithmVersion >= 2;
    final presetIndex = (effect.parameters['preset'] ?? 0).round().clamp(
      0,
      CameraShakePreset.all.length - 1,
    );
    final autoZoomDefinition = version2
        ? byKey['autoZoom']!
        : EffectParameterDefinition(
            key: 'autoZoom',
            label: 'Auto Zoom',
            minimum: 0,
            maximum: 2,
            defaultValue: 1,
            kind: EffectParameterKind.choice,
            choices: byKey['autoZoom']!.choices.take(3).toList(),
          );
    return ListView(
      children: [
        _parameterControl(effect, byKey['preset']!),
        _parameterControl(effect, byKey['intensity']!),
        _parameterControl(effect, byKey['speed']!),
        _parameterControl(effect, byKey['animationMode']!),
        _parameterControl(effect, autoZoomDefinition),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              const Text('Controls'),
              const Spacer(),
              ChoiceChip(
                label: const Text('Basic'),
                selected: !_advancedCameraShake,
                onSelected: (_) => setState(() => _advancedCameraShake = false),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('Advanced'),
                selected: _advancedCameraShake,
                onSelected: (_) => setState(() => _advancedCameraShake = true),
              ),
            ],
          ),
        ),
        if (_advancedCameraShake) ...[
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Motion Engine'),
            subtitle: Text(
              version2
                  ? 'V2 procedural motion'
                  : 'V1 legacy motion; saved project appearance is preserved',
            ),
            trailing: DropdownButton<int>(
              value: version2 ? 2 : 1,
              items: const [
                DropdownMenuItem(value: 1, child: Text('V1')),
                DropdownMenuItem(value: 2, child: Text('V2')),
              ],
              onChanged: (next) {
                if (next == null) return;
                _update(effect.copyWith(algorithmVersion: next));
              },
            ),
          ),
          _parameterControl(effect, byKey['horizontalAmount']!),
          _parameterControl(effect, byKey['verticalAmount']!),
          _parameterControl(effect, byKey['rotationAmount']!),
          _parameterControl(effect, byKey['zoomAmount']!),
          _parameterControl(effect, byKey['frequency']!),
          _parameterControl(effect, byKey['randomness']!),
          _parameterControl(effect, byKey['smoothness']!),
          _parameterControl(effect, byKey['burstProbability']!),
          _parameterControl(effect, byKey['attack']!),
          _parameterControl(effect, byKey['hold']!),
          _parameterControl(effect, byKey['decay']!),
          _parameterControl(effect, byKey['seed']!),
          _parameterControl(effect, byKey['edgeMode']!),
          if (version2) ...[
            _parameterControl(effect, byKey['strengthProfile']!),
            _parameterControl(effect, byKey['frequencyVariation']!),
            _parameterControl(effect, byKey['amplitudeVariation']!),
            _parameterControl(effect, byKey['directionVariation']!),
            if (presetIndex != 2 && presetIndex != 3)
              _parameterControl(effect, byKey['motionPath']!)
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  presetIndex == 2
                      ? 'Horizontal Shake keeps movement on the X axis.'
                      : 'Vertical Shake keeps movement on the Y axis.',
                  style: const TextStyle(
                    color: AppColors.secondaryText,
                    fontSize: 12,
                  ),
                ),
              ),
            _parameterControl(effect, byKey['driftAmount']!),
            _parameterControl(effect, byKey['vibrationAmount']!),
            _parameterControl(effect, byKey['channelVariation']!),
            _parameterControl(effect, byKey['impactRebound']!),
            _parameterControl(effect, byKey['damping']!),
            _parameterControl(effect, byKey['animationCurve']!),
          ],
        ],
        _slider(
          title: 'Mix',
          value: effect.mix,
          minimum: 0,
          maximum: 1,
          divisions: 100,
          suffix: '%',
          displayValue: '${(effect.mix * 100).round()}%',
          onChanged: (value) => _update(effect.copyWith(mix: value)),
        ),
        const Text(
          'Motion is evaluated from the clip timeline, so seeking and export stay deterministic.',
          style: TextStyle(color: AppColors.secondaryText, fontSize: 11),
        ),
      ],
    );
  }

  Widget _motionBlurSettings(
    CineRokEffectInstance effect,
    EffectDefinition definition,
  ) {
    final byKey = {for (final item in definition.parameters) item.key: item};
    final currentIndex = _effects.indexWhere(
      (item) => item.instanceId == effect.instanceId,
    );
    final precedingEnabledEffect = currentIndex <= 0
        ? null
        : _effects.take(currentIndex).where((item) => item.enabled).lastOrNull;
    final hasCameraShakeProvider = precedingEnabledEffect?.effectId == 'FX007';
    final isStandaloneMotionBlur = effect.algorithmVersion >= 2;
    final motionSource = (effect.parameters['motionSource'] ?? 0).round();
    final canUseTransformMotion = hasCameraShakeProvider && motionSource != 2;
    return ListView(
      children: [
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: const Text('Enabled'),
          value: effect.enabled,
          onChanged: (enabled) => _update(effect.copyWith(enabled: enabled)),
        ),
        if (isStandaloneMotionBlur)
          _parameterControl(effect, byKey['motionSource']!),
        _parameterControl(effect, byKey['strength']!),
        _parameterControl(effect, byKey['shutterAngle']!),
        _parameterControl(effect, byKey['quality']!),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              const Text('Controls'),
              const Spacer(),
              ChoiceChip(
                label: const Text('Basic'),
                selected: !_advancedMotionBlur,
                onSelected: (_) => setState(() => _advancedMotionBlur = false),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('Advanced'),
                selected: _advancedMotionBlur,
                onSelected: (_) => setState(() => _advancedMotionBlur = true),
              ),
            ],
          ),
        ),
        if (_advancedMotionBlur) ...[
          _parameterControl(effect, byKey['shutterPhase']!),
          _parameterControl(effect, byKey['maximumBlur']!),
          _parameterControl(effect, byKey['adaptiveSampling']!),
          _parameterControl(effect, byKey['edgeMode']!),
        ],
        _slider(
          title: 'Mix',
          value: effect.mix,
          minimum: 0,
          maximum: 1,
          divisions: 100,
          suffix: '%',
          displayValue: '${(effect.mix * 100).round()}%',
          onChanged: (value) => _update(effect.copyWith(mix: value)),
        ),
        const SizedBox(height: 8),
        Text(
          defaultTargetPlatform != TargetPlatform.android
              ? 'Motion Blur currently renders on Android only.'
              : isStandaloneMotionBlur
              ? motionSource == 2
                    ? 'Optical Flow tracks motion in the video; Camera Shake is not required.'
                    : canUseTransformMotion && motionSource == 0
                    ? 'Automatic is using Camera Shake transform data for motion.'
                    : canUseTransformMotion && motionSource == 1
                    ? 'Transform motion is using the Camera Shake track.'
                    : motionSource == 1
                    ? 'No Camera Shake transform is available, so Optical Flow tracks motion in the video.'
                    : 'Automatic uses Optical Flow when no Camera Shake transform is available.'
              : hasCameraShakeProvider
              ? 'Motion source: Transform-Based · Camera Shake'
              : 'Add Camera Shake immediately before Motion Blur to provide transform motion.',
          style: TextStyle(
            color:
                defaultTargetPlatform != TargetPlatform.android ||
                    (!isStandaloneMotionBlur && !hasCameraShakeProvider)
                ? AppColors.primary
                : AppColors.secondaryText,
            fontSize: 11,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          isStandaloneMotionBlur
              ? 'Optical Flow estimates image motion between decoded video frames. The first frame after a seek stays sharp until a valid frame pair is available.'
              : 'V1 evaluates Camera Shake deterministically. Position, rotation and scale keyframes, text layers and transitions are not connected.',
          style: const TextStyle(color: AppColors.secondaryText, fontSize: 10),
        ),
      ],
    );
  }

  void _updateDigitalGlitchPreset(
    CineRokEffectInstance effect,
    DigitalGlitchPreset preset,
  ) {
    final parameters = <String, double>{
      for (final parameter in CineRokEffectRegistry.digitalGlitch.parameters)
        parameter.key: parameter.defaultValue,
      ...preset.defaults,
      'seed': effect.parameters['seed'] ?? 1,
      'preset': DigitalGlitchPreset.all.indexOf(preset).toDouble(),
      'animationMode': preset.animationMode.toDouble(),
    };
    _update(
      effect.copyWith(
        algorithmVersion: CineRokEffectRegistry.digitalGlitch.algorithmVersion,
        presetId: preset.id,
        presetVersion: 4,
        parameters: parameters,
        enabled: true,
      ),
    );
  }

  Widget _rgbSettings(
    CineRokEffectInstance effect,
    EffectDefinition definition,
  ) {
    final mode = RGBModePreset.fromIndex(effect.parameters['mode']);
    const channelControls = [
      'redOffsetX',
      'redOffsetY',
      'greenOffsetX',
      'greenOffsetY',
      'blueOffsetX',
      'blueOffsetY',
    ];
    final controls = _advancedRgb
        ? switch (mode.name) {
            'Glitch' => [
              ...channelControls,
              'randomness',
              'burstProbability',
              'burstFrequency',
              'attack',
              'hold',
              'recovery',
              'seed',
              'edgeMode',
            ],
            'Radial' => [
              ...channelControls,
              'radialCenterX',
              'radialCenterY',
              'falloff',
              'edgeMode',
            ],
            'Vertical' => [...channelControls, 'phase', 'edgeMode'],
            'Shake' => [
              ...channelControls,
              'shakeHorizontal',
              'shakeVertical',
              'phase',
              'edgeMode',
            ],
            'Pulse' => [
              ...channelControls,
              'pulseMinimum',
              'pulseFrequency',
              'phase',
              'edgeMode',
            ],
            'Cinema' => [
              ...channelControls,
              'radialCenterX',
              'radialCenterY',
              'falloff',
              'edgeMode',
            ],
            'Orbit' => [
              ...channelControls,
              'orbitDirection',
              'phase',
              'edgeMode',
            ],
            _ => [...channelControls, 'edgeMode'],
          }
        : const <String>[];
    final byKey = {for (final p in definition.parameters) p.key: p};

    return ListView(
      children: [
        _parameterControl(effect, byKey['mode']!),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              const Text('Controls'),
              const Spacer(),
              ChoiceChip(
                label: const Text('Basic'),
                selected: !_advancedRgb,
                onSelected: (_) => setState(() => _advancedRgb = false),
              ),
              const SizedBox(width: 6),
              ChoiceChip(
                label: const Text('Advanced'),
                selected: _advancedRgb,
                onSelected: (_) => setState(() => _advancedRgb = true),
              ),
            ],
          ),
        ),
        _parameterControl(effect, byKey['intensity']!),
        if (!const {'Radial', 'Cinema'}.contains(mode.name))
          _parameterControl(effect, byKey['direction']!),
        _parameterControl(effect, byKey['speed']!),
        if (_advancedRgb)
          for (final key in controls) _parameterControl(effect, byKey[key]!),
        _slider(
          title: 'Mix',
          value: effect.mix,
          minimum: 0,
          maximum: 1,
          divisions: 100,
          suffix: '%',
          displayValue: '${(effect.mix * 100).round()}%',
          onChanged: (value) => _update(effect.copyWith(mix: value)),
        ),
      ],
    );
  }

  Widget _parameterControl(
    CineRokEffectInstance effect,
    EffectParameterDefinition parameter,
  ) {
    final hasParameterKeyframes = effect.parameterKeyframes.any(
      (frame) => frame['parameter'] == parameter.key,
    );
    final canKeyframe =
        effect.effectId == 'FX013' &&
        (effect.parameters['preset'] ?? 0).round() == 6 &&
        const {
          'glitchBurstIntensity',
          'glitchBurstSpeed',
          'glitchBurstFrequency',
        }.contains(parameter.key);
    final keyframeTimeUs = canKeyframe
        ? math.max(
            0,
            widget.maskKeyframeTimeUs() - (effect.runtimeTimeOffsetUs ?? 0),
          )
        : 0;
    final value = canKeyframe
        ? effect.parameterValueAt(parameter.key, keyframeTimeUs)
        : effect.parameters[parameter.key] ?? parameter.defaultValue;
    if (parameter.kind == EffectParameterKind.choice) {
      final index = value.round().clamp(0, parameter.choices.length - 1);
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(parameter.label),
        subtitle:
            parameter.key == 'strengthProfile' && effect.effectId == 'FX003'
            ? const Text(
                'Applied to Cyber Glitch and Glitch Impact in the stable renderer.',
              )
            : parameter.key == 'mode' && effect.effectId == 'FX001'
            ? Text(
                RGBModePreset.fromIndex(value).motionClass ==
                        EffectMotionClass.dynamicEffect
                    ? (RGBModePreset.fromIndex(value).name == 'Glitch'
                          ? 'Dynamic · deterministic from clip time and seed'
                          : 'Dynamic · follows clip time')
                    : 'Static preset',
              )
            : parameter.description == null
            ? null
            : Text(parameter.description!),
        trailing: DropdownButton<double>(
          value: index.toDouble(),
          items: [
            for (var i = 0; i < parameter.choices.length; i++)
              DropdownMenuItem(
                value: i.toDouble(),
                child: Text(parameter.choices[i]),
              ),
          ],
          onChanged: (next) {
            if (next == null) return;
            if (effect.effectId == 'FX013' &&
                parameter.key == 'rayDirectionPreset') {
              _applyRayDirection(effect, next.round());
              return;
            }
            if (effect.effectId == 'FX001' && parameter.key == 'mode') {
              _updateRgbMode(effect, next);
              return;
            }
            if (effect.effectId == 'FX007' && parameter.key == 'preset') {
              _updateCameraShakePreset(effect, next);
              return;
            }
            if (effect.effectId == 'FX003' &&
                parameter.key == 'digitalStreakEnabled') {
              final enableStreak = next >= 0.5;
              _update(
                effect.copyWith(
                  parameters: {
                    ...effect.parameters,
                    parameter.key: next,
                    'digitalStreakVersion': enableStreak
                        ? 1.0
                        : (effect.parameters['digitalStreakVersion'] ?? 1.0),
                  },
                ),
              );
              return;
            }
            _updateEffectParameter(effect, parameter.key, next);
          },
        ),
      );
    }
    var controlMaximum = parameter.maximum;
    if (effect.effectId == 'FX013') {
      final duration = effect.parameters['durationMs'] ?? 180;
      final attack = effect.parameters['attackMs'] ?? 0;
      final hold = effect.parameters['holdMs'] ?? 0;
      if (parameter.key == 'attackMs') {
        controlMaximum = math
            .min(parameter.maximum, math.max(0, duration - hold - 1))
            .toDouble();
      } else if (parameter.key == 'holdMs') {
        controlMaximum = math
            .min(parameter.maximum, math.max(0, duration - attack - 1))
            .toDouble();
      }
    }
    final isKeyframeAtPlayhead =
        canKeyframe &&
        effect.parameterKeyframes.any(
          (frame) =>
              frame['parameter'] == parameter.key &&
              (frame['timeUs'] as num?)?.toInt() == keyframeTimeUs,
        );
    final slider = _slider(
      title: parameter.label,
      value: value.clamp(parameter.minimum, controlMaximum).toDouble(),
      minimum: parameter.minimum,
      maximum: controlMaximum,
      suffix: parameter.unit,
      divisions: effect.effectId == 'FX013' && parameter.key == 'flashAtSeconds'
          ? 300
          : effect.effectId == 'FX013' && parameter.key == 'sweepStartSeconds'
          ? 300
          : effect.effectId == 'FX013' && parameter.key == 'leakSpeed'
          ? 45
          : effect.effectId == 'FX013' && parameter.key == 'raySpeed'
          ? 80
          : parameter.kind == EffectParameterKind.integer
          ? (controlMaximum - parameter.minimum).round()
          : 100,
      trailing: canKeyframe
          ? IconButton(
              tooltip: isKeyframeAtPlayhead
                  ? 'Remove keyframe at playhead'
                  : 'Add keyframe at playhead',
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              color: isKeyframeAtPlayhead
                  ? AppColors.primary
                  : AppColors.secondaryText,
              onPressed: () => _toggleGlitchBurstKeyframe(
                effect,
                parameter.key,
                keyframeTimeUs,
                value,
              ),
              icon: const Icon(Icons.key_outlined),
            )
          : null,
      onChanged: (next) {
        final normalized = parameter.kind == EffectParameterKind.integer
            ? next.roundToDouble()
            : next;
        if (canKeyframe && hasParameterKeyframes) {
          _setGlitchBurstKeyframe(
            effect,
            parameter.key,
            keyframeTimeUs,
            normalized,
          );
        } else {
          _updateEffectParameter(effect, parameter.key, normalized);
        }
      },
      displayValue:
          effect.effectId == 'FX013' && parameter.key == 'flashAtSeconds'
          ? '${value.toStringAsFixed(1)} s'
          : effect.effectId == 'FX013' && parameter.key == 'sweepStartSeconds'
          ? '${value.toStringAsFixed(1)} s'
          : effect.effectId == 'FX013' && parameter.key == 'leakSpeed'
          ? '${value.toStringAsFixed(2)} cycles/s'
          : effect.effectId == 'FX013' && parameter.key == 'raySpeed'
          ? '${value.toStringAsFixed(3)} cycles/s'
          : (effect.effectId == 'FX001' || effect.effectId == 'FX003') &&
                parameter.key == 'speed'
          ? '${(value * 100).round()}%'
          : null,
    );
    if (parameter.description == null) return slider;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        slider,
        Padding(
          padding: const EdgeInsets.only(left: 12, right: 12, bottom: 8),
          child: Text(
            parameter.description!,
            style: const TextStyle(
              color: AppColors.secondaryText,
              fontSize: 11,
            ),
          ),
        ),
      ],
    );
  }

  void _updateEffectParameter(
    CineRokEffectInstance effect,
    String key,
    double value,
  ) {
    final parameters = <String, double>{...effect.parameters, key: value};
    if (effect.effectId == 'FX013') {
      if (key == 'raySourceX' || key == 'raySourceY' || key == 'rayAngle') {
        parameters['rayDirectionPreset'] = 6;
      }
      final duration = parameters['durationMs'] ?? 180;
      if (key == 'durationMs') {
        final attack = math
            .min(parameters['attackMs'] ?? 0, math.max(0, duration - 1))
            .toDouble();
        parameters['attackMs'] = attack;
        parameters['holdMs'] = math
            .min(parameters['holdMs'] ?? 0, math.max(0, duration - attack - 1))
            .toDouble();
      } else if (key == 'attackMs') {
        parameters['attackMs'] = math
            .min(value, math.max(0, duration - (parameters['holdMs'] ?? 0) - 1))
            .toDouble();
      } else if (key == 'holdMs') {
        parameters['holdMs'] = math
            .min(
              value,
              math.max(0, duration - (parameters['attackMs'] ?? 0) - 1),
            )
            .toDouble();
      }
    }
    final isSymmetricEcho =
        effect.effectId == 'FX008' &&
        (effect.parameters['preset'] ?? 0).round() == 7;
    if (isSymmetricEcho && key == 'symmetry' && value >= 0.5) {
      parameters['rightCopies'] = parameters['leftCopies'] ?? 5;
    } else if (isSymmetricEcho &&
        (parameters['symmetry'] ?? 0) >= 0.5 &&
        key == 'leftCopies') {
      parameters['rightCopies'] = value;
    } else if (isSymmetricEcho &&
        (parameters['symmetry'] ?? 0) >= 0.5 &&
        key == 'rightCopies') {
      parameters['leftCopies'] = value;
    }
    _update(effect.copyWith(parameters: parameters));
  }

  void _toggleGlitchBurstKeyframe(
    CineRokEffectInstance effect,
    String key,
    int timeUs,
    double value,
  ) {
    final frames = effect.parameterKeyframes
        .map((frame) => Map<String, Object?>.from(frame))
        .toList();
    final existingIndex = frames.indexWhere(
      (frame) =>
          frame['parameter'] == key &&
          (frame['timeUs'] as num?)?.toInt() == timeUs,
    );
    if (existingIndex >= 0) {
      frames.removeAt(existingIndex);
    } else {
      frames.add({'parameter': key, 'timeUs': timeUs, 'value': value});
    }
    frames.sort(
      (first, second) =>
          (first['timeUs'] as num).compareTo(second['timeUs'] as num),
    );
    _update(effect.copyWith(parameterKeyframes: frames));
  }

  void _setGlitchBurstKeyframe(
    CineRokEffectInstance effect,
    String key,
    int timeUs,
    double value,
  ) {
    final frames = effect.parameterKeyframes
        .map((frame) => Map<String, Object?>.from(frame))
        .where(
          (frame) =>
              frame['parameter'] != key ||
              (frame['timeUs'] as num?)?.toInt() != timeUs,
        )
        .toList();
    frames.add({'parameter': key, 'timeUs': timeUs, 'value': value});
    frames.sort(
      (first, second) =>
          (first['timeUs'] as num).compareTo(second['timeUs'] as num),
    );
    _update(effect.copyWith(parameterKeyframes: frames));
  }

  void _updateRgbMode(CineRokEffectInstance effect, double nextMode) {
    final preset = RGBModePreset.fromIndex(nextMode);
    final definition = effect.definition!;
    final parameters = {
      ...definition.defaultParameters,
      ...preset.defaults,
      'mode': nextMode,
      'maxDisplacementRatio': preset.maximumDisplacementRatio,
    };
    _update(
      effect.copyWith(
        presetId: preset.id,
        presetVersion: 2,
        parameters: parameters,
        mix: preset.mix,
      ),
    );
  }

  Widget _slider({
    required String title,
    required double value,
    required double minimum,
    required double maximum,
    required int divisions,
    required ValueChanged<double> onChanged,
    String suffix = '',
    String? displayValue,
    Widget? trailing,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(child: Text(title)),
          ?trailing,
          Text(
            displayValue ??
                '${value.toStringAsFixed(value == value.roundToDouble() ? 0 : 1)}$suffix',
            style: const TextStyle(color: AppColors.secondaryText),
          ),
        ],
      ),
      Slider(
        value: value.clamp(minimum, maximum),
        min: minimum,
        max: maximum,
        divisions: divisions > 0 ? divisions : null,
        onChanged: onChanged,
      ),
    ],
  );

  void _addEffect(EffectDefinition definition) {
    final existingIndex = _effects.lastIndexWhere(
      (effect) => effect.effectId == definition.id,
    );
    if (existingIndex >= 0) {
      setState(() {
        _selectedIndex = existingIndex;
        _isAdjusting = false;
      });
      _syncMaskEditorController();
      return;
    }
    setState(() {
      _effects.add(CineRokEffectInstance.create(definition, _effects.length));
      _selectedIndex = _effects.length - 1;
      _isAdjusting = false;
    });
    _syncMaskEditorController();
    widget.onPreviewChanged(List.unmodifiable(_effects));
  }

  Widget _effectCard(EffectDefinition effect, {required bool selected}) {
    final appliedIndex = _effects.lastIndexWhere(
      (instance) => instance.effectId == effect.id,
    );
    final isApplied = appliedIndex >= 0;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _addEffect(effect),
        child: Ink(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.divider,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  _effectIcon(effect.id),
                  color: AppColors.primary,
                  size: 20,
                ),
                const SizedBox(height: 3),
                Text(
                  effect.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 9),
                ),
                const SizedBox(height: 2),
                if (isApplied)
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _selectedIndex = appliedIndex;
                        _isAdjusting = true;
                      });
                    },
                    icon: const Icon(Icons.tune, size: 13),
                    label: const Text('Adjust'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      textStyle: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      minimumSize: const Size(0, 24),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                  )
                else
                  const Text(
                    'Add',
                    style: TextStyle(
                      fontSize: 10,
                      color: AppColors.secondaryText,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  IconData _effectIcon(String id) => switch (id) {
    'FX001' => Icons.color_lens_outlined,
    'FX002' => Icons.blur_on_outlined,
    'FX003' => Icons.broken_image_outlined,
    'FX004' => Icons.motion_photos_on_outlined,
    'FX012' => Icons.lens_blur_outlined,
    'FX013' => Icons.flash_on,
    'FX007' => Icons.vibration,
    _ => Icons.auto_awesome_outlined,
  };

  void _resetSelected(EffectDefinition definition) {
    final index = _selectedIndex;
    if (index == null) return;
    final current = _effects[index];
    final defaults = <String, double>{
      for (final parameter in definition.parameters)
        parameter.key: parameter.defaultValue,
    };
    final preset = current.effectId == 'FX001'
        ? RGBModePreset.fromIndex(current.parameters['mode'])
        : null;
    final glitchPreset = current.effectId == 'FX003'
        ? (current.presetId != null
              ? DigitalGlitchPreset.fromId(current.presetId)
              : DigitalGlitchPreset.fromIndex(current.parameters['preset']))
        : null;
    final lensPreset = current.effectId == 'FX012'
        ? LensDistortionPreset.fromMode(current.parameters['mode'])
        : null;
    final cameraShakePreset = current.effectId == 'FX007'
        ? CameraShakePreset.fromId(current.presetId)
        : null;
    final echoMotionPreset = current.effectId == 'FX008'
        ? (current.presetId != null
              ? EchoMotionPreset.fromId(current.presetId)
              : EchoMotionPreset.fromIndex(current.parameters['preset']))
        : null;
    if (preset != null) {
      defaults
        ..addAll(preset.defaults)
        ..['maxDisplacementRatio'] = preset.maximumDisplacementRatio;
    }
    if (glitchPreset != null) {
      defaults
        ..addAll(glitchPreset.defaults)
        ..['preset'] = DigitalGlitchPreset.all.indexOf(glitchPreset).toDouble()
        ..['animationMode'] = glitchPreset.animationMode.toDouble();
    }
    if (lensPreset != null) defaults.addAll(lensPreset.defaults);
    if (cameraShakePreset != null) defaults.addAll(cameraShakePreset.defaults);
    if (echoMotionPreset != null) defaults.addAll(echoMotionPreset.defaults);
    _update(
      current.copyWith(
        algorithmVersion: definition.algorithmVersion,
        presetId:
            preset?.id ??
            glitchPreset?.id ??
            lensPreset?.id ??
            cameraShakePreset?.id ??
            echoMotionPreset?.id ??
            current.presetId,
        presetVersion: lensPreset != null
            ? (lensPreset.motionClass == EffectMotionClass.dynamicEffect
                  ? 2
                  : 1)
            : preset != null || glitchPreset != null
            ? 2
            : current.presetVersion,
        parameters: defaults,
        mix: preset?.mix ?? 1,
        enabled: true,
      ),
    );
  }

  void _applyNeonGlitch(CineRokEffectInstance effect) {
    _update(
      effect.copyWith(
        algorithmVersion: CineRokEffectRegistry.digitalGlitch.algorithmVersion,
        parameters: {
          ...effect.parameters,
          ...CineRokEffectRegistry.neonGlitchParameters,
        },
        mix: 1,
        enabled: true,
      ),
    );
  }

  void _update(CineRokEffectInstance updated) {
    final index = _selectedIndex;
    if (index == null) return;
    final definition = updated.definition;
    if (updated.effectId == 'FX001') {
      final preset = RGBModePreset.fromIndex(updated.parameters['mode']);
      updated = updated.copyWith(
        presetId: preset.id,
        presetVersion: 2,
        parameters: {
          ...updated.parameters,
          'maxDisplacementRatio': preset.maximumDisplacementRatio,
        },
      );
    }
    if (updated.effectId == 'FX003' && updated.presetVersion < 4) {
      final preset = DigitalGlitchPreset.fromIndex(
        updated.parameters['preset'],
      );
      updated = updated.copyWith(
        algorithmVersion: CineRokEffectRegistry.digitalGlitch.algorithmVersion,
        presetId: preset.id,
        presetVersion: 4,
      );
    }
    if (updated.effectId == 'FX012') {
      final preset = LensDistortionPreset.fromMode(updated.parameters['mode']);
      final previous = _effects[index];
      final previousMode = (previous.parameters['mode'] ?? 0).round();
      final updatedMode = (updated.parameters['mode'] ?? 0).round();
      final parameters = <String, double>{
        ...updated.parameters,
        if (previousMode != updatedMode) ...preset.defaults,
      };
      updated = updated.copyWith(
        presetId: preset.id,
        presetVersion: preset.motionClass == EffectMotionClass.dynamicEffect
            ? 2
            : 1,
        parameters: parameters,
      );
    }
    if (updated.effectId == 'FX007') {
      final preset = CameraShakePreset.fromIndex(updated.parameters['preset']);
      updated = updated.copyWith(presetId: preset.id, presetVersion: 1);
    }
    if (updated.effectId != 'FX007' &&
        updated.effectId != 'FX008' &&
        definition != null &&
        updated.algorithmVersion < definition.algorithmVersion) {
      updated = updated.copyWith(algorithmVersion: definition.algorithmVersion);
    }
    setState(() => _effects[index] = updated);
    _syncMaskEditorController();
    widget.onPreviewChanged(List.unmodifiable(_effects));
  }

  void _updateCameraShakePreset(
    CineRokEffectInstance effect,
    double nextPreset,
  ) {
    final preset = CameraShakePreset.fromIndex(nextPreset);
    _update(
      effect.copyWith(
        algorithmVersion: CineRokEffectRegistry.cameraShake.algorithmVersion,
        presetId: preset.id,
        presetVersion: 1,
        parameters: {
          ...CineRokEffectRegistry.cameraShake.defaultParameters,
          ...preset.defaults,
          'preset': CameraShakePreset.all.indexOf(preset).toDouble(),
        },
        enabled: true,
      ),
    );
  }

  void _removeSelected() {
    final index = _selectedIndex;
    if (index == null) return;
    setState(() {
      _effects.removeAt(index);
      _effects = [
        for (var i = 0; i < _effects.length; i++)
          _effects[i].copyWith(position: i),
      ];
      _selectedIndex = _effects.isEmpty
          ? null
          : index.clamp(0, _effects.length - 1);
      _isAdjusting = false;
    });
    _syncMaskEditorController();
    widget.onPreviewChanged(List.unmodifiable(_effects));
  }
}
