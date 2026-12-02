import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

enum ExportResolution {
  hd720(720, '720p', 'HD'),
  fullHd1080(1080, '1080p', 'Full HD'),
  ultraHd4k(2160, '4K', 'Ultra HD');

  const ExportResolution(this.shortSide, this.label, this.subtitle);

  final int shortSide;
  final String label;
  final String subtitle;

  int get videoBitrate => switch (this) {
    ExportResolution.hd720 => 5_000_000,
    ExportResolution.fullHd1080 => 9_000_000,
    ExportResolution.ultraHd4k => 32_000_000,
  };
}

class ExportProfile {
  const ExportProfile({
    required this.width,
    required this.height,
    required this.frameRate,
    required this.videoBitrate,
  });

  final int width;
  final int height;
  final int frameRate;
  final int videoBitrate;
}

class ExportShareScreen extends StatefulWidget {
  const ExportShareScreen({
    required this.previewBytes,
    required this.durationUs,
    required this.aspectRatio,
    required this.onExport,
    required this.onSaveToGallery,
    required this.onShare,
    super.key,
  });

  final Uint8List? previewBytes;
  final int durationUs;
  final double aspectRatio;
  final Future<String> Function(ExportProfile) onExport;
  final Future<String> Function(String) onSaveToGallery;
  final Future<void> Function(String) onShare;

  @override
  State<ExportShareScreen> createState() => _ExportShareScreenState();
}

class _ExportShareScreenState extends State<ExportShareScreen> {
  ExportResolution _resolution = ExportResolution.fullHd1080;
  int _frameRate = 30;
  bool _isExporting = false;
  bool _isSharing = false;
  String? _outputPath;
  String? _galleryUri;
  String? _errorMessage;

  int get _outputWidth => _resolution.shortSide == 2160
      ? _dimension(
          widget.aspectRatio >= 1 ? 3840 : (3840 * widget.aspectRatio).round(),
        )
      : _dimension(
          widget.aspectRatio >= 1
              ? (_resolution.shortSide * widget.aspectRatio).round()
              : _resolution.shortSide,
        );
  int get _outputHeight => _resolution.shortSide == 2160
      ? _dimension(
          widget.aspectRatio >= 1 ? (3840 / widget.aspectRatio).round() : 3840,
        )
      : _dimension(
          widget.aspectRatio >= 1
              ? _resolution.shortSide
              : (_resolution.shortSide / widget.aspectRatio).round(),
        );

  int get _estimatedBytes {
    final seconds = widget.durationUs / Duration.microsecondsPerSecond;
    final fpsMultiplier = _frameRate == 60
        ? 1.55
        : (_frameRate == 24 ? 0.82 : 1.0);
    final videoBitrate = (_resolution.videoBitrate * fpsMultiplier).round();
    const audioBitrate = 192000;
    return (seconds * (videoBitrate + audioBitrate) / 8 * 1.08).round();
  }

  int _dimension(int value) => (value ~/ 2) * 2;

  String get _estimatedSizeLabel {
    final megabytes = _estimatedBytes / (1024 * 1024);
    if (megabytes >= 1024) {
      return '~ ${(megabytes / 1024).toStringAsFixed(1)} GB';
    }
    return '~ ${megabytes.round()} MB';
  }

