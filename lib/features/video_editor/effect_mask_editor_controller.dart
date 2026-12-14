import 'dart:ui' show Offset;

import 'package:flutter/foundation.dart';

class EffectMaskEditorController extends ChangeNotifier {
  bool isPaintingSelection = false;
  final List<List<Offset>> selectionStrokes = [];
  Map<String, Object?>? activeMask;
  bool canEditMask = false;
  bool keepMaskVisible = false;
  double selectionBrushSize = 0.05;
  VoidCallback? onAddKeyframe;
  List<Offset>? _currentStroke;

  List<Offset> get selectionPoints => [
    for (final stroke in selectionStrokes) ...stroke,
  ];
  Offset? get selectedPoint =>
      selectionPoints.isEmpty ? null : selectionPoints.last;

  bool get hasClosedSelection =>
      !isPaintingSelection && selectionPoints.isNotEmpty;

  void toggleBrushSelection() {
    if (isPaintingSelection) {
      isPaintingSelection = false;
    } else {
      selectionStrokes.clear();
      _currentStroke = null;
      isPaintingSelection = true;
    }
    notifyListeners();
  }

  void addBrushPoint(Offset point) {
    if (!isPaintingSelection) return;
    final normalized = Offset(
      point.dx.clamp(0.0, 1.0).toDouble(),
      point.dy.clamp(0.0, 1.0).toDouble(),
    );
    if (_currentStroke == null) {
      _currentStroke = <Offset>[];
      selectionStrokes.add(_currentStroke!);
    }
    if (_currentStroke!.isNotEmpty &&
        (_currentStroke!.last - normalized).distance < 0.002) {
      return;
    }
    _currentStroke!.add(normalized);
    notifyListeners();
  }

  void finishSelectionStroke() {
    if (_currentStroke == null) return;
    _currentStroke = null;
    notifyListeners();
  }

  void setSelectionBrushSize(double value) {
    final next = value.clamp(0.02, 0.12).toDouble();
    if (selectionBrushSize == next) return;
    selectionBrushSize = next;
    notifyListeners();
  }

  void clearSelection() {
    if (selectionStrokes.isEmpty && !isPaintingSelection) return;
    selectionStrokes.clear();
    _currentStroke = null;
    isPaintingSelection = false;
    notifyListeners();
  }

  void addKeyframe() {
    if (canEditMask) onAddKeyframe?.call();
  }

  void updateMask(Map<String, Object?>? mask) {
    if (identical(activeMask, mask)) return;
    activeMask = mask;
    notifyListeners();
  }

  void setCanEdit(bool value) {
    if (canEditMask == value) return;
    canEditMask = value;
    notifyListeners();
  }

  void setKeepMaskVisible(bool value) {
    if (keepMaskVisible == value) return;
    keepMaskVisible = value;
    if (!value && !canEditMask) activeMask = null;
    notifyListeners();
  }
}
