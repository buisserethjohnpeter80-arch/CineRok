import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../../core/cinerok_route_observer.dart';
import '../../models/clip.dart' as timeline;
import '../../models/project.dart';
import '../../models/media_asset.dart';
import '../../models/sequence.dart';
import '../../models/track.dart';
import '../../models/text_clip_style.dart';
import '../../models/timeline_effect.dart';
import '../media_selector/media_selector_service.dart';
import '../media_selector/selected_media.dart';
import '../media_selector/voice_recorder_sheet.dart';
import '../export_manager/export_manager.dart';
import '../export_manager/export_share_screen.dart';
import '../../services/project_service.dart';
import '../../services/thumbnail_service.dart';
import '../../theme/app_theme.dart';
import '../playback/playback_controller.dart';
import '../playback/video_preview.dart';
import '../timeline/timeline_engine.dart';
import 'text_clip_editor_sheet.dart';
import 'effect_stack_editor_sheet.dart';
import 'effect_mask_editor_controller.dart';
import 'mask_shape_picker.dart';

enum _TrackMediaChoice { gallery, camera, audioLibrary, recordVoice }

enum _CameraCaptureChoice { photo, video }

enum _ClipAction {
  cut,
  copy,
  paste,
  duplicate,
  split,
  delete,
  volume,
  speed,
  crop,
  opacity,
  rotation,
  reverse,
  effect,
  animation,
  cutSelection,
  maskSelection,
  maskEllipse,
  maskCircle,
  maskRectangle,
  clearSelection,
  editEffects,
  editText,
  toggleSnapping,
}

class VideoEditorScreen extends StatefulWidget {
  const VideoEditorScreen({
    required this.project,
    required this.projectService,
    required this.mediaSelector,
    super.key,
  });

  final Project project;
  final ProjectService projectService;
  final MediaSelectorService mediaSelector;

  @override
  State<VideoEditorScreen> createState() => _VideoEditorScreenState();
}

