import 'dart:math' as math;

import 'package:flutter/material.dart';

class CashflowScreen extends StatefulWidget {
  const CashflowScreen({super.key});

  @override
  State<CashflowScreen> createState() => _CashflowScreenState();
}

class _CashflowScreenState extends State<CashflowScreen> {
  double _progress = 50;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: _RatRace(progress: _progress / 100)),
        const SizedBox(height: 12),
        Text(
          _progress >= 100 ? 'Free from the race!' : 'Running toward freedom',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 20),
        LinearProgressIndicator(
          value: (_progress / 100).clamp(0.0, 1.0),
          semanticsLabel: 'Progress toward freedom',
          minHeight: 12,
          borderRadius: const BorderRadius.all(Radius.circular(12)),
        ),
        const SizedBox(height: 16),
        Text(
          'Test progress: ${_progress.round()}%',
          textAlign: TextAlign.center,
        ),
        Slider(
          key: const ValueKey('cashflow-progress-slider'),
          value: _progress,
          min: 0,
          max: 150,
          divisions: 150,
          label: '${_progress.round()}%',
          semanticFormatterCallback: (value) => '${value.round()} percent',
          onChanged: (value) => setState(() => _progress = value),
        ),
      ],
    ),
  );
}

class _RatRace extends StatefulWidget {
  const _RatRace({required this.progress});
  final double progress;

  @override
  State<_RatRace> createState() => _RatRaceState();
}

class _RatRaceState extends State<_RatRace> with TickerProviderStateMixin {
  late final _animation = AnimationController(vsync: this, duration: _duration);
  late final _escape = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4400),
  );

  late final _stumble = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );

  Duration get _duration => widget.progress >= 1
      ? const Duration(milliseconds: 2000)
      : Duration(
          milliseconds: (1400 + widget.progress.clamp(0.0, 1.0) * 2600).round(),
        );

  @override
  void didUpdateWidget(_RatRace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.progress == 0 && oldWidget.progress != 0) {
      if (!MediaQuery.disableAnimationsOf(context)) _stumble.repeat();
    } else if (widget.progress != 0 && oldWidget.progress == 0) {
      _stumble.reset();
    }
    if (oldWidget.progress < 1 && widget.progress >= 1) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _escape.value = 1;
      } else {
        _escape.forward(from: 0);
      }
    } else if (widget.progress < 1 && oldWidget.progress >= 1) {
      _escape.reset();
    }
    if (oldWidget.progress != widget.progress) {
      _animation.duration = _duration;
      if (!MediaQuery.disableAnimationsOf(context)) _animation.repeat();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _animation.stop();
      _escape.stop();
      _stumble.stop();
      if (widget.progress >= 1) _escape.value = 1;
    } else if (!_animation.isAnimating) {
      _animation.repeat();
      if (widget.progress >= 1 && _escape.value < 1) _escape.forward();
      if (widget.progress == 0 && !_stumble.isAnimating) _stumble.repeat();
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    _escape.dispose();
    _stumble.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.progress >= 1
        ? 'Rat escapes, becomes human, kicks the wheel away and celebrates in the center'
        : 'Rat ${widget.progress < .35
              ? 'bounding'
              : widget.progress < .75
              ? 'jogging'
              : 'walking'} inside a wheel; speed decreases as progress increases',
    image: true,
    child: RepaintBoundary(
      child: SizedBox(
        width: 320,
        height: 260,
        child: CustomPaint(
          painter: _RatRacePainter(
            animation: _animation,
            escape: _escape,
            stumble: _stumble,
            colors: Theme.of(context).colorScheme,
            happy: widget.progress >= 1,
            progress: widget.progress,
          ),
        ),
      ),
    ),
  );
}

class _RatRacePainter extends CustomPainter {
  _RatRacePainter({
    required this.animation,
    required this.colors,
    required this.happy,
    required this.escape,
    required this.progress,
    required this.stumble,
  }) : super(repaint: Listenable.merge([animation, escape, stumble]));

