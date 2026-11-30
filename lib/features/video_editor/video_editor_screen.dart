import 'dart:io';

import 'package:flutter/material.dart';

import '../../models/clip.dart' as timeline;
import '../../models/project.dart';
import '../../models/media_asset.dart';
import '../../models/sequence.dart';
import '../../models/track.dart';
import '../../services/project_service.dart';
import '../../services/thumbnail_service.dart';
import '../../theme/app_theme.dart';
import '../playback/playback_controller.dart';
import '../playback/video_preview.dart';
import '../timeline/timeline_engine.dart';

class VideoEditorScreen extends StatefulWidget {
  const VideoEditorScreen({
    required this.project,
    required this.projectService,
    super.key,
  });

  final Project project;
  final ProjectService projectService;

  @override
  State<VideoEditorScreen> createState() => _VideoEditorScreenState();
}

class _VideoEditorScreenState extends State<VideoEditorScreen>
    with WidgetsBindingObserver {
  Sequence? _sequence;
  List<Track> _tracks = const [];
  List<timeline.Clip> _clips = const [];
  CineRokPlaybackController? _playback;
  final TimelineEngine _timelineEngine = const TimelineEngine();
  final ThumbnailService _thumbnailService = ThumbnailService();
  double _pixelsPerSecond = 180;
  bool _snappingEnabled = true;
  timeline.Clip? _selectedClip;
  Track? _selectedTrack;
  String _aspectRatio = 'original';
  bool _isLoading = true;
  DateTime _lastPlayheadSave = DateTime.fromMillisecondsSinceEpoch(0);
  Object? _loadError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _aspectRatio = widget.project.aspectRatio;
    _loadTimeline();
  }

  Future<void> _loadTimeline() async {
    try {
      final repository = widget.projectService.timelineRepository;
      if (repository == null) {
        throw StateError('Timeline database unavailable.');
      }
      var data = await repository.load(widget.project.id);
      data ??= await repository.createInitial(widget.project);
      if (!mounted) return;
      setState(() {
        _sequence = data!.sequence;
        _tracks = data.tracks;
        _clips = data.clips;
        _selectedTrack = _tracks.isNotEmpty ? _tracks.first : null;
        _aspectRatio = data.sequence.aspectRatio;
        _isLoading = false;
      });
      _playback = CineRokPlaybackController(
        sequence: data.sequence,
        clips: data.clips,
        media: widget.project.media,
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

  void _playbackChanged() {
    if (!mounted) return;
    setState(() {});
    final now = DateTime.now();
    if (_playback?.isPlaying == true &&
        now.difference(_lastPlayheadSave) >= const Duration(seconds: 1)) {
      _lastPlayheadSave = now;
      widget.projectService.timelineRepository?.savePlayhead(
        widget.project.id,
        _playback!.playheadUs,
      );
    }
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
      await widget.projectService.timelineRepository?.savePlayhead(
        widget.project.id,
        _playback?.playheadUs ?? 0,
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _playback?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 48,
        leading: IconButton(
          tooltip: 'Back',
          onPressed: () async {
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
          _AspectRatioMenu(value: _aspectRatio, onChanged: _changeAspectRatio),
          IconButton(
            tooltip: 'Undo',
            onPressed: null,
            icon: const Icon(Icons.undo, size: 20),
          ),
          IconButton(
            tooltip: 'Redo',
            onPressed: null,
            icon: const Icon(Icons.redo, size: 20),
          ),
          IconButton(
            tooltip: 'Export',
            onPressed: null,
            icon: const Icon(Icons.upload_outlined, size: 20),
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
                      child: VideoPreview(
                        controller: _playback!,
                        projectAspectRatio: _aspectRatio,
                        projectClips: _clips,
                        media: widget.project.media,
                      ),
                    ),
                  ),
                  _PlaybackControls(
                    playback: _playback!,
                    sequenceDurationUs: _sequence!.durationUs,
                    onPlayPause: _togglePlayback,
                    onSeek: _seek,
                    onPrevious: _playback!.previousClip,
                    onNext: _playback!.nextClip,
                    onFullscreen: _openFullscreen,
                  ),
                  Expanded(
                    flex: 6,
                    child: _TimelineArea(
                      sequence: _sequence!,
                      tracks: _tracks,
                      clips: _clips,
                      media: widget.project.media,
                      thumbnailService: _thumbnailService,
                      selectedClip: _selectedClip,
                      selectedTrack: _selectedTrack,
                      pixelsPerSecond: _pixelsPerSecond,
                      snappingEnabled: _snappingEnabled,
                      playheadUs: _playback!.playheadUs,
                      engine: _timelineEngine,
                      onSeek: _seek,
                      onSelectClip: (clip) {
                        setState(() {
                          _selectedClip = clip;
                          _selectedTrack = _tracks
                              .where((track) => track.id == clip.trackId)
                              .firstOrNull;
                        });
                      },
                      onClearSelection: () =>
                          setState(() => _selectedClip = null),
                      onMoveClip: _moveClip,
                      onZoomChanged: (value) =>
                          setState(() => _pixelsPerSecond = value),
                      onToggleSnapping: () =>
                          setState(() => _snappingEnabled = !_snappingEnabled),
                      onAddTrack: _addTrack,
                    ),
                  ),
                  _EditingToolbar(
                    selectedClip: _selectedClip,
                    selectedTrack: _selectedTrack,
                    onLockTrack: _toggleTrackLock,
                    onRenameTrack: _renameTrack,
                    onDeleteTrack: _deleteTrack,
                  ),
                ],
              ),
      ),
    );
  }

  Future<void> _changeAspectRatio(String value) async {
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
    }
  }

  Future<void> _moveClip(
    timeline.Clip clip,
    Track destination,
    int startUs,
  ) async {
    if (destination.isLocked) return;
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
      return;
    }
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
    await widget.projectService.timelineRepository?.saveMoves([moved]);
    await widget.projectService.timelineRepository?.saveDuration(
      updatedSequence.id,
      durationUs,
    );
  }

  Future<void> _addTrack(TrackType type) async {
    final repository = widget.projectService.timelineRepository;
    if (repository == null || _sequence == null) return;
    final track = await repository.addTrack(_sequence!, type);
    if (!mounted) return;
    setState(() {
      _tracks = [..._tracks, track];
      _selectedTrack = track;
    });
  }

  Future<void> _toggleTrackLock(Track track) async {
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
  }

  Future<void> _renameTrack(Track track) async {
    final controller = TextEditingController(text: track.name);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename track'),
        content: TextField(controller: controller, autofocus: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || name.isEmpty) return;
    await widget.projectService.timelineRepository?.renameTrack(track, name);
    final updated = track.copyWith(name: name);
    if (!mounted) return;
    setState(() {
      _tracks = [
        for (final item in _tracks)
          if (item.id == track.id) updated else item,
      ];
      _selectedTrack = updated;
    });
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
    await widget.projectService.timelineRepository?.deleteTrack(track);
    if (!mounted) return;
    setState(() {
      _tracks = _tracks.where((item) => item.id != track.id).toList();
      _clips = _clips.where((item) => item.trackId != track.id).toList();
      if (_selectedTrack?.id == track.id) _selectedTrack = null;
      if (_selectedClip != null && _selectedClip!.trackId == track.id) {
        _selectedClip = null;
      }
    });
  }

  Future<void> _openFullscreen() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            title: const Text('Preview'),
          ),
          body: Center(
            child: VideoPreview(
              controller: _playback!,
              projectAspectRatio: _aspectRatio,
              projectClips: _clips,
              media: widget.project.media,
            ),
          ),
        ),
      ),
    );
  }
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