class _VideoEditorScreenState extends State<VideoEditorScreen>
    with WidgetsBindingObserver, RouteAware {
  Sequence? _sequence;
  List<Track> _tracks = const [];
  List<timeline.Clip> _clips = const [];
  List<MediaAsset> _mediaAssets = const [];
  Map<String, String> _effectsByClip = const {};
  final Map<String, String> _previewEffectsByClip = {};
  CineRokPlaybackController? _playback;
  final TimelineEngine _timelineEngine = const TimelineEngine();
  final ThumbnailService _thumbnailService = ThumbnailService();
  final ExportManager _exportManager = const ExportManager();
  final GlobalKey _previewCaptureKey = GlobalKey();
  final EffectMaskEditorController _maskEditorController =
      EffectMaskEditorController();
  _TimelineSnapshot? _maskDragBefore;
  String? _maskDragClipId;
  Offset _maskDragOffset = Offset.zero;
  bool _maskDragChanged = false;
  double _maskDragStartRadiusX = 0.25;
  double _maskDragStartRadiusY = 0.25;
  bool _resumePlaybackAfterMaskDrag = false;
  int _maskDragLocalTimeUs = 0;
  double _pixelsPerSecond = 180;
  // Auto keeps normal previews at Full and lowers FX003 preview work to 1/2.
  // The export path never reads this preview-only quality choice.
  int _previewResolutionDivisor = 0;
  bool _snappingEnabled = true;
  timeline.Clip? _selectedClip;
  timeline.Clip? _clipClipboard;
  String? _clipboardEffect;
  final List<_TimelineSnapshot> _undoStack = [];
  final List<_TimelineSnapshot> _redoStack = [];
  bool _historyApplying = false;
  Track? _selectedTrack;
  String _aspectRatio = 'original';
  bool _isLoading = true;
  bool _isExporting = false;
  bool _isCapturingFrame = false;
  DateTime _lastPlayheadSave = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastPlaybackUiRefresh = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _playbackUiRefreshTimer;
  Timer? _effectAutosaveTimer;
  _PendingEffectSave? _pendingEffectSave;
  Future<void> _effectAutosaveQueue = Future<void>.value();
  bool _effectAutosaveFailed = false;
  _EffectEditorSession? _effectEditorSession;
  bool _closingEffectEditor = false;
  ModalRoute<dynamic>? _route;
  bool _isCurrentRoute = true;
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _maskEditorController.addListener(_maskEditorChanged);
    _aspectRatio = widget.project.aspectRatio;
    _mediaAssets = widget.project.media;
    _loadTimeline();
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
      _setRouteCurrent(nextRoute.isCurrent);
    }
  }

  @override
  void didPush() => _setRouteCurrent(true);

  @override
  void didPushNext() => _setRouteCurrent(false);

  @override
  void didPopNext() => _setRouteCurrent(true);

  @override
  void didPop() => _setRouteCurrent(false);

  void _setRouteCurrent(bool isCurrent) {
    if (_isCurrentRoute == isCurrent) return;
    _isCurrentRoute = isCurrent;
    if (!isCurrent) {
      _playbackUiRefreshTimer?.cancel();
      _playbackUiRefreshTimer = null;
    } else if (mounted) {
      setState(() {});
    }
  }

  Future<void> _loadTimeline() async {
    try {
      final repository = widget.projectService.timelineRepository;
      if (repository == null) {
        throw StateError('Timeline database unavailable.');
      }
      var data = await repository.load(widget.project.id);
      data ??= await repository.createInitial(widget.project);
      final effects = await repository.loadClipEffects(data.sequence.id);
      if (!mounted) return;
      setState(() {
        _sequence = data!.sequence;
        _tracks = data.tracks;
        _clips = data.clips;
        _effectsByClip = effects;
        _selectedTrack = _tracks.isNotEmpty ? _tracks.first : null;
        _aspectRatio = data.sequence.aspectRatio;
        _isLoading = false;
      });
      _playback = CineRokPlaybackController(
        sequence: data.sequence,
        clips: data.clips,
        tracks: data.tracks,
        media: _mediaAssets,
      );
      _playback!.addListener(_playbackChanged);
      await _playback!.initialize(widget.project.playheadUs);
      _playbackChanged();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadError = error;
        _isLoading = false;
      });
    }
  }

  _TimelineSnapshot? _captureTimelineSnapshot() {
    final sequence = _sequence;
    if (sequence == null) return null;
    return _TimelineSnapshot(
      sequence: sequence,
      tracks: List.unmodifiable(_tracks),
      clips: List.unmodifiable(_clips),
      effectsByClip: Map.unmodifiable(_effectsByClip),
      playheadUs: _playback?.playheadUs ?? 0,
      selectedClipId: _selectedClip?.id,
      selectedTrackId: _selectedTrack?.id,
    );
  }

  void _recordUndo(_TimelineSnapshot? snapshot) {
    if (snapshot == null || _historyApplying) return;
    _undoStack.add(snapshot);
    if (_undoStack.length > 100) _undoStack.removeAt(0);
    _redoStack.clear();
    if (mounted) setState(() {});
  }

  Future<void> _undo() async {
    if (_undoStack.isEmpty) return;
    final current = _captureTimelineSnapshot();
    final previous = _undoStack.removeLast();
    if (current != null) _redoStack.add(current);
    if (mounted) setState(() {});
    try {
      _historyApplying = true;
      await _restoreTimelineSnapshot(previous);
    } catch (error) {
      _undoStack.add(previous);
      if (current != null && _redoStack.isNotEmpty) _redoStack.removeLast();
      _showActionMessage('Could not undo: $error');
    } finally {
      _historyApplying = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _redo() async {
    if (_redoStack.isEmpty) return;
    final current = _captureTimelineSnapshot();
    final next = _redoStack.removeLast();
    if (current != null) _undoStack.add(current);
    if (mounted) setState(() {});
    try {
      _historyApplying = true;
      await _restoreTimelineSnapshot(next);
    } catch (error) {
      _redoStack.add(next);
      if (current != null && _undoStack.isNotEmpty) _undoStack.removeLast();
      _showActionMessage('Could not redo: $error');
    } finally {
      _historyApplying = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _restoreTimelineSnapshot(_TimelineSnapshot snapshot) async {
    final repository = widget.projectService.timelineRepository;
    final playback = _playback;
    if (repository == null || playback == null) {
      throw StateError('Timeline is unavailable.');
    }
    await repository.restoreTimeline(
      projectId: widget.project.id,
      sequence: snapshot.sequence,
      tracks: snapshot.tracks,
      clips: snapshot.clips,
      effectsByClip: snapshot.effectsByClip,
    );
    if (!mounted) return;
    setState(() {
      _sequence = snapshot.sequence;
      _tracks = snapshot.tracks;
      _clips = snapshot.clips;
      _effectsByClip = snapshot.effectsByClip;
      _previewEffectsByClip.clear();
      _aspectRatio = snapshot.sequence.aspectRatio;
      _selectedClip = snapshot.clips
          .where((clip) => clip.id == snapshot.selectedClipId)
          .firstOrNull;
      _selectedTrack = snapshot.tracks
          .where((track) => track.id == snapshot.selectedTrackId)
          .firstOrNull;
    });
    playback.updateClips(snapshot.clips);
    playback.updateSequence(snapshot.sequence);
    await playback.updateTracks(snapshot.tracks);
    await _seek(snapshot.playheadUs.clamp(0, snapshot.sequence.durationUs));
    if (_maskEditorController.keepMaskVisible) {
      final previewClip = playback.topVisualClipAt(playback.playheadUs);
      final restoredMask =
          CineRokEffectStack.decode(snapshot.effectsByClip[previewClip?.id])
              .where(
                (effect) => effect.effectId == 'FX008' && effect.mask != null,
              )
              .lastOrNull
              ?.mask;
      _maskEditorController.updateMask(restoredMask);
    }
  }

  void _playbackChanged() {
    if (!mounted) return;
    final now = DateTime.now();
    if (_isCurrentRoute) {
      const minimumUiRefreshInterval = Duration(milliseconds: 50);
      final elapsed = now.difference(_lastPlaybackUiRefresh);
      if (elapsed >= minimumUiRefreshInterval) {
        _playbackUiRefreshTimer?.cancel();
        _playbackUiRefreshTimer = null;
        _lastPlaybackUiRefresh = now;
        setState(() {});
      } else {
        _playbackUiRefreshTimer ??= Timer(
          minimumUiRefreshInterval - elapsed,
          () {
            _playbackUiRefreshTimer = null;
            if (!mounted || !_isCurrentRoute) return;
            _lastPlaybackUiRefresh = DateTime.now();
            setState(() {});
          },
        );
      }
    }
    if (_playback?.isPlaying == true &&
        now.difference(_lastPlayheadSave) >= const Duration(seconds: 1)) {
      _lastPlayheadSave = now;
      widget.projectService.timelineRepository?.savePlayhead(
        widget.project.id,
        _playback!.playheadUs,
      );
    }
  }

  void _maskEditorChanged() {
    if (mounted) setState(() {});
  }

  void _togglePlayback() {
    final playback = _playback;
    if (playback == null) return;
    if (playback.isPlaying) {
      playback.pause();
    } else {
      playback.play();
    }
  }

  Future<void> _seek(int positionUs) async {
    await _playback?.seek(positionUs);
    if (_sequence != null) {
      await widget.projectService.timelineRepository?.savePlayhead(
        widget.project.id,
        positionUs,
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      await _playback?.pause();
      await _flushEffectAutosave();
      await widget.projectService.timelineRepository?.savePlayhead(
        widget.project.id,
        _playback?.playheadUs ?? 0,
      );
    }
  }

  @override
  void dispose() {
    _maskEditorController.removeListener(_maskEditorChanged);
    _maskEditorController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    if (_route is PageRoute<dynamic>) {
      cinerokRouteObserver.unsubscribe(this);
    }
    _playbackUiRefreshTimer?.cancel();
    _effectAutosaveTimer?.cancel();
    unawaited(_flushEffectAutosave());
    _playback?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectEditorSession = _effectEditorSession;
    return PopScope<void>(
      canPop: effectEditorSession == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _effectEditorSession != null) {
          unawaited(_closeEffectEditor());
        }
      },
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: 48,
          leading: IconButton(
            tooltip: 'Back',
            onPressed: () async {
              if (_effectEditorSession != null) {
                await _closeEffectEditor();
                return;
              }
              final navigator = Navigator.of(context);
              await _playback?.pause();
              await widget.projectService.timelineRepository?.savePlayhead(
                widget.project.id,
                _playback?.playheadUs ?? 0,
              );
              if (!mounted) return;
              navigator.pop();
            },
            icon: const Icon(Icons.arrow_back, size: 21),
          ),
          title: Text(
            widget.project.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          actions: [
            _AspectRatioMenu(
              value: _aspectRatio,
              onChanged: _changeAspectRatio,
            ),
            IconButton(
              tooltip: 'Undo',
              onPressed: _undoStack.isEmpty ? null : _undo,
              icon: const Icon(Icons.undo, size: 20),
            ),
            IconButton(
              tooltip: 'Redo',
              onPressed: _redoStack.isEmpty ? null : _redo,
              icon: const Icon(Icons.redo, size: 20),
            ),
            IconButton(
              tooltip: 'Export',
              onPressed: _isExporting ? null : _exportProject,
              icon: _isExporting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.upload_outlined, size: 20),
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          child: _isLoading
              ? const Center(child: CircularProgressIndicator(strokeWidth: 2))
              : _loadError != null
              ? Center(
                  child: Text(
                    'Could not open editor: $_loadError',
                    style: const TextStyle(color: AppColors.secondaryText),
                  ),
                )
              : Column(
                  children: [
                    Expanded(
                      flex: 7,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: RepaintBoundary(
                          key: _previewCaptureKey,
                          child: VideoPreview(
                            controller: _playback!,
                            projectAspectRatio: _aspectRatio,
                            projectClips: _clips,
                            media: _mediaAssets,
                            thumbnailService: _thumbnailService,
                            effectPreset: _effectPresetForClip(
                              _playback!.clipAt(_playback!.playheadUs)?.id,
                            ),
                            effectPresetForClip: _textEffectPresetForClip,
                            previewResolutionDivisor: _previewResolutionDivisor,
                            outputFrameRate: _sequence?.frameRate ?? 30,
                            isSelectingRegion:
                                _maskEditorController.isPaintingSelection,
                            selectionStrokes: List.unmodifiable([
                              for (final stroke
                                  in _maskEditorController.selectionStrokes)
                                List<Offset>.unmodifiable(stroke),
                            ]),
                            selectionBrushSize:
                                _maskEditorController.selectionBrushSize,
                            onSelectionPointAdded:
                                _maskEditorController.addBrushPoint,
                            onSelectionStrokeEnded:
                                _maskEditorController.finishSelectionStroke,
                            maskOverlay: _maskEditorController.activeMask,
                            onMaskDragStarted: _beginMaskDrag,
                            onMaskPositionChanged: _moveMaskToPreviewPoint,
                            onMaskScaleChanged: _resizeMaskByScale,
                            onMaskDragEnded: _finishMaskDrag,
                          ),
                        ),
                      ),
                    ),
                    _PlaybackControls(
                      playback: _playback!,
                      sequenceDurationUs: _sequence!.durationUs,
                      onPlayPause: _togglePlayback,
                      onPrevious: _playback!.previousClip,
                      onNext: _playback!.nextClip,
                      onFullscreen: _openFullscreen,
                      onCaptureFrame: _capturePreviewFrame,
                      previewResolutionDivisor: _previewResolutionDivisor,
                      onPreviewResolutionChanged: (divisor) =>
                          setState(() => _previewResolutionDivisor = divisor),
                      maskEditorController: _maskEditorController,
                    ),
                    Expanded(
                      flex: 6,
                      child: effectEditorSession != null
                          ? EffectStackEditorSheet(
                              initialEffects:
                                  effectEditorSession.initialEffects,
                              playbackController: _playback!,
                              maskEditorController: _maskEditorController,
                              maskKeyframeTimeUs:
                                  effectEditorSession.maskKeyframeTimeUs,
                              onPreviewChanged:
                                  effectEditorSession.onPreviewChanged,
                              onClose: _closeEffectEditor,
                            )
                          : _TimelineArea(
                              sequence: _sequence!,
                              tracks: _tracks,
                              clips: _clips,
                              selectedClip: _selectedClip,
                              previewClip: _playback!.topVisualClipAt(
                                _playback!.playheadUs,
                              ),
                              selectedTrack: _selectedTrack,
                              pixelsPerSecond: _pixelsPerSecond,
                              snappingEnabled: _snappingEnabled,
                              playheadUs: _playback!.playheadUs,
                              engine: _timelineEngine,
                              onSeek: _seek,
                              onSelectClip: (clip) {
                                setState(() {
                                  _selectedClip = _selectedClip?.id == clip.id
                                      ? null
                                      : clip;
                                  _selectedTrack = _tracks
                                      .where(
                                        (track) => track.id == clip.trackId,
                                      )
                                      .firstOrNull;
                                });
                              },
                              onEditTextClip: _editTextClipFromTimeline,
                              onSelectTrack: (track) => setState(() {
                                _selectedTrack = track;
                                _selectedClip = null;
                              }),
                              onTrackLongPress: _showTrackOptions,
                              onClearSelection: () =>
                                  setState(() => _selectedClip = null),
                              onMoveClip: _moveClip,
                              onTrimClip: _trimClip,
                              mediaAssets: _mediaAssets,
                              onZoomChanged: (value) =>
                                  setState(() => _pixelsPerSecond = value),
                              onAddTrack: _addTrack,
                              onAddMedia: _addMediaToTrack,
                              onAddText: _addTextToTrack,
                              onAddEffect: _addEffectFromTrack,
                              onClipAction: _handleClipAction,
                              canPaste: _canPasteClipboard,
                              selectionController: _maskEditorController,
                            ),
                    ),
                    if (_effectEditorSession == null && _selectedClip != null)
                      _EditingToolbar(
                        actions: _footerActionsFor(_selectedClip!),
                        isActionEnabled: (action) =>
                            _isFooterActionEnabled(_selectedClip!, action),
                        onAction: (action) {
                          if (action == _ClipAction.maskSelection) {
                            unawaited(_showFooterMaskPicker(_selectedClip!));
                          } else {
                            unawaited(_handleClipAction(action));
                          }
                        },
                      ),
                  ],
                ),
        ),
      ),
    );
  }

  List<_ClipAction> _footerActionsFor(timeline.Clip clip) {
    final actions = <_ClipAction>[
      _ClipAction.cut,
      _ClipAction.split,
      _ClipAction.copy,
    ];
    switch (clip.type) {
      case timeline.ClipType.video:
        actions.addAll([
          _ClipAction.animation,
          _ClipAction.volume,
          _ClipAction.effect,
          _ClipAction.speed,
          _ClipAction.maskSelection,
          _ClipAction.crop,
          _ClipAction.opacity,
          _ClipAction.rotation,
        ]);
      case timeline.ClipType.image:
        actions.addAll([
          _ClipAction.animation,
          _ClipAction.effect,
          _ClipAction.speed,
          _ClipAction.maskSelection,
          _ClipAction.crop,
          _ClipAction.opacity,
          _ClipAction.rotation,
        ]);
        if (_maskEditorController.hasClosedSelection) {
          actions.addAll([
            _ClipAction.cutSelection,
            _ClipAction.clearSelection,
          ]);
        }
      case timeline.ClipType.audio:
        actions.addAll([_ClipAction.volume, _ClipAction.speed]);
      case timeline.ClipType.text:
        actions.addAll([
          _ClipAction.animation,
          _ClipAction.editText,
          _ClipAction.effect,
        ]);
      case timeline.ClipType.effect:
        actions.add(_ClipAction.editEffects);
    }
    actions.addAll([_ClipAction.duplicate, _ClipAction.delete]);
    if (_canPasteClipboard) actions.add(_ClipAction.paste);
    return actions;
  }

  bool _isFooterActionEnabled(timeline.Clip clip, _ClipAction action) {
    final track = _tracks.where((item) => item.id == clip.trackId).firstOrNull;
    if (action == _ClipAction.paste) return _canPasteClipboard;
    if (action == _ClipAction.clearSelection) {
      return _maskEditorController.selectionPoints.isNotEmpty;
    }
    if (action == _ClipAction.cutSelection) {
      return clip.type == timeline.ClipType.image &&
          _maskEditorController.hasClosedSelection;
    }
    if (action == _ClipAction.split) {
      final playheadUs = _playback?.playheadUs ?? 0;
      return track?.isLocked != true &&
          playheadUs > clip.timelineStartUs &&
          playheadUs < clip.timelineEndUs;
    }
    return track?.isLocked != true;
  }

  Future<void> _showFooterMaskPicker(timeline.Clip clip) async {
    final effects = CineRokEffectStack.decode(_effectsByClip[clip.id]);
    final activeMask = effects
        .where((effect) => effect.effectId == 'FX008' && effect.mask != null)
        .lastOrNull
        ?.mask;
    final shape = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.background,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Mask',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 3, bottom: 12),
                child: Text(
                  'Choose a shape. Drag to move it or pinch to resize it.',
                  style: TextStyle(
                    color: AppColors.secondaryText,
                    fontSize: 11,
                  ),
                ),
              ),
              MaskShapePicker(
                selectedType: activeMask?['type'] as String?,
                onSelected: (value) => Navigator.pop(sheetContext, value),
              ),
            ],
          ),
        ),
      ),
    );
    if (shape != null && mounted) {
      await _applyMaskToClip(clip, shape: shape);
    }
  }

  Future<void> _changeAspectRatio(String value) async {
    final before = _captureTimelineSnapshot();
    setState(() => _aspectRatio = value);
    if (_sequence != null) {
      await widget.projectService.timelineRepository?.saveAspectRatio(
        widget.project.id,
        _sequence!.id,
        value,
      );
      setState(() {
        _sequence = _sequence!.copyWith(aspectRatio: value);
      });
      _recordUndo(before);
    }
  }

  Future<void> _moveClip(
    timeline.Clip clip,
    Track destination,
    int startUs,
  ) async {
    if (destination.isLocked) {
      unawaited(HapticFeedback.vibrate());
      _showActionMessage('Unlock the destination track before moving clips.');
      return;
    }
    if (!_trackAcceptsClip(clip, destination)) {
      unawaited(HapticFeedback.vibrate());
      _showActionMessage('This clip cannot be moved to that track.');
      return;
    }
    final trackClips = _clips
        .where((item) => item.trackId == destination.id)
        .toList();
    var snapped = startUs;
    if (_snappingEnabled) {
      snapped = _timelineEngine.snapTimeUs(
        startUs,
        _playback?.playheadUs ?? 0,
        trackClips,
        _pixelsPerSecond,
        true,
      );
    }
    if (!_timelineEngine.canMoveClip(
      clip: clip,
      destinationTrack: destination,
      newStartUs: snapped,
      trackClips: trackClips,
    )) {
      unawaited(HapticFeedback.vibrate());
      _showActionMessage('That spot is occupied. Choose an open position.');
      return;
    }
    final before = _captureTimelineSnapshot();
    final moved = clip.copyWith(
      trackId: destination.id,
      timelineStartUs: snapped,
    );
    final updatedClips = [
      for (final item in _clips)
        if (item.id == clip.id) moved else item,
    ];
    final durationUs = updatedClips.fold<int>(
      0,
      (end, item) => item.timelineEndUs > end ? item.timelineEndUs : end,
    );
    final updatedSequence = _sequence!.copyWith(durationUs: durationUs);
    setState(() {
      _clips = updatedClips;
      _sequence = updatedSequence;
      _selectedClip = moved;
    });
    _playback?.updateClips(updatedClips);
    _playback?.updateSequence(updatedSequence);
    await _playback?.updateTracks(_tracks);
    await widget.projectService.timelineRepository?.saveMoves([moved]);
    await widget.projectService.timelineRepository?.saveDuration(
      updatedSequence.id,
      durationUs,
    );
    _recordUndo(before);
  }

  Future<void> _handleClipAction(_ClipAction action) async {
    final clip = _selectedClip;
    switch (action) {
      case _ClipAction.cut:
        if (clip == null) return;
        if (_tracks.any(
          (track) => track.id == clip.trackId && track.isLocked,
        )) {
          _showActionMessage('Unlock the clip track before editing it.');
          return;
        }
        _clipClipboard = clip;
        _clipboardEffect = _effectsByClip[clip.id];
        await _deleteClip(clip);
      case _ClipAction.copy:
        if (clip == null) return;
        setState(() => _clipClipboard = clip);
        _clipboardEffect = _effectsByClip[clip.id];
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Clip copied. Choose Paste to add it.')),
        );
      case _ClipAction.paste:
        final copied = _clipClipboard;
        if (copied != null) await _pasteClip(copied);
      case _ClipAction.duplicate:
        if (clip != null) {
          await _pasteClip(
            clip,
            startUs: clip.timelineEndUs,
            targetTrackId: clip.trackId,
          );
        }
      case _ClipAction.split:
        if (clip != null) await _splitClip(clip);
      case _ClipAction.delete:
        if (clip != null) await _deleteClip(clip);
      case _ClipAction.volume:
        if (clip != null) await _editClipSlider(clip, _ClipAction.volume);
      case _ClipAction.speed:
        if (clip != null) await _editClipSlider(clip, _ClipAction.speed);
      case _ClipAction.crop:
        if (clip != null) await _editClipSlider(clip, _ClipAction.crop);
      case _ClipAction.opacity:
        if (clip != null) await _editClipSlider(clip, _ClipAction.opacity);
      case _ClipAction.rotation:
        if (clip != null) await _editClipRotation(clip);
      case _ClipAction.reverse:
        _showActionMessage('Reverse playback is not available yet.');
      case _ClipAction.effect:
        if (clip != null) await _chooseClipEffect(clip);
      case _ClipAction.animation:
        if (clip != null) await _editClipAnimation(clip);
      case _ClipAction.cutSelection:
        await _cutSelectedImageRegion(_selectionTargetClip);
      case _ClipAction.maskSelection:
        break;
      case _ClipAction.maskEllipse:
      case _ClipAction.maskCircle:
      case _ClipAction.maskRectangle:
        final maskClip = _selectionTargetClip;
        if (maskClip != null) {
          final shape = switch (action) {
            _ClipAction.maskCircle => 'circle',
            _ClipAction.maskRectangle => 'rectangle',
            _ => 'ellipse',
          };
          await _applyMaskToClip(maskClip, shape: shape);
        }
      case _ClipAction.clearSelection:
        _maskEditorController.clearSelection();
      case _ClipAction.editEffects:
        if (clip != null && clip.type == timeline.ClipType.effect) {
          await _chooseClipEffect(clip);
        }
      case _ClipAction.editText:
        if (clip != null) await _editTextClip(clip);
      case _ClipAction.toggleSnapping:
        setState(() => _snappingEnabled = !_snappingEnabled);
    }
  }

  Future<void> _editClipAnimation(timeline.Clip clip) async {
    const presets = [
      ('elastic_impact', 'Elastic Impact', Icons.zoom_in),
      ('cinematic_drift', 'Cinematic Drift', Icons.motion_photos_on),
      ('gravity_drop', 'Gravity Drop', Icons.south),
      ('magnetic_snap', 'Magnetic Snap', Icons.ads_click),
      ('liquid_motion', 'Liquid Motion', Icons.water),
      ('perspective_3d', '3D Perspective', Icons.view_in_ar),
      ('rhythmic_pulse', 'Rhythmic Pulse', Icons.favorite),
      ('spiral_motion', 'Spiral Motion', Icons.rotate_right),
    ];
    final before = _captureTimelineSnapshot();
    var latest = clip;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.background,
      showDragHandle: true,
      builder: (sheetContext) => _ClipAnimationPicker(
        clip: clip,
        presets: presets,
        onChanged: (category, presetId, duration) {
          final animation = presetId == null
              ? <String, Object?>{}
              : <String, Object?>{
                  'presetId': presetId,
                  'durationUs': (duration * 1000000).round(),
                };
          latest = switch (category) {
            'In' => latest.copyWith(animationIn: animation),
            'Out' => latest.copyWith(animationOut: animation),
            _ => latest.copyWith(animationLoop: animation),
          };
          setState(() {
            _clips = [
              for (final item in _clips) item.id == latest.id ? latest : item,
            ];
            _selectedClip = latest;
          });
          _playback?.updateClips(_clips);
          unawaited(
            widget.projectService.timelineRepository?.saveClipAndMoves(
                  latest,
                  const [],
                ) ??
                Future<void>.value(),
          );
        },
      ),
    );
    if (mounted && latest != clip) _recordUndo(before);
  }

  timeline.Clip? get _selectionTargetClip {
    final playheadUs = _playback?.playheadUs ?? 0;
    final previewClip = _playback?.topVisualClipAt(playheadUs);
    if (previewClip != null) return previewClip;
    return _selectedClip;
  }

  Future<void> _applyMaskToClip(
    timeline.Clip clip, {
    required String shape,
  }) async {
    final points = List<Offset>.of(_maskEditorController.selectionPoints);
    if (clip.type != timeline.ClipType.image &&
        clip.type != timeline.ClipType.video) {
      _showActionMessage('Select a photo or video before applying a mask.');
      return;
    }
    final effects = [...CineRokEffectStack.decode(_effectsByClip[clip.id])];
    var maskIndex = effects.lastIndexWhere(
      (effect) => effect.effectId == 'FX008',
    );
    if (maskIndex < 0) {
      effects.add(
        CineRokEffectInstance.create(
          CineRokEffectRegistry.echoMotionTrails,
          effects.length,
        ),
      );
      maskIndex = effects.length - 1;
    }
    if (maskIndex > 0) {
      final maskEffect = effects.removeAt(maskIndex);
      effects.insert(0, maskEffect);
      for (var index = 0; index < effects.length; index++) {
        effects[index] = effects[index].copyWith(position: index);
      }
      maskIndex = 0;
    }

    final currentMask = effects[maskIndex].mask;
    final selectionMask = points.isEmpty
        ? <String, Object?>{
            'centerX': 0.5,
            'centerY': 0.5,
            'radiusX': 0.25,
            'radiusY': 0.25,
            'feather': 0.04,
            'keyframes': const <Object?>[],
            ...?currentMask,
            'type': shape,
          }
        : _maskFromBrushSelection(points, shape);
    effects[maskIndex] = effects[maskIndex].copyWith(
      algorithmVersion: CineRokEffectRegistry.echoMotionTrails.algorithmVersion,
      enabled: true,
      mask: selectionMask,
    );

    final before = _captureTimelineSnapshot();
    _previewAndQueueEffectSave(clip, effects);
    final saved = await _flushEffectAutosave();
    if (!saved) {
      if (before != null && mounted) await _restoreTimelineSnapshot(before);
      return;
    }
    if (before != null) _recordUndo(before);
    _maskEditorController.setKeepMaskVisible(true);
    _maskEditorController.updateMask(selectionMask);
    if (points.isNotEmpty || _maskEditorController.isPaintingSelection) {
      _maskEditorController.clearSelection();
    }
    _showActionMessage(
      '${shape[0].toUpperCase()}${shape.substring(1)} mask applied.',
    );
  }

  void _beginMaskDrag(Offset pointerPosition) {
    final clip = _selectionTargetClip;
    if (clip == null) return;
    final track = _tracks.where((item) => item.id == clip.trackId).firstOrNull;
    if (track == null || track.isLocked) return;
    final effects = CineRokEffectStack.decode(_effectsByClip[clip.id]);
    final maskEffect = effects
        .where((item) => item.effectId == 'FX008' && item.mask != null)
        .lastOrNull;
    final mask = maskEffect?.mask;
    if (mask == null) return;
    _maskEditorController.setKeepMaskVisible(true);
    _maskDragBefore = _captureTimelineSnapshot();
    _maskDragClipId = clip.id;
    _maskDragChanged = false;
    _resumePlaybackAfterMaskDrag = _playback?.isPlaying ?? false;
    if (_resumePlaybackAfterMaskDrag && _playback != null) {
      unawaited(_playback!.pause());
    }
    final localTimeUs =
        (_playback?.playheadUs ?? clip.timelineStartUs) - clip.timelineStartUs;
    _maskDragLocalTimeUs = localTimeUs;
    _maskDragStartRadiusX = (mask['radiusX'] as num?)?.toDouble() ?? 0.25;
    _maskDragStartRadiusY = (mask['radiusY'] as num?)?.toDouble() ?? 0.25;
    final center = _maskCenterAtTime(mask, localTimeUs);
    _maskDragOffset = Offset(
      center.dx - pointerPosition.dx,
      center.dy - pointerPosition.dy,
    );
  }

  void _moveMaskToPreviewPoint(Offset pointerPosition) {
    final clipId = _maskDragClipId;
    if (clipId == null) return;
    final clip = _clips.where((item) => item.id == clipId).firstOrNull;
    if (clip == null) return;
    final effects = [...CineRokEffectStack.decode(_effectsByClip[clipId])];
    final maskIndex = effects.lastIndexWhere(
      (item) => item.effectId == 'FX008' && item.mask != null,
    );
    if (maskIndex < 0) return;
    final oldMask = effects[maskIndex].mask!;
    final radiusX = ((oldMask['radiusX'] as num?)?.toDouble() ?? 0.25)
        .clamp(0.0, 0.5)
        .toDouble();
    final radiusY = ((oldMask['radiusY'] as num?)?.toDouble() ?? 0.25)
        .clamp(0.0, 0.5)
        .toDouble();
    final verticalRadius = oldMask['type'] == 'circle'
        ? (radiusX * _previewAspectRatio()).clamp(0.0, 0.5).toDouble()
        : radiusY;
    final desiredX = (pointerPosition.dx + _maskDragOffset.dx)
        .clamp(radiusX, 1 - radiusX)
        .toDouble();
    final desiredY = (pointerPosition.dy + _maskDragOffset.dy)
        .clamp(verticalRadius, 1 - verticalRadius)
        .toDouble();
    final previousCenter = _maskCenterAtTime(oldMask, _maskDragLocalTimeUs);
    final deltaX = desiredX - previousCenter.dx;
    final deltaY = desiredY - previousCenter.dy;
    if (deltaX.abs() < 0.0001 && deltaY.abs() < 0.0001) {
      return;
    }
    _maskDragChanged = true;
    final baseCenterX = ((oldMask['centerX'] as num?)?.toDouble() ?? 0.5);
    final baseCenterY = ((oldMask['centerY'] as num?)?.toDouble() ?? 0.5);
    final oldKeyframes = oldMask['keyframes'];
    final nextKeyframes = oldKeyframes is List
        ? [
            for (final entry in oldKeyframes)
              if (entry is Map)
                <String, Object?>{
                  ...Map<String, Object?>.from(entry),
                  if (entry['centerX'] is num)
                    'centerX': ((entry['centerX'] as num).toDouble() + deltaX)
                        .clamp(radiusX, 1 - radiusX),
                  if (entry['centerY'] is num)
                    'centerY': ((entry['centerY'] as num).toDouble() + deltaY)
                        .clamp(verticalRadius, 1 - verticalRadius),
                },
          ]
        : const <Object?>[];
    final nextMask = {
      ...oldMask,
      'centerX': (baseCenterX + deltaX).clamp(radiusX, 1 - radiusX),
      'centerY': (baseCenterY + deltaY).clamp(
        verticalRadius,
        1 - verticalRadius,
      ),
      if (oldKeyframes is List) 'keyframes': nextKeyframes,
    };
    effects[maskIndex] = effects[maskIndex].copyWith(mask: nextMask);
    _maskEditorController.updateMask(nextMask);
    _previewAndQueueEffectSave(clip, effects);
  }

  void _resizeMaskByScale(double gestureScale) {
    final clipId = _maskDragClipId;
    if (clipId == null || !gestureScale.isFinite || gestureScale <= 0) return;
    final clip = _clips.where((item) => item.id == clipId).firstOrNull;
    if (clip == null) return;
    final effects = [...CineRokEffectStack.decode(_effectsByClip[clipId])];
    final maskIndex = effects.lastIndexWhere(
      (item) => item.effectId == 'FX008' && item.mask != null,
    );
    if (maskIndex < 0) return;
    final oldMask = effects[maskIndex].mask!;
    final centers = <Offset>[
      Offset(
        (oldMask['centerX'] as num?)?.toDouble() ?? 0.5,
        (oldMask['centerY'] as num?)?.toDouble() ?? 0.5,
      ),
      for (final frame
          in (oldMask['keyframes'] as List? ?? const []).whereType<Map>())
        if (frame['centerX'] is num && frame['centerY'] is num)
          Offset(
            (frame['centerX'] as num).toDouble(),
            (frame['centerY'] as num).toDouble(),
          ),
    ];
    final isCircle = oldMask['type'] == 'circle';
    final aspectRatio = _previewAspectRatio();
    final maxRadiusX = isCircle
        ? centers
              .map(
                (point) => math.min(
                  math.min(point.dx, 1 - point.dx),
                  math.min(point.dy, 1 - point.dy) / aspectRatio,
                ),
              )
              .reduce(math.min)
        : centers
              .map((point) => math.min(point.dx, 1 - point.dx))
              .reduce(math.min);
    final nextRadiusX = (_maskDragStartRadiusX * gestureScale)
        .clamp(0.03, maxRadiusX.clamp(0.03, 0.5))
        .toDouble();
    final nextRadiusY = isCircle
        ? (nextRadiusX * aspectRatio).clamp(0.03, 0.5).toDouble()
        : (_maskDragStartRadiusY * gestureScale)
              .clamp(
                0.03,
                centers
                    .map((point) => math.min(point.dy, 1 - point.dy))
                    .reduce(math.min)
                    .clamp(0.03, 0.5),
              )
              .toDouble();
    final oldRadiusX = (oldMask['radiusX'] as num?)?.toDouble() ?? 0.25;
    final oldRadiusY = (oldMask['radiusY'] as num?)?.toDouble() ?? 0.25;
    if ((nextRadiusX - oldRadiusX).abs() < 0.0005 &&
        (nextRadiusY - oldRadiusY).abs() < 0.0005) {
      return;
    }
    _maskDragChanged = true;
    final nextMask = {
      ...oldMask,
      'radiusX': nextRadiusX,
      'radiusY': nextRadiusY,
    };
    effects[maskIndex] = effects[maskIndex].copyWith(mask: nextMask);
    _maskEditorController.updateMask(nextMask);
    _previewAndQueueEffectSave(clip, effects);
  }

  Offset _maskCenterAtTime(Map<String, Object?> mask, int localTimeUs) {
    var center = Offset(
      (mask['centerX'] as num?)?.toDouble() ?? 0.5,
      (mask['centerY'] as num?)?.toDouble() ?? 0.5,
    );
    final keyframes =
        (mask['keyframes'] as List? ?? const [])
            .whereType<Map>()
            .map(Map<String, Object?>.from)
            .where(
              (frame) =>
                  frame['timeUs'] is num &&
                  frame['centerX'] is num &&
                  frame['centerY'] is num,
            )
            .toList()
          ..sort(
            (first, second) =>
                (first['timeUs'] as num).compareTo(second['timeUs'] as num),
          );
    Map<String, Object?>? before;
    Map<String, Object?>? after;
    for (final frame in keyframes) {
      if ((frame['timeUs'] as num).toInt() <= localTimeUs) {
        before = frame;
      } else {
        after = frame;
        break;
      }
    }
    if (before == null && after != null) {
      center = Offset(
        (after['centerX'] as num).toDouble(),
        (after['centerY'] as num).toDouble(),
      );
    } else if (before != null && after == null) {
      center = Offset(
        (before['centerX'] as num).toDouble(),
        (before['centerY'] as num).toDouble(),
      );
    } else if (before != null && after != null) {
      final beforeTime = (before['timeUs'] as num).toInt();
      final afterTime = (after['timeUs'] as num).toInt();
      final span = math.max(1, afterTime - beforeTime);
      final amount = ((localTimeUs - beforeTime) / span)
          .clamp(0.0, 1.0)
          .toDouble();
      final beforeX = (before['centerX'] as num).toDouble();
      final beforeY = (before['centerY'] as num).toDouble();
      center = Offset(
        beforeX + ((after['centerX'] as num).toDouble() - beforeX) * amount,
        beforeY + ((after['centerY'] as num).toDouble() - beforeY) * amount,
      );
    }
    return center;
  }

  Future<void> _finishMaskDrag() async {
    final before = _maskDragBefore;
    final changed = _maskDragChanged;
    final resumePlayback = _resumePlaybackAfterMaskDrag;
    _maskDragBefore = null;
    _maskDragClipId = null;
    _maskDragOffset = Offset.zero;
    _maskDragChanged = false;
    _maskDragStartRadiusX = 0.25;
    _maskDragStartRadiusY = 0.25;
    _resumePlaybackAfterMaskDrag = false;
    if (before == null || !changed) {
      if (resumePlayback) await _resumePlaybackAfterMaskDragIfNeeded();
      return;
    }
    final saved = await _flushEffectAutosave();
    if (!saved) {
      if (mounted) await _restoreTimelineSnapshot(before);
      if (resumePlayback) await _resumePlaybackAfterMaskDragIfNeeded();
      return;
    }
    if (_effectEditorSession == null) _recordUndo(before);
    if (resumePlayback) await _resumePlaybackAfterMaskDragIfNeeded();
  }

  Future<void> _resumePlaybackAfterMaskDragIfNeeded() async {
    final playback = _playback;
    if (!mounted || playback == null || playback.isPlaying) return;
    try {
      await playback.play();
    } catch (_) {
      // A failed resume should not invalidate the saved mask position.
    }
  }

  Map<String, Object?> _maskFromBrushSelection(
    List<Offset> points,
    String shape,
  ) {
    var minX = points.first.dx;
    var maxX = points.first.dx;
    var minY = points.first.dy;
    var maxY = points.first.dy;
    for (final point in points.skip(1)) {
      minX = math.min(minX, point.dx);
      maxX = math.max(maxX, point.dx);
      minY = math.min(minY, point.dy);
      maxY = math.max(maxY, point.dy);
    }
    final horizontalBrushRadius = _maskEditorController.selectionBrushSize / 2;
    final verticalBrushRadius = horizontalBrushRadius * _previewAspectRatio();
    minX = (minX - horizontalBrushRadius).clamp(0.0, 1.0).toDouble();
    maxX = (maxX + horizontalBrushRadius).clamp(0.0, 1.0).toDouble();
    minY = (minY - verticalBrushRadius).clamp(0.0, 1.0).toDouble();
    maxY = (maxY + verticalBrushRadius).clamp(0.0, 1.0).toDouble();
    return {
      'type': shape,
      'centerX': (minX + maxX) / 2,
      'centerY': (minY + maxY) / 2,
      'radiusX': ((maxX - minX) / 2).clamp(0.03, 0.5),
      'radiusY': ((maxY - minY) / 2).clamp(0.03, 0.5),
      'feather': 0.04,
      'keyframes': const <Object?>[],
    };
  }

  Future<void> _cutSelectedImageRegion(timeline.Clip? clip) async {
    final sourceClip = clip;
    final strokes = _maskEditorController.selectionStrokes
        .map((stroke) => List<Offset>.of(stroke))
        .where((stroke) => stroke.isNotEmpty)
        .toList();
    if (strokes.isEmpty) {
      _showActionMessage('Brush over the area you want to cut first.');
      return;
    }
    if (sourceClip?.type != timeline.ClipType.image) {
      _showActionMessage('Cut Image currently works on photo clips.');
      return;
    }
    if (sourceClip == null) return;
    final repository = widget.projectService.timelineRepository;
    final sequence = _sequence;
    final asset = _mediaAssets
        .where((item) => item.id == sourceClip.mediaAssetId)
        .firstOrNull;
    if (repository == null || sequence == null || asset == null) {
      _showActionMessage('The selected image is unavailable.');
      return;
    }

    final temporaryFiles = <File>[];
    ui.Image? sourceImage;
    ui.Image? cutoutImage;
    ui.Image? backgroundImage;
    Track? createdLayerTrack;
    timeline.Clip? createdCutoutClip;
    var sourceAssetReplaced = false;
    try {
      final codec = await ui.instantiateImageCodec(
        await File(asset.path).readAsBytes(),
      );
      final frame = await codec.getNextFrame();
      sourceImage = frame.image;
      codec.dispose();

      final canvasRatio = _selectionCanvasRatio(sourceImage);
      final imageRatio = sourceImage.width / sourceImage.height;
      final canvasSize = Size(canvasRatio, 1);
      final imageSize = Size(
        sourceImage.width.toDouble(),
        sourceImage.height.toDouble(),
      );
      final fitted = applyBoxFit(BoxFit.contain, imageSize, canvasSize);
      final fittedRect = Alignment.center.inscribe(
        fitted.destination,
        Offset.zero & canvasSize,
      );
      final radians = sourceClip.rotationDegrees * math.pi / 180;
      final cosine = math.cos(radians);
      final sine = math.sin(radians);
      final cropScale = sourceClip.cropScale.clamp(1.0, 3.0);
      final sourceStrokes = <List<Offset>>[];
      for (final stroke in strokes) {
        final sourceStroke = <Offset>[];
        for (final point in stroke) {
          final centeredX = point.dx - 0.5;
          final centeredY = point.dy - 0.5;
          final imageX =
              ((cosine * centeredX + sine * centeredY) / cropScale + 0.5) *
              canvasSize.width;
          final imageY =
              ((-sine * centeredX + cosine * centeredY) / cropScale + 0.5) *
              canvasSize.height;
          final u = (imageX - fittedRect.left) / fittedRect.width;
          final v = (imageY - fittedRect.top) / fittedRect.height;
          if (u < 0 || u > 1 || v < 0 || v > 1) {
            _showActionMessage('Keep the brush strokes inside the image.');
            return;
          }
          sourceStroke.add(
            Offset(u * sourceImage.width, v * sourceImage.height),
          );
        }
        sourceStrokes.add(sourceStroke);
      }
      if (!imageRatio.isFinite) return;

      final brushWidth =
          (_maskEditorController.selectionBrushSize *
                  canvasSize.width /
                  fittedRect.width *
                  sourceImage.width)
              .clamp(
                1.0,
                math.max(sourceImage.width, sourceImage.height).toDouble(),
              )
              .toDouble();
      final selectionPath = Path();
      final singlePointStrokes = <Offset>[];
      for (final stroke in sourceStrokes) {
        if (stroke.length == 1) {
          singlePointStrokes.add(stroke.single);
        } else {
          selectionPath.moveTo(stroke.first.dx, stroke.first.dy);
          for (final point in stroke.skip(1)) {
            selectionPath.lineTo(point.dx, point.dy);
          }
        }
      }
      final cutoutBrushPaint = Paint()
        ..color = Colors.white
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = brushWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..blendMode = BlendMode.dstIn;
      final cutoutDotPaint = Paint()
        ..color = Colors.white
        ..isAntiAlias = true
        ..blendMode = BlendMode.dstIn;
      final backgroundBrushPaint = Paint()
        ..color = Colors.white
        ..isAntiAlias = true
        ..style = PaintingStyle.stroke
        ..strokeWidth = brushWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..blendMode = BlendMode.dstOut;
      final backgroundDotPaint = Paint()
        ..color = Colors.white
        ..isAntiAlias = true
        ..blendMode = BlendMode.dstOut;

      final cutoutRecorder = ui.PictureRecorder();
      final cutoutCanvas = Canvas(cutoutRecorder);
      final imageRect = Rect.fromLTWH(
        0,
        0,
        sourceImage.width.toDouble(),
        sourceImage.height.toDouble(),
      );
      cutoutCanvas.saveLayer(imageRect, Paint());
      cutoutCanvas.drawImage(
        sourceImage,
        Offset.zero,
        Paint()..isAntiAlias = true,
      );
      cutoutCanvas.drawPath(selectionPath, cutoutBrushPaint);
      for (final point in singlePointStrokes) {
        cutoutCanvas.drawCircle(point, brushWidth / 2, cutoutDotPaint);
      }
      cutoutCanvas.restore();
      final cutoutPicture = cutoutRecorder.endRecording();
      cutoutImage = await cutoutPicture.toImage(
        sourceImage.width,
        sourceImage.height,
      );
      cutoutPicture.dispose();

      final backgroundRecorder = ui.PictureRecorder();
      final backgroundCanvas = Canvas(backgroundRecorder);
      backgroundCanvas.saveLayer(imageRect, Paint());
      backgroundCanvas.drawImage(
        sourceImage,
        Offset.zero,
        Paint()..isAntiAlias = true,
      );
      backgroundCanvas.drawPath(selectionPath, backgroundBrushPaint);
      for (final point in singlePointStrokes) {
        backgroundCanvas.drawCircle(point, brushWidth / 2, backgroundDotPaint);
      }
      backgroundCanvas.restore();
      final backgroundPicture = backgroundRecorder.endRecording();
      backgroundImage = await backgroundPicture.toImage(
        sourceImage.width,
        sourceImage.height,
      );
      backgroundPicture.dispose();

      final cutoutPng = await cutoutImage.toByteData(
        format: ui.ImageByteFormat.png,
      );
      final backgroundPng = await backgroundImage.toByteData(
        format: ui.ImageByteFormat.png,
      );
      if (cutoutPng == null || backgroundPng == null) {
        throw StateError('Could not create the separated image layers.');
      }

      final timestamp = DateTime.now().microsecondsSinceEpoch;
      final tempDirectory = await getTemporaryDirectory();
      final backgroundFile = File(
        path.join(tempDirectory.path, 'cinerok_background_$timestamp.png'),
      );
      final cutoutFile = File(
        path.join(tempDirectory.path, 'cinerok_cutout_$timestamp.png'),
      );
      temporaryFiles.addAll([backgroundFile, cutoutFile]);
      await backgroundFile.writeAsBytes(
        backgroundPng.buffer.asUint8List(
          backgroundPng.offsetInBytes,
          backgroundPng.lengthInBytes,
        ),
      );
      await cutoutFile.writeAsBytes(
        cutoutPng.buffer.asUint8List(
          cutoutPng.offsetInBytes,
          cutoutPng.lengthInBytes,
        ),
      );
      final project = Project(
        id: widget.project.id,
        name: widget.project.name,
        createdAt: widget.project.createdAt,
        updatedAt: widget.project.updatedAt,
        media: _mediaAssets,
        durationMs: widget.project.durationMs,
        thumbnailPath: widget.project.thumbnailPath,
        aspectRatio: _aspectRatio,
        playheadUs: _playback?.playheadUs ?? widget.project.playheadUs,
      );
      final addedAssets = await widget.projectService.addMediaToProject(
        project,
        [
          SelectedMedia(
            sourcePath: backgroundFile.path,
            name: '${path.basenameWithoutExtension(asset.name)}_background.png',
            type: MediaType.image,
          ),
          SelectedMedia(
            sourcePath: cutoutFile.path,
            name: '${path.basenameWithoutExtension(asset.name)}_cutout.png',
            type: MediaType.image,
          ),
        ],
      );
      if (addedAssets.length != 2) {
        throw StateError('The separated image layers were not saved.');
      }

      final before = _captureTimelineSnapshot();
      final updatedSourceClip = sourceClip.copyWith(
        mediaAssetId: addedAssets.first.id,
      );
      final overlayTrack = await repository.addTrack(sequence, TrackType.video);
      createdLayerTrack = overlayTrack;
      final overlayClip = timeline.Clip(
        id: '${addedAssets.last.id}_layer',
        trackId: overlayTrack.id,
        mediaAssetId: addedAssets.last.id,
        type: timeline.ClipType.image,
        name: '${path.basenameWithoutExtension(asset.name)} Cutout',
        timelineStartUs: sourceClip.timelineStartUs,
        sourceInUs: 0,
        sourceOutUs: sourceClip.timelineDurationUs,
      );
      createdCutoutClip = overlayClip;
      await repository.insertClip(overlayClip);
      await repository.updateClipMediaAsset(
        sourceClip.id,
        addedAssets.first.id,
      );
      sourceAssetReplaced = true;
      final refreshed = await repository.load(widget.project.id);
      final updatedClips =
          refreshed?.clips ??
          [
            for (final item in _clips)
              if (item.id == updatedSourceClip.id) updatedSourceClip else item,
            overlayClip,
          ];
      final updatedTracks = refreshed?.tracks ?? [..._tracks, overlayTrack];
      if (!mounted) return;
      _recordUndo(before);
      setState(() {
        _mediaAssets = [..._mediaAssets, ...addedAssets];
        _clips = updatedClips;
        _tracks = updatedTracks;
        _selectedClip = overlayClip;
        _selectedTrack = overlayTrack;
      });
      _playback?.updateMedia(_mediaAssets);
      _playback?.updateClips(updatedClips);
      await _playback?.updateTracks(updatedTracks);
      await _playback?.seek(_playback!.playheadUs, loadOnly: true);
      _maskEditorController.clearSelection();
      _showActionMessage('Selection and background separated into two layers.');
    } catch (error) {
      try {
        if (sourceAssetReplaced) {
          await repository.updateClipMediaAsset(sourceClip.id, asset.id);
        }
        final cutoutClip = createdCutoutClip;
        if (cutoutClip != null) await repository.deleteClip(cutoutClip.id);
        final layerTrack = createdLayerTrack;
        if (layerTrack != null) await repository.deleteTrack(layerTrack);
      } catch (_) {
        // Preserve the original cutout error if best-effort cleanup fails.
      }
      _showActionMessage('Could not cut out the selected image: $error');
    } finally {
      sourceImage?.dispose();
      cutoutImage?.dispose();
      backgroundImage?.dispose();
      for (final temporaryFile in temporaryFiles) {
        if (!await temporaryFile.exists()) continue;
        try {
          await temporaryFile.delete();
        } on FileSystemException {
          // Temporary cutout files can be cleaned up by the operating system.
        }
      }
    }
  }

  double _selectionCanvasRatio(ui.Image image) {
    if (_aspectRatio == 'original') {
      final active = _playback?.activeController;
      if (active?.value.isInitialized == true &&
          active!.value.aspectRatio > 0) {
        return active.value.aspectRatio;
      }
      return 16 / 9;
    }
    final parts = _aspectRatio.split(':');
    if (parts.length == 2) {
      final width = double.tryParse(parts[0]);
      final height = double.tryParse(parts[1]);
      if (width != null && height != null && width > 0 && height > 0) {
        return width / height;
      }
    }
    return image.width / image.height;
  }

  double _previewAspectRatio() {
    if (_aspectRatio == 'original') {
      final active = _playback?.activeController;
      if (active?.value.isInitialized == true &&
          active!.value.aspectRatio > 0) {
        return active.value.aspectRatio;
      }
      return 16 / 9;
    }
    final parts = _aspectRatio.split(':');
    if (parts.length == 2) {
      final width = double.tryParse(parts[0]);
      final height = double.tryParse(parts[1]);
      if (width != null && height != null && width > 0 && height > 0) {
        return width / height;
      }
    }
    return 16 / 9;
  }

  Future<void> _trimClip(timeline.Clip updated) async {
    final repository = widget.projectService.timelineRepository;
    final track = _tracks
        .where((item) => item.id == updated.trackId)
        .firstOrNull;
    if (repository == null || track == null || track.isLocked) return;
    final before = _captureTimelineSnapshot();
    final updatedClips = [
      for (final clip in _clips)
        if (clip.id == updated.id) updated else clip,
    ];
    final durationUs = updatedClips.fold<int>(
      0,
      (end, clip) => clip.timelineEndUs > end ? clip.timelineEndUs : end,
    );
    final updatedSequence = _sequence!.copyWith(durationUs: durationUs);
    try {
      await repository.saveClipAndMoves(updated, const []);
      await repository.saveDuration(updatedSequence.id, durationUs);
      if (!mounted) return;
      _recordUndo(before);
      setState(() {
        _clips = updatedClips;
        _sequence = updatedSequence;
        _selectedClip = updated;
      });
      _playback?.updateClips(updatedClips);
      _playback?.updateSequence(updatedSequence);
      await _playback?.seek(_playback!.playheadUs, loadOnly: true);
    } catch (error) {
      _showActionMessage('Could not trim clip. Please try again.');
    }
  }

  bool _trackAcceptsClip(timeline.Clip clip, Track track) =>
      switch (track.type) {
        TrackType.video =>
          clip.type == timeline.ClipType.video ||
              clip.type == timeline.ClipType.image,
        TrackType.audio => clip.type == timeline.ClipType.audio,
        TrackType.text => clip.type == timeline.ClipType.text,
        TrackType.effects => clip.type == timeline.ClipType.effect,
      };

  bool get _canPasteClipboard {
    final clipboard = _clipClipboard;
    if (clipboard == null) return false;
    final target =
        _selectedTrack ??
        _tracks.where((track) => track.id == clipboard.trackId).firstOrNull;
    return target != null &&
        !target.isLocked &&
        _trackAcceptsClip(clipboard, target);
  }

  Future<void> _pasteClip(
    timeline.Clip source, {
    int? startUs,
    String? targetTrackId,
  }) async {
    final repository = widget.projectService.timelineRepository;
    final requestedTrackId =
        targetTrackId ?? _selectedTrack?.id ?? source.trackId;
    final track = _tracks
        .where((item) => item.id == requestedTrackId)
        .firstOrNull;
    if (repository == null || track == null) {
      _showActionMessage('Choose a track for this clip.');
      return;
    }
    if (!_trackAcceptsClip(source, track)) {
      _showActionMessage('Choose a track that supports this clip type.');
      return;
    }
    if (track.isLocked) {
      _showActionMessage('Unlock the clip track before editing it.');
      return;
    }
    final before = _captureTimelineSnapshot();
    final destinationStartUs = (startUs ?? (_playback?.playheadUs ?? 0))
        .clamp(0, 1 << 62)
        .toInt();
    final pasted = source.copyWith(
      id: '${source.id}_copy_${DateTime.now().microsecondsSinceEpoch}',
      trackId: track.id,
      timelineStartUs: destinationStartUs,
    );
    final durationUs = pasted.timelineDurationUs;
    final updatedById = <String, timeline.Clip>{};
    final addedClips = <timeline.Clip>[];
    final tailEffects = <String, String>{};
    for (final existing in _clips.where((item) => item.trackId == track.id)) {
      if (existing.timelineStartUs >= destinationStartUs) {
        updatedById[existing.id] = existing.copyWith(
          timelineStartUs: existing.timelineStartUs + durationUs,
        );
      } else if (existing.timelineEndUs > destinationStartUs) {
        final splitSourceUs = existing
            .sourcePositionUs(destinationStartUs)
            .clamp(existing.sourceInUs + 1, existing.sourceOutUs - 1)
            .toInt();
        updatedById[existing.id] = existing.copyWith(
          sourceOutUs: splitSourceUs,
        );
        final tail = existing.copyWith(
          id: '${existing.id}_tail_${DateTime.now().microsecondsSinceEpoch}',
          timelineStartUs: destinationStartUs + durationUs,
          sourceInUs: splitSourceUs,
        );
        addedClips.add(tail);
        final effect = _effectsByClip[existing.id];
        if (effect != null) tailEffects[tail.id] = effect;
      }
    }
    final updatedRippleClips = updatedById.values.toList();
    final effect = source.id == _clipClipboard?.id
        ? _clipboardEffect
        : _effectsByClip[source.id];
    try {
      await repository.insertClipWithRipple(
        insertedClip: pasted,
        updatedClips: updatedRippleClips,
        addedClips: addedClips,
      );
      final pastedTrack = _tracks
          .where((item) => item.id == pasted.trackId)
          .firstOrNull;
      if (pastedTrack != null && effect != null) {
        await repository.saveClipEffect(
          clipId: pasted.id,
          effectTrackId: pastedTrack.id,
          preset: effect,
        );
      }
      for (final entry in tailEffects.entries) {
        final tail = addedClips
            .where((clip) => clip.id == entry.key)
            .firstOrNull;
        if (tail != null) {
          await repository.saveClipEffect(
            clipId: entry.key,
            effectTrackId: tail.trackId,
            preset: entry.value,
          );
        }
      }
      final updatedClips = [
        for (final item in _clips) updatedById[item.id] ?? item,
        pasted,
        ...addedClips,
      ];
      final timelineDurationUs = updatedClips.fold<int>(
        0,
        (end, item) => item.timelineEndUs > end ? item.timelineEndUs : end,
      );
      final updatedSequence = _sequence!.copyWith(
        durationUs: timelineDurationUs,
      );
      await repository.saveDuration(updatedSequence.id, timelineDurationUs);
      if (!mounted) return;
      setState(() {
        _clips = updatedClips;
        _sequence = updatedSequence;
        _selectedClip = pasted;
        _selectedTrack = track;
        final nextEffects = Map<String, String>.from(_effectsByClip);
        if (effect != null) {
          nextEffects[pasted.id] = effect;
        }
        nextEffects.addAll(tailEffects);
        _effectsByClip = nextEffects;
      });
      _recordUndo(before);
      _playback?.updateClips(updatedClips);
      _playback?.updateSequence(updatedSequence);
      await _seek(destinationStartUs);
    } catch (error) {
      _showActionMessage('Could not paste clip: $error');
    }
  }

  Future<void> _splitClip(timeline.Clip clip) async {
    final repository = widget.projectService.timelineRepository;
    final track = _tracks.where((item) => item.id == clip.trackId).firstOrNull;
    if (track?.isLocked ?? false) {
      _showActionMessage('Unlock the clip track before editing it.');
      return;
    }
    final playheadUs = _playback?.playheadUs ?? 0;
    if (repository == null ||
        playheadUs <= clip.timelineStartUs ||
        playheadUs >= clip.timelineEndUs) {
      _showActionMessage('Move the playhead inside the clip to split it.');
      return;
    }
    final splitSourceUs = clip
        .sourcePositionUs(playheadUs)
        .clamp(clip.sourceInUs + 1, clip.sourceOutUs - 1)
        .toInt();
    final before = _captureTimelineSnapshot();
    final firstHalf = clip.copyWith(sourceOutUs: splitSourceUs);
    final secondHalf = clip.copyWith(
      id: '${clip.id}_split_${DateTime.now().microsecondsSinceEpoch}',
      timelineStartUs: playheadUs,
      sourceInUs: splitSourceUs,
    );
    try {
      await repository.splitClip(firstHalf, secondHalf);
      final effect = _effectsByClip[clip.id];
      if (effect != null) {
        await repository.saveClipEffect(
          clipId: secondHalf.id,
          effectTrackId: secondHalf.trackId,
          preset: effect,
        );
      }
      final updatedClips = [
        for (final item in _clips)
          if (item.id == clip.id) firstHalf else item,
        secondHalf,
      ];
      final durationUs = updatedClips.fold<int>(
        0,
        (end, item) => item.timelineEndUs > end ? item.timelineEndUs : end,
      );
      final updatedSequence = _sequence!.copyWith(durationUs: durationUs);
      await repository.saveDuration(updatedSequence.id, durationUs);
      _recordUndo(before);
      if (!mounted) return;
      setState(() {
        _clips = updatedClips;
        _sequence = updatedSequence;
        _selectedClip = secondHalf;
        if (effect != null) {
          _effectsByClip = {..._effectsByClip, secondHalf.id: effect};
        }
      });
      _playback?.updateClips(updatedClips);
      _playback?.updateSequence(updatedSequence);
    } catch (error) {
      _showActionMessage('Could not split clip: $error');
    }
  }

  Future<void> _deleteClip(timeline.Clip clip) async {
    final repository = widget.projectService.timelineRepository;
    if (repository == null) return;
    final track = _tracks.where((item) => item.id == clip.trackId).firstOrNull;
    if (track?.isLocked ?? false) {
      _showActionMessage('Unlock the clip track before editing it.');
      return;
    }
    final before = _captureTimelineSnapshot();
    try {
      await repository.deleteClip(clip.id);
      final updatedClips = _clips.where((item) => item.id != clip.id).toList();
      final durationUs = updatedClips.fold<int>(
        0,
        (end, item) => item.timelineEndUs > end ? item.timelineEndUs : end,
      );
      final updatedSequence = _sequence!.copyWith(durationUs: durationUs);
      await repository.saveDuration(updatedSequence.id, durationUs);
      _recordUndo(before);
      if (!mounted) return;
      setState(() {
        _clips = updatedClips;
        _sequence = updatedSequence;
        _selectedClip = null;
        _effectsByClip = Map.from(_effectsByClip)..remove(clip.id);
      });
      _playback?.updateClips(updatedClips);
      _playback?.updateSequence(updatedSequence);
      _showActionMessage('Clip deleted.');
    } catch (error) {
      _showActionMessage('Could not delete clip: $error');
    }
  }

  Future<void> _editClipSlider(timeline.Clip clip, _ClipAction property) async {
    final settings = switch (property) {
      _ClipAction.volume => (
        title: 'Volume',
        min: 0.0,
        max: 1.0,
        value: clip.volume,
      ),
      _ClipAction.speed => (
        title: 'Speed',
        min: 0.25,
        max: 4.0,
        value: clip.speed,
      ),
      _ClipAction.crop => (
        title: 'Crop / zoom',
        min: 1.0,
        max: 3.0,
        value: clip.cropScale,
      ),
      _ClipAction.opacity => (
        title: 'Opacity',
        min: 0.0,
        max: 1.0,
        value: clip.opacity,
      ),
      _ => throw ArgumentError.value(property, 'property'),
    };
    var value = settings.value.clamp(settings.min, settings.max).toDouble();
    final result = await showDialog<double>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(settings.title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Slider(
                value: value,
                min: settings.min,
                max: settings.max,
                onChanged: (next) => setDialogState(() => value = next),
              ),
              Text(_formatAdjustment(property, value)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, value),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    if (result == null) return;
    final updated = switch (property) {
      _ClipAction.volume => clip.copyWith(volume: result),
      _ClipAction.speed => clip.copyWith(speed: result),
      _ClipAction.crop => clip.copyWith(cropScale: result),
      _ClipAction.opacity => clip.copyWith(opacity: result),
      _ => clip,
    };
    await _updateClipSettings(updated);
  }

  String _formatAdjustment(_ClipAction property, double value) =>
      switch (property) {
        _ClipAction.volume => '${(value * 100).round()}%',
        _ClipAction.speed => '${value.toStringAsFixed(2)}×',
        _ClipAction.crop => '${value.toStringAsFixed(1)}×',
        _ClipAction.opacity => '${(value * 100).round()}%',
        _ => value.toStringAsFixed(0),
      };

  Future<void> _editClipRotation(timeline.Clip clip) async {
    final degrees = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final value in [0, 90, 180, 270])
              ListTile(
                title: Text('$value°'),
                trailing: clip.rotationDegrees == value
                    ? const Icon(Icons.check, color: AppColors.primary)
                    : null,
                onTap: () => Navigator.pop(context, value),
              ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
    if (degrees == null) return;
    await _updateClipSettings(clip.copyWith(rotationDegrees: degrees));
  }

  Future<void> _updateClipSettings(timeline.Clip updated) async {
    final repository = widget.projectService.timelineRepository;
    final track = _tracks
        .where((item) => item.id == updated.trackId)
        .firstOrNull;
    if (repository == null || track == null || track.isLocked) {
      _showActionMessage('Unlock the clip track before editing it.');
      return;
    }
    final before = _captureTimelineSnapshot();
    final original = _clips.where((item) => item.id == updated.id).firstOrNull;
    if (original == null) return;
    final orderedClips =
        _clips
            .where((item) => item.trackId == track.id && item.id != updated.id)
            .toList()
          ..sort((a, b) => a.timelineStartUs.compareTo(b.timelineStartUs));
    final shiftedById = <String, timeline.Clip>{};
    var cursorUs = updated.timelineEndUs;
    for (final item in orderedClips) {
      if (item.timelineStartUs < updated.timelineStartUs) {
        if (item.timelineEndUs > updated.timelineStartUs) {
          _showActionMessage('The clip overlaps existing media on its track.');
          return;
        }
        continue;
      }
      if (item.timelineStartUs < cursorUs) {
        final shifted = item.copyWith(timelineStartUs: cursorUs);
        shiftedById[item.id] = shifted;
        cursorUs = shifted.timelineEndUs;
      } else {
        cursorUs = item.timelineEndUs;
      }
    }
    final shiftedClips = shiftedById.values.toList();
    final updatedClips = [
      for (final item in _clips)
        shiftedById[item.id] ?? (item.id == updated.id ? updated : item),
    ];
    final durationUs = updatedClips.fold<int>(
      0,
      (end, item) => item.timelineEndUs > end ? item.timelineEndUs : end,
    );
    final updatedSequence = _sequence!.copyWith(durationUs: durationUs);
    final playback = _playback;
    if (!mounted) return;
    setState(() {
      _clips = updatedClips;
      _sequence = updatedSequence;
      _selectedClip = updated;
    });
    playback?.updateClips(updatedClips);
    playback?.updateSequence(updatedSequence);
    if (playback != null) {
      unawaited(playback.applyClipPlaybackSettings(updated));
    }
    try {
      await repository.saveClipMovesAndDuration(
        clip: updated,
        shiftedClips: shiftedClips,
        sequenceId: updatedSequence.id,
        durationUs: durationUs,
      );
      _recordUndo(before);
    } catch (error) {
      if (before != null && mounted) {
        setState(() {
          _clips = before.clips;
          _sequence = before.sequence;
          _selectedClip = original;
        });
        playback?.updateClips(before.clips);
        playback?.updateSequence(before.sequence);
        if (playback != null) {
          await playback.applyClipPlaybackSettings(original);
          await playback.seek(before.playheadUs, loadOnly: true);
        }
      }
      _showActionMessage('Could not apply clip changes: $error');
    }
  }

  void _previewAndQueueEffectSave(
    timeline.Clip clip,
    List<CineRokEffectInstance> effects,
  ) {
    final track = _tracks.where((item) => item.id == clip.trackId).firstOrNull;
    if (track == null) return;
    final preset = effects.isEmpty
        ? 'none'
        : CineRokEffectStack.encode(effects);
    setState(() {
      _previewEffectsByClip[clip.id] = preset;
      final next = Map<String, String>.from(_effectsByClip);
      if (effects.isEmpty) {
        next.remove(clip.id);
      } else {
        next[clip.id] = preset;
      }
      _effectsByClip = next;
    });
    _pendingEffectSave = _PendingEffectSave(
      clipId: clip.id,
      trackId: track.id,
      preset: preset,
    );
    _effectAutosaveFailed = false;
    _effectAutosaveTimer?.cancel();
    _effectAutosaveTimer = Timer(
      const Duration(milliseconds: 180),
      () => unawaited(_flushEffectAutosave()),
    );
  }

  Future<bool> _flushEffectAutosave() async {
    _effectAutosaveTimer?.cancel();
    _effectAutosaveTimer = null;
    final pending = _pendingEffectSave;
    _pendingEffectSave = null;
    if (pending == null) {
      try {
        await _effectAutosaveQueue;
        return !_effectAutosaveFailed;
      } catch (_) {
        return false;
      }
    }
    final repository = widget.projectService.timelineRepository;
    if (repository == null) return false;
    final write = _effectAutosaveQueue
        .catchError((Object _) {})
        .then(
          (_) => repository.saveClipEffect(
            clipId: pending.clipId,
            effectTrackId: pending.trackId,
            preset: pending.preset,
          ),
        );
    _effectAutosaveQueue = write.catchError((Object _) {});
    try {
      await write;
      _effectAutosaveFailed = false;
      return true;
    } catch (_) {
      _effectAutosaveFailed = true;
      if (mounted) {
        _showActionMessage('Could not save the effect adjustment. Try again.');
      }
      return false;
    }
  }

  bool _effectStateChanged(_TimelineSnapshot? before) {
    if (before == null) return false;
    if (before.effectsByClip.length != _effectsByClip.length) return true;
    for (final entry in _effectsByClip.entries) {
      if (before.effectsByClip[entry.key] != entry.value) return true;
    }
    return false;
  }

  void _openEffectEditor(_EffectEditorSession session) {
    if (!mounted || _effectEditorSession != null) return;
    setState(() => _effectEditorSession = session);
  }

  Future<void> _closeEffectEditor() async {
    final session = _effectEditorSession;
    if (session == null || _closingEffectEditor) return;
    _closingEffectEditor = true;
    try {
      await session.onClose();
    } finally {
      _closingEffectEditor = false;
      if (mounted && identical(_effectEditorSession, session)) {
        setState(() => _effectEditorSession = null);
      }
    }
  }

  Future<void> _chooseClipEffect(
    timeline.Clip clip, {
    Map<String, Object?>? selectionMask,
  }) async {
    final before = _captureTimelineSnapshot();
    if (!clip.containsTimelinePosition(_playback?.playheadUs ?? 0)) {
      await _seek(clip.timelineStartUs);
      if (!mounted) return;
    }
    final initialEffects = [
      ...CineRokEffectStack.decode(_effectsByClip[clip.id]),
    ];
    if (selectionMask != null) {
      var maskIndex = initialEffects.lastIndexWhere(
        (effect) => effect.effectId == 'FX008',
      );
      if (maskIndex < 0) {
        initialEffects.add(
          CineRokEffectInstance.create(
            CineRokEffectRegistry.echoMotionTrails,
            initialEffects.length,
          ),
        );
        maskIndex = initialEffects.length - 1;
      }
      if (maskIndex > 0) {
        final maskEffect = initialEffects.removeAt(maskIndex);
        initialEffects.insert(0, maskEffect);
        for (var index = 0; index < initialEffects.length; index++) {
          initialEffects[index] = initialEffects[index].copyWith(
            position: index,
          );
        }
        maskIndex = 0;
      }
      initialEffects[maskIndex] = initialEffects[maskIndex].copyWith(
        algorithmVersion:
            CineRokEffectRegistry.echoMotionTrails.algorithmVersion,
        mask: selectionMask,
      );
    }
    _openEffectEditor(
      _EffectEditorSession(
        initialEffects: initialEffects,
        maskKeyframeTimeUs: () =>
            (_playback?.playheadUs ?? clip.timelineStartUs) -
            clip.timelineStartUs,
        onPreviewChanged: (effects) {
          if (mounted) _previewAndQueueEffectSave(clip, effects);
        },
        onClose: () async {
          final saved = await _flushEffectAutosave();
          if (!saved && before != null && mounted) {
            await _restoreTimelineSnapshot(before);
          } else if (_effectStateChanged(before)) {
            _recordUndo(before);
          }
          if (mounted) setState(() => _previewEffectsByClip.remove(clip.id));
        },
      ),
    );
    if (selectionMask != null) {
      _previewAndQueueEffectSave(clip, initialEffects);
    }
  }

  Future<void> _addEffectFromTrack(Track track, int timelineUs) async {
    final repository = widget.projectService.timelineRepository;
    final sequence = _sequence;
    if (repository == null ||
        sequence == null ||
        track.type != TrackType.effects ||
        track.isLocked) {
      _showActionMessage('Unlock the effects track before adding an effect.');
      return;
    }
    final trackClips = _clips
        .where((clip) => clip.trackId == track.id)
        .toList();
    final previewClip = _playback?.clipAt(timelineUs);
    if (previewClip == null) {
      _showActionMessage('Place the playhead over a video or photo first.');
      return;
    }
    const minimumEffectDurationUs = 100000;
    const defaultEffectDurationUs = 600000;
    if (previewClip.timelineDurationUs < minimumEffectDurationUs) {
      _showActionMessage('This video clip is too short for an effect.');
      return;
    }
    final effectStartUs = timelineUs
        .clamp(
          previewClip.timelineStartUs,
          previewClip.timelineEndUs - minimumEffectDurationUs,
        )
        .toInt();
    final remainingVideoUs = previewClip.timelineEndUs - effectStartUs;
    if (remainingVideoUs < minimumEffectDurationUs) {
      _showActionMessage('This video clip is too short for an effect.');
      return;
    }
    final nextEffectStartUs = trackClips
        .where((clip) => clip.timelineStartUs >= effectStartUs)
        .fold<int>(
          _sequence!.durationUs,
          (start, clip) =>
              clip.timelineStartUs < start ? clip.timelineStartUs : start,
        );
    final availableTrackUs = nextEffectStartUs - effectStartUs;
    final effectDurationUs = math
        .min(
          defaultEffectDurationUs,
          math.min(remainingVideoUs, availableTrackUs),
        )
        .toInt();
    if (effectDurationUs < minimumEffectDurationUs) {
      _showActionMessage('Choose an open space on the effects track.');
      return;
    }
    final before = _captureTimelineSnapshot();
    await _seek(timelineUs);
    if (!mounted) return;
    final previewClipId = previewClip.id;
    final effectClip = timeline.Clip(
      id: '${sequence.id}_effect_${DateTime.now().microsecondsSinceEpoch}',
      trackId: track.id,
      mediaAssetId: null,
      type: timeline.ClipType.effect,
      name: 'Effect',
      timelineStartUs: effectStartUs,
      sourceInUs: 0,
      sourceOutUs: effectDurationUs,
    );
    if (!_timelineEngine.canMoveClip(
      clip: effectClip,
      destinationTrack: track,
      newStartUs: effectStartUs,
      trackClips: trackClips,
    )) {
      _showActionMessage(
        'This effect overlaps another FX clip. Edit that clip or add an FX track.',
      );
      return;
    }
    final updatedClips = [..._clips, effectClip];
    final durationUs = updatedClips.fold<int>(
      0,
      (end, clip) => clip.timelineEndUs > end ? clip.timelineEndUs : end,
    );
    final updatedSequence = sequence.copyWith(durationUs: durationUs);
    var effectClipSaved = false;
    var savingEffects = false;
    var isSheetOpen = true;
    List<CineRokEffectInstance> latestEffects = const [];
    String? persistedPreset;
    Timer? saveTimer;
    Future<void> saveQueue = Future<void>.value();

    Future<void> saveEffectsNow() async {
      saveTimer?.cancel();
      if (savingEffects) return;
      savingEffects = true;
      final effects = latestEffects;
      if (effects.isEmpty) {
        savingEffects = false;
        return;
      }
      final preset = CineRokEffectStack.encode(effects);
      final write = saveQueue.catchError((Object _) {}).then((_) async {
        if (!effectClipSaved) {
          final clipForState = effectClip.copyWith(
            name: effects.length == 1
                ? effects.first.definition?.name ?? 'Effect'
                : 'Effects (${effects.length})',
          );
          await repository.insertEffectClip(
            clip: clipForState,
            preset: preset,
            sequenceId: sequence.id,
            durationUs: durationUs,
          );
          effectClipSaved = true;
          if (mounted) {
            setState(() {
              _clips = [..._clips, clipForState];
              _sequence = updatedSequence;
              _selectedClip = clipForState;
              _selectedTrack = track;
              _effectsByClip = {..._effectsByClip, effectClip.id: preset};
              _previewEffectsByClip.remove(previewClipId);
            });
            _playback?.updateClips(_clips);
            _playback?.updateSequence(updatedSequence);
          }
        } else {
          await repository.saveClipEffect(
            clipId: effectClip.id,
            effectTrackId: track.id,
            preset: preset,
          );
          if (mounted) {
            setState(() {
              _effectsByClip = {..._effectsByClip, effectClip.id: preset};
              _previewEffectsByClip.remove(effectClip.id);
            });
          }
        }
        persistedPreset = preset;
      });
      saveQueue = write.catchError((Object _) {});
      try {
        await write;
      } catch (_) {
        if (mounted) {
          setState(() {
            if (effectClipSaved) {
              _previewEffectsByClip.remove(effectClip.id);
            } else {
              _previewEffectsByClip.remove(previewClipId);
            }
          });
          _showActionMessage(
            'Could not save the effect adjustment. Try again.',
          );
        }
      } finally {
        savingEffects = false;
        if (isSheetOpen &&
            latestEffects.isNotEmpty &&
            CineRokEffectStack.encode(latestEffects) != preset) {
          saveTimer = Timer(
            const Duration(milliseconds: 180),
            () => unawaited(saveEffectsNow()),
          );
        }
      }
    }

    _openEffectEditor(
      _EffectEditorSession(
        initialEffects: const [],
        maskKeyframeTimeUs: () =>
            (_playback?.playheadUs ?? effectStartUs) - effectStartUs,
        onPreviewChanged: (previewEffects) {
          if (!mounted) return;
          latestEffects = previewEffects;
          final preset = previewEffects.isEmpty
              ? 'none'
              : CineRokEffectStack.encode(previewEffects);
          setState(() {
            if (effectClipSaved) {
              if (previewEffects.isEmpty) {
                _previewEffectsByClip.remove(effectClip.id);
              } else {
                _previewEffectsByClip[effectClip.id] = preset;
              }
            } else {
              final combined = [
                ...CineRokEffectStack.decode(_effectsByClip[previewClipId]),
                ...previewEffects,
              ];
              _previewEffectsByClip[previewClipId] = CineRokEffectStack.encode(
                combined,
              );
            }
          });
          if (previewEffects.isEmpty && !effectClipSaved) return;
          saveTimer?.cancel();
          saveTimer = Timer(
            const Duration(milliseconds: 180),
            () => unawaited(saveEffectsNow()),
          );
        },
        onClose: () async {
          isSheetOpen = false;
          saveTimer?.cancel();
          while (latestEffects.isNotEmpty &&
              CineRokEffectStack.encode(latestEffects) != persistedPreset) {
            final previousPreset = persistedPreset;
            await saveEffectsNow();
            await saveQueue;
            if (persistedPreset == previousPreset) break;
          }
          if (mounted) {
            setState(() => _previewEffectsByClip.remove(previewClipId));
          }
          if (!mounted) return;
          if (effectClipSaved && latestEffects.isNotEmpty) {
            _recordUndo(before);
          } else if (effectClipSaved && before != null) {
            await _restoreTimelineSnapshot(before);
          }
        },
      ),
    );
  }

  Future<TextClipDraft?> _showTextClipEditor({
    String initialText = '',
    TextClipStyle initialStyle = const TextClipStyle(),
    bool isEditing = false,
  }) => showModalBottomSheet<TextClipDraft>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: AppColors.surface,
    builder: (_) => TextClipEditorSheet(
      initialText: initialText,
      initialStyle: initialStyle,
      isEditing: isEditing,
    ),
  );

  Future<void> _addTextToTrack(
    Track track,
    int startUs,
    int availableDurationUs,
  ) async {
    final repository = widget.projectService.timelineRepository;
    final sequence = _sequence;
    if (repository == null || sequence == null || track.isLocked) return;
    final draft = await _showTextClipEditor();
    if (draft == null || !mounted) return;
    final durationUs = math.min(3000000, availableDurationUs).toInt();
    if (durationUs < 100000) {
      _showActionMessage('Make more room on the text track first.');
      return;
    }
    final clip = timeline.Clip(
      id: '${sequence.id}_text_${DateTime.now().microsecondsSinceEpoch}',
      trackId: track.id,
      mediaAssetId: null,
      type: timeline.ClipType.text,
      name: 'Text: ${draft.text.replaceAll('\n', ' ')}',
      timelineStartUs: startUs,
      sourceInUs: 0,
      sourceOutUs: durationUs,
      textContent: draft.text,
      textStyle: draft.style,
    );
    final trackClips = _clips
        .where((item) => item.trackId == track.id)
        .toList();
    if (!_timelineEngine.canMoveClip(
      clip: clip,
      destinationTrack: track,
      newStartUs: startUs,
      trackClips: trackClips,
    )) {
      _showActionMessage('Choose an open space on the text track.');
      return;
    }
    final before = _captureTimelineSnapshot();
    try {
      final updatedClips = [..._clips, clip];
      final duration = updatedClips.fold<int>(
        0,
        (end, item) => item.timelineEndUs > end ? item.timelineEndUs : end,
      );
      final updatedSequence = sequence.copyWith(durationUs: duration);
      await repository.insertClipAndUpdateDuration(
        clip,
        updatedSequence.id,
        duration,
      );
      if (!mounted) return;
      setState(() {
        _clips = updatedClips;
        _sequence = updatedSequence;
        _selectedClip = clip;
        _selectedTrack = track;
      });
      _recordUndo(before);
      _playback?.updateClips(updatedClips);
      _playback?.updateSequence(updatedSequence);
      await _seek(startUs);
    } catch (_) {
      _showActionMessage('Could not add text. Please try again.');
    }
  }

  Future<void> _editTextClip(timeline.Clip clip) async {
    final text = clip.textContent;
    if (text == null) return;
    final draft = await _showTextClipEditor(
      initialText: text,
      initialStyle: clip.textStyle ?? const TextClipStyle(),
      isEditing: true,
    );
    if (draft == null) return;
    await _updateClipSettings(
      clip.copyWith(
        name: 'Text: ${draft.text.replaceAll('\n', ' ')}',
        textContent: draft.text,
        textStyle: draft.style,
      ),
    );
  }

  Future<void> _editTextClipFromTimeline(timeline.Clip clip) async {
    final track = _tracks.where((item) => item.id == clip.trackId).firstOrNull;
    if (track == null || clip.type != timeline.ClipType.text) return;
    if (track.isLocked) {
      _showActionMessage('Unlock the text track before editing it.');
      return;
    }
    if (!mounted) return;
    setState(() {
      _selectedClip = clip;
      _selectedTrack = track;
    });
    try {
      await _editTextClip(clip);
    } catch (_) {
      _showActionMessage('Could not open the text editor. Please try again.');
    }
  }

  Future<void> _capturePreviewFrame() async {
    if (_isCapturingFrame) return;
    final playback = _playback;
    if (playback == null || playback.clipAt(playback.playheadUs) == null) {
      _showActionMessage('There is no visible frame to capture.');
      return;
    }
    final boundary = _previewCaptureKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary || !boundary.hasSize) {
      _showActionMessage('Preview is not ready to capture yet.');
      return;
    }
    if (playback.isBuffering) {
      _showActionMessage('Wait for the preview to finish loading.');
      return;
    }

    _isCapturingFrame = true;
    final resumePlayback = playback.isPlaying;
    File? temporaryFile;
    ui.Image? image;
    try {
      if (resumePlayback) await playback.pause();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted) return;
      final pixelRatio = MediaQuery.devicePixelRatioOf(context)
          .clamp(2.0, 3.0)
          .toDouble();
      image = await boundary.toImage(pixelRatio: pixelRatio);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) throw StateError('Could not encode preview frame.');

      final temporaryDirectory = await getTemporaryDirectory();
      final timestamp = DateTime.now().microsecondsSinceEpoch;
      temporaryFile = File(
        path.join(temporaryDirectory.path, 'cinerok_frame_$timestamp.png'),
      );
      await temporaryFile.writeAsBytes(
        byteData.buffer.asUint8List(
          byteData.offsetInBytes,
          byteData.lengthInBytes,
        ),
      );

      final project = await widget.projectService.getProject(widget.project.id);
      if (project == null) throw StateError('Project is unavailable.');
      final added = await widget.projectService.addMediaToProject(project, [
        SelectedMedia(
          sourcePath: temporaryFile.path,
          name: 'Frame_${timestamp ~/ 1000}.png',
          type: MediaType.image,
        ),
      ]);
      if (!mounted) return;
      setState(() => _mediaAssets = [..._mediaAssets, ...added]);
      _playback?.updateMedia(_mediaAssets);
      _showActionMessage('Frame saved to project media.');
    } catch (_) {
      _showActionMessage('Could not capture frame. Please try again.');
    } finally {
      image?.dispose();
      if (temporaryFile != null && await temporaryFile.exists()) {
        try {
          await temporaryFile.delete();
        } on FileSystemException {
          // A temporary capture can be cleaned up by the operating system.
        }
      }
      _isCapturingFrame = false;
      if (resumePlayback && mounted && !playback.isPlaying) {
        try {
          await playback.play();
        } catch (_) {
          _showActionMessage('Could not resume playback.');
        }
      }
    }
  }

  void _showActionMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _addTrack(TrackType type) async {
    final repository = widget.projectService.timelineRepository;
    if (repository == null || _sequence == null) return;
    final before = _captureTimelineSnapshot();
    final track = await repository.addTrack(_sequence!, type);
    final refreshed = await repository.load(widget.project.id);
    if (!mounted) return;
    final updatedTracks = refreshed?.tracks ?? [..._tracks, track];
    setState(() {
      _tracks = updatedTracks;
      _selectedTrack =
          updatedTracks.where((item) => item.id == track.id).firstOrNull ??
          track;
    });
    await _playback?.updateTracks(updatedTracks);
    _recordUndo(before);
  }

  Future<void> _addMediaToTrack(Track track, int startUs) async {
    if (track.isLocked ||
        (track.type != TrackType.video && track.type != TrackType.audio)) {
      return;
    }
    final compatibleMedia = _mediaAssets.where((asset) {
      return track.type == TrackType.video
          ? asset.type == MediaType.video || asset.type == MediaType.image
          : asset.type == MediaType.audio;
    }).toList();
    final choice = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.58,
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                  child: Text(
                    'Add to ${track.name}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (track.type == TrackType.audio) ...[
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: const Icon(
                      Icons.library_music_outlined,
                      color: AppColors.primary,
                    ),
                    title: const Text('Choose audio'),
                    subtitle: const Text('Select an audio file on your phone'),
                    onTap: () => Navigator.pop(
                      sheetContext,
                      _TrackMediaChoice.audioLibrary,
                    ),
                  ),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: const Icon(
                      Icons.mic_none,
                      color: AppColors.primary,
                    ),
                    title: const Text('Record voice'),
                    subtitle: const Text('Record a voice note in CineRok'),
                    onTap: () => Navigator.pop(
                      sheetContext,
                      _TrackMediaChoice.recordVoice,
                    ),
                  ),
                ] else ...[
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: const Icon(
                      Icons.photo_library_outlined,
                      color: AppColors.primary,
                    ),
                    title: const Text('Gallery'),
                    subtitle: const Text('Choose a photo or video'),
                    onTap: () =>
                        Navigator.pop(sheetContext, _TrackMediaChoice.gallery),
                  ),
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                    leading: const Icon(
                      Icons.photo_camera_outlined,
                      color: AppColors.primary,
                    ),
                    title: const Text('Camera'),
                    subtitle: const Text('Take a photo or record a video'),
                    onTap: () =>
                        Navigator.pop(sheetContext, _TrackMediaChoice.camera),
                  ),
                ],
                if (compatibleMedia.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.fromLTRB(4, 10, 4, 4),
                    child: Text(
                      'In this project',
                      style: TextStyle(
                        color: AppColors.secondaryText,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: compatibleMedia.length,
                      itemBuilder: (context, index) {
                        final asset = compatibleMedia[index];
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                          ),
                          leading: Icon(
                            asset.type == MediaType.audio
                                ? Icons.audiotrack
                                : asset.type == MediaType.image
                                ? Icons.image_outlined
                                : Icons.movie_outlined,
                            color: AppColors.primary,
                          ),
                          title: Text(
                            asset.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => Navigator.pop(sheetContext, asset),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;

    late MediaAsset asset;
    SelectedMedia? selectedMedia;
    try {
      if (choice is MediaAsset) {
        asset = choice;
      } else {
        final sourceChoice = choice as _TrackMediaChoice;
        selectedMedia = switch (sourceChoice) {
          _TrackMediaChoice.gallery =>
            await widget.mediaSelector.pickGalleryMedia(),
          _TrackMediaChoice.audioLibrary =>
            await widget.mediaSelector.pickAudioMedia(),
          _TrackMediaChoice.camera => await _captureTrackMedia(),
          _TrackMediaChoice.recordVoice => await _recordVoiceForTrack(),
        };
        if (!mounted || selectedMedia == null) return;
        if (!_mediaMatchesTrack(selectedMedia.type, track.type)) {
          _showActionMessage(
            track.type == TrackType.audio
                ? 'Choose an audio file for this track.'
                : 'Choose a photo or video for this track.',
          );
          return;
        }
        final currentProject = Project(
          id: widget.project.id,
          name: widget.project.name,
          createdAt: widget.project.createdAt,
          updatedAt: widget.project.updatedAt,
          media: _mediaAssets,
          durationMs: widget.project.durationMs,
          thumbnailPath: widget.project.thumbnailPath,
          aspectRatio: _aspectRatio,
          playheadUs: _playback?.playheadUs ?? widget.project.playheadUs,
        );
        final added = await widget.projectService.addMediaToProject(
          currentProject,
          [selectedMedia],
        );
        if (added.isEmpty || !mounted) return;
        setState(() => _mediaAssets = [..._mediaAssets, ...added]);
        _playback?.updateMedia(_mediaAssets);
        asset = added.first;
      }
      await _insertMediaClip(asset, track, startUs);
    } on FormatException catch (error) {
      _showActionMessage(error.message);
    } on ArgumentError {
      _showActionMessage(
        track.type == TrackType.audio
            ? 'Choose a supported audio file: MP3, M4A, AAC, WAV, FLAC, OGG, or AIFF.'
            : 'Choose a supported photo or video from your gallery.',
      );
    } catch (_) {
      _showActionMessage('Media could not be added. Please try again.');
    } finally {
      if (selectedMedia != null) {
        await widget.mediaSelector.cleanupTemporaryMedia(selectedMedia);
      }
    }
  }

  Future<SelectedMedia?> _captureTrackMedia() async {
    final capture = await showModalBottomSheet<_CameraCaptureChoice>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Take photo'),
                onTap: () =>
                    Navigator.pop(sheetContext, _CameraCaptureChoice.photo),
              ),
              ListTile(
                leading: const Icon(Icons.videocam_outlined),
                title: const Text('Record video'),
                onTap: () =>
                    Navigator.pop(sheetContext, _CameraCaptureChoice.video),
              ),
            ],
          ),
        ),
      ),
    );
    if (capture == null || !mounted) return null;
    return capture == _CameraCaptureChoice.photo
        ? widget.mediaSelector.capturePhoto()
        : widget.mediaSelector.recordVideo();
  }

  Future<SelectedMedia?> _recordVoiceForTrack() =>
      showModalBottomSheet<SelectedMedia>(
        context: context,
        isScrollControlled: true,
        backgroundColor: AppColors.surface,
        showDragHandle: true,
        builder: (_) => const VoiceRecorderSheet(),
      );

  Future<void> _insertMediaClip(
    MediaAsset asset,
    Track track,
    int startUs,
  ) async {
    final repository = widget.projectService.timelineRepository;
    if (repository == null || _sequence == null) return;
    final clipType = switch (asset.type) {
      MediaType.video => timeline.ClipType.video,
      MediaType.image => timeline.ClipType.image,
      MediaType.audio => timeline.ClipType.audio,
    };
    final compatible = _mediaMatchesTrack(asset.type, track.type);
    if (!compatible) return;
    final durationUs = asset.type == MediaType.image
        ? 3000000
        : (asset.durationMs ?? 0) * 1000;
    if (durationUs <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This media could not be read.')),
      );
      return;
    }

    final before = _captureTimelineSnapshot();
    final insertAtUs = startUs.clamp(0, 1 << 62).toInt();
    final shiftedClips = _clips
        .where(
          (clip) =>
              clip.trackId == track.id && clip.timelineStartUs >= insertAtUs,
        )
        .map(
          (clip) =>
              clip.copyWith(timelineStartUs: clip.timelineStartUs + durationUs),
        )
        .toList();
    final inserted = timeline.Clip(
      id: '${asset.id}_clip_${DateTime.now().microsecondsSinceEpoch}',
      trackId: track.id,
      mediaAssetId: asset.id,
      type: clipType,
      name: asset.name,
      timelineStartUs: insertAtUs,
      sourceInUs: 0,
      sourceOutUs: durationUs,
    );
    await repository.insertClipAndShift(inserted, shiftedClips);
    final shiftedById = {for (final clip in shiftedClips) clip.id: clip};
    final updatedClips = [
      for (final clip in _clips) shiftedById[clip.id] ?? clip,
      inserted,
    ];
    final duration = updatedClips.fold<int>(
      0,
      (end, clip) => clip.timelineEndUs > end ? clip.timelineEndUs : end,
    );
    final updatedSequence = _sequence!.copyWith(durationUs: duration);
    await repository.saveDuration(updatedSequence.id, duration);
    _recordUndo(before);
    if (!mounted) return;
    setState(() {
      _clips = updatedClips;
      _sequence = updatedSequence;
      _selectedClip = inserted;
      _selectedTrack = track;
    });
    _playback?.updateClips(updatedClips);
    _playback?.updateSequence(updatedSequence);
    await _playback?.seek(insertAtUs);
  }

  bool _mediaMatchesTrack(MediaType mediaType, TrackType trackType) =>
      trackType == TrackType.video
      ? mediaType == MediaType.video || mediaType == MediaType.image
      : trackType == TrackType.audio && mediaType == MediaType.audio;

  Future<void> _toggleTrackLock(Track track) async {
    final before = _captureTimelineSnapshot();
    final updated = track.copyWith(isLocked: !track.isLocked);
    await widget.projectService.timelineRepository?.updateTrackLock(
      track,
      updated.isLocked,
    );
    if (!mounted) return;
    setState(() {
      _tracks = [
        for (final item in _tracks)
          if (item.id == track.id) updated else item,
      ];
      _selectedTrack = updated;
    });
    _recordUndo(before);
  }

  Future<void> _toggleTrackMute(Track track) async {
    if (track.type != TrackType.audio) return;
    final before = _captureTimelineSnapshot();
    final updated = track.copyWith(isMuted: !track.isMuted);
    await widget.projectService.timelineRepository?.updateTrackMute(
      track,
      updated.isMuted,
    );
    final updatedTracks = [
      for (final item in _tracks)
        if (item.id == track.id) updated else item,
    ];
    await _playback?.updateTracks(updatedTracks);
    if (!mounted) return;
    setState(() {
      _tracks = updatedTracks;
      _selectedTrack = updated;
    });
    _recordUndo(before);
  }

  Future<void> _toggleTrackVisibility(Track track) async {
    if (track.type != TrackType.video) return;
    final before = _captureTimelineSnapshot();
    final updated = track.copyWith(isVisible: !track.isVisible);
    await widget.projectService.timelineRepository?.updateTrackVisibility(
      track,
      updated.isVisible,
    );
    final updatedTracks = [
      for (final item in _tracks)
        if (item.id == track.id) updated else item,
    ];
    await _playback?.updateTracks(updatedTracks);
    if (!mounted) return;
    setState(() {
      _tracks = updatedTracks;
      _selectedTrack = updated;
    });
    _recordUndo(before);
  }

  Future<void> _showTrackOptions(Track track) async {
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  track.name,
                  style: const TextStyle(
                    color: AppColors.primaryText,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.add, color: AppColors.primary),
                title: Text('Add ${_trackTypeLabel(track.type)} track'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _addTrack(track.type);
                },
              ),
              if (track.type == TrackType.audio)
                ListTile(
                  leading: Icon(
                    track.isMuted ? Icons.volume_up : Icons.volume_off,
                  ),
                  title: Text(track.isMuted ? 'Unmute track' : 'Mute track'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _toggleTrackMute(track);
                  },
                ),
              if (track.type == TrackType.video)
                ListTile(
                  leading: Icon(
                    track.isVisible ? Icons.visibility_off : Icons.visibility,
                  ),
                  title: Text(track.isVisible ? 'Hide track' : 'Show track'),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _toggleTrackVisibility(track);
                  },
                ),
              ListTile(
                leading: Icon(track.isLocked ? Icons.lock_open : Icons.lock),
                title: Text(track.isLocked ? 'Unlock track' : 'Lock track'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _toggleTrackLock(track);
                },
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_outline,
                  color: Colors.redAccent,
                ),
                title: const Text('Delete track'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _deleteTrack(track);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _effectPresetForClip(String? clipId) {
    if (clipId == null) return 'none';
    final stacks = <CineRokEffectInstance>[
      ...CineRokEffectStack.decode(
        _previewEffectsByClip[clipId] ?? _effectsByClip[clipId],
      ),
    ];
    final activeEffectClips =
        _clips.where((effectClip) {
          if (effectClip.type != timeline.ClipType.effect ||
              !effectClip.containsTimelinePosition(
                _playback?.playheadUs ?? 0,
              )) {
            return false;
          }
          final track = _tracks
              .where((item) => item.id == effectClip.trackId)
              .firstOrNull;
          return track?.type == TrackType.effects &&
              track!.isVisible &&
              !track.isMuted;
        }).toList()..sort((a, b) {
          final aOrder =
              _tracks
                  .where((track) => track.id == a.trackId)
                  .firstOrNull
                  ?.order ??
              0;
          final bOrder =
              _tracks
                  .where((track) => track.id == b.trackId)
                  .firstOrNull
                  ?.order ??
              0;
          final trackOrder = aOrder.compareTo(bOrder);
          return trackOrder != 0
              ? trackOrder
              : a.timelineStartUs.compareTo(b.timelineStartUs);
        });
    final previewClip = _clips.where((clip) => clip.id == clipId).firstOrNull;
    for (final effectClip in activeEffectClips) {
      final clipEffects = CineRokEffectStack.decode(
        _previewEffectsByClip[effectClip.id] ?? _effectsByClip[effectClip.id],
      );
      final effectOffsetUs = previewClip == null
          ? 0
          : effectClip.timelineStartUs - previewClip.timelineStartUs;
      stacks.addAll(
        clipEffects.map(
          (effect) => effect.copyWith(runtimeTimeOffsetUs: effectOffsetUs),
        ),
      );
    }
    if (stacks.isEmpty) return 'none';
    return CineRokEffectStack.encode([
      for (var index = 0; index < stacks.length; index++)
        stacks[index].copyWith(position: index),
    ]);
  }

  String _textEffectPresetForClip(String? clipId) => clipId == null
      ? 'none'
      : _previewEffectsByClip[clipId] ?? _effectsByClip[clipId] ?? 'none';

  String _trackTypeLabel(TrackType type) => switch (type) {
    TrackType.video => 'video',
    TrackType.audio => 'audio',
    TrackType.text => 'text',
    TrackType.effects => 'effects',
  };

  Future<void> _exportProject() async {
    if (_sequence == null || _isExporting) return;
    if (!_exportManager.isAvailable) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Video export is not available on this device yet.'),
        ),
      );
      return;
    }
    final previewBytes = await _capturePreviewForExport();
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ExportShareScreen(
          previewBytes: previewBytes,
          durationUs: _sequence!.durationUs,
          aspectRatio: _projectAspectRatio,
          onExport: (profile) async {
            setState(() => _isExporting = true);
            try {
              await _playback?.pause();
              return await _exportManager.exportTimeline(
                clips: _clips,
                tracks: _tracks,
                mediaPaths: {
                  for (final asset in _mediaAssets) asset.id: asset.path,
                },
                clipEffects: _effectsByClip,
                outputWidth: profile.width,
                outputHeight: profile.height,
                frameRate: profile.frameRate,
                videoBitrate: profile.videoBitrate,
              );
            } finally {
              if (mounted) setState(() => _isExporting = false);
            }
          },
          onSaveToGallery: _exportManager.saveToGallery,
          onShare: _exportManager.shareExport,
        ),
      ),
    );
  }

  double get _projectAspectRatio {
    final parts = _aspectRatio.split(':');
    if (parts.length == 2) {
      final width = double.tryParse(parts.first);
      final height = double.tryParse(parts.last);
      if (width != null && height != null && width > 0 && height > 0) {
        return width / height;
      }
    }
    final ratio = _playback?.activeController?.value.aspectRatio;
    return ratio != null && ratio.isFinite && ratio > 0 ? ratio : 16 / 9;
  }

  Future<Uint8List?> _capturePreviewForExport() async {
    final boundary = _previewCaptureKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary || !boundary.hasSize) return null;
    final playback = _playback;
    final resumePlayback = playback?.isPlaying ?? false;
    ui.Image? image;
    try {
      if (resumePlayback) await playback?.pause();
      await WidgetsBinding.instance.endOfFrame;
      image = await boundary.toImage(pixelRatio: 1.5);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) return null;
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
      if (resumePlayback &&
          mounted &&
          playback != null &&
          !playback.isPlaying) {
        try {
          await playback.play();
        } catch (_) {
          // Opening the export page should not depend on resuming playback.
        }
      }
    }
  }

  Future<void> _deleteTrack(Track track) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete track?'),
        content: Text('Delete "${track.name}" and its clips?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final before = _captureTimelineSnapshot();
    await widget.projectService.timelineRepository?.deleteTrack(track);
    if (!mounted) return;
    final remainingClips = _clips
        .where((item) => item.trackId != track.id)
        .toList();
    final remainingEffects = <String, String>{
      for (final entry in _effectsByClip.entries)
        if (remainingClips.any((clip) => clip.id == entry.key))
          entry.key: entry.value,
    };
    final remainingDuration = remainingClips.fold<int>(
      0,
      (end, clip) => clip.timelineEndUs > end ? clip.timelineEndUs : end,
    );
    final updatedSequence = _sequence!.copyWith(durationUs: remainingDuration);
    final remainingTracks = _tracks
        .where((item) => item.id != track.id)
        .toList();
    setState(() {
      _tracks = remainingTracks;
      _clips = remainingClips;
      _effectsByClip = remainingEffects;
      _sequence = updatedSequence;
      if (_selectedTrack?.id == track.id) _selectedTrack = null;
      if (_selectedClip != null && _selectedClip!.trackId == track.id) {
        _selectedClip = null;
      }
    });
    _playback?.updateClips(remainingClips);
    _playback?.updateSequence(updatedSequence);
    await _playback?.updateTracks(remainingTracks);
    await widget.projectService.timelineRepository?.saveDuration(
      updatedSequence.id,
      remainingDuration,
    );
    _recordUndo(before);
  }

  Future<void> _openFullscreen() async {
    final navigator = Navigator.of(context);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    try {
      if (!mounted) return;
      await navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => _FullscreenPreviewPage(
            controller: _playback!,
            aspectRatio: _aspectRatio,
            clips: _clips,
            effectPresetForClip: _effectPresetForClip,
            textEffectPresetForClip: _textEffectPresetForClip,
            previewResolutionDivisor: _previewResolutionDivisor,
            outputFrameRate: _sequence?.frameRate ?? 30,
            media: _mediaAssets,
            thumbnailService: _thumbnailService,
            onMinimize: () => Navigator.of(context).pop(),
          ),
        ),
      );
    } finally {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }
}

