import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Theme-scoped display lists. Record once; transform and replay each frame.
/// The owning widget disposes these when the theme changes or it unmounts.
class CashflowWheel {
  CashflowWheel(ColorScheme colors) {
    support = _record((canvas) {
      final stand = Paint()
        ..color = colors.outlineVariant
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 3;
      canvas.drawPath(
        Path()
          ..moveTo(-34, 112)
          ..lineTo(-18, 83)
          ..lineTo(0, 0)
          ..lineTo(18, 83)
          ..lineTo(34, 112),
        stand,
      );
      canvas.drawLine(
        const Offset(-47, 113),
        const Offset(47, 113),
        stand..strokeWidth = 4,
      );
      canvas.drawOval(
        const Rect.fromLTWH(-50, 112, 100, 4),
        Paint()
          ..color = colors.onSurface.withValues(alpha: .06)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      );
    });
    rim = _record((canvas) {
      final track = Paint()..color = colors.primary.withValues(alpha: .07);
      canvas.drawCircle(Offset.zero, 102, track);
      track
        ..style = PaintingStyle.stroke
        ..color = colors.outlineVariant
        ..strokeWidth = 2;
      canvas.drawCircle(Offset.zero, 105, track);
      canvas.drawCircle(Offset.zero, 96, track);
    });
    rotor = _record((canvas) {
      final track = Paint()
        ..style = PaintingStyle.stroke
        ..color = colors.outlineVariant
        ..strokeWidth = 2;
      for (var i = 0; i < 32; i++) {
        final angle = i * math.pi / 16;
        canvas.drawLine(
          Offset(math.cos(angle) * 96, math.sin(angle) * 96),
          Offset(math.cos(angle) * 105, math.sin(angle) * 105),
          track,
        );
      }
      for (var i = 0; i < 64; i++) {
        final a = i * math.pi / 32;
        canvas.drawLine(
          Offset(math.cos(a) * 99, math.sin(a) * 99),
          Offset(math.cos(a + .012) * 102, math.sin(a + .012) * 102),
          Paint()
            ..color = colors.outlineVariant.withValues(alpha: .65)
            ..strokeWidth = .55,
        );
      }
      final spokes = Paint()
        ..color = colors.primary.withValues(alpha: .12)
        ..strokeWidth = 2;
      for (var i = 0; i < 6; i++) {
        final angle = i * math.pi / 3;
        canvas.drawLine(
          Offset.zero,
          Offset(math.cos(angle) * 96, math.sin(angle) * 96),
          spokes,
        );
      }
      canvas.drawCircle(Offset.zero, 6, Paint()..color = colors.surface);
      canvas.drawCircle(Offset.zero, 5, track);
      canvas.drawCircle(Offset.zero, 2, Paint()..color = colors.outline);
    });
  }

  late final ui.Picture support;
  late final ui.Picture rim;
  late final ui.Picture rotor;

  static ui.Picture _record(void Function(Canvas) draw) {
    final recorder = ui.PictureRecorder();
    draw(Canvas(recorder));
    return recorder.endRecording();
  }

  void dispose() {
    support.dispose();
    rim.dispose();
    rotor.dispose();
  }
}