class _PlaybackControls extends StatefulWidget {
  const _PlaybackControls({
    required this.playback,
    required this.sequenceDurationUs,
    required this.onPlayPause,
    required this.onSeek,
    required this.onPrevious,
    required this.onNext,
    required this.onFullscreen,
  });

  final CineRokPlaybackController playback;
  final int sequenceDurationUs;
  final VoidCallback onPlayPause;
  final Future<void> Function(int) onSeek;
  final Future<void> Function() onPrevious;
  final Future<void> Function() onNext;
  final VoidCallback onFullscreen;

  @override
  State<_PlaybackControls> createState() => _PlaybackControlsState();
}

class _PlaybackControlsState extends State<_PlaybackControls> {
  double? _scrubbingUs;

  @override
  Widget build(BuildContext context) {
    final playback = widget.playback;
    final sequenceDurationUs = widget.sequenceDurationUs;
    return SizedBox(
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
          Expanded(
            child: Slider(
              value: (_scrubbingUs ?? playback.playheadUs.toDouble())
                  .clamp(0, sequenceDurationUs)
                  .toDouble(),
              min: 0,
              max: sequenceDurationUs == 0 ? 1 : sequenceDurationUs.toDouble(),
              onChanged: (value) => setState(() => _scrubbingUs = value),
              onChangeEnd: (value) {
                setState(() => _scrubbingUs = null);
                widget.onSeek(value.round());
              },
              activeColor: AppColors.primary,
              inactiveColor: AppColors.divider,
            ),
          ),
          Text(
            '${_formatTime((_scrubbingUs ?? playback.playheadUs).round())} / '
            '${_formatTime(sequenceDurationUs)}',
            style: const TextStyle(
              color: AppColors.secondaryText,
              fontSize: 10,
            ),
          ),
          IconButton(
            tooltip: 'Fullscreen preview',
            onPressed: widget.onFullscreen,
            icon: const Icon(Icons.fullscreen, size: 21),
          ),
        ],
      ),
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
    required this.media,
    required this.thumbnailService,
    required this.selectedClip,
    required this.selectedTrack,
    required this.pixelsPerSecond,
    required this.snappingEnabled,
    required this.playheadUs,
    required this.engine,
    required this.onSeek,
    required this.onSelectClip,
    required this.onClearSelection,
    required this.onMoveClip,
    required this.onZoomChanged,
    required this.onToggleSnapping,
    required this.onAddTrack,
  });

  final Sequence sequence;
  final List<Track> tracks;
  final List<timeline.Clip> clips;
  final List<MediaAsset> media;
  final ThumbnailService thumbnailService;
  final timeline.Clip? selectedClip;
  final Track? selectedTrack;
  final double pixelsPerSecond;
  final bool snappingEnabled;
  final int playheadUs;
  final TimelineEngine engine;
  final Future<void> Function(int) onSeek;
  final ValueChanged<timeline.Clip> onSelectClip;
  final VoidCallback onClearSelection;
  final Future<void> Function(timeline.Clip, Track, int) onMoveClip;
  final ValueChanged<double> onZoomChanged;
  final VoidCallback onToggleSnapping;
  final Future<void> Function(TrackType) onAddTrack;

  @override
  State<_TimelineArea> createState() => _TimelineAreaState();
}