class _FullscreenPreviewPage extends StatelessWidget {
  const _FullscreenPreviewPage({
    required this.controller,
    required this.aspectRatio,
    required this.clips,
    required this.media,
    required this.thumbnailService,
    required this.effectPresetForClip,
    required this.textEffectPresetForClip,
    required this.previewResolutionDivisor,
    required this.outputFrameRate,
    required this.onMinimize,
  });

  final CineRokPlaybackController controller;
  final String aspectRatio;
  final List<timeline.Clip> clips;
  final List<MediaAsset> media;
  final ThumbnailService thumbnailService;
  final String Function(String?) effectPresetForClip;
  final String Function(String?) textEffectPresetForClip;
  final int previewResolutionDivisor;
  final double outputFrameRate;
  final VoidCallback onMinimize;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    body: AnimatedBuilder(
      animation: controller,
      builder: (context, _) => Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: VideoPreview(
              controller: controller,
              projectAspectRatio: aspectRatio,
              projectClips: clips,
              media: media,
              thumbnailService: thumbnailService,
              effectPreset: effectPresetForClip(
                controller.clipAt(controller.playheadUs)?.id,
              ),
              effectPresetForClip: textEffectPresetForClip,
              previewResolutionDivisor: previewResolutionDivisor,
              outputFrameRate: outputFrameRate,
            ),
          ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 10,
            right: 12,
            child: _FullscreenIconButton(
              icon: Icons.fullscreen_exit,
              label: 'Minimize preview',
              onPressed: onMinimize,
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: MediaQuery.paddingOf(context).bottom + 8,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 28, 12, 8),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black87],
                ),
              ),
              child: Row(
                children: [
                  _FullscreenIconButton(
                    icon: Icons.skip_previous,
                    label: 'Previous clip',
                    onPressed: controller.previousClip,
                  ),
                  _FullscreenIconButton(
                    icon: controller.isPlaying ? Icons.pause : Icons.play_arrow,
                    label: controller.isPlaying ? 'Pause' : 'Play',
                    onPressed: () => controller.isPlaying
                        ? controller.pause()
                        : controller.play(),
                    color: AppColors.primary,
                  ),
                  _FullscreenIconButton(
                    icon: Icons.skip_next,
                    label: 'Next clip',
                    onPressed: controller.nextClip,
                  ),
                  Expanded(
                    child: Slider(
                      value: controller.playheadUs
                          .clamp(0, controller.sequence.durationUs)
                          .toDouble(),
                      min: 0,
                      max: controller.sequence.durationUs == 0
                          ? 1
                          : controller.sequence.durationUs.toDouble(),
                      activeColor: AppColors.primary,
                      onChanged: (_) {},
                      onChangeEnd: (value) => controller.seek(value.round()),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _FullscreenIconButton extends StatelessWidget {
  const _FullscreenIconButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.color = Colors.white,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    onPressed: onPressed,
    color: color,
    icon: Icon(icon),
  );
}

class _AspectRatioMenu extends StatelessWidget {
  const _AspectRatioMenu({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    const values = ['original', '16:9', '9:16', '1:1', '4:5', '4:3', '21:9'];
    return PopupMenuButton<String>(
      tooltip: 'Aspect ratio',
      onSelected: onChanged,
      itemBuilder: (context) => [
        for (final item in values)
          PopupMenuItem(
            value: item,
            child: Text(item == 'original' ? 'Original' : item),
          ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Center(
          child: Text(
            value == 'original' ? 'Auto' : value,
            style: const TextStyle(
              color: AppColors.primary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewResolutionMenu extends StatelessWidget {
  const _PreviewResolutionMenu({
    required this.divisor,
    required this.onChanged,
  });

  final int divisor;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => PopupMenuButton<int>(
    tooltip: 'Preview quality',
    onSelected: onChanged,
    itemBuilder: (context) => [
      for (final value in const [0, 1, 2, 4, 8, 16])
        PopupMenuItem(value: value, child: Text(_previewQualityLabel(value))),
    ],
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _previewQualityLabel(divisor),
            style: const TextStyle(
              color: AppColors.secondaryText,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Icon(Icons.arrow_drop_down, size: 16),
        ],
      ),
    ),
  );

  static String _previewQualityLabel(int divisor) => switch (divisor) {
    0 => 'Auto',
    1 => 'Full',
    _ => '1/$divisor',
  };
}

class _PlaybackControls extends StatefulWidget {
  const _PlaybackControls({
    required this.playback,
    required this.sequenceDurationUs,
    required this.onPlayPause,
    required this.onPrevious,
    required this.onNext,
    required this.onFullscreen,
    required this.onCaptureFrame,
    required this.previewResolutionDivisor,
    required this.onPreviewResolutionChanged,
    required this.maskEditorController,
  });

  final CineRokPlaybackController playback;
  final int sequenceDurationUs;
  final VoidCallback onPlayPause;
  final Future<void> Function() onPrevious;
  final Future<void> Function() onNext;
  final VoidCallback onFullscreen;
  final Future<void> Function() onCaptureFrame;
  final int previewResolutionDivisor;
  final ValueChanged<int> onPreviewResolutionChanged;
  final EffectMaskEditorController maskEditorController;

  @override
  State<_PlaybackControls> createState() => _PlaybackControlsState();
}

class _PlaybackControlsState extends State<_PlaybackControls> {
  bool _capturing = false;

  @override
  Widget build(BuildContext context) {
    final playback = widget.playback;
    final sequenceDurationUs = widget.sequenceDurationUs;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 52,
          child: Row(
            children: [
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Previous clip',
                onPressed: widget.onPrevious,
                icon: const Icon(Icons.skip_previous, size: 21),
              ),
              IconButton(
                tooltip: playback.isPlaying ? 'Pause' : 'Play',
                onPressed: widget.onPlayPause,
                icon: Icon(
                  playback.isPlaying ? Icons.pause : Icons.play_arrow,
                  color: AppColors.primary,
                  size: 25,
                ),
              ),
              IconButton(
                tooltip: 'Next clip',
                onPressed: widget.onNext,
                icon: const Icon(Icons.skip_next, size: 21),
              ),
              IconButton(
                tooltip: 'Capture frame',
                onPressed: _capturing
                    ? null
                    : () async {
                        setState(() => _capturing = true);
                        try {
                          await widget.onCaptureFrame();
                        } finally {
                          if (mounted) setState(() => _capturing = false);
                        }
                      },
                icon: _capturing
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.photo_camera_outlined, size: 20),
              ),
              Flexible(
                child: Text(
                  '${_formatTime(playback.playheadUs)} / '
                  '${_formatTime(sequenceDurationUs)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.secondaryText,
                    fontSize: 10,
                  ),
                ),
              ),
              _PreviewResolutionMenu(
                divisor: widget.previewResolutionDivisor,
                onChanged: widget.onPreviewResolutionChanged,
              ),
              IconButton(
                tooltip: 'Fullscreen preview',
                onPressed: widget.onFullscreen,
                icon: const Icon(Icons.fullscreen, size: 21),
              ),
            ],
          ),
        ),
        if (widget.maskEditorController.isPaintingSelection)
          SizedBox(
            height: 46,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  const Text(
                    'Size',
                    style: TextStyle(
                      color: AppColors.secondaryText,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 22,
                    height: 22,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.secondaryText.withValues(
                            alpha: 0.55,
                          ),
                        ),
                      ),
                      child: Center(
                        child: Container(
                          width:
                              (widget.maskEditorController.selectionBrushSize *
                                      130)
                                  .clamp(4.0, 16.0)
                                  .toDouble(),
                          height:
                              (widget.maskEditorController.selectionBrushSize *
                                      130)
                                  .clamp(4.0, 16.0)
                                  .toDouble(),
                          decoration: const BoxDecoration(
                            color: AppColors.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Decrease brush size',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed:
                        widget.maskEditorController.selectionBrushSize <= 0.02
                        ? null
                        : () =>
                              widget.maskEditorController.setSelectionBrushSize(
                                widget.maskEditorController.selectionBrushSize -
                                    0.01,
                              ),
                    icon: const Icon(Icons.remove, size: 18),
                  ),
                  Expanded(
                    child: Slider(
                      value: widget.maskEditorController.selectionBrushSize,
                      min: 0.02,
                      max: 0.12,
                      divisions: 10,
                      onChanged:
                          widget.maskEditorController.setSelectionBrushSize,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Increase brush size',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed:
                        widget.maskEditorController.selectionBrushSize >= 0.12
                        ? null
                        : () =>
                              widget.maskEditorController.setSelectionBrushSize(
                                widget.maskEditorController.selectionBrushSize +
                                    0.01,
                              ),
                    icon: const Icon(Icons.add, size: 18),
                  ),
                  Text(
                    '${(widget.maskEditorController.selectionBrushSize * 100).round()}%',
                    style: const TextStyle(
                      color: AppColors.secondaryText,
                      fontSize: 10,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  String _formatTime(int microseconds) {
    final milliseconds = microseconds ~/ 1000;
    final minutes = milliseconds ~/ 60000;
    final seconds = (milliseconds ~/ 1000) % 60;
    final millis = milliseconds % 1000;
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}.'
        '${millis.toString().padLeft(3, '0')}';
  }
}

class _TimelineArea extends StatefulWidget {
  const _TimelineArea({
    required this.sequence,
    required this.tracks,
    required this.clips,
    required this.selectedClip,
    required this.previewClip,
    required this.selectedTrack,
    required this.pixelsPerSecond,
    required this.snappingEnabled,
    required this.playheadUs,
    required this.engine,
    required this.onSeek,
    required this.onSelectClip,
    required this.onEditTextClip,
    required this.onSelectTrack,
    required this.onTrackLongPress,
    required this.onClearSelection,
    required this.onMoveClip,
    required this.onTrimClip,
    required this.mediaAssets,
    required this.onZoomChanged,
    required this.onAddTrack,
    required this.onAddMedia,
    required this.onAddText,
    required this.onAddEffect,
    required this.onClipAction,
    required this.canPaste,
    required this.selectionController,
  });

  final Sequence sequence;
  final List<Track> tracks;
  final List<timeline.Clip> clips;
  final timeline.Clip? selectedClip;
  final timeline.Clip? previewClip;
  final Track? selectedTrack;
  final double pixelsPerSecond;
  final bool snappingEnabled;
  final int playheadUs;
  final TimelineEngine engine;
  final Future<void> Function(int) onSeek;
  final ValueChanged<timeline.Clip> onSelectClip;
  final Future<void> Function(timeline.Clip) onEditTextClip;
  final ValueChanged<Track> onSelectTrack;
  final ValueChanged<Track> onTrackLongPress;
  final VoidCallback onClearSelection;
  final Future<void> Function(timeline.Clip, Track, int) onMoveClip;
  final Future<void> Function(timeline.Clip) onTrimClip;
  final List<MediaAsset> mediaAssets;
  final ValueChanged<double> onZoomChanged;
  final Future<void> Function(TrackType) onAddTrack;
  final Future<void> Function(Track, int) onAddMedia;
  final Future<void> Function(Track, int, int) onAddText;
  final Future<void> Function(Track, int) onAddEffect;
  final Future<void> Function(_ClipAction) onClipAction;
  final bool canPaste;
  final EffectMaskEditorController selectionController;

  @override
  State<_TimelineArea> createState() => _TimelineAreaState();
}

class _TimelineAreaState extends State<_TimelineArea> {
  timeline.Clip? _dragging;
  Track? _dragDestination;
  int _dragStartUs = 0;
  Offset _dragPointerOrigin = Offset.zero;
  double _dragOriginPixels = 0;
  final ScrollController _timelineScrollController = ScrollController();
  final GlobalKey _timelineViewportKey = GlobalKey();
  final Map<String, GlobalKey> _trackRowKeys = {};
  final Map<int, Offset> _activePointers = {};
  final ValueNotifier<_ClipDragState?> _clipDragState = ValueNotifier(null);
  int? _scrubbingPlayheadUs;
  int? _lastPlayheadSnapUs;
  Timer? _scrubSeekTimer;
  double _pinchStartDistance = 0;
  double _pinchStartPixelsPerSecond = 180;
  double _pinchAnchorTimeUs = 0;
  double _pinchFocalX = 0;
  double _zoomScale = 180;
  double _viewportWidth = 360;
  double _pendingZoomScale = 180;
  bool _zoomScrollScheduled = false;
  bool _isPinching = false;
  bool _clipActionsExpanded = false;
  timeline.Clip? _trimPreviewClip;
  timeline.Clip? _trimOriginalClip;
  bool _trimmingLeft = false;
  double _trimPointerOriginX = 0;

  double get _minimumZoomScale {
    final durationSeconds = widget.sequence.durationUs <= 0
        ? 1.0
        : widget.sequence.durationUs / 1000000;
    final drawableWidth = math.max(280.0, _viewportWidth);
    return drawableWidth / durationSeconds;
  }

  double get _maximumZoomScale {
    final minimum = _minimumZoomScale;
    return math
        .max(minimum, math.min(2400.0, math.max(1800.0, minimum * 24)))
        .toDouble();
  }

  double get _scale =>
      _zoomScale.clamp(_minimumZoomScale, _maximumZoomScale).toDouble();

  @override
  void initState() {
    super.initState();
    _zoomScale = widget.pixelsPerSecond;
    _pendingZoomScale = widget.pixelsPerSecond;
  }

  @override
  void didUpdateWidget(covariant _TimelineArea oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pixelsPerSecond != widget.pixelsPerSecond && !_isPinching) {
      _zoomScale = widget.pixelsPerSecond;
      _pendingZoomScale = widget.pixelsPerSecond;
    }
  }

  int _playheadAtRulerX(double localX, double contentWidth) {
    final rawCandidate = widget.engine
        .pixelsToTime(localX.clamp(0, contentWidth), _scale)
        .clamp(0, widget.sequence.durationUs)
        .toInt();
    final frameDurationUs = (1000000 / widget.sequence.frameRate).round();
    final candidate = frameDurationUs <= 0
        ? rawCandidate
        : ((rawCandidate / frameDurationUs).round() * frameDurationUs)
              .clamp(0, widget.sequence.durationUs)
              .toInt();
    if (!widget.snappingEnabled) return candidate;
    final toleranceUs = (12 / _scale * 1000000).clamp(50000, 250000).round();
    final points = <int>{0, widget.sequence.durationUs};
    for (final clip in widget.clips) {
      points
        ..add(clip.timelineStartUs)
        ..add(clip.timelineEndUs);
    }
    int? nearest;
    var nearestDistance = toleranceUs + 1;
    for (final point in points) {
      final distance = (candidate - point).abs();
      if (distance <= toleranceUs && distance < nearestDistance) {
        nearest = point;
        nearestDistance = distance;
      }
    }
    if (nearest != null && nearest != _lastPlayheadSnapUs) {
      _lastPlayheadSnapUs = nearest;
      unawaited(HapticFeedback.selectionClick());
    } else if (nearest == null) {
      _lastPlayheadSnapUs = null;
    }
    return nearest ?? candidate;
  }

  void _updateRulerScrub(double localX, double contentWidth) {
    final positionUs = _playheadAtRulerX(localX, contentWidth);
    setState(() => _scrubbingPlayheadUs = positionUs);
    _scrubSeekTimer?.cancel();
    _scrubSeekTimer = Timer(
      const Duration(milliseconds: 30),
      () => widget.onSeek(positionUs),
    );
  }

  void _finishRulerScrub(double? localX, double contentWidth) {
    _scrubSeekTimer?.cancel();
    final positionUs = localX == null
        ? (_scrubbingPlayheadUs ?? widget.playheadUs)
        : _playheadAtRulerX(localX, contentWidth);
    setState(() => _scrubbingPlayheadUs = null);
    widget.onSeek(positionUs);
    _lastPlayheadSnapUs = null;
  }

  Track? _trackAtGlobalPosition(Offset position) {
    for (final track in widget.tracks) {
      final box = _trackRowKeys[track.id]?.currentContext?.findRenderObject();
      if (box is RenderBox && box.attached) {
        final bounds = box.localToGlobal(Offset.zero) & box.size;
        if (bounds.contains(position)) return track;
      }
    }
    return null;
  }

  bool _canDropOn(timeline.Clip clip, Track track, int startUs) {
    final targetClips = widget.clips
        .where((item) => item.trackId == track.id)
        .toList();
    return widget.engine.canMoveClip(
      clip: clip,
      destinationTrack: track,
      newStartUs: startUs,
      trackClips: targetClips,
    );
  }

  Offset _localPointerPosition(Offset globalPosition) {
    final renderObject = _timelineViewportKey.currentContext
        ?.findRenderObject();
    if (renderObject is RenderBox) {
      return renderObject.globalToLocal(globalPosition);
    }
    return globalPosition;
  }

  void _handlePointerDown(PointerDownEvent event) {
    _activePointers[event.pointer] = _localPointerPosition(event.position);
    if (_activePointers.length != 2) return;
    _startPinch();
  }

  void _startPinch() {
    final points = _activePointers.values.toList();
    _pinchStartDistance = (points[0] - points[1]).distance;
    if (_pinchStartDistance <= 0) return;
    _isPinching = true;
    _pinchStartPixelsPerSecond = _scale;
    _pinchFocalX = (points[0].dx + points[1].dx) / 2;
    final scrollOffset = _timelineScrollController.hasClients
        ? _timelineScrollController.offset
        : 0.0;
    _pinchAnchorTimeUs =
        ((scrollOffset + _pinchFocalX - 52).clamp(0, double.infinity) /
            _pinchStartPixelsPerSecond) *
        1000000;
    _dragging = null;
    _dragDestination = null;
    _clipDragState.value = null;
    setState(() {});
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (!_activePointers.containsKey(event.pointer)) return;
    _activePointers[event.pointer] = _localPointerPosition(event.position);
    if (!_isPinching || _activePointers.length != 2) return;
    final points = _activePointers.values.toList();
    final distance = (points[0] - points[1]).distance;
    if (_pinchStartDistance <= 0) return;
    _pinchFocalX = (points[0].dx + points[1].dx) / 2;
    final nextScale =
        (_pinchStartPixelsPerSecond * distance / _pinchStartDistance)
            .clamp(_minimumZoomScale, _maximumZoomScale)
            .toDouble();
    _pendingZoomScale = nextScale;
    if ((nextScale - _scale).abs() >= 0.01) {
      setState(() => _zoomScale = nextScale);
    }
    _scheduleZoomScroll();
  }

  void _scheduleZoomScroll() {
    if (_zoomScrollScheduled) return;
    _zoomScrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _zoomScrollScheduled = false;
      if (!mounted || !_timelineScrollController.hasClients) return;
      final target =
          _pinchAnchorTimeUs / 1000000 * _pendingZoomScale + 52 - _pinchFocalX;
      _timelineScrollController.jumpTo(
        target
            .clamp(0, _timelineScrollController.position.maxScrollExtent)
            .toDouble(),
      );
    });
  }

  void _startClipTrim(timeline.Clip clip, bool fromLeft, double globalX) {
    final track = widget.tracks
        .where((item) => item.id == clip.trackId)
        .firstOrNull;
    if (_isPinching || track == null || track.isLocked) return;
    _trimOriginalClip = clip;
    _trimmingLeft = fromLeft;
    _trimPointerOriginX = globalX;
    setState(() => _trimPreviewClip = clip);
    unawaited(HapticFeedback.selectionClick());
  }

  void _updateClipTrim(double globalX) {
    final original = _trimOriginalClip;
    if (original == null || _isPinching) return;
    final trackClips =
        widget.clips
            .where(
              (item) =>
                  item.trackId == original.trackId && item.id != original.id,
            )
            .toList()
          ..sort((a, b) => a.timelineStartUs.compareTo(b.timelineStartUs));
    timeline.Clip? previous;
    timeline.Clip? next;
    for (final other in trackClips) {
      if (other.timelineEndUs <= original.timelineStartUs) previous = other;
      if (other.timelineStartUs >= original.timelineEndUs) {
        next = other;
        break;
      }
    }
    const minimumSourceDurationUs = 100000;
    final minimumTimelineDurationUs = (minimumSourceDurationUs / original.speed)
        .ceil();
    final deltaUs = widget.engine.pixelsToTime(
      globalX - _trimPointerOriginX,
      _scale,
    );
    timeline.Clip updated;
    if (_trimmingLeft) {
      final minimumStartUs = previous?.timelineEndUs ?? 0;
      final maximumStartUs = original.timelineEndUs - minimumTimelineDurationUs;
      final candidateStartUs = (original.timelineStartUs + deltaUs)
          .clamp(minimumStartUs, maximumStartUs)
          .toInt();
      final sourceInUs =
          (original.sourceInUs +
                  ((candidateStartUs - original.timelineStartUs) *
                          original.speed)
                      .round())
              .clamp(0, original.sourceOutUs - minimumSourceDurationUs)
              .toInt();
      final timelineStartUs =
          original.timelineStartUs +
          ((sourceInUs - original.sourceInUs) / original.speed).round();
      updated = original.copyWith(
        sourceInUs: sourceInUs,
        timelineStartUs: timelineStartUs,
      );
    } else {
      final asset = widget.mediaAssets
          .where((item) => item.id == original.mediaAssetId)
          .firstOrNull;
      final visualContentEndUs = widget.clips
          .where(
            (item) =>
                item.type == timeline.ClipType.video ||
                item.type == timeline.ClipType.image,
          )
          .fold<int>(
            0,
            (end, item) => item.timelineEndUs > end ? item.timelineEndUs : end,
          );
      final maximumSourceOutUs = asset?.durationMs != null
          ? math.max(original.sourceOutUs, asset!.durationMs! * 1000)
          : original.type == timeline.ClipType.effect
          ? math.max(
              original.sourceOutUs,
              original.sourceInUs +
                  ((math.max(original.timelineEndUs, visualContentEndUs) -
                              original.timelineStartUs) *
                          original.speed)
                      .round(),
            )
          : original.type == timeline.ClipType.image ||
                original.type == timeline.ClipType.text
          ? math.max(
              original.sourceOutUs,
              widget.sequence.durationUs + 60000000,
            )
          : original.sourceOutUs;
      final maximumEndUs = math.min(
        next?.timelineStartUs ??
            original.timelineStartUs +
                ((maximumSourceOutUs - original.sourceInUs) / original.speed)
                    .round(),
        original.timelineStartUs +
            ((maximumSourceOutUs - original.sourceInUs) / original.speed)
                .round(),
      );
      final minimumEndUs = original.timelineStartUs + minimumTimelineDurationUs;
      final candidateEndUs = (original.timelineEndUs + deltaUs)
          .clamp(minimumEndUs, math.max(minimumEndUs, maximumEndUs))
          .toInt();
      final sourceOutUs =
          (original.sourceInUs +
                  ((candidateEndUs - original.timelineStartUs) * original.speed)
                      .round())
              .clamp(
                original.sourceInUs + minimumSourceDurationUs,
                maximumSourceOutUs,
              )
              .toInt();
      updated = original.copyWith(sourceOutUs: sourceOutUs);
    }
    setState(() => _trimPreviewClip = updated);
  }

  Future<void> _finishClipTrim() async {
    final original = _trimOriginalClip;
    final updated = _trimPreviewClip;
    _trimOriginalClip = null;
    if (original != null &&
        updated != null &&
        (original.sourceInUs != updated.sourceInUs ||
            original.sourceOutUs != updated.sourceOutUs ||
            original.timelineStartUs != updated.timelineStartUs)) {
      await widget.onTrimClip(updated);
    }
    if (mounted) setState(() => _trimPreviewClip = null);
  }

  void _cancelClipTrim() {
    if (_trimOriginalClip == null) return;
    _trimOriginalClip = null;
    setState(() => _trimPreviewClip = null);
  }

  void _handlePointerEnd(PointerEvent event) {
    _activePointers.remove(event.pointer);
    if (_activePointers.length == 2) {
      _startPinch();
    } else if (_isPinching) {
      setState(() => _isPinching = false);
      widget.onZoomChanged(_scale);
    }
  }

  void _showClipActions() {
    setState(() => _clipActionsExpanded = !_clipActionsExpanded);
  }

  Widget _buildClipActionsPanel() => AnimatedSize(
    duration: const Duration(milliseconds: 180),
    curve: Curves.easeOutCubic,
    alignment: Alignment.topCenter,
    child: _clipActionsExpanded
        ? ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 146),
            child: Container(
              width: double.infinity,
              color: AppColors.surface,
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.selectedClip?.name ?? 'Timeline actions',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (widget.selectedClip == null)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'Select a clip to show its editing tools in the footer.',
                          style: TextStyle(color: AppColors.secondaryText),
                        ),
                      ),
                    if (widget.selectedClip == null && widget.canPaste)
                      _actionSection('Clipboard', [_ClipAction.paste]),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Snap to timeline'),
                      value: widget.snappingEnabled,
                      onChanged: (_) {
                        setState(() => _clipActionsExpanded = false);
                        unawaited(
                          widget.onClipAction(_ClipAction.toggleSnapping),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          )
        : const SizedBox.shrink(),
  );

  Future<void> _showAddTrackOptions() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 2, 4, 8),
                child: Text(
                  'Add track',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
              for (final option in const [
                (TrackType.video, Icons.video_library_outlined, 'Video'),
                (TrackType.audio, Icons.audiotrack, 'Audio'),
                (TrackType.text, Icons.title, 'Text'),
                (TrackType.effects, Icons.auto_awesome_outlined, 'Effects'),
              ])
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                  leading: Icon(option.$2, color: AppColors.primary),
                  title: Text('Add ${option.$3} Track'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    unawaited(widget.onAddTrack(option.$1));
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionSection(String title, List<_ClipAction> actions) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 8, bottom: 6),
        child: Text(
          title.toUpperCase(),
          style: const TextStyle(
            color: AppColors.secondaryText,
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final action in actions)
            _ClipActionChip(
              action: action,
              enabled: _isActionAvailable(action),
              onPressed: () {
                setState(() {
                  _clipActionsExpanded = false;
                });
                unawaited(widget.onClipAction(action));
              },
            ),
        ],
      ),
    ],
  );

  bool _isActionAvailable(_ClipAction action) {
    if (action == _ClipAction.maskSelection ||
        action == _ClipAction.maskEllipse ||
        action == _ClipAction.maskCircle ||
        action == _ClipAction.maskRectangle) {
      final clip = widget.previewClip;
      if (clip == null ||
          (clip.type != timeline.ClipType.image &&
              clip.type != timeline.ClipType.video)) {
        return false;
      }
      final track = widget.tracks
          .where((item) => item.id == clip.trackId)
          .firstOrNull;
      return track != null && !track.isLocked;
    }
    if (action == _ClipAction.clearSelection) {
      return widget.selectionController.selectionPoints.isNotEmpty;
    }
    if (action == _ClipAction.cutSelection) {
      final clip = widget.previewClip;
      if (!widget.selectionController.hasClosedSelection || clip == null) {
        return false;
      }
      return clip.type == timeline.ClipType.image;
    }
    if (action == _ClipAction.reverse) return false;
    if (action == _ClipAction.paste) return widget.canPaste;
    final clip = widget.selectedClip;
    if (clip == null) return false;
    if (action == _ClipAction.editText) {
      return clip.type == timeline.ClipType.text && clip.textContent != null;
    }
    final track = widget.tracks
        .where((item) => item.id == clip.trackId)
        .firstOrNull;
    if (track?.isLocked ?? false) return false;
    if (action == _ClipAction.split) {
      return widget.playheadUs > clip.timelineStartUs &&
          widget.playheadUs < clip.timelineEndUs;
    }
    return true;
  }

  @override
  void dispose() {
    _scrubSeekTimer?.cancel();
    _timelineScrollController.dispose();
    _clipDragState.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sequenceDurationUs = widget.sequence.durationUs == 0
        ? 1000000
        : widget.sequence.durationUs;
    final clipEndUs = widget.clips.fold<int>(
      0,
      (end, clip) => clip.timelineEndUs > end ? clip.timelineEndUs : end,
    );
    final contentEndUs = math.max(sequenceDurationUs, clipEndUs);
    final addControlTailUs = _scale > 0
        ? math.max(100000, (140 / _scale * 1000000).ceil()).toInt()
        : 3000000;
    final durationUs = contentEndUs + addControlTailUs;
    final contentWidth = (durationUs / 1000000 * _scale).clamp(280, 100000);
    final contentWidthDouble = contentWidth.toDouble();
    final displayedPlayheadUs = _scrubbingPlayheadUs ?? widget.playheadUs;
    return Container(
      color: AppColors.background,
      child: Column(
        children: [
          SizedBox(
            height: 38,
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Clip actions',
                  onPressed: _showClipActions,
                  icon: const Icon(Icons.more_vert, size: 22),
                ),
                const Spacer(),
                if (switch (widget.previewClip?.type) {
                  timeline.ClipType.image || timeline.ClipType.video => true,
                  _ => false,
                })
                  IconButton(
                    tooltip: widget.selectionController.isPaintingSelection
                        ? 'Finish brush selection'
                        : 'Paint selection',
                    visualDensity: VisualDensity.compact,
                    onPressed: () {
                      widget.selectionController.toggleBrushSelection();
                      setState(() {});
                    },
                    color: widget.selectionController.isPaintingSelection
                        ? AppColors.primary
                        : null,
                    icon: Icon(
                      widget.selectionController.isPaintingSelection
                          ? Icons.check_circle_outline
                          : Icons.brush,
                      size: 19,
                    ),
                  ),
                if (widget.selectionController.selectionPoints.isNotEmpty)
                  IconButton(
                    tooltip: 'Clear brush selection',
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.selectionController.clearSelection,
                    icon: const Icon(Icons.close, size: 19),
                  ),
                if (widget.selectionController.canEditMask)
                  IconButton(
                    tooltip: 'Add animation keyframe',
                    visualDensity: VisualDensity.compact,
                    onPressed: widget.selectionController.activeMask == null
                        ? null
                        : widget.selectionController.addKeyframe,
                    icon: const Icon(Icons.add_location_alt_outlined, size: 19),
                  ),
                const Spacer(),
                IconButton(
                  tooltip: 'Add track',
                  onPressed: _showAddTrackOptions,
                  icon: const Icon(Icons.add_box_outlined, size: 20),
                ),
              ],
            ),
          ),
          _buildClipActionsPanel(),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                _viewportWidth = (constraints.maxWidth - 52).clamp(
                  0,
                  double.infinity,
                );
                final rulerWidth = contentWidthDouble;
                final timelineHeight = 24.0 + widget.tracks.length * 48.0;
                return Listener(
                  key: _timelineViewportKey,
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: _handlePointerDown,
                  onPointerMove: _handlePointerMove,
                  onPointerUp: _handlePointerEnd,
                  onPointerCancel: _handlePointerEnd,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.vertical,
                    child: SizedBox(
                      height: timelineHeight,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 52,
                            child: Column(
                              children: [
                                const SizedBox(height: 24),
                                for (final track in widget.tracks)
                                  GestureDetector(
                                    onTap: () => widget.onSelectTrack(track),
                                    onLongPress: () =>
                                        widget.onTrackLongPress(track),
                                    child: Container(
                                      height: 48,
                                      alignment: Alignment.center,
                                      decoration: const BoxDecoration(
                                        color: AppColors.surface,
                                        border: Border(
                                          bottom: BorderSide(
                                            color: AppColors.divider,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        track.name,
                                        style: TextStyle(
                                          color: track.isLocked
                                              ? AppColors.secondaryText
                                              : widget.selectedTrack?.id ==
                                                    track.id
                                              ? AppColors.primary
                                              : AppColors.primaryText,
                                          fontSize: 10,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Expanded(
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              controller: _timelineScrollController,
                              physics: _isPinching
                                  ? const NeverScrollableScrollPhysics()
                                  : const ClampingScrollPhysics(),
                              child: SizedBox(
                                width: rulerWidth,
                                child: Column(
                                  children: [
                                    GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTapUp: (details) {
                                        _finishRulerScrub(
                                          details.localPosition.dx,
                                          contentWidthDouble,
                                        );
                                      },
                                      onHorizontalDragStart: (details) =>
                                          _updateRulerScrub(
                                            details.localPosition.dx,
                                            contentWidthDouble,
                                          ),
                                      onHorizontalDragUpdate: (details) =>
                                          _updateRulerScrub(
                                            details.localPosition.dx,
                                            contentWidthDouble,
                                          ),
                                      onHorizontalDragEnd: (_) =>
                                          _finishRulerScrub(
                                            null,
                                            contentWidthDouble,
                                          ),
                                      child: SizedBox(
                                        height: 24,
                                        child: Row(
                                          children: [
                                            SizedBox(
                                              width: contentWidth.toDouble(),
                                              child: CustomPaint(
                                                painter: _TimeRulerPainter(
                                                  pixelsPerSecond: _scale,
                                                  durationUs: durationUs,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    ...List.generate(widget.tracks.length, (
                                      index,
                                    ) {
                                      final track = widget.tracks[index];
                                      final rowKey = _trackRowKeys.putIfAbsent(
                                        track.id,
                                        GlobalKey.new,
                                      );
                                      return SizedBox(
                                        key: rowKey,
                                        height: 48,
                                        child: GestureDetector(
                                          onTap: widget.onClearSelection,
                                          child: SizedBox(
                                            width: contentWidth.toDouble(),
                                            child: Stack(
                                              clipBehavior: Clip.hardEdge,
                                              children: [
                                                Container(
                                                  decoration:
                                                      const BoxDecoration(
                                                        color: Color(
                                                          0xFF17191D,
                                                        ),
                                                        border: Border(
                                                          bottom: BorderSide(
                                                            color: AppColors
                                                                .divider,
                                                          ),
                                                        ),
                                                      ),
                                                ),
                                                ..._buildEmptySlots(
                                                  track,
                                                  durationUs,
                                                ),
                                                for (final clip
                                                    in widget.clips.where(
                                                      (item) =>
                                                          item.trackId ==
                                                          track.id,
                                                    ))
                                                  _buildClip(
                                                    _trimPreviewClip?.id ==
                                                            clip.id
                                                        ? _trimPreviewClip!
                                                        : clip,
                                                    track,
                                                    contentWidth.toDouble(),
                                                  ),
                                                ValueListenableBuilder<
                                                  _ClipDragState?
                                                >(
                                                  valueListenable:
                                                      _clipDragState,
                                                  builder: (context, drag, _) {
                                                    if (drag == null ||
                                                        (drag.sourceTrack.id !=
                                                                track.id &&
                                                            drag
                                                                    .destinationTrack
                                                                    .id !=
                                                                track.id)) {
                                                      return const SizedBox.shrink();
                                                    }
                                                    final isSource =
                                                        drag.sourceTrack.id ==
                                                        track.id;
                                                    final isTarget =
                                                        drag
                                                            .destinationTrack
                                                            .id ==
                                                        track.id;
                                                    final isValid =
                                                        isTarget &&
                                                        _canDropOn(
                                                          drag.clip,
                                                          track,
                                                          drag.startUs,
                                                        );
                                                    return Stack(
                                                      children: [
                                                        if (isTarget)
                                                          Positioned.fill(
                                                            child: IgnorePointer(
                                                              child: Container(
                                                                color:
                                                                    (isValid
                                                                            ? AppColors.primary
                                                                            : Colors.redAccent)
                                                                        .withValues(
                                                                          alpha:
                                                                              0.08,
                                                                        ),
                                                                foregroundDecoration: BoxDecoration(
                                                                  border: Border(
                                                                    top: BorderSide(
                                                                      color:
                                                                          isValid
                                                                          ? AppColors.primary
                                                                          : Colors.redAccent,
                                                                    ),
                                                                    bottom: BorderSide(
                                                                      color:
                                                                          isValid
                                                                          ? AppColors.primary
                                                                          : Colors.redAccent,
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        if (isSource)
                                                          _buildClipDragPlaceholder(
                                                            drag.clip,
                                                            contentWidth
                                                                .toDouble(),
                                                          ),
                                                        if (isTarget)
                                                          _buildClipDragPreview(
                                                            drag.clip,
                                                            contentWidth
                                                                .toDouble(),
                                                            drag.startUs,
                                                            isValid,
                                                          ),
                                                      ],
                                                    );
                                                  },
                                                ),
                                                Positioned(
                                                  left: widget.engine
                                                      .timeToPixels(
                                                        displayedPlayheadUs,
                                                        _scale,
                                                      ),
                                                  top: 0,
                                                  bottom: 0,
                                                  width: 2,
                                                  child: Container(
                                                    color: AppColors.primary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      );
                                    }),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildEmptySlots(Track track, int durationUs) {
    if (track.isLocked ||
        (track.type != TrackType.video &&
            track.type != TrackType.audio &&
            track.type != TrackType.text &&
            track.type != TrackType.effects)) {
      return const [];
    }
    final isTextTrack = track.type == TrackType.text;
    final isEffectsTrack = track.type == TrackType.effects;
    final trackClips = widget.clips
        .where((clip) => clip.trackId == track.id)
        .toList();
    trackClips.sort((a, b) => a.timelineStartUs.compareTo(b.timelineStartUs));
    final gaps = <(int, int)>[];
    var cursorUs = 0;
    for (final clip in trackClips) {
      final startUs = clip.timelineStartUs.clamp(0, durationUs).toInt();
      if (startUs > cursorUs) gaps.add((cursorUs, startUs));
      cursorUs = clip.timelineEndUs.clamp(cursorUs, durationUs).toInt();
    }
    if (cursorUs < durationUs) gaps.add((cursorUs, durationUs));

    return [
      for (final (startUs, endUs) in gaps)
        if (widget.engine.timeToPixels(endUs - startUs, _scale) >= 52)
          Positioned(
            left: widget.engine.timeToPixels(startUs, _scale).toDouble(),
            width: widget.engine
                .timeToPixels(endUs - startUs, _scale)
                .toDouble(),
            top: 0,
            bottom: 0,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 8),
                child: SizedBox(
                  height: 32,
                  child:
                      widget.engine.timeToPixels(endUs - startUs, _scale) < 88
                      ? IconButton.filledTonal(
                          tooltip: isEffectsTrack
                              ? 'Add an effect clip'
                              : isTextTrack
                              ? 'Add text to ${track.name}'
                              : 'Add media to ${track.name}',
                          onPressed: () => isEffectsTrack
                              ? widget.onAddEffect(track, startUs)
                              : isTextTrack
                              ? widget.onAddText(
                                  track,
                                  startUs,
                                  endUs - startUs,
                                )
                              : widget.onAddMedia(track, startUs),
                          icon: Icon(
                            isEffectsTrack
                                ? Icons.auto_awesome_outlined
                                : Icons.add,
                            size: 18,
                          ),
                          color: AppColors.primaryText,
                          style: IconButton.styleFrom(
                            backgroundColor: AppColors.surface,
                            padding: EdgeInsets.zero,
                          ),
                        )
                      : SizedBox(
                          width:
                              (widget.engine.timeToPixels(
                                        endUs - startUs,
                                        _scale,
                                      ) -
                                      8)
                                  .clamp(72, 132)
                                  .toDouble(),
                          child: OutlinedButton.icon(
                            onPressed: () => isEffectsTrack
                                ? widget.onAddEffect(track, startUs)
                                : isTextTrack
                                ? widget.onAddText(
                                    track,
                                    startUs,
                                    endUs - startUs,
                                  )
                                : widget.onAddMedia(track, startUs),
                            icon: Icon(
                              isEffectsTrack
                                  ? Icons.auto_awesome_outlined
                                  : Icons.add,
                              size: 16,
                            ),
                            label: Text(
                              isEffectsTrack
                                  ? 'Add effect'
                                  : isTextTrack
                                  ? 'Add text'
                                  : 'Add media',
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.primaryText,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                              ),
                              textStyle: const TextStyle(fontSize: 10),
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ),
    ];
  }

  Widget _buildClip(timeline.Clip clip, Track track, double contentWidth) {
    final start = widget.engine
        .timeToPixels(clip.timelineStartUs, _scale)
        .toDouble();
    final width = widget.engine
        .timeToPixels(clip.timelineDurationUs, _scale)
        .clamp(18, contentWidth)
        .toDouble();
    final isSelected = widget.selectedClip?.id == clip.id;
    final clipColor = switch (clip.type) {
      timeline.ClipType.video || timeline.ClipType.image => AppColors.primary,
      timeline.ClipType.audio => const Color(0xFF3D9BE9),
      timeline.ClipType.text => const Color(0xFF9B4DCA),
      timeline.ClipType.effect => const Color(0xFFE85D9E),
    };
    return Positioned(
      left: start,
      top: 5,
      width: width,
      height: 38,
      child: GestureDetector(
        dragStartBehavior: DragStartBehavior.down,
        onTap: () => widget.onSelectClip(clip),
        onDoubleTap: clip.type == timeline.ClipType.text
            ? () => unawaited(widget.onEditTextClip(clip))
            : null,
        onPanStart: (details) {
          if (_isPinching) return;
          if (widget.selectedClip?.id != clip.id) {
            widget.onSelectClip(clip);
          }
          _dragPointerOrigin = details.globalPosition;
          _dragOriginPixels = start;
          unawaited(HapticFeedback.selectionClick());
          _dragging = clip;
          _dragDestination = track;
          _dragStartUs = clip.timelineStartUs;
          _clipDragState.value = _ClipDragState(
            clip: clip,
            sourceTrack: track,
            destinationTrack: track,
            startUs: _dragStartUs,
          );
        },
        onPanUpdate: (details) {
          if (_isPinching || _dragging?.id != clip.id) return;
          final destination = _trackAtGlobalPosition(details.globalPosition);
          final rawStartUs = widget.engine.pixelsToTime(
            _dragOriginPixels +
                details.globalPosition.dx -
                _dragPointerOrigin.dx,
            _scale,
          );
          final candidateUs = rawStartUs < 0 ? 0 : rawStartUs;
          if (destination != null) _dragDestination = destination;
          final target = _dragDestination ?? track;
          final targetClips = widget.clips
              .where((item) => item.trackId == target.id)
              .toList();
          _dragStartUs = widget.snappingEnabled
              ? widget.engine.snapTimeUs(
                  candidateUs,
                  widget.playheadUs,
                  targetClips,
                  _scale,
                  true,
                )
              : candidateUs;
          _clipDragState.value = _ClipDragState(
            clip: clip,
            sourceTrack: track,
            destinationTrack: target,
            startUs: _dragStartUs,
          );
        },
        onPanEnd: (_) async {
          final moving = _dragging;
          final destination = _dragDestination;
          final startUs = _dragStartUs;
          _dragging = null;
          _dragDestination = null;
          _clipDragState.value = null;
          if (moving != null && destination != null) {
            await widget.onMoveClip(moving, destination, startUs);
          }
        },
        onPanCancel: () {
          if (_dragging?.id != clip.id) return;
          _dragging = null;
          _dragDestination = null;
          _clipDragState.value = null;
        },
        child: Stack(
          children: [
            Container(
              decoration: BoxDecoration(
                color: clipColor,
                borderRadius: BorderRadius.circular(4),
                border: isSelected
                    ? Border.all(color: Colors.white, width: 2)
                    : null,
              ),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              alignment: Alignment.centerLeft,
              child: Text(
                clip.type == timeline.ClipType.effect
                    ? 'FX · ${clip.name}'
                    : clip.speed == 1
                    ? clip.name
                    : '${clip.speed.toStringAsFixed(2)}× · ${clip.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.primaryText,
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (isSelected && !track.isLocked) ...[
              _trimHandle(clip, fromLeft: true),
              _trimHandle(clip, fromLeft: false),
            ],
          ],
        ),
      ),
    );
  }

  Widget _trimHandle(timeline.Clip clip, {required bool fromLeft}) =>
      Positioned(
        left: fromLeft ? 0 : null,
        right: fromLeft ? null : 0,
        top: 0,
        bottom: 0,
        width: 14,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (details) =>
              _startClipTrim(clip, fromLeft, details.globalPosition.dx),
          onHorizontalDragUpdate: (details) =>
              _updateClipTrim(details.globalPosition.dx),
          onHorizontalDragEnd: (_) => unawaited(_finishClipTrim()),
          onHorizontalDragCancel: _cancelClipTrim,
          child: Center(
            child: Container(
              width: 4,
              height: 24,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(4),
                boxShadow: const [
                  BoxShadow(color: Color(0x55000000), blurRadius: 3),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _buildClipDragPreview(
    timeline.Clip clip,
    double contentWidth,
    int startUs,
    bool isValid,
  ) {
    final left = widget.engine.timeToPixels(startUs, _scale).toDouble();
    final width = widget.engine
        .timeToPixels(clip.timelineDurationUs, _scale)
        .clamp(18, contentWidth)
        .toDouble();
    return Positioned(
      left: left,
      top: 5,
      width: width,
      height: 38,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: isValid ? Colors.white : Colors.redAccent,
              width: 2,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 5),
          alignment: Alignment.centerLeft,
          child: Text(
            clip.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.primaryText,
              fontSize: 9,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildClipDragPlaceholder(timeline.Clip clip, double contentWidth) {
    final left = widget.engine
        .timeToPixels(clip.timelineStartUs, _scale)
        .toDouble();
    final width = widget.engine
        .timeToPixels(clip.timelineDurationUs, _scale)
        .clamp(18, contentWidth)
        .toDouble();
    return Positioned(
      left: left,
      top: 5,
      width: width,
      height: 38,
      child: IgnorePointer(
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xB817191D),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: AppColors.primary.withValues(alpha: 0.7)),
          ),
        ),
      ),
    );
  }
}

class _ClipActionChip extends StatelessWidget {
  const _ClipActionChip({
    required this.action,
    required this.enabled,
    required this.onPressed,
  });

  final _ClipAction action;
  final bool enabled;
  final VoidCallback onPressed;

  String get _label => switch (action) {
    _ClipAction.cut => 'Cut',
    _ClipAction.cutSelection => 'Cut image',
    _ClipAction.maskSelection => 'Mask',
    _ClipAction.maskEllipse => 'Ellipse',
    _ClipAction.maskCircle => 'Circle',
    _ClipAction.maskRectangle => 'Rectangle',
    _ClipAction.clearSelection => 'Clear selection',
    _ClipAction.copy => 'Copy',
    _ClipAction.paste => 'Paste',
    _ClipAction.duplicate => 'Duplicate',
    _ClipAction.split => 'Split',
    _ClipAction.delete => 'Delete',
    _ClipAction.volume => 'Volume',
    _ClipAction.speed => 'Speed',
    _ClipAction.crop => 'Crop',
    _ClipAction.opacity => 'Opacity',
    _ClipAction.rotation => 'Rotate',
    _ClipAction.reverse => 'Reverse',
    _ClipAction.effect => 'Effects',
    _ClipAction.animation => 'Animation',
    _ClipAction.editEffects => 'Edit effects',
    _ClipAction.editText => 'Edit text',
    _ClipAction.toggleSnapping => 'Snap',
  };

  IconData get _icon => switch (action) {
    _ClipAction.cut => Icons.content_cut,
    _ClipAction.cutSelection => Icons.content_cut,
    _ClipAction.maskSelection => Icons.crop_free,
    _ClipAction.maskEllipse => Icons.panorama_fish_eye,
    _ClipAction.maskCircle => Icons.circle_outlined,
    _ClipAction.maskRectangle => Icons.crop_square,
    _ClipAction.clearSelection => Icons.close,
    _ClipAction.copy => Icons.copy_outlined,
    _ClipAction.paste => Icons.content_paste,
    _ClipAction.duplicate => Icons.control_point_duplicate,
    _ClipAction.split => Icons.vertical_split,
    _ClipAction.delete => Icons.delete_outline,
    _ClipAction.volume => Icons.volume_up_outlined,
    _ClipAction.speed => Icons.speed,
    _ClipAction.crop => Icons.crop,
    _ClipAction.opacity => Icons.opacity,
    _ClipAction.rotation => Icons.rotate_90_degrees_cw_outlined,
    _ClipAction.reverse => Icons.fast_rewind,
    _ClipAction.effect => Icons.auto_awesome,
    _ClipAction.animation => Icons.animation,
    _ClipAction.editEffects => Icons.tune,
    _ClipAction.editText => Icons.edit_note,
    _ClipAction.toggleSnapping => Icons.auto_fix_high,
  };

  @override
  Widget build(BuildContext context) => Tooltip(
    message: action == _ClipAction.reverse
        ? 'Reverse playback is not supported by the current renderer yet.'
        : '',
    child: SizedBox(
      width: 96,
      child: OutlinedButton.icon(
        onPressed: enabled ? onPressed : null,
        icon: Icon(_icon, size: 16),
        label: Text(_label, maxLines: 1, overflow: TextOverflow.ellipsis),
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 9),
          textStyle: const TextStyle(fontSize: 11),
          foregroundColor: action == _ClipAction.delete
              ? Colors.redAccent
              : null,
        ),
      ),
    ),
  );
}

class _TimeRulerPainter extends CustomPainter {
  const _TimeRulerPainter({
    required this.pixelsPerSecond,
    required this.durationUs,
  });

  final double pixelsPerSecond;
  final int durationUs;

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = AppColors.secondaryText
      ..strokeWidth = 1;
    final textPainter = TextPainter(textDirection: TextDirection.ltr);
    const niceIntervalsSeconds = <double>[
      0.1,
      0.2,
      0.5,
      1,
      2,
      5,
      10,
      15,
      30,
      60,
      120,
      300,
      600,
      900,
      1800,
      3600,
      7200,
      21600,
      86400,
    ];
    final desiredIntervalSeconds = 72 / pixelsPerSecond;
    final majorIntervalSeconds =
        niceIntervalsSeconds
            .where((interval) => interval >= desiredIntervalSeconds)
            .firstOrNull ??
        niceIntervalsSeconds.last;
    final intervalUs = (majorIntervalSeconds * 1000000).round();
    final majorIntervalPixels = majorIntervalSeconds * pixelsPerSecond;
    final divisions = majorIntervalPixels >= 60 ? 4 : 2;
    final minorUs = (intervalUs / divisions).round().clamp(1, intervalUs);
    for (var time = 0; time <= durationUs; time += minorUs) {
      final x = time / 1000000 * pixelsPerSecond;
      final major = time % intervalUs == 0;
      canvas.drawLine(
        Offset(x, major ? 8 : 16),
        Offset(x, size.height),
        linePaint,
      );
      if (major) {
        final seconds = time / 1000000;
        final hours = seconds ~/ 3600;
        final minutes = (seconds % 3600) ~/ 60;
        textPainter.text = TextSpan(
          text: hours > 0
              ? '$hours:${minutes.toString().padLeft(2, '0')}'
                    ':${(seconds % 60).round().toString().padLeft(2, '0')}'
              : seconds >= 60
              ? '${seconds ~/ 60}:${(seconds % 60).round().toString().padLeft(2, '0')}'
              : '${seconds.toStringAsFixed(seconds % 1 == 0 ? 0 : 1)}s',
          style: const TextStyle(color: AppColors.secondaryText, fontSize: 8),
        );
        textPainter.layout();
        textPainter.paint(canvas, Offset(x + 2, 0));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TimeRulerPainter oldDelegate) =>
      oldDelegate.pixelsPerSecond != pixelsPerSecond ||
      oldDelegate.durationUs != durationUs;
}

class _ClipAnimationPicker extends StatefulWidget {
  const _ClipAnimationPicker({
    required this.clip,
    required this.presets,
    required this.onChanged,
  });

  final timeline.Clip clip;
  final List<(String, String, IconData)> presets;
  final void Function(String category, String? presetId, double duration)
  onChanged;

  @override
  State<_ClipAnimationPicker> createState() => _ClipAnimationPickerState();
}

class _ClipAnimationPickerState extends State<_ClipAnimationPicker> {
  String _category = 'In';
  String? _presetId;
  double _duration = 0.6;

  Map<String, Object?>? get _active => switch (_category) {
    'In' => widget.clip.animationIn,
    'Out' => widget.clip.animationOut,
    _ => widget.clip.animationLoop,
  };

  @override
  void initState() {
    super.initState();
    final active = _active;
    _presetId = active?['presetId'] as String?;
    _duration =
        ((active?['durationUs'] as num?)?.toDouble() ?? 600000) / 1000000;
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Animation',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              for (final category in const ['In', 'Out', 'Loop'])
                Expanded(
                  child: TextButton(
                    onPressed: () => setState(() {
                      _category = category;
                      final active = _active;
                      _presetId = active?['presetId'] as String?;
                      _duration =
                          ((active?['durationUs'] as num?)?.toDouble() ??
                              600000) /
                          1000000;
                    }),
                    child: Text(
                      category,
                      style: TextStyle(
                        color: _category == category
                            ? AppColors.primary
                            : AppColors.primaryText,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          GridView.builder(
            shrinkWrap: true,
            itemCount: widget.presets.length + 1,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              childAspectRatio: 0.92,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
            ),
            itemBuilder: (context, index) {
              final none = index == 0;
              final preset = none ? null : widget.presets[index - 1];
              final id = preset?.$1;
              final selected = none ? _presetId == null : _presetId == id;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => setState(() {
                  _presetId = none ? null : id;
                  widget.onChanged(_category, _presetId, _duration);
                }),
                child: Container(
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: selected ? AppColors.primary : AppColors.divider,
                      width: selected ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        preset?.$3 ?? Icons.block,
                        size: 28,
                        color: selected
                            ? AppColors.primary
                            : AppColors.primaryText,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        preset?.$2 ?? 'None',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 10),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Text('Duration'),
              const Spacer(),
              Text(
                '${_duration.toStringAsFixed(1)}s',
                style: const TextStyle(color: AppColors.primary),
              ),
            ],
          ),
          Slider(
            value: _duration,
            min: 0.2,
            max: _category == 'Loop' ? 4 : 2,
            onChanged: (value) => setState(() {
              _duration = value;
              if (_presetId != null) {
                widget.onChanged(_category, _presetId, value);
              }
            }),
          ),
          Row(
            children: [
              const Spacer(),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Done'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _EditingToolbar extends StatelessWidget {
  const _EditingToolbar({
    required this.actions,
    required this.isActionEnabled,
    required this.onAction,
  });

  final List<_ClipAction> actions;
  final bool Function(_ClipAction) isActionEnabled;
  final ValueChanged<_ClipAction> onAction;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
      child: Container(
        height: 72,
        decoration: const BoxDecoration(
          color: AppColors.surface,
          border: Border(top: BorderSide(color: AppColors.divider)),
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            children: [
              for (final action in actions)
                _FooterClipActionButton(
                  action: action,
                  enabled: isActionEnabled(action),
                  onPressed: () => onAction(action),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FooterClipActionButton extends StatelessWidget {
  const _FooterClipActionButton({
    required this.action,
    required this.enabled,
    required this.onPressed,
  });

  final _ClipAction action;
  final bool enabled;
  final VoidCallback onPressed;

  String get _label => switch (action) {
    _ClipAction.cut => 'Cut',
    _ClipAction.copy => 'Copy',
    _ClipAction.paste => 'Paste',
    _ClipAction.duplicate => 'Duplicate',
    _ClipAction.split => 'Split',
    _ClipAction.delete => 'Delete',
    _ClipAction.volume => 'Audio',
    _ClipAction.speed => 'Speed',
    _ClipAction.crop => 'Crop',
    _ClipAction.opacity => 'Opacity',
    _ClipAction.rotation => 'Rotate',
    _ClipAction.effect => 'Effects',
    _ClipAction.animation => 'Animation',
    _ClipAction.editEffects => 'Edit FX',
    _ClipAction.editText => 'Text',
    _ClipAction.maskSelection => 'Mask',
    _ClipAction.cutSelection => 'Cutout',
    _ClipAction.clearSelection => 'Clear',
    _ClipAction.reverse => 'Reverse',
    _ClipAction.maskEllipse => 'Ellipse',
    _ClipAction.maskCircle => 'Circle',
    _ClipAction.maskRectangle => 'Rectangle',
    _ClipAction.toggleSnapping => 'Snap',
  };

  IconData get _icon => switch (action) {
    _ClipAction.cut || _ClipAction.cutSelection => Icons.content_cut,
    _ClipAction.copy => Icons.copy_outlined,
    _ClipAction.paste => Icons.content_paste,
    _ClipAction.duplicate => Icons.control_point_duplicate,
    _ClipAction.split => Icons.vertical_split,
    _ClipAction.delete => Icons.delete_outline,
    _ClipAction.volume => Icons.audiotrack,
    _ClipAction.speed => Icons.speed,
    _ClipAction.crop => Icons.crop,
    _ClipAction.opacity => Icons.opacity,
    _ClipAction.rotation => Icons.rotate_90_degrees_cw_outlined,
    _ClipAction.effect || _ClipAction.editEffects => Icons.auto_awesome,
    _ClipAction.animation => Icons.animation,
    _ClipAction.editText => Icons.edit_note,
    _ClipAction.maskSelection => Icons.crop_free,
    _ClipAction.clearSelection => Icons.close,
    _ClipAction.reverse => Icons.fast_rewind,
    _ClipAction.maskEllipse => Icons.panorama_fish_eye,
    _ClipAction.maskCircle => Icons.circle_outlined,
    _ClipAction.maskRectangle => Icons.crop_square,
    _ClipAction.toggleSnapping => Icons.auto_fix_high,
  };

  @override
  Widget build(BuildContext context) {
    final color = !enabled
        ? AppColors.secondaryText.withValues(alpha: 0.42)
        : action == _ClipAction.delete
        ? Colors.redAccent
        : AppColors.primaryText;
    return Tooltip(
      message: _label,
      child: SizedBox(
        width: 62,
        height: 64,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: enabled ? onPressed : null,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(_icon, size: 21, color: color),
                const SizedBox(height: 4),
                Text(
                  _label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 9,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TimelineSnapshot {
  const _TimelineSnapshot({
    required this.sequence,
    required this.tracks,
    required this.clips,
    required this.effectsByClip,
    required this.playheadUs,
    required this.selectedClipId,
    required this.selectedTrackId,
  });

  final Sequence sequence;
  final List<Track> tracks;
  final List<timeline.Clip> clips;
  final Map<String, String> effectsByClip;
  final int playheadUs;
  final String? selectedClipId;
  final String? selectedTrackId;
}

class _PendingEffectSave {
  const _PendingEffectSave({
    required this.clipId,
    required this.trackId,
    required this.preset,
  });

  final String clipId;
  final String trackId;
  final String preset;
}

class _EffectEditorSession {
  const _EffectEditorSession({
    required this.initialEffects,
    required this.maskKeyframeTimeUs,
    required this.onPreviewChanged,
    required this.onClose,
  });

  final List<CineRokEffectInstance> initialEffects;
  final int Function() maskKeyframeTimeUs;
  final ValueChanged<List<CineRokEffectInstance>> onPreviewChanged;
  final Future<void> Function() onClose;
}

class _ClipDragState {
  const _ClipDragState({
    required this.clip,
    required this.sourceTrack,
    required this.destinationTrack,
    required this.startUs,
  });

  final timeline.Clip clip;
  final Track sourceTrack;
  final Track destinationTrack;
  final int startUs;
}
