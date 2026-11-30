import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The CineRok CR monogram, drawn as vectors so it stays crisp at any size.
///
/// The geometry matches `cinerok-logo-e-cr.svg` exactly (viewBox
/// 348 138 878 700): the C with its vertical top cut and diagonal bottom cut,
/// interlocked with the R (top bar, bowl, middle bar, diagonal leg).
/// No text is part of the mark itself — the app name is shown separately
/// next to it in the UI.
class CineRokLogo extends StatelessWidget {
  const CineRokLogo({super.key, this.height = 38});

  final double height;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'CineRok logo',
      child: SizedBox(
        width: height * 878 / 700,
        height: height,
        child: const CustomPaint(painter: _CineRokLogoPainter()),
      ),
    );
  }
}

class _CineRokLogoPainter extends CustomPainter {
  const _CineRokLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 878;
    final paint = Paint()..color = AppColors.primary;
    canvas.save();
    canvas.translate(-348 * scale, -138 * scale);
    canvas.scale(scale);

    // C: outer arc (top to bottom, through the left), diagonal bottom cut,
    // inner arc (bottom to top, through the left), vertical top cut.
    final c = Path()
      ..moveTo(711, 158.3)
      ..arcTo(
        Rect.fromCircle(center: const Offset(698, 488), radius: 330),
        -1.5314,
        -3.8497,
        false,
      )
      ..lineTo(827.6, 653.3)
      ..arcTo(
        Rect.fromCircle(center: const Offset(698, 488), radius: 210),
        0.9057,
        3.869,
        false,
      )
      ..close();
    canvas.drawPath(c, paint);

    // R top bar.
    canvas.drawRect(const Rect.fromLTWH(778, 158, 232, 118), paint);

    // R bowl: outer arc down the right side, then the hollow's
    // D-shaped inner arc back up. The closing edge hides under the top bar.
    final bowl = Path()
      ..moveTo(1000, 158)
      ..arcTo(
        Rect.fromCircle(center: const Offset(1000, 356), radius: 198),
        -math.pi / 2,
        2.1616,
        false,
      )
      ..lineTo(976, 466)
      ..arcTo(
        Rect.fromCircle(center: const Offset(976, 371), radius: 95),
        math.pi / 2,
        -math.pi,
        false,
      )
      ..close();
    canvas.drawPath(bowl, paint);

    // R middle bar: flat top, rounded bottom-right corner, diagonal
    // left edge (the leg's upper edge).
    final bar = Path()
      ..moveTo(782, 466)
      ..lineTo(1177, 466)
      ..arcTo(
        Rect.fromCircle(center: const Offset(1011, 395), radius: 180.5),
        0.4043,
        1.1666,
        false,
      )
      ..lineTo(850, 554)
      ..close();
    canvas.drawPath(bar, paint);

    // R leg.
    final leg = Path()
      ..moveTo(850, 554)
      ..lineTo(1055, 818)
      ..lineTo(1206, 818)
      ..lineTo(1002, 554)
      ..close();
    canvas.drawPath(leg, paint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