  final Animation<double> animation;
  final Animation<double> escape;
  final Animation<double> stumble;
  final ColorScheme colors;
  final bool happy;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = math.min(size.width, size.height) / 240;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    // Shared timing keeps planted paws locked to the rotating inner rim.
    final time = animation.value;
    final gait = time * math.pi * 8;
    final cycle = (time * 4) % 1;
    // A half-turn per loop is seamless for both the spokes and the treads.
    // Each hind-leg push adds speed; the wheel coasts between pushes.
    double wheelAngle(double t) =>
        math.pi * t - .025 * math.sin(t * math.pi * 8);
    final exit = happy ? escape.value : 0.0;
    final wheelShift = Curves.easeInOut.transform((exit / .45).clamp(0.0, 1.0));
    final kickedAway = Curves.easeIn.transform(
      ((exit - .86) / .14).clamp(0.0, 1.0),
    );
    final moveToCenter = Curves.easeInOut.transform(
      ((exit - .90) / .10).clamp(0.0, 1.0),
    );
    final fall = progress == 0
        ? ((stumble.value - .72) / .28).clamp(0.0, 1.0)
        : 0.0;
    // At 0% a normal loop lasts 1.4s; a full wheel turn takes 2.8s.
    // Allow 0.28s to lose footing, 2.8s riding on the back, and 0.28s to rise.
    final eventSeconds = fall * 3.36;
    final catchOn = Curves.easeInOut.transform(
      (eventSeconds / .28).clamp(0.0, 1.0),
    );
    final release = Curves.easeInOut.transform(
      ((eventSeconds - 3.08) / .28).clamp(0.0, 1.0),
    );
    final carried = catchOn * (1 - release);
    final rideSeconds = (eventSeconds - .28).clamp(0.0, 2.8);
    final rideStart = time - rideSeconds / 1.4;
    final orbitAngle = wheelAngle(time) - wheelAngle(rideStart);
    // The stumble never drives or retimes the wheel's existing motion.
    final rotation = wheelAngle(time) * (1 - wheelShift);
    if (happy) {
      canvas.saveLayer(
        const Rect.fromLTWH(-160, -130, 320, 260),
        Paint()..color = Colors.white.withValues(alpha: 1 - kickedAway),
      );
      canvas.translate(
        -38 * wheelShift - kickedAway * 190,
        -10 * wheelShift - math.sin(kickedAway * math.pi / 2) * 35,
      );
      canvas.scale(1 - .34 * wheelShift);
    } else {
      canvas.save();
    }
    final track = Paint()..color = colors.primary.withValues(alpha: .07);
    canvas.drawCircle(Offset.zero, 102, track);
    track
      ..style = PaintingStyle.stroke
      ..color = colors.outlineVariant
      ..strokeWidth = 2;
    canvas.drawCircle(Offset.zero, 105, track);
    canvas.drawCircle(Offset.zero, 96, track);
    canvas.save();
    canvas.rotate(rotation - kickedAway * math.pi * 3);
    for (var i = 0; i < 32; i++) {
      final angle = i * math.pi / 16;
      canvas.drawLine(
        Offset(math.cos(angle) * 96, math.sin(angle) * 96),
        Offset(math.cos(angle) * 105, math.sin(angle) * 105),
        track,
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
    canvas.drawCircle(Offset.zero, 5, track);
    canvas.restore();

    canvas.restore();
    if (happy && exit >= .55) {
      final morph = Curves.easeInOut.transform(
        ((exit - .55) / .25).clamp(0.0, 1.0),
      );
      if (morph < 1) {
        canvas.saveLayer(
          const Rect.fromLTWH(-150, -120, 300, 240),
          Paint()..color = Colors.white.withValues(alpha: 1 - morph),
        );
        _dance(canvas, time);
        canvas.restore();
      }
      if (morph > 0) {
        canvas.saveLayer(
          const Rect.fromLTWH(-150, -120, 300, 240),
          Paint()..color = Colors.white.withValues(alpha: morph),
        );
        _human(canvas, time, morph, exit, moveToCenter);
        canvas.restore();
      }
      if (exit >= .65) {
        _celebrate(
          canvas,
          ((exit - .65) / .35).clamp(0.0, 1.0),
          centerX: 76 * (1 - moveToCenter),
        );
      }
      canvas.restore();
      return;
    }

    double blend(double start, double end) => Curves.easeInOut.transform(
      ((progress - start) / (end - start)).clamp(0.0, 1.0),
    );
    final jog = happy ? 0.0 : blend(.25, .60);
    final walk = happy ? 0.0 : blend(.60, .90);
    final boundWeight = 1 - jog;
    final stride = math.sin(gait);
    final flight = ((cycle - .68) / .32).clamp(0.0, 1.0);
    final hop = math.sin(flight * math.pi) * boundWeight;
    final compression = math.max(0.0, math.cos(gait)) * boundWeight;
    final runOut = Curves.easeIn.transform((exit / .55).clamp(0.0, 1.0));
    // Back against the inner rim, paws facing inward while struggling.
    // After the full revolution, roll upright and scramble back into the run.
    final tuck = carried;
    final landing = math.sin(release * math.pi);
    final runningX = 1.5 * math.sin(gait) + 83 * runOut;
    final runningY =
        73 -
        hop * 6 -
        math.sin(gait * 2) * jog * (1 - walk * .8) * .8 -
        9 * runOut;
    final bodyX =
        runningX * (1 - carried) - math.sin(orbitAngle) * 81 * carried;
    final bodyY =
        runningY * (1 - carried) +
        math.cos(orbitAngle) * 81 * carried +
        landing * 3;
    final pitch =
        math.sin(gait) * (.065 * boundWeight + .012 * jog) * (1 - carried) +
        orbitAngle +
        math.pi * carried +
        math.sin(release * math.pi * 4) * math.sin(release * math.pi) * .22;
    final sx = 1.15 * (1 + compression * .035);
    final sy = 1.15 * (1 - compression * .06 - landing * .08);
    canvas.translate(bodyX, bodyY);
    canvas.rotate(pitch);
    canvas.scale(sx, sy);

    Offset relativeToBody(Offset point) {
      final dx = point.dx - bodyX;
      final dy = point.dy - bodyY;
      return Offset(
        (dx * math.cos(pitch) + dy * math.sin(pitch)) / sx,
        (-dx * math.sin(pitch) + dy * math.cos(pitch)) / sy,
      );
    }

    final feet = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final far in [true, false]) {
      feet.color = far
          ? colors.secondary.withValues(alpha: .4)
          : colors.onSurface;
      feet.strokeWidth = far ? 2.2 : 2.6;
      for (final front in [false, true]) {
        // Bound in pairs, then diagonal jogging pairs, then four-beat walking.
        final boundStart = front ? 0.0 : .36;
        final jogStart = front ? (far ? .5 : 0.0) : (far ? 0.0 : .5);
        final walkStart = front ? (far ? .5 : 0.0) : (far ? .25 : .75);
        final start =
            boundStart +
            (jogStart - boundStart) * jog +
            (walkStart - jogStart) * walk;
        // Overlapping stance keeps paws grounded during a walk: no flight phase.
        final stance = (front ? .30 : .32) * (1 - jog) + .52 * jog + .18 * walk;
        final phase = (cycle - start + 1) % 1;
        final touchdown = time - phase / 4;
        final landingAngle = math.acos((front ? 27.0 : -3.0) / 96);
        Offset rim(double angle) =>
            Offset(96 * math.cos(angle), 96 * math.sin(angle));
        Offset pawWorld;
        if (phase <= stance) {
          // No sliding: the paw follows the same piece of rim throughout push-off.
          pawWorld = rim(landingAngle + rotation - wheelAngle(touchdown));
        } else {
          final swing = (phase - stance) / (1 - stance);
          final release = rim(
            landingAngle +
                wheelAngle(touchdown + stance / 4) -
                wheelAngle(touchdown),
          );
          final landing = rim(landingAngle);
          final ease = swing * swing * (3 - 2 * swing);
          pawWorld =
              Offset.lerp(release, landing, ease)! -
              Offset(0, math.sin(swing * math.pi) * (16 - jog * 6 - walk * 6));
        }
        if (happy) {
          final step = math.sin(gait + (front ? 0 : math.pi));
          pawWorld = Offset(
            bodyX + (front ? 13 : -14) + step * 8,
            bodyY + 21 - math.max(0.0, -step) * 8,
          );
        }
        if (walk > 0 && !happy) {
          // Short walking steps stay beneath each shoulder/hip. Preserve the
          // existing wheel and faster gaits, including the paw's recovery lift.
          final anchorX = bodyX + (front ? 12 : -13) * sx;
          final compactX = anchorX + (pawWorld.dx - anchorX) * .4;
          final x = pawWorld.dx + (compactX - pawWorld.dx) * walk;
          double rimY(double x) => math.sqrt(math.max(0.0, 96 * 96 - x * x));
          final lift = math.max(0.0, rimY(pawWorld.dx) - pawWorld.dy);
          pawWorld = Offset(x, rimY(x) - lift);
        }
        final plantedPaw =
            relativeToBody(pawWorld) + Offset(far ? -2 : 1, far ? -1 : 0);
        final struggle = math.sin(gait * 2 + (front ? 0 : math.pi));
        final paw = Offset.lerp(
          plantedPaw,
          Offset((front ? 13 : -12) + struggle * 4, 12 + struggle * 6),
          tuck,
        )!;
        final hip = Offset(front ? 12 : -13, 6);
        final knee = Offset(
          front ? hip.dx - 4 : hip.dx + 7,
          (hip.dy + paw.dy) * .5 - (phase > stance ? 4 : 0),
        );
        final wrist = paw + const Offset(-1, -2);
        _limb(canvas, hip, knee, wrist, hind: !front, opacity: far ? .55 : 1);
        _paw(
          canvas,
          paw,
          angle: phase <= stance ? -.08 : -.45,
          gripping: phase <= stance,
          opacity: far ? .55 : 1,
        );
      }
    }
    feet
      ..color = colors.secondary
      ..strokeWidth = 2;
    final tail = Path()
      ..moveTo(-17, 0)
      ..cubicTo(-29, -3, -31, 13 + stride * 3, -42, 9);
    canvas.drawPath(tail, feet..style = PaintingStyle.stroke);
    final fur = Paint()
      ..shader = const RadialGradient(
        center: Alignment(-.25, -.5),
        radius: 1.2,
        colors: [Colors.white, Color(0xFFF4F3F0), Color(0xFFCACDD2)],
      ).createShader(const Rect.fromLTWH(-23, -14, 54, 30));
    final furOutline = Paint()
      ..color = const Color(0xFF8B929B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final head = Path()
      ..moveTo(8, -10)
      ..quadraticBezierTo(23, -10, 30, 1)
      ..quadraticBezierTo(20, 11, 8, 9)
      ..close();
    final silhouette = Path.combine(
      PathOperation.union,
      Path()..addOval(const Rect.fromLTWH(-21, -12, 37, 24)),
      head,
    );
    canvas.drawPath(silhouette, fur);
    canvas.drawPath(silhouette, furOutline);
    // Shoulder, haunch and fine coat strokes give the white body volume.
    final detail = Paint()
      ..color = const Color(0xFFB5BAC1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .6;
    canvas.drawArc(
      const Rect.fromLTWH(-18, -8, 18, 19),
      -.8,
      1.7,
      false,
      detail,
    );
    canvas.drawArc(
      const Rect.fromLTWH(2, -7, 10, 17),
      -1.2,
      1.4,
      false,
      detail,
    );
    for (var i = 0; i < 7; i++) {
      final x = -15.0 + i * 3.5;
      canvas.drawLine(Offset(x, -7), Offset(x + 2, -9), detail);
    }
    canvas.drawCircle(const Offset(10, -9), 7, fur);
    canvas.drawCircle(const Offset(10, -9), 7, furOutline);
    canvas.drawCircle(
      const Offset(10, -9),
      4,
      Paint()..color = const Color(0xFFF2CED3),
    );
    canvas.drawCircle(
      const Offset(21, -3),
      2,
      Paint()..color = const Color(0xFF30343B),
    );
    canvas.drawCircle(
      const Offset(21.5, -3.5),
      .65,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(
      const Offset(29, 1),
      2.5,
      Paint()..color = const Color(0xFFD695A1),
    );
    final whiskers = Paint()
      ..color = colors.onSurfaceVariant
      ..strokeWidth = 1;
    canvas.drawLine(const Offset(25, 2), const Offset(34, -4), whiskers);
    canvas.drawLine(const Offset(25, 3), const Offset(35, 6), whiskers);
    canvas.drawLine(const Offset(24, 2), const Offset(36, 1), whiskers);
    canvas.drawArc(const Rect.fromLTWH(21, 2, 7, 5), .2, 1.8, false, whiskers);
    canvas.restore();
  }

  void _limb(
    Canvas canvas,
    Offset root,
    Offset joint,
    Offset tip, {
    bool hind = false,
    double opacity = 1,
  }) {
    final outline = Paint()
      ..color = const Color(0xFF9299A2).withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .65;
    final fill = Paint()
      ..shader =
          LinearGradient(
            colors: [
              const Color(0xFFFBFAF7).withValues(alpha: opacity),
              const Color(0xFFD2D6DB).withValues(alpha: opacity),
            ],
          ).createShader(
            Rect.fromPoints(
              root - const Offset(5, 5),
              tip + const Offset(5, 5),
            ),
          );
    void segment(Offset a, Offset b, double startWidth, double endWidth) {
      final delta = b - a;
      final length = delta.distance;
      if (length < .01) return;
      final normal = Offset(-delta.dy / length, delta.dx / length);
      final a1 = a + normal * startWidth / 2;
      final a2 = a - normal * startWidth / 2;
      final b1 = b + normal * endWidth / 2;
      final b2 = b - normal * endWidth / 2;
      final shape = Path()
        ..moveTo(a1.dx, a1.dy)
        ..quadraticBezierTo(
          (a1.dx + b1.dx) / 2 + normal.dx * .4,
          (a1.dy + b1.dy) / 2 + normal.dy * .4,
          b1.dx,
          b1.dy,
        )
        ..quadraticBezierTo(
          b.dx + delta.dx / length,
          b.dy + delta.dy / length,
          b2.dx,
          b2.dy,
        )
        ..lineTo(a2.dx, a2.dy)
        ..quadraticBezierTo(
          a.dx - delta.dx / length,
          a.dy - delta.dy / length,
          a1.dx,
          a1.dy,
        )
        ..close();
      canvas.drawPath(shape, fill);
      canvas.drawPath(shape, outline);
    }

    // A fuller haunch tapers through the knee into a slender ankle.
    segment(root, joint, hind ? 7 : 4.5, hind ? 4 : 2.8);
    segment(joint, tip, hind ? 3.5 : 2.6, 1.4);
    canvas.drawCircle(joint, hind ? 1.6 : 1.1, fill);
  }

  void _paw(
    Canvas canvas,
    Offset wrist, {
    required double angle,
    required bool gripping,
    double opacity = 1,
  }) {
    canvas.save();
    canvas.translate(wrist.dx, wrist.dy);
    canvas.rotate(angle);
    canvas.scale(.68);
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
    canvas.restore();
  }

  void _dance(Canvas canvas, double time) {
    final beat = math.sin(time * math.pi * 4);
    canvas.save();
    canvas.translate(83, 42 - beat.abs() * 6);
    canvas.rotate(beat * .12);
    final line = Paint()
      ..color = const Color(0xFF7F8790)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final pink = Paint()..color = const Color(0xFFE1ABB4);
    final tail = Path()
      ..moveTo(-9, 12)
      ..cubicTo(-44, 16, -33, 38 + beat * 7, -51, 27);
    canvas.drawPath(tail, line..color = const Color(0xFFDCA7B1));
    line.color = const Color(0xFF7F8790);
    for (final side in [-1.0, 1.0]) {
      final shoulder = Offset(side * 11, -13);
      final elbow = Offset(side * (18 + beat * side * 1.5), -18);
      final wrist = Offset(side * 19, -26 + beat * side * 4);
      _limb(canvas, shoulder, elbow, wrist);
      _paw(
        canvas,
        wrist,
        angle: -math.pi / 2 + side * (.25 + beat * .18),
        gripping: false,
      );
      final lift = math.max(0.0, beat * side) * 5;
      final hip = Offset(side * 7, 13);
      final knee = Offset(side * 12, 20 - lift * .4);
      final ankle = Offset(side * 10, 26 - lift);
      _limb(canvas, hip, knee, ankle, hind: true);
      _paw(canvas, ankle, angle: side < 0 ? math.pi : 0, gripping: false);
    }
    final body = Paint()
      ..shader = const RadialGradient(colors: [Colors.white, Color(0xFFCFD2D7)])
          .createShader(const Rect.fromLTWH(-16, -25, 32, 47));
    canvas.drawOval(const Rect.fromLTWH(-15, -23, 30, 46), body);
    canvas.drawOval(const Rect.fromLTWH(-15, -23, 30, 46), line);
    for (final side in [-1.0, 1.0]) {
      canvas.drawCircle(
        Offset(side * 13, -46),
        9,
        Paint()..color = Colors.white,
      );
      canvas.drawCircle(Offset(side * 13, -46), 9, line);
      canvas.drawCircle(Offset(side * 13, -46), 5.5, pink);
    }
    canvas.drawOval(const Rect.fromLTWH(-18, -49, 36, 30), body);
    canvas.drawOval(const Rect.fromLTWH(-18, -49, 36, 30), line);
    for (final side in [-1.0, 1.0]) {
      canvas.drawArc(
        Rect.fromCenter(center: Offset(side * 7, -37), width: 7, height: 5),
        math.pi,
        math.pi,
        false,
        line,
      );
      for (var i = 0; i < 3; i++) {
        canvas.drawLine(
          Offset(side * 9, -29.0 + i),
          Offset(side * 26, -33.0 + i * 5),
          line..strokeWidth = .8,
        );
      }
    }
    canvas.drawOval(const Rect.fromLTWH(-3, -31, 6, 4), pink);
    canvas.drawArc(
      const Rect.fromLTWH(-5, -28, 10, 7),
      0,
      math.pi,
      false,
      line..strokeWidth = 1.5,
    );
    canvas.restore();
    final spark = Paint()..color = colors.primary.withValues(alpha: .75);
    for (var i = 0; i < 5; i++) {
      final x = 60.0 + i * 12;
      final y = -42.0 - math.sin(time * math.pi * 2 + i) * 8;
      canvas.drawCircle(Offset(x, y), 1.5 + (i % 2), spark);
    }
  }

  void _human(
    Canvas canvas,
    double time,
    double morph,
    double exit,
    double centered,
  ) {
    final beat = math.sin(time * math.pi * 4);
    canvas.save();
    final windup = Curves.easeInOut.transform(
      ((exit - .80) / .04).clamp(0.0, 1.0),
    );
    final strike = Curves.easeOut.transform(
      ((exit - .84) / .02).clamp(0.0, 1.0),
    );
    final retract = Curves.easeInOut.transform(
      ((exit - .87) / .04).clamp(0.0, 1.0),
    );
    final kick = strike * (1 - retract);
    canvas.translate(
      83 * (1 - centered),
      46 - beat.abs() * 4 * (1 - windup + centered),
    );
    canvas.rotate(beat * .07 * (1 - kick) + kick * .10);
    canvas.scale(.85 + .15 * morph);
    final skin = Paint()..color = const Color(0xFFE4B89A);
    final outline = Paint()
      ..color = const Color(0xFF70564C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final limbs = Paint()
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6;
    for (final side in [-1.0, 1.0]) {
      final arm = Path()
        ..moveTo(side * 10, -19)
        ..lineTo(side * 23, -29 + beat * side * 4)
        ..lineTo(side * 26, -47 + beat * side * 4);
      canvas.drawPath(arm, limbs..color = skin.color);
      canvas.drawCircle(Offset(side * 26, -47 + beat * side * 4), 3.5, skin);
      final danceFoot = Offset(side * 12, 30 - math.max(0.0, beat * side) * 7);
      final tuckedFoot = Offset.lerp(
        danceFoot,
        const Offset(2, 13),
        windup * (1 - strike),
      )!;
      final foot = side < 0
          ? Offset.lerp(tuckedFoot, const Offset(-62, -24), kick)!
          : danceFoot;
      final knee = side < 0
          ? Offset.lerp(const Offset(-10, 20), const Offset(-29, -12), kick)!
          : const Offset(10, 20);
      final leg = Path()
        ..moveTo(side * 6, 7)
        ..lineTo(knee.dx, knee.dy)
        ..lineTo(foot.dx, foot.dy);
      canvas.drawPath(
        leg,
        limbs
          ..color = const Color(0xFF334963)
          ..strokeWidth = 7,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: foot + Offset(side * 2, 2),
            width: 13,
            height: 6,
          ),
          const Radius.circular(3),
        ),
        Paint()..color = const Color(0xFF28303B),
      );
      limbs.strokeWidth = 6;
    }
    final shirt = Path()
      ..moveTo(-11, -23)
      ..quadraticBezierTo(0, -28, 11, -23)
      ..lineTo(13, 8)
      ..quadraticBezierTo(0, 13, -13, 8)
      ..close();
    canvas.drawPath(shirt, Paint()..color = colors.primary);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-3, -32, 6, 10),
        const Radius.circular(2),
      ),
      skin,
    );
    canvas.drawOval(const Rect.fromLTWH(-12, -55, 24, 29), skin);
    canvas.drawOval(const Rect.fromLTWH(-12, -55, 24, 29), outline);
    final hair = Path()
      ..moveTo(-12, -41)
      ..lineTo(-13, -50)
      ..quadraticBezierTo(-9, -62, 5, -56)
      ..quadraticBezierTo(15, -54, 12, -42)
      ..lineTo(7, -50)
      ..quadraticBezierTo(-3, -46, -9, -50)
      ..close();
    canvas.drawPath(hair, Paint()..color = const Color(0xFF44332E));
    for (final side in [-1.0, 1.0]) {
      canvas.drawArc(
        Rect.fromCenter(center: Offset(side * 5, -42), width: 5, height: 4),
        math.pi,
        math.pi,
        false,
        outline,
      );
    }
    canvas.drawArc(
      const Rect.fromLTWH(-5, -39, 10, 7),
      0,
      math.pi,
      false,
      outline..strokeWidth = 1.4,
    );
    canvas.restore();
  }

  void _celebrate(Canvas canvas, double burst, {double centerX = 76}) {
    final palette = [
      colors.primary,
      const Color(0xFFE9B949),
      const Color(0xFF66BDA0),
      const Color(0xFFDD7797),
    ];
    for (var i = 0; i < 24; i++) {
      final angle = -math.pi + i * math.pi / 24;
      final distance = 10 + burst * (40 + (i % 5) * 9);
      final point = Offset(
        centerX + math.cos(angle) * distance,
        -16 + math.sin(angle) * distance + burst * burst * 20,
      );
      canvas.save();
      canvas.translate(point.dx, point.dy);
      canvas.rotate(i + burst * 5);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-1.5, -3, 3, 6),
          const Radius.circular(.5),
        ),
        Paint()
          ..color = palette[i % palette.length].withValues(
            alpha: 1 - burst * .6,
          ),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_RatRacePainter oldDelegate) =>
      oldDelegate.colors != colors ||
      oldDelegate.animation != animation ||
      oldDelegate.happy != happy ||
      oldDelegate.progress != progress ||
      oldDelegate.stumble != stumble ||
      oldDelegate.escape != escape;
}
