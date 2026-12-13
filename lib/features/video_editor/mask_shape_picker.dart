import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

class MaskShapePicker extends StatelessWidget {
  const MaskShapePicker({
    required this.selectedType,
    required this.onSelected,
    this.compact = false,
    super.key,
  });

  final String? selectedType;
  final ValueChanged<String> onSelected;
  final bool compact;

  static const _shapes = [
    ('circle', 'Circle'),
    ('rectangle', 'Rectangle'),
    ('ellipse', 'Ellipse'),
  ];

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final shape in _shapes) ...[
        if (shape != _shapes.first) SizedBox(width: compact ? 6 : 8),
        Expanded(
          child: _MaskShapeCard(
            type: shape.$1,
            label: shape.$2,
            selected: selectedType == shape.$1,
            compact: compact,
            onTap: () => onSelected(shape.$1),
          ),
        ),
      ],
    ],
  );
}

class _MaskShapeCard extends StatelessWidget {
  const _MaskShapeCard({
    required this.type,
    required this.label,
    required this.selected,
    required this.compact,
    required this.onTap,
  });

  final String type;
  final String label;
  final bool selected;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = selected ? AppColors.primary : AppColors.secondaryText;
    return Semantics(
      button: true,
      selected: selected,
      label: '$label mask',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: compact ? 60 : 72,
            decoration: BoxDecoration(
              color: selected
                  ? AppColors.primary.withValues(alpha: 0.13)
                  : AppColors.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected
                    ? AppColors.primary
                    : AppColors.divider.withValues(alpha: 0.75),
                width: selected ? 1.5 : 1,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CustomPaint(
                  size: Size(compact ? 27 : 32, compact ? 19 : 23),
                  painter: _MaskShapeIconPainter(
                    type: type,
                    color: accent,
                    fill: selected,
                  ),
                ),
                SizedBox(height: compact ? 3 : 5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? AppColors.primaryText : accent,
                    fontSize: compact ? 10 : 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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

class _MaskShapeIconPainter extends CustomPainter {
  const _MaskShapeIconPainter({
    required this.type,
    required this.color,
    required this.fill,
  });

  final String type;
  final Color color;
  final bool fill;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(1, 1, size.width - 2, size.height - 2);
    final path = switch (type) {
      'circle' =>
        Path()..addOval(
          Rect.fromCircle(
            center: size.center(Offset.zero),
            radius: size.height / 2 - 1,
          ),
        ),
      'rectangle' =>
        Path()
          ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(3))),
      _ => Path()..addOval(rect),
    };
    if (fill) {
      canvas.drawPath(path, Paint()..color = color.withValues(alpha: 0.2));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.7
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(covariant _MaskShapeIconPainter oldDelegate) =>
      oldDelegate.type != type ||
      oldDelegate.color != color ||
      oldDelegate.fill != fill;
}
