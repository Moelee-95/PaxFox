import 'dart:math' as math;

import 'package:flutter/material.dart';

// Time to the landing, shared by the event clock and the painter.
double _landingSeconds(double progress) {
  final level = progress.clamp(0.0, .5);
  final turns = (3 - level * 4).roundToDouble();
  final loop = 1.4 + level * 2.6;
  final duration = turns * 4 * loop;
  for (var turn = 0; turn < turns; turn++) {
    final fraction = 1 - math.sqrt(1 - (2 * turn + 1) / (2 * turns));
    final speed = math.pi / loop * (1 - fraction);
    if (speed * speed * 81 < 220) return fraction * duration + .7;
  }
  return duration;
}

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
          max: 100,
          divisions: 100,
          label: '${_progress.round()}%',
          semanticFormatterCallback: (value) => '${value.round()} percent',
          onChanged: (value) =>
              setState(() => _progress = value.clamp(0.0, 100.0)),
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
    duration: _stumbleDuration,
  );

  Duration get _duration => widget.progress >= 1
      ? const Duration(milliseconds: 2000)
      : Duration(
          milliseconds: (1400 + widget.progress.clamp(0.0, 1.0) * 2600).round(),
        );

  double get _runSeconds => 5 + widget.progress.clamp(0.0, .5) * 40;
  double get _rideSeconds => _landingSeconds(widget.progress) + .15;
  Duration get _stumbleDuration => Duration(
    milliseconds: ((_runSeconds + _rideSeconds + 2.5) * 1000).round(),
  );

  @override
  void didUpdateWidget(_RatRace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.progress != oldWidget.progress) {
      _stumble.reset();
      _stumble.duration = _stumbleDuration;
      if (widget.progress <= .5 && !MediaQuery.disableAnimationsOf(context)) {
        _stumble.repeat();
      }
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
      if (widget.progress <= .5 && !_stumble.isAnimating) _stumble.repeat();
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
    final level = progress.clamp(0.0, 1.0);
    final turns = (3 - level.clamp(0.0, .5) * 4).roundToDouble();
    final loopSeconds = 1.4 + level * 2.6;
    final runSeconds = 5 + level.clamp(0.0, .5) * 40;
    // Decelerate from the running speed through whole turns, then pause.
    final rideDuration = turns * 4 * loopSeconds;
    final landedAt = _landingSeconds(level);
    final wakeAt = landedAt + .15;
    final elapsed = progress <= .5
        ? stumble.value * (runSeconds + wakeAt + 2.5) - runSeconds
        : -1.0;
    final riding = elapsed >= 0;
    final ride = (elapsed / rideDuration).clamp(0.0, 1.0);
    final orbitAngle = math.pi * 2 * turns * (2 * ride - ride * ride);
    // Lose contact at an upper crossing once centripetal support is too weak.
    double dropAt = rideDuration;
    double dropAngle = math.pi * 2 * turns;
    for (var turn = 0; turn < turns; turn++) {
      final angle = math.pi * (2 * turn + 1);
      final fraction = 1 - math.sqrt(1 - angle / (math.pi * 2 * turns));
      final speed = math.pi / loopSeconds * (1 - fraction);
      if (speed * speed * 81 < 220) {
        dropAt = fraction * rideDuration;
        dropAngle = angle;
        break;
      }
    }
    final dropping = elapsed >= dropAt && dropAt < rideDuration;
    final drop = ((elapsed - dropAt) / .7).clamp(0.0, 1.0);
    final fallEase = drop * drop;
    final ratAngle = dropping ? dropAngle : orbitAngle;
    final strikeTime = elapsed - wakeAt;
    final striking = riding && strikeTime >= 0 && strikeTime < .5;
    final pain = riding && strikeTime >= .2
        ? (1 - (strikeTime - .2) / 2.3).clamp(0.0, 1.0)
        : 0.0;
    final scream = striking && strikeTime >= .2;
    final waking = ((elapsed - wakeAt - .5) / 1.2).clamp(0.0, 1.0);
    final scanning = riding && elapsed >= wakeAt + .5 && waking < 1;
    final release = Curves.easeInOut.transform(
      ((elapsed - wakeAt - 1.7) / .8).clamp(0.0, 1.0),
    );
    final catchOn = Curves.easeInOut.transform((elapsed / .18).clamp(0.0, 1.0));
    final carried = catchOn * (1 - release);
    final startTime = time - math.max(0.0, elapsed) / loopSeconds;
    // Residual momentum carries the rat a little uphill, then it slides down.
    final coast = ((elapsed - landedAt) / .65).clamp(0.0, 1.0);
    final carryUp = math.sin(coast * math.pi) * .28;
    final landingRide = (landedAt / rideDuration).clamp(0.0, 1.0);
    final landingAngle =
        math.pi * 2 * turns * (2 * landingRide - landingRide * landingRide);
    final stoppedAngle = elapsed < landedAt
        ? orbitAngle
        : landingAngle + .32 * (2 * coast - coast * coast);
    final runningAgain = ((release - .85) / .15).clamp(0.0, 1.0);
    final rotation =
        (riding
            ? wheelAngle(startTime) +
                  stoppedAngle +
                  math.pi / loopSeconds * .06 * runningAgain * runningAgain
            : wheelAngle(time)) *
        (1 - wheelShift);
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
    final active = 1 - carried;
    final stride = math.sin(gait) * active;
    final flight = ((cycle - .68) / .32).clamp(0.0, 1.0);
    final hop = math.sin(flight * math.pi) * boundWeight;
    final compression = math.max(0.0, math.cos(gait)) * boundWeight * active;
    final runOut = Curves.easeIn.transform((exit / .55).clamp(0.0, 1.0));
    // Keep the belly facing the track while the wheel carries the rat.
    // After stopping at the bottom, regain footing and resume running.
    final tuck = carried;
    final landing = math.sin(release * math.pi);
    final runningX = 1.5 * math.sin(gait) + 83 * runOut;
    // Keep the body closer to the planted paws for slightly shorter legs.
    final runningY =
        76 -
        hop * 6 -
        math.sin(gait * 2) * jog * (1 - walk * .8) * .8 -
        9 * runOut;
    final bodyX =
        runningX * (1 - carried) -
        (dropping && drop >= 1 ? math.sin(carryUp) : math.sin(ratAngle)) *
            77 *
            carried;
    final bodyY =
        runningY * (1 - carried) +
        (dropping
                ? (drop >= 1 ? math.cos(carryUp) * 78 : -77 + 155 * fallEase)
                : math.cos(ratAngle) * 77) *
            carried +
        landing * 3;
    final pitch =
        math.sin(gait) * (.065 * boundWeight + .012 * jog) * (1 - carried) +
        (dropping
            ? dropAngle + (math.pi + .12) * fallEase + carryUp
            : orbitAngle) +
        math.sin(release * math.pi * 4) * math.sin(release * math.pi) * .22;
    final breath = math.sin(gait * (1.5 - level)) * (1 - level) * active;
    final sx = 1.15 * (1 + level * .12 + compression * .035);
    final sy =
        1.15 *
        (1 + level * .08 + breath * .025 - compression * .06 - landing * .08);
    canvas.save();
    // The rat remains behind the inner edge of the track during a fall.
    if (!happy) {
      canvas.clipPath(
        Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 96)),
      );
    }
    if (striking) {
      final lash = (strikeTime / .25).clamp(0.0, 1.0);
      final fade = ((.5 - strikeTime) / .2).clamp(0.0, 1.0);
      final handle = Paint()
        ..color = const Color(0xFF6D482C).withValues(alpha: fade)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 5;
      canvas.drawLine(const Offset(-86, -77), const Offset(-70, -48), handle);
      canvas.drawLine(
        const Offset(-85, -76),
        const Offset(-79, -65),
        Paint()
          ..color = const Color(0xFF302B29).withValues(alpha: fade)
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 6,
      );
      final whip = Path()
        ..moveTo(-70, -48)
        ..cubicTo(-95 + lash * 42, -12, 26 - lash * 32, 8, -8, 24 + lash * 46);
      canvas.drawPath(
        whip,
        Paint()
          ..color = const Color(0xFF795548).withValues(alpha: fade)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.8,
      );
      if (scream) {
        final impact = Paint()
          ..color = const Color(0xFFE89B44).withValues(alpha: fade)
          ..strokeWidth = 1.6;
        for (var i = 0; i < 5; i++) {
          final angle = -math.pi + i * math.pi / 4;
          final direction = Offset(math.cos(angle), math.sin(angle));
          canvas.drawLine(
            const Offset(-8, 68) + direction * 5,
            const Offset(-8, 68) + direction * 10,
            impact,
          );
        }
      }
    }
    canvas.translate(bodyX, bodyY);
    canvas.rotate(pitch + (scream ? math.sin(strikeTime * 65) * .045 : 0));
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
        final struggle = 0.0;
        final paw = Offset.lerp(
          plantedPaw,
          Offset((front ? 11 : -11) + struggle * 4, 7 + struggle * 6),
          tuck,
        )!;
        final hip = Offset(front ? 12 : -13, 6);
        final knee = Offset(
          front ? hip.dx - 4 : hip.dx + 7,
          (hip.dy + paw.dy) * .5 - (phase > stance ? 4 * active : 0),
        );
        final wrist = paw + const Offset(-1, -2);
        _limb(canvas, hip, knee, wrist, hind: !front, opacity: far ? .55 : 1);
        _paw(
          canvas,
          paw,
          angle: (-.08 + (phase <= stance ? 0 : -.37) * active),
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
      ..shader = RadialGradient(
        center: Alignment(-.25, -.5),
        radius: 1.2,
        colors: [
          Color.lerp(const Color(0xFFD8CCB5), Colors.white, level)!,
          Color.lerp(const Color(0xFFBBAF97), const Color(0xFFF4F3F0), level)!,
          const Color(0xFFCACDD2),
        ],
      ).createShader(const Rect.fromLTWH(-23, -14, 54, 30));
    final furOutline = Paint()
      ..color = const Color(0xFF8B929B)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final head = Path()
      ..moveTo(7, -9)
      ..cubicTo(13, -13, 20, -9, 24, -4)
      ..quadraticBezierTo(27, -2, 31, 0)
      ..quadraticBezierTo(32, 3, 27, 4)
      ..cubicTo(23, 9, 15, 11, 8, 7)
      ..close();
    final silhouette = Path()..addOval(const Rect.fromLTWH(-21, -12, 37, 24));
    canvas.drawPath(silhouette, fur);
    canvas.drawPath(silhouette, furOutline);
    if (pain > 0) {
      canvas.drawPath(
        silhouette,
        Paint()..color = const Color(0xFFE97873).withValues(alpha: pain * .18),
      );
    }
    // Dirt fades as health improves; a fuller build and muscle contours emerge.
    canvas.save();
    canvas.clipPath(silhouette);
    final dirt = Paint()
      ..color = const Color(0xFF75634D).withValues(alpha: (1 - level) * .45);
    for (var i = 0; i < 9; i++) {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(-17 + i * 4.5, (i % 3 - 1) * 5.0),
          width: 3,
          height: 2,
        ),
        dirt,
      );
    }
    canvas.restore();
    final flex = math.sin(gait) * (1 - carried);
    final muscle = Paint()
      ..color = const Color(0xFF9299A2).withValues(alpha: level * .75)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawArc(
      Rect.fromLTWH(-17 - flex, -6 + flex, 14 + flex * 2, 14 - flex),
      -.9,
      2.1,
      false,
      muscle,
    );
    canvas.drawArc(
      Rect.fromLTWH(1 + flex, -5 - flex, 10 - flex, 12 + flex),
      -1.1,
      2,
      false,
      muscle,
    );
    final sweat = Paint()
      ..color = const Color(0xFF65B9DE)
          .withValues(alpha: (1 - level) * .85 * active);
    for (var i = 0; i < 3; i++) {
      final drip = (time * 4 + i / 3) % 1;
      final x = 7.0 - i * 11;
      final y = -17 + drip * 20;
      final droplet = Path()
        ..moveTo(x, y - 2.5)
        ..cubicTo(x - .5, y - 1, x - 1.7, y + .8, x - .8, y + 1.7)
        ..quadraticBezierTo(x + 1, y + 2.5, x + 1.1, y + .6)
        ..quadraticBezierTo(x + 1, y - .5, x, y - 2.5);
      canvas.drawPath(droplet, sweat);
      canvas.drawLine(
        Offset(x - .4, y + .2),
        Offset(x - .3, y + 1),
        Paint()
          ..color = Colors.white.withValues(alpha: (1 - level) * active * .6)
          ..strokeWidth = .4,
      );
    }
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
    final attention = level * active;
    final wakeLook = math.sin(waking * math.pi * 2) * .9;
    final look = scanning ? wakeLook : math.sin(time * math.pi * 2) * attention;
    canvas.save();
    canvas.translate(8, 0);
    canvas.rotate(look * .22);
    // A slight change in muzzle width suggests looking toward and away from us.
    canvas.scale(1 - math.max(0.0, -look) * .22, 1);
    canvas.translate(-8, 0);
    canvas.drawPath(head, fur);
    canvas.drawPath(head, furOutline);
    // Thin cupped pinnae: asymmetric rims, a narrow root and folded cartilage.
    void ear(double x, double y, double tilt, double opacity) {
      canvas.save();
      canvas.translate(x, y);
      canvas.rotate(tilt);
      final outer = Path()
        ..moveTo(-2, 4)
        ..cubicTo(-6, 1, -7, -7, -3, -10)
        ..cubicTo(1, -13, 6, -9, 5, -4)
        ..quadraticBezierTo(5, 1, 1, 4)
        ..close();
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
      final fold = Path()
        ..moveTo(-1, 2)
        ..cubicTo(-4, -2, -4, -7, -1, -8)
        ..cubicTo(3, -9, 3, -3, 1, -1)
        ..quadraticBezierTo(-1, -3, -1, 2);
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
      canvas.restore();
    }

    ear(14, -9, .18 + flex * .04, .65);
    ear(9, -8, -.3 + flex * .09 + breath * .025, 1);
    // Cheek and tapered muzzle keep the face distinct from the shoulder.
    canvas.drawPath(
      Path()
        ..moveTo(16, 1)
        ..quadraticBezierTo(19, 8, 25, 5),
      detail,
    );
    canvas.drawOval(
      const Rect.fromLTWH(23, 0, 7, 5),
      Paint()..color = const Color(0xFFF7EDE7),
    );
    final blinkPhase = (time * (1 + level)) % 1;
    final closed = riding && elapsed < wakeAt + .5 && !scream;
    final blink = blinkPhase > .91 && blinkPhase < .97;
    if (closed || blink) {
      canvas.drawPath(
        Path()
          ..moveTo(19, -3)
          ..quadraticBezierTo(21, -1.5, 23, -3),
        Paint()
          ..color = const Color(0xFF52505A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .8,
      );
    } else {
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(21 + look * .7, -3),
          width: 3,
          height: 2.4 + level * 1.6,
        ),
        Paint()..color = const Color(0xFF30343B),
      );
      canvas.drawCircle(
        Offset(21.5 + look * .7, -3.5),
        .6,
        Paint()..color = Colors.white,
      );
    }
    // A raised brow and pause in the gaze give the alert rat a thoughtful look.
    canvas.drawPath(
      Path()
        ..moveTo(18.5, -6 - attention)
        ..quadraticBezierTo(21, -7.5 - look, 23, -6.5),
      Paint()
        ..color = const Color(0xFF9299A2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .6,
    );
    final nose = Path()
      ..moveTo(28, -.8)
      ..quadraticBezierTo(33, -1, 32, 1.5)
      ..quadraticBezierTo(30, 4, 28.5, 2)
      ..close();
    canvas.drawPath(nose, Paint()..color = const Color(0xFFC38493));
    canvas.drawOval(
      const Rect.fromLTWH(29, -.4, 1.8, .8),
      Paint()..color = const Color(0xFFFFDCE0),
    );
    canvas.drawCircle(
      const Offset(31, 1.3),
      .45,
      Paint()..color = const Color(0xFF76515E),
    );
    final whiskers = Paint()
      ..color = colors.onSurfaceVariant
      ..strokeWidth = 1;
    canvas.drawLine(const Offset(29, 3), const Offset(27, 5), whiskers);
    canvas.drawLine(const Offset(25, 2), const Offset(34, -4), whiskers);
    canvas.drawLine(const Offset(25, 3), const Offset(35, 6), whiskers);
    canvas.drawLine(const Offset(24, 2), const Offset(36, 1), whiskers);
    if (scream) {
      canvas.drawOval(
        const Rect.fromLTWH(24, 3, 5, 7),
        Paint()..color = const Color(0xFF714853),
      );
      canvas.drawOval(
        const Rect.fromLTWH(25, 7, 3, 2),
        Paint()..color = const Color(0xFFE5A3AA),
      );
      final cry = Paint()
        ..color = colors.onSurfaceVariant.withValues(alpha: .8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .9;
      canvas.drawArc(const Rect.fromLTWH(31, 1, 5, 9), -.8, 1.6, false, cry);
      canvas.drawArc(const Rect.fromLTWH(33, -1, 9, 13), -.8, 1.6, false, cry);
    }
    // Panting and an open mouth ease into a relaxed smile as progress rises.
    if (level < .8 && !riding) {
      canvas.drawOval(
        Rect.fromCenter(
          center: const Offset(26, 6),
          width: 3,
          height: 2 + (breath + 1) * (1 - level) * 2,
        ),
        Paint()..color = const Color(0xFF78676B).withValues(alpha: 1 - level),
      );
      final exhale = (time * 4) % 1;
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(34 + exhale * 9, 7 - exhale * 3),
          width: 3 + exhale * 5,
          height: 2 + exhale * 3,
        ),
        Paint()
          ..color = colors.onSurfaceVariant.withValues(
            alpha: (1 - level) * (1 - exhale) * .2,
          ),
      );
    }
    if (!scream) {
      canvas.drawArc(
        const Rect.fromLTWH(21, 2, 7, 5),
        .2,
        1.8,
        false,
        whiskers,
      );
    }
    canvas.restore();
    canvas.restore();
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