  Future<void> _startExport() async {
    if (_isExporting) return;
    setState(() {
      _isExporting = true;
      _errorMessage = null;
    });
    try {
      final outputPath = await widget.onExport(
        ExportProfile(
          width: _outputWidth,
          height: _outputHeight,
          frameRate: _frameRate,
          videoBitrate:
              (_resolution.videoBitrate *
                      (_frameRate == 60
                          ? 1.55
                          : (_frameRate == 24 ? 0.82 : 1.0)))
                  .round(),
        ),
      );
      if (!mounted) return;
      setState(() => _outputPath = outputPath);
      try {
        final galleryUri = await widget.onSaveToGallery(outputPath);
        if (mounted) setState(() => _galleryUri = galleryUri);
      } catch (_) {
        // The private export remains available to share if gallery saving fails.
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorMessage = 'CineRok could not export this video. Try a lower resolution or frame rate.',
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  Future<void> _shareVideo() async {
    final source = _galleryUri ?? _outputPath;
    if (source == null || _isSharing) return;
    setState(() => _isSharing = true);
    try {
      await widget.onShare(source);
    } catch (_) {
      if (mounted) {
        setState(() => _errorMessage = 'The share menu could not be opened.');
      }
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final exported = _outputPath != null;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Export & Share'),
        centerTitle: false,
        backgroundColor: AppColors.background,
        leading: IconButton(
          tooltip: 'Back',
          onPressed: _isExporting ? null : () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 28),
          children: [
            _ExportPreview(
              previewBytes: widget.previewBytes,
              duration: _formatTime(widget.durationUs),
              aspectRatio: widget.aspectRatio,
            ),
            const SizedBox(height: 22),
            if (exported) ...[
              _ExportComplete(
                savedToGallery: _galleryUri != null,
                onShare: _shareVideo,
                isSharing: _isSharing,
                onDone: () => Navigator.pop(context),
              ),
            ] else ...[
              _sectionTitle(
                'Resolution',
                'Higher resolution uses more storage',
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final resolution in ExportResolution.values) ...[
                    if (resolution != ExportResolution.values.first)
                      const SizedBox(width: 8),
                    Expanded(
                      child: _SelectionCard(
                        title: resolution.label,
                        subtitle: resolution.subtitle,
                        selected: _resolution == resolution,
                        onTap: _isExporting
                            ? null
                            : () => setState(() => _resolution = resolution),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 20),
              _sectionTitle(
                'Frame Rate',
                'Higher frame rates use more storage',
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  for (final rate in const [24, 30, 60]) ...[
                    if (rate != 24) const SizedBox(width: 8),
                    Expanded(
                      child: _SelectionCard(
                        title: '$rate fps',
                        selected: _frameRate == rate,
                        onTap: _isExporting
                            ? null
                            : () => setState(() => _frameRate = rate),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 18),
              _EstimateCard(
                sizeLabel: _estimatedSizeLabel,
                detail:
                    '$_outputWidth × $_outputHeight  ·  $_frameRate fps  ·  H.264',
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorMessage!,
                  style: const TextStyle(
                    color: Color(0xFFFF8C82),
                    fontSize: 12,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              SizedBox(
                height: 48,
                child: FilledButton.icon(
                  onPressed: _isExporting ? null : _startExport,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: AppColors.primaryText,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: _isExporting
                      ? const SizedBox.square(
                          dimension: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.file_upload_outlined),
                  label: Text(
                    _isExporting ? 'Rendering video…' : 'Export Video',
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String title, String hint) => Row(
    children: [
      Text(
        title,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
      ),
      const Spacer(),
      Flexible(
        child: Text(
          hint,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.right,
          style: const TextStyle(color: AppColors.secondaryText, fontSize: 9),
        ),
      ),
    ],
  );

  String _formatTime(int microseconds) {
    final totalSeconds = microseconds ~/ Duration.microsecondsPerSecond;
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
  }
}

class _ExportPreview extends StatelessWidget {
  const _ExportPreview({
    required this.previewBytes,
    required this.duration,
    required this.aspectRatio,
  });

  final Uint8List? previewBytes;
  final String duration;
  final double aspectRatio;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: AspectRatio(
        aspectRatio: aspectRatio.clamp(0.5, 2.4),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (previewBytes != null)
              Image.memory(previewBytes!, fit: BoxFit.contain)
            else
              const ColoredBox(
                color: AppColors.surface,
                child: Center(
                  child: Icon(
                    Icons.movie_outlined,
                    size: 34,
                    color: AppColors.secondaryText,
                  ),
                ),
              ),
            Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.48),
                  shape: BoxShape.circle,
                ),
                child: const Padding(
                  padding: EdgeInsets.all(11),
                  child: Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 25,
                  ),
                ),
              ),
            ),
            Positioned(
              right: 10,
              bottom: 10,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.78),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 4,
                  ),
                  child: Text(duration, style: const TextStyle(fontSize: 11)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SelectionCard extends StatelessWidget {
  const _SelectionCard({
    required this.title,
    required this.selected,
    required this.onTap,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: selected
        ? AppColors.primary.withValues(alpha: 0.15)
        : AppColors.surface,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.divider,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: selected ? AppColors.primary : AppColors.primaryText,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 2),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.secondaryText,
                  fontSize: 9,
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _EstimateCard extends StatelessWidget {
  const _EstimateCard({required this.sizeLabel, required this.detail});

  final String sizeLabel;
  final String detail;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        const Icon(
          Icons.storage_outlined,
          color: AppColors.secondaryText,
          size: 21,
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Estimated file size', style: TextStyle(fontSize: 11)),
              const SizedBox(height: 4),
              Text(
                detail,
                style: const TextStyle(
                  color: AppColors.secondaryText,
                  fontSize: 9,
                ),
              ),
            ],
          ),
        ),
        Text(
          sizeLabel,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
}

class _ExportComplete extends StatelessWidget {
  const _ExportComplete({
    required this.savedToGallery,
    required this.onShare,
    required this.isSharing,
    required this.onDone,
  });

  final bool savedToGallery;
  final VoidCallback onShare;
  final bool isSharing;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const SizedBox(height: 16),
      const Icon(Icons.check_circle, color: AppColors.primary, size: 48),
      const SizedBox(height: 10),
      const Text(
        'Video exported successfully',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 5),
      Text(
        savedToGallery
            ? 'Saved to Movies / CineRok'
            : 'Your video is ready to share.',
        style: const TextStyle(color: AppColors.secondaryText, fontSize: 12),
      ),
      const SizedBox(height: 20),
      SizedBox(
        width: double.infinity,
        height: 48,
        child: FilledButton.icon(
          onPressed: isSharing ? null : onShare,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.primaryText,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          icon: isSharing
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.share_outlined),
          label: const Text('Share Video'),
        ),
      ),
      const SizedBox(height: 8),
      TextButton(onPressed: onDone, child: const Text('Done')),
    ],
  );
}
