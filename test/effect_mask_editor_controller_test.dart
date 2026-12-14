import 'package:flutter_test/flutter_test.dart';
import 'package:cinerok/features/video_editor/effect_mask_editor_controller.dart';

void main() {
  group('EffectMaskEditorController brush selection', () {
    late EffectMaskEditorController controller;

    setUp(() {
      controller = EffectMaskEditorController();
      controller.toggleBrushSelection();
    });

    tearDown(() => controller.dispose());

    test('exposes the active stroke while the user is still drawing', () {
      controller.addBrushPoint(const Offset(0.2, 0.3));
      controller.addBrushPoint(const Offset(0.4, 0.5));

      expect(controller.selectionStrokes, hasLength(1));
      expect(controller.selectionStrokes.single, [
        const Offset(0.2, 0.3),
        const Offset(0.4, 0.5),
      ]);
      expect(controller.selectionPoints, controller.selectionStrokes.single);
    });

    test('keeps a finished stroke and starts the next stroke separately', () {
      controller.addBrushPoint(const Offset(0.2, 0.3));
      controller.finishSelectionStroke();
      controller.addBrushPoint(const Offset(0.6, 0.7));

      expect(controller.selectionStrokes, hasLength(2));
      expect(controller.selectionStrokes.first, [const Offset(0.2, 0.3)]);
      expect(controller.selectionStrokes.last, [const Offset(0.6, 0.7)]);
    });

    test('clamps brush points to the preview and clears active strokes', () {
      controller.addBrushPoint(const Offset(-0.2, 1.4));
      expect(controller.selectionPoints, [const Offset(0, 1)]);

      controller.clearSelection();

      expect(controller.selectionStrokes, isEmpty);
      expect(controller.isPaintingSelection, isFalse);
    });
  });
}