class _TimelineAreaState extends State<_TimelineArea> {
  timeline.Clip? _dragging;
  Track? _dragDestination;
  int _dragStartUs = 0;
  double _basePixelsPerSecond = 180;

  @override
  Widget build(BuildContext context) {
    final durationUs = widget.sequence.durationUs == 0
        ? 1000000
        : widget.sequence.durationUs;
    final contentWidth = (durationUs / 1000000 * widget.pixelsPerSecond).clamp(
      280,
      100000,
    );
    return GestureDetector(
      onScaleStart: (_) {
        _basePixelsPerSecond = widget.pixelsPerSecond;
      },
      onScaleUpdate: (details) {
        if (details.scale == 1) return;
        final next = (_basePixelsPerSecond * details.scale)
            .clamp(70, 900)
            .toDouble();
        widget.onZoomChanged(next);
      },
      child: Container(
        color: AppColors.background,
        child: Column(
          children: [
            SizedBox(
              height: 38,
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Add video track',
                    onPressed: () => widget.onAddTrack(TrackType.video),
                    icon: const Icon(Icons.add_box_outlined, size: 18),
                  ),
                  IconButton(
                    tooltip: 'Add audio track',
                    onPressed: () => widget.onAddTrack(TrackType.audio),
                    icon: const Icon(Icons.library_music_outlined, size: 18),
                  ),
                  IconButton(
                    tooltip: widget.snappingEnabled
                        ? 'Disable snapping'
                        : 'Enable snapping',
                    onPressed: widget.onToggleSnapping,
                    icon: Icon(
                      Icons.auto_fix_high,
                      size: 18,
                      color: widget.snappingEnabled
                          ? AppColors.primary
                          : AppColors.secondaryText,
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Zoom out',
                    onPressed: () => widget.onZoomChanged(
                      (widget.pixelsPerSecond - 30).clamp(70, 900).toDouble(),
                    ),
                    icon: const Icon(Icons.zoom_out, size: 18),
                  ),
                  IconButton(
                    tooltip: 'Zoom in',
                    onPressed: () => widget.onZoomChanged(
                      (widget.pixelsPerSecond + 30).clamp(70, 900).toDouble(),
                    ),
                    icon: const Icon(Icons.zoom_in, size: 18),
                  ),
                ],
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final rulerWidth = contentWidth.toDouble() + 52;
                  return SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: rulerWidth,
                      child: Column(
                        children: [
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapDown: (details) {
                              final x = details.localPosition.dx - 52;
                              if (x < 0) return;
                              widget.onSeek(
                                widget.engine
                                    .pixelsToTime(x, widget.pixelsPerSecond)
                                    .clamp(0, durationUs),
                              );
                            },
                            child: SizedBox(
                              height: 24,
                              child: Row(
                                children: [
                                  const SizedBox(width: 52),
                                  SizedBox(
                                    width: contentWidth.toDouble(),
                                    child: CustomPaint(
                                      painter: _TimeRulerPainter(
                                        pixelsPerSecond: widget.pixelsPerSecond,
                                        durationUs: durationUs,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Expanded(
                            child: ListView.builder(
                              itemCount: widget.tracks.length,
                              itemBuilder: (context, index) {
                                final track = widget.tracks[index];
                                return SizedBox(
                                  height: 48,
                                  child: Row(
                                    children: [
                                      GestureDetector(
                                        onTap: () {},
                                        child: Container(
                                          width: 52,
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
                                                  : AppColors.primaryText,
                                              fontSize: 10,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                      ),
                                      GestureDetector(
                                        onTap: widget.onClearSelection,
                                        child: SizedBox(
                                          width: contentWidth.toDouble(),
                                          child: Stack(
                                            clipBehavior: Clip.hardEdge,
                                            children: [
                                              Container(
                                                decoration: const BoxDecoration(
                                                  color: Color(0xFF17191D),
                                                  border: Border(
                                                    bottom: BorderSide(
                                                      color: AppColors.divider,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              for (final clip
                                                  in widget.clips.where(
                                                    (item) =>
                                                        item.trackId ==
                                                        track.id,
                                                  ))
                                                _buildClip(
                                                  clip,
                                                  track,
                                                  contentWidth.toDouble(),
                                                ),
                                              Positioned(
                                                left: widget.engine
                                                    .timeToPixels(
                                                      widget.playheadUs,
                                                      widget.pixelsPerSecond,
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
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildClip(timeline.Clip clip, Track track, double contentWidth) {
    final start = widget.engine
        .timeToPixels(clip.timelineStartUs, widget.pixelsPerSecond)
        .toDouble();
    final width = widget.engine
        .timeToPixels(clip.durationUs, widget.pixelsPerSecond)
        .clamp(18, contentWidth)
        .toDouble();
    final isSelected = widget.selectedClip?.id == clip.id;
    MediaAsset? asset;
    for (final item in widget.media) {
      if (item.id == clip.mediaAssetId) {
        asset = item;
        break;
      }
    }
    return Positioned(
      left: _dragging?.id == clip.id ? start + _dragDelta : start,
      top: 5,
      width: width,
      height: 38,
      child: GestureDetector(
        onTap: () => widget.onSelectClip(clip),
        onPanStart: (_) {
          setState(() {
            _dragging = clip;
            _dragDestination = track;
            _dragDelta = 0;
            _dragStartUs = clip.timelineStartUs;
          });
        },
        onPanUpdate: (details) {
          setState(() {
            _dragDelta += details.delta.dx;
            final candidateUs = widget.engine.pixelsToTime(
              start + _dragDelta,
              widget.pixelsPerSecond,
            );
            _dragStartUs = candidateUs < 0 ? 0 : candidateUs;
            final box = context.findRenderObject();
            if (box is RenderBox) {
              final local = box.globalToLocal(details.globalPosition);
              final trackIndex = ((local.dy - 62) / 48)
                  .floor()
                  .clamp(0, widget.tracks.length - 1)
                  .toInt();
              _dragDestination = widget.tracks[trackIndex];
            }
          });
        },
        onPanEnd: (_) async {
          final moving = _dragging;
          final destination = _dragDestination;
          final startUs = _dragStartUs;
          setState(() {
            _dragging = null;
            _dragDelta = 0;
          });
          if (moving != null && destination != null) {
            await widget.onMoveClip(moving, destination, startUs);
          }
        },
        child: Container(
          decoration: BoxDecoration(
            color: clip.type == timeline.ClipType.audio
                ? const Color(0xFF3B5D73)
                : AppColors.primary.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: isSelected ? Colors.white : Colors.transparent,
              width: isSelected ? 2 : 1,
            ),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 5),
          alignment: Alignment.centerLeft,
          child: Row(
            children: [
              if (clip.type == timeline.ClipType.image && asset != null)
                FutureBuilder<String?>(
                  future: widget.thumbnailService.cachedImage(
                    projectId: widget.sequence.projectId,
                    mediaId: asset.id,
                    sourcePath: asset.path,
                  ),
                  builder: (context, snapshot) => snapshot.data == null
                      ? const SizedBox(width: 0)
                      : Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Image.file(
                            File(snapshot.data!),
                            width: 28,
                            height: 28,
                            fit: BoxFit.cover,
                          ),
                        ),
                ),
              Expanded(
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
            ],
          ),
        ),
      ),
    );
  }

  double _dragDelta = 0;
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
    final intervalUs = pixelsPerSecond >= 500
        ? 100000
        : pixelsPerSecond >= 220
        ? 1000000
        : 10000000;
    final minorUs = pixelsPerSecond >= 500
        ? 100000
        : pixelsPerSecond >= 220
        ? 250000
        : 2000000;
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
        textPainter.text = TextSpan(
          text: seconds >= 60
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

class _EditingToolbar extends StatelessWidget {
  const _EditingToolbar({
    required this.selectedClip,
    required this.selectedTrack,
    required this.onLockTrack,
    required this.onRenameTrack,
    required this.onDeleteTrack,
  });

  final timeline.Clip? selectedClip;
  final Track? selectedTrack;
  final Future<void> Function(Track) onLockTrack;
  final Future<void> Function(Track) onRenameTrack;
  final Future<void> Function(Track) onDeleteTrack;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      color: AppColors.surface,
      child: Row(
        children: [
          const SizedBox(width: 8),
          if (selectedClip != null)
            Expanded(
              child: Text(
                selectedClip!.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppColors.primaryText,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            )
          else if (selectedTrack != null)
            Expanded(
              child: Text(
                '${selectedTrack!.name} track',
                style: const TextStyle(
                  color: AppColors.secondaryText,
                  fontSize: 11,
                ),
              ),
            )
          else
            const Expanded(child: SizedBox()),
          if (selectedTrack != null) ...[
            IconButton(
              tooltip: selectedTrack!.isLocked ? 'Unlock track' : 'Lock track',
              onPressed: () => onLockTrack(selectedTrack!),
              icon: Icon(
                selectedTrack!.isLocked ? Icons.lock : Icons.lock_open,
                size: 18,
              ),
            ),
            IconButton(
              tooltip: 'Rename track',
              onPressed: () => onRenameTrack(selectedTrack!),
              icon: const Icon(Icons.drive_file_rename_outline, size: 18),
            ),
            IconButton(
              tooltip: 'Delete track',
              onPressed: () => onDeleteTrack(selectedTrack!),
              icon: const Icon(Icons.delete_outline, size: 18),
            ),
          ],
        ],
      ),
    );
  }
}
