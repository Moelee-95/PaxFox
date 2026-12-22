import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'cashflow_motion.dart';

/// Vector antagonist and app-supplied liability labels; no ledger data is read.
class CashflowCollector {
  CashflowCollector(List<String> labels) {
    updateLabels(labels);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawOval(
      const Rect.fromLTWH(-30, 109, 63, 7),
      Paint()
        ..color = const Color(0x33000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );
    final coat = Path()
      ..moveTo(-19, 26)
      ..quadraticBezierTo(0, 17, 18, 27)
      ..lineTo(25, 75)
      ..quadraticBezierTo(0, 84, -25, 74)
      ..close();
    canvas.drawPath(
      coat,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFF484052), Color(0xFF211E2B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ).createShader(const Rect.fromLTWH(-25, 22, 50, 58)),
    );
    canvas.drawPath(
      Path()
        ..moveTo(-11, 25)
        ..lineTo(0, 52)
        ..lineTo(10, 25)
        ..close(),
      Paint()..color = const Color(0xFFD9D3D0),
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, 29)
        ..lineTo(-4, 38)
        ..lineTo(-1, 53)
        ..lineTo(4, 38)
        ..close(),
      Paint()..color = const Color(0xFFA53445),
    );
    final seam = Paint()
      ..color = const Color(0xFF716479)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7;
    canvas.drawPath(
      Path()
        ..moveTo(-13, 26)
        ..lineTo(-7, 42)
        ..lineTo(-12, 46)
        ..lineTo(0, 56)
        ..lineTo(12, 44)
        ..lineTo(7, 41)
        ..lineTo(12, 26),
      seam,
    );
    final headRecorder = ui.PictureRecorder();
    final headCanvas = Canvas(headRecorder);
    final skin = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFD9B7A1), Color(0xFF9D796F)],
      ).createShader(const Rect.fromLTWH(-13, -9, 30, 36));
    headCanvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-4, 14, 11, 14),
        const Radius.circular(3),
      ),
      skin,
    );
    headCanvas.drawOval(const Rect.fromLTWH(-14, -9, 29, 34), skin);
    headCanvas.drawOval(const Rect.fromLTWH(-17, 4, 6, 10), skin);
    headCanvas.drawPath(
      Path()
        ..moveTo(-14, 1)
        ..quadraticBezierTo(-19, -15, 1, -14)
        ..quadraticBezierTo(17, -15, 16, 3)
        ..lineTo(9, -3)
        ..lineTo(4, 0)
        ..lineTo(-3, -5)
        ..close(),
      Paint()..color = const Color(0xFF29232C),
    );
    headCanvas.drawPath(
      Path()
        ..moveTo(10, 4)
        ..lineTo(22, 10)
        ..lineTo(11, 13),
      skin,
    );
    headCanvas.drawOval(
      const Rect.fromLTWH(-5, 7, 5, 3),
      Paint()..color = const Color(0xFFE9DBCE),
    );
    headCanvas.drawOval(
      const Rect.fromLTWH(5, 7, 5, 3),
      Paint()..color = const Color(0xFFE9DBCE),
    );
    headCanvas.drawPath(
      Path()
        ..moveTo(1, 24)
        ..lineTo(6, 28)
        ..lineTo(10, 22),
      Paint()
        ..color = const Color(0xFF3B2934)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    head = headRecorder.endRecording();
    final label = _text('Liabilities', 8.5, const Color(0xFFFFC5CD));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-23, 55, 48, 14),
        const Radius.circular(3),
      ),
      Paint()..color = const Color(0xFF211B28),
    );
    label.paint(canvas, Offset(-label.width / 2, 57));
    label.dispose();
    body = recorder.endRecording();
  }

  late final ui.Picture body;
  late final ui.Picture head;
  List<String> _labels = const [];
  final _labelImages = <ui.Image>[];
  final _labelPaint = Paint()..filterQuality = FilterQuality.low;
  final _labelSizes = <Size>[];

  void updateLabels(List<String> values) {
    final next = values
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (listEquals(next, _labels)) return;
    for (final picture in _labelImages) {
      picture.dispose();
    }
    _labelImages.clear();
    _labelSizes.clear();
    _labels = List.unmodifiable(next);
    for (final label in _labels) {
      final text = TextPainter(
        text: TextSpan(
          text: label,
          style: const TextStyle(
            fontFamily: 'PaxFoxRoboto',
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: Color(0xFFD52B3E),
          ),
        ),
        textDirection: _direction(label),
        maxLines: 1,
        ellipsis: '...',
      )..layout(maxWidth: 105);
      final size = text.size;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder)..scale(2);
      text.paint(canvas, Offset.zero);
      final picture = recorder.endRecording();
      _labelImages.add(
        picture.toImageSync(
          math.max(1, (size.width * 2).ceil()),
          math.max(1, (size.height * 2).ceil()),
        ),
      );
      picture.dispose();
      _labelSizes.add(size);
      text.dispose();
    }
  }

  static TextDirection _direction(String text) =>
      RegExp(r'[\u0590-\u08FF]').hasMatch(text)
      ? TextDirection.rtl
      : TextDirection.ltr;

  static TextPainter _text(String text, double size, Color color) =>
      TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: 'PaxFoxRoboto',
            fontSize: size,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  void paint(
    Canvas canvas, {
    required double strikeTime,
    required Offset target,
    required CashflowPressure pressure,
    required bool hit,
    required int visit,
  }) {
    // All impacts share the rat's pulse clock; recovery follows the last lash.
    final phase = pressure.strikePhase(strikeTime);
    final recoveryTime = strikeTime - pressure.extraStrikeTime;
    if (strikeTime < -.5 || recoveryTime > 2.5) return;
    final entry = Curves.easeOutCubic.transform(
      ((strikeTime + .5) / .5).clamp(0.0, 1.0),
    );
    final leaving = Curves.easeInCubic.transform(
      ((recoveryTime - 1.7) / .8).clamp(0.0, 1.0),
    );
    final x = -220 + 102 * entry - 102 * leaving;
    const scale = 1.05;
    const y = -5.0;
    final walking = entry < 1 || leaving > 0;
    final stride = walking
        ? math.sin(strikeTime * (22 + pressure.anger * 12))
        : 0.0;
    final striking =
        hit &&
        strikeTime >= 0 &&
        strikeTime < pressure.attackDuration &&
        phase < .4;
    final swing = striking
        ? math.sin((phase / .4) * math.pi) * (.4 + .6 * pressure.strikeStrength)
        : 0.0;
    final laughing =
        hit && strikeTime >= pressure.attackDuration && recoveryTime < 1.7;
    final laugh = laughing
        ? math.sin((strikeTime - pressure.attackDuration) * 23)
        : 0.0;
    final bob = walking ? -stride.abs() * 2 : -laugh.abs() * 1.1;
    canvas.save();
    canvas.translate(x, y + bob);
    canvas.scale(scale);
    final trousers = Paint()
      ..color = const Color(0xFF252331)
      ..strokeWidth = 11
      ..strokeCap = StrokeCap.round;
    final shoes = Paint()
      ..color = const Color(0xFF171923)
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round;
    for (final side in [-1, 1]) {
      final foot = Offset(
        side * 16.0 + stride * side * 10,
        106 - math.max(0.0, stride * side) * 7,
      );
      canvas.drawLine(
        Offset(side * 10.0, 70),
        Offset(foot.dx - stride * side * 4, 88),
        trousers,
      );
      canvas.drawLine(Offset(foot.dx - stride * side * 4, 88), foot, trousers);
      canvas.drawLine(
        foot + const Offset(-5, 1),
        foot + const Offset(9, 1),
        shoes,
      );
    }
    canvas.drawPicture(body);
    canvas.save();
    canvas.translate(0, 24);
    canvas.rotate(
      -swing * .1 +
          laugh * .09 +
          stride * .025 +
          (!hit ? math.sin(strikeTime * 9) * .025 * (1 - pressure.level) : 0),
    );
    canvas.translate(0, -24);
    canvas.drawPicture(head);
    final pupil = Paint()
      ..color = Color.lerp(
        const Color(0xFF8C2635),
        const Color(0xFF514D53),
        pressure.level,
      )!;
    canvas.drawCircle(const Offset(-1, 8), 1.2, pupil);
    canvas.drawCircle(const Offset(9, 8), 1.2, pupil);
    final expression = Paint()
      ..color = const Color(0xFF4A3038)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(-7, 5 - pressure.anger * 2),
      Offset(0, 5 + pressure.anger),
      expression,
    );
    canvas.drawLine(
      Offset(5, 5 + pressure.anger),
      Offset(11, 5 - pressure.anger * 3),
      expression,
    );
    final speaking = !hit && strikeTime >= .15 && strikeTime < 1.7;
    final syllable = speaking
        ? math.sin(strikeTime * (13 + pressure.voiceForce * 14)).abs()
        : 0.0;
    if (speaking) {
      canvas.drawOval(
        Rect.fromCenter(
          center: const Offset(6, 18),
          width: 5 + pressure.voiceForce * 6,
          height: 1.5 + syllable * (2 + pressure.voiceForce * 5),
        ),
        Paint()..color = const Color(0xFF542B36),
      );
    } else if (!laughing) {
      canvas.drawPath(
        Path()
          ..moveTo(-2, 17)
          ..quadraticBezierTo(6, 18 + pressure.anger * 3, 13, 16),
        expression..strokeWidth = 1,
      );
    }
    if (laughing) {
      canvas.drawOval(
        Rect.fromCenter(
          center: const Offset(6, 18),
          width: 11,
          height: 3 + laugh.abs() * 4,
        ),
        Paint()..color = const Color(0xFF542B36),
      );
      canvas.drawLine(
        const Offset(2, 16),
        const Offset(10, 15),
        Paint()
          ..color = const Color(0xFFF3DFCD)
          ..strokeWidth = 1.2,
      );
    }
    canvas.restore();
    final shoulder = const Offset(16, 30);
    final gesture = !hit && strikeTime >= 0 && strikeTime < 1.7
        ? math.sin(strikeTime * (8 + pressure.voiceForce * 9)) *
              (2 + pressure.voiceForce * 7)
        : 0.0;
    final elbow = Offset(28 + swing * 7, 43 - swing * 27 - gesture * .3);
    final hand = Offset(43 + swing * 10, 37 - swing * 38 - gesture);
    final arm = Path()
      ..moveTo(shoulder.dx, shoulder.dy)
      ..lineTo(elbow.dx, elbow.dy)
      ..lineTo(hand.dx, hand.dy);
    canvas.drawPath(
      arm,
      Paint()
        ..color = const Color(0xFF342D40)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 10,
    );
    canvas.drawCircle(hand, 4.5, Paint()..color = const Color(0xFFCEA38C));
    final handleEnd = hand + Offset(10 - swing * 9, -21);
    canvas.drawLine(
      hand + const Offset(-3, 6),
      handleEnd,
      Paint()
        ..color = const Color(0xFF69462C)
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      hand + const Offset(-3, 6),
      hand,
      Paint()
        ..color = const Color(0xFF25252B)
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round,
    );
    canvas.restore();
    if (!hit && strikeTime >= .15 && strikeTime < 1.7) {
      final voice = Paint()
        ..color = Color.lerp(
          const Color(0xFF8A8091),
          const Color(0xFFC74B53),
          pressure.voiceForce,
        )!
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7 + pressure.voiceForce;
      for (var i = 0; i < (pressure.voiceForce > .5 ? 3 : 1); i++) {
        final radius = 5.0 + i * 5;
        canvas.drawArc(
          Rect.fromCenter(
            center: Offset(x + 24, y + 18),
            width: radius,
            height: radius * 1.4,
          ),
          -.65,
          1.3,
          false,
          voice,
        );
      }
    }
    final root = handleEnd * scale + Offset(x, y + bob);
    final lash = Path()..moveTo(root.dx, root.dy);
    if (striking) {
      final reach = math.sin((phase / .4) * math.pi);
      final tip = Offset.lerp(root + const Offset(-25, 70), target, reach)!;
      lash.cubicTo(
        root.dx + 35,
        root.dy - 60 * (1 - reach),
        tip.dx - 40,
        tip.dy - 30,
        tip.dx,
        tip.dy,
      );
    } else {
      lash.cubicTo(root.dx - 18, root.dy + 20, x + 20, 85, x + 30, 106);
    }
    canvas.drawPath(
      lash,
      Paint()
        ..color = const Color(0xFF6D4735)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.5,
    );
    final emissionStart = hit ? .18 : .15;
    if (strikeTime >= emissionStart && _labelImages.isNotEmpty) {
      // Strikes emit from the rat; speech emits from the collector's mouth.
      // Both reuse the same cached, staggered fading stream.
      final origin = hit
          ? target + const Offset(5, -16)
          : Offset(x + 6 * scale, y + bob + 18 * scale);
      const lifetime = 1.45;
      final count = math.min(3, _labelImages.length);
      for (var word = 0; word < count; word++) {
        final age = strikeTime - emissionStart - word * .4;
        if (age < 0 || age >= lifetime) continue;
        final index = (visit * 3 + word) % _labelImages.length;
        final size = _labelSizes[index];
        final opacity = 1 - age / lifetime;
        canvas.save();
        canvas.translate(
          hit ? origin.dx - size.width / 2 : origin.dx + 5 + age * 10,
          origin.dy - age * 57,
        );
        final image = _labelImages[index];
        _labelPaint.color = Colors.white.withValues(alpha: opacity);
        canvas.drawImageRect(
          image,
          Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
          Offset.zero & size,
          _labelPaint,
        );
        canvas.restore();
      }
    }
  }

  void dispose() {
    body.dispose();
    head.dispose();
    for (final picture in _labelImages) {
      picture.dispose();
    }
  }
}
