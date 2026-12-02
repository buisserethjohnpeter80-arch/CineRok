import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/clip.dart';
import '../../models/timeline_effect.dart';
import '../playback/playback_controller.dart';

class EffectVideoPreview extends StatefulWidget {
  const EffectVideoPreview({
    required this.controller,
    required this.clip,
    required this.sourcePath,
    required this.effects,
    super.key,
  });

  final CineRokPlaybackController controller;
  final Clip clip;
  final String sourcePath;
  final List<CineRokEffectInstance> effects;

  @override
  State<EffectVideoPreview> createState() => _EffectVideoPreviewState();
}

class _EffectVideoPreviewState extends State<EffectVideoPreview> {
  MethodChannel? _channel;
  late String _effectsJson;
  int? _lastSourcePositionUs;
  bool? _lastPlaying;
  double? _lastSpeed;

  @override
  void initState() {
    super.initState();
    _effectsJson = _encodeEffects(widget.effects);
  }

  @override
  void didUpdateWidget(covariant EffectVideoPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextEffects = _encodeEffects(widget.effects);
    if (nextEffects != _effectsJson) {
      _effectsJson = nextEffects;
      _sendUpdateEffects();
    }
    final sourcePositionUs = _sourcePositionUs;
    if (_lastSourcePositionUs != sourcePositionUs ||
        _lastPlaying != widget.controller.isPlaying ||
        _lastSpeed != widget.clip.speed) {
      _sendSync();
    }
  }

  @override
  Widget build(BuildContext context) {
    final params = _creationParams;
    if (Platform.isAndroid) {
      return AndroidView(
        key: ValueKey(widget.clip.id),
        viewType: 'cinerok/effect_preview',
        creationParamsCodec: const StandardMessageCodec(),
        creationParams: params,
        onPlatformViewCreated: _onPlatformViewCreated,
      );
    }
    if (Platform.isIOS) {
      return UiKitView(
        key: ValueKey(widget.clip.id),
        viewType: 'cinerok/effect_preview',
        creationParamsCodec: const StandardMessageCodec(),
        creationParams: params,
        onPlatformViewCreated: _onPlatformViewCreated,
      );
    }
    return const SizedBox.shrink();
  }

  Map<String, Object?> get _creationParams => {
    'path': widget.sourcePath,
    'type': widget.clip.type.name,
    'sourcePositionUs': _sourcePositionUs,
    'sourceInUs': widget.clip.sourceInUs,
    'isPlaying': widget.controller.isPlaying,
    'speed': widget.clip.speed,
    'effects': widget.effects.map((effect) => effect.toMap()).toList(),
  };

  int get _sourcePositionUs =>
      widget.clip.sourcePositionUs(widget.controller.playheadUs);

  void _onPlatformViewCreated(int id) {
    _channel = MethodChannel('cinerok/effect_preview/$id');
    _sendSync();
  }

  void _sendSync() {
    final channel = _channel;
    if (channel == null) return;
    _lastSourcePositionUs = _sourcePositionUs;
    _lastPlaying = widget.controller.isPlaying;
    _lastSpeed = widget.clip.speed;
    unawaited(
      channel
          .invokeMethod<void>('sync', {
            'sourcePositionUs': _sourcePositionUs,
            'sourceInUs': widget.clip.sourceInUs,
            'isPlaying': widget.controller.isPlaying,
            'speed': widget.clip.speed,
          })
          .catchError((Object _) {}),
    );
  }

  void _sendUpdateEffects() {
    final channel = _channel;
    if (channel == null) return;
    unawaited(
      channel
          .invokeMethod<void>('updateEffects', {
            'effects': widget.effects.map((effect) => effect.toMap()).toList(),
          })
          .catchError((Object _) {}),
    );
  }

  String _encodeEffects(List<CineRokEffectInstance> effects) =>
      jsonEncode([for (final effect in effects) effect.toMap()]);
}
