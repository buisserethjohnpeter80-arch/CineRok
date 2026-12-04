import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/cinerok_route_observer.dart';
import '../../models/clip.dart';
import '../../models/timeline_effect.dart';
import '../playback/playback_controller.dart';

class EffectVideoPreview extends StatefulWidget {
  const EffectVideoPreview({
    required this.controller,
    required this.clip,
    required this.sourcePath,
    required this.effects,
    this.previewResolutionDivisor = 1,
    super.key,
  });

  final CineRokPlaybackController controller;
  final Clip clip;
  final String sourcePath;
  final List<CineRokEffectInstance> effects;
  final int previewResolutionDivisor;

  @override
  State<EffectVideoPreview> createState() => _EffectVideoPreviewState();
}

class _EffectVideoPreviewState extends State<EffectVideoPreview>
    with RouteAware {
  MethodChannel? _channel;
  late String _effectsJson;
  ModalRoute<dynamic>? _route;
  bool _isActive = false;
  int? _lastSourcePositionUs;
  bool? _lastPlaying;
  double? _lastSpeed;
  double? _lastVolume;
  int _activationGeneration = 0;

  @override
  void initState() {
    super.initState();
    _effectsJson = _encodeEffects(widget.effects);
  }

  @override
  void didUpdateWidget(covariant EffectVideoPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller && _isActive) {
      unawaited(oldWidget.controller.detachEffectPreview());
      unawaited(widget.controller.attachEffectPreview());
    }
    final nextEffects = _encodeEffects(widget.effects);
    if (nextEffects != _effectsJson) {
      _effectsJson = nextEffects;
      if (_isActive) _sendUpdateEffects();
    }
    if (oldWidget.previewResolutionDivisor != widget.previewResolutionDivisor) {
      if (_isActive) _sendUpdatePreviewResolution();
    }
    final sourcePositionUs = _sourcePositionUs;
    if (_lastSourcePositionUs != sourcePositionUs ||
        _lastPlaying != widget.controller.isPlaying ||
        _lastSpeed != widget.clip.speed ||
        _lastVolume != widget.clip.volume) {
      if (_isActive) _sendSync();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextRoute = ModalRoute.of(context);
    if (_route == nextRoute) return;
    if (_route is PageRoute<dynamic>) {
      cinerokRouteObserver.unsubscribe(this);
    }
    _route = nextRoute;
    if (nextRoute is PageRoute<dynamic>) {
      cinerokRouteObserver.subscribe(this, nextRoute);
      _setActive(nextRoute.isCurrent);
    } else {
      _setActive(true);
    }
  }

  @override
  void didPush() => _setActive(true);

  @override
  void didPushNext() => _setActive(false);

  @override
  void didPopNext() => _setActive(true);

  @override
  void didPop() => _setActive(false);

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
    'volume': widget.clip.volume,
    'isActive': _isActive,
    'effects': widget.effects.map((effect) => effect.toMap()).toList(),
    'previewResolutionDivisor': widget.previewResolutionDivisor,
  };

  int get _sourcePositionUs =>
      widget.clip.sourcePositionUs(widget.controller.playheadUs);

  void _onPlatformViewCreated(int id) {
    _channel = MethodChannel('cinerok/effect_preview/$id');
    if (_isActive) _sendSync();
  }

  void _sendSync() {
    final channel = _channel;
    if (channel == null || !_isActive) return;
    _lastSourcePositionUs = _sourcePositionUs;
    _lastPlaying = widget.controller.isPlaying;
    _lastSpeed = widget.clip.speed;
    _lastVolume = widget.clip.volume;
    unawaited(
      channel
          .invokeMethod<int>('sync', {
            'sourcePositionUs': _sourcePositionUs,
            'sourceInUs': widget.clip.sourceInUs,
            'isPlaying': widget.controller.isPlaying,
            'speed': widget.clip.speed,
            'volume': widget.clip.volume,
          })
          .then((positionUs) {
            if (mounted && positionUs != null) {
              widget.controller.reportEffectPreviewPosition(
                clipId: widget.clip.id,
                sourcePositionUs: positionUs,
              );
            }
          })
          .catchError((Object _) {}),
    );
  }

  void _sendUpdateEffects() {
    final channel = _channel;
    if (channel == null || !_isActive) return;
    unawaited(
      channel
          .invokeMethod<void>('updateEffects', {
            'effects': widget.effects.map((effect) => effect.toMap()).toList(),
          })
          .catchError((Object _) {}),
    );
  }

  void _sendUpdatePreviewResolution() {
    final channel = _channel;
    if (channel == null || !_isActive) return;
    unawaited(
      channel
          .invokeMethod<void>('updatePreviewResolution', {
            'divisor': widget.previewResolutionDivisor,
          })
          .catchError((Object _) {}),
    );
  }

  void _setActive(bool active) {
    if (_isActive == active) return;
    _isActive = active;
    unawaited(_updateActivation(active, ++_activationGeneration));
  }

  Future<void> _updateActivation(bool active, int generation) async {
    final channel = _channel;
    if (active) {
      await widget.controller.attachEffectPreview();
      if (!mounted || generation != _activationGeneration) return;
      if (channel != null) {
        try {
          await channel.invokeMethod<void>('setActive', {'active': true});
        } catch (_) {
          // The platform view may not have been created yet.
        }
      }
      if (generation == _activationGeneration) {
        _sendUpdateEffects();
        _sendSync();
      }
      return;
    }
    if (channel != null) {
      try {
        await channel.invokeMethod<void>('setActive', {'active': false});
      } catch (_) {
        // The native view is already being disposed.
      }
    }
    await widget.controller.detachEffectPreview();
  }

  String _encodeEffects(List<CineRokEffectInstance> effects) =>
      jsonEncode([for (final effect in effects) effect.toMap()]);

  @override
  void dispose() {
    if (_route is PageRoute<dynamic>) {
      cinerokRouteObserver.unsubscribe(this);
    }
    if (_isActive) {
      unawaited(widget.controller.detachEffectPreview());
    }
    super.dispose();
  }
}
