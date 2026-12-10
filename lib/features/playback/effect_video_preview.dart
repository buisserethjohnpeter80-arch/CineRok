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
    required this.projectAspectRatio,
    this.previewResolutionDivisor = 1,
    this.outputFrameRate = 30,
    super.key,
  });

  final CineRokPlaybackController controller;
  final Clip clip;
  final String sourcePath;
  final List<CineRokEffectInstance> effects;
  final String projectAspectRatio;
  final int previewResolutionDivisor;
  final double outputFrameRate;

  @override
  State<EffectVideoPreview> createState() => _EffectVideoPreviewState();
}

class _EffectVideoPreviewState extends State<EffectVideoPreview>
    with RouteAware {
  MethodChannel? _channel;
  late String _effectsJson;
  ModalRoute<dynamic>? _route;
  bool _isActive = false;
  bool _hasRenderedFirstFrame = false;
  String? _previewError;
  String? _effectWarning;
  int? _lastSourcePositionUs;
  int? _lastSeekRevision;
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
    if (oldWidget.clip.id != widget.clip.id ||
        oldWidget.sourcePath != widget.sourcePath) {
      _channel?.setMethodCallHandler(null);
      _channel = null;
      _hasRenderedFirstFrame = false;
      _previewError = null;
      _effectWarning = null;
      _lastSourcePositionUs = null;
      _lastSeekRevision = null;
      _lastPlaying = null;
      _lastSpeed = null;
      _lastVolume = null;
    }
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
    if (oldWidget.projectAspectRatio != widget.projectAspectRatio &&
        _isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refreshNativeLayout();
      });
    }
    final sourcePositionUs = _sourcePositionUs;
    final seekRevision = widget.controller.seekRevision;
    final forceSeek = _lastSeekRevision != seekRevision;
    if ((!widget.controller.isPlaying &&
            _lastSourcePositionUs != sourcePositionUs) ||
        forceSeek ||
        _lastPlaying != widget.controller.isPlaying ||
        _lastSpeed != widget.clip.speed ||
        _lastVolume != widget.clip.volume) {
      if (_isActive) _sendSync(forceSeek: forceSeek);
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
    final isVideo = widget.clip.type == ClipType.video;
    final previewError = _previewError;
    final effectWarning = _effectWarning;
    final platformView = Platform.isAndroid
        ? AndroidView(
            key: ValueKey(widget.clip.id),
            viewType: 'cinerok/effect_preview',
            creationParamsCodec: const StandardMessageCodec(),
            creationParams: params,
            onPlatformViewCreated: _onPlatformViewCreated,
          )
        : Platform.isIOS
        ? UiKitView(
            key: ValueKey(widget.clip.id),
            viewType: 'cinerok/effect_preview',
            creationParamsCodec: const StandardMessageCodec(),
            creationParams: params,
            onPlatformViewCreated: _onPlatformViewCreated,
          )
        : const SizedBox.shrink();
    return Stack(
      fit: StackFit.expand,
      children: [
        platformView,
        if (isVideo && !_hasRenderedFirstFrame && previewError == null)
          const Center(
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.deepOrange,
            ),
          ),
        if (isVideo && previewError != null)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                previewError,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ),
          ),
        if (effectWarning case final warning?)
          Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.black87,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.deepOrangeAccent),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 16,
                      color: Colors.deepOrangeAccent,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        warning,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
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
    'durationUs': widget.clip.timelineDurationUs,
    'outputFrameRate': widget.outputFrameRate,
  };

  int get _sourcePositionUs =>
      widget.clip.sourcePositionUs(widget.controller.playheadUs);

  void _onPlatformViewCreated(int id) {
    _channel = MethodChannel('cinerok/effect_preview/$id');
    _channel!.setMethodCallHandler(_handleNativeCallback);
    unawaited(_loadNativePreviewState());
    if (_isActive) _sendSync(forceSeek: true);
  }

  Future<void> _loadNativePreviewState() async {
    try {
      final state = await _channel?.invokeMapMethod<String, Object?>(
        'getPreviewState',
      );
      if (!mounted || state == null) return;
      setState(() {
        _hasRenderedFirstFrame =
            _hasRenderedFirstFrame || state['ready'] == true;
        final error = state['error'];
        _previewError = _hasRenderedFirstFrame
            ? null
            : error is String
            ? error
            : null;
        final warning = state['warning'];
        _effectWarning = warning is String ? warning : null;
      });
    } catch (_) {
      // First-frame and error callbacks continue to update the live state.
    }
  }

  Future<void> _handleNativeCallback(MethodCall call) async {
    if (!mounted) return;
    if (call.method == 'firstFrameRendered') {
      setState(() {
        _hasRenderedFirstFrame = true;
        _previewError = null;
      });
    } else if (call.method == 'previewError') {
      final message = call.arguments is String
          ? call.arguments as String
          : null;
      setState(() {
        _previewError = message ?? 'Could not load this video preview.';
      });
    } else if (call.method == 'effectRenderWarning') {
      final warning = call.arguments is String
          ? call.arguments as String
          : null;
      setState(() => _effectWarning = warning);
    }
  }

  void _sendSync({bool forceSeek = false}) {
    final channel = _channel;
    if (channel == null || !_isActive) return;
    _lastSourcePositionUs = _sourcePositionUs;
    _lastSeekRevision = widget.controller.seekRevision;
    _lastPlaying = widget.controller.isPlaying;
    _lastSpeed = widget.clip.speed;
    _lastVolume = widget.clip.volume;
    unawaited(
      channel
          .invokeMethod<int>('sync', {
            'sourcePositionUs': _sourcePositionUs,
            'sourceInUs': widget.clip.sourceInUs,
            'isPlaying': widget.controller.isPlaying,
            'forceSeek': forceSeek,
            'speed': widget.clip.speed,
            'volume': widget.clip.volume,
          })
          .catchError((Object _) => null),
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

  void _refreshNativeLayout() {
    final channel = _channel;
    if (channel == null || !_isActive) return;
    unawaited(
      channel.invokeMethod<void>('refreshLayout').catchError((Object _) {}),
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
    _channel?.setMethodCallHandler(null);
    if (_route is PageRoute<dynamic>) {
      cinerokRouteObserver.unsubscribe(this);
    }
    if (_isActive) {
      unawaited(widget.controller.detachEffectPreview());
    }
    super.dispose();
  }
}
