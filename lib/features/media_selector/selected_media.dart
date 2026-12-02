import '../../models/media_asset.dart';

class SelectedMedia {
  const SelectedMedia({
    required this.sourcePath,
    required this.name,
    required this.type,
    this.isTemporary = false,
    this.durationMs,
  });

  final String sourcePath;
  final String name;
  final MediaType type;
  final bool isTemporary;
  final int? durationMs;
}
