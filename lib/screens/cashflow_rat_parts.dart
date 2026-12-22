import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Immutable paw/ear display lists avoid rebuilding paths, paints and shaders.
class CashflowRatParts {
  CashflowRatParts() {
    _cacheEars();
    for (final far in [false, true]) {
      for (final gripping in [false, true]) {
        final opacity = far ? .55 : 1.0;
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        final skin = Paint()
          ..color = const Color(0xFFE7BBC0).withValues(alpha: opacity);
        final crease = Paint()
          ..color = const Color(0xFFB7818D).withValues(alpha: opacity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .55
          ..strokeCap = StrokeCap.round;
        canvas.drawOval(const Rect.fromLTWH(-2, -2, 5, 3.6), skin);
        // Four slender digits, with gently curled tips when gripping the rim.
        for (var i = 0; i < 4; i++) {
          final y = -1.6 + i * .95;
          final length = (i == 0 || i == 3) ? 3.0 : 4.0;
          final finger = Path()
            ..moveTo(1, y)
            ..quadraticBezierTo(
              3.2,
              y - .45,
              2 + length,
              y + (gripping ? .7 : -.25),
            );
          canvas.drawPath(
            finger,
            Paint()
              ..color = skin.color
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeWidth = 1.05,
          );
          canvas.drawPath(finger, crease);
          canvas.drawLine(
            Offset(2 + length, y + (gripping ? .7 : -.25)),
            Offset(2.8 + length, y + (gripping ? 1 : -.4)),
            Paint()
              ..color = const Color(0xFFF8EDE5).withValues(alpha: opacity)
              ..strokeWidth = .65,
          );
        }
        canvas.drawArc(
          const Rect.fromLTWH(-.5, -1.2, 2, 2),
          -.8,
          1.7,
          false,
          crease,
        );

        _paws.add(recorder.endRecording());
      }
    }
  }
  static final earOuter = Path()
    ..moveTo(-2, 4)
    ..cubicTo(-6, 1, -7, -7, -3, -10)
    ..cubicTo(1, -13, 6, -9, 5, -4)
    ..quadraticBezierTo(5, 1, 1, 4)
    ..close();
  static final earFold = Path()
    ..moveTo(-1, 2)
    ..cubicTo(-4, -2, -4, -7, -1, -8)
    ..cubicTo(3, -9, 3, -3, 1, -1)
    ..quadraticBezierTo(-1, -3, -1, 2);
  final _ears = <ui.Picture>[];
  void _cacheEars() {
    for (final opacity in [.65, 1.0]) {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      final outer = earOuter;
      canvas.drawPath(
        outer,
        Paint()
          ..shader = LinearGradient(
            colors: [
              const Color(0xFFF9E6E2).withValues(alpha: opacity),
              const Color(0xFFC796A0).withValues(alpha: opacity),
            ],
          ).createShader(const Rect.fromLTWH(-6, -11, 12, 16)),
      );
      canvas.drawPath(
        outer,
        Paint()
          ..color = const Color(0xFF9B858C).withValues(alpha: opacity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .7,
      );
      final fold = earFold;
      canvas.drawPath(
        fold,
        Paint()
          ..color = const Color(0xFFB77D8A).withValues(alpha: opacity * .7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .8,
      );
      canvas.drawLine(
        const Offset(-3, -7),
        const Offset(-2, -4),
        Paint()
          ..color = Colors.white.withValues(alpha: opacity * .7)
          ..strokeWidth = .7,
      );

      _ears.add(recorder.endRecording());
    }
  }

  void paintEar(Canvas canvas, double x, double y, double tilt, bool far) {
    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(tilt);
    canvas.drawPicture(_ears[far ? 0 : 1]);
    canvas.restore();
  }

  final _paws = <ui.Picture>[];

  void paintPaw(
    Canvas canvas,
    Offset wrist, {
    required double angle,
    required bool gripping,
    required bool far,
  }) {
    canvas.save();
    canvas.translate(wrist.dx, wrist.dy);
    canvas.rotate(angle);
    canvas.scale(.68);
    canvas.drawPicture(_paws[(far ? 2 : 0) + (gripping ? 1 : 0)]);
    canvas.restore();
  }

  void dispose() {
    for (final picture in _ears) {
      picture.dispose();
    }
    for (final picture in _paws) {
      picture.dispose();
    }
  }
}
