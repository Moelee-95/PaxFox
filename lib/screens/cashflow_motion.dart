import 'dart:math' as math;

/// Continuous effort/fatigue state. Advancement is subdivided to avoid jumps
/// after a delayed frame; it never simulates time spent off screen.
class CashflowMotion {
  double phase = 0;
  double wheelAngle = 0;
  double seconds = 0;
  double effort = .75;
  double fatigue = 0;
  double speed = 1;
  double _stridePulse = 0;

  void advance(double dt, double progress, {required bool running}) {
    var remaining = dt.clamp(0.0, .1);
    final level = progress.clamp(0.0, 1.0);
    final inverseLoop = 1 / (1.4 + level * 2.6);
    var previousStep = -1.0;
    var effortBlend = 0.0;
    var fatigueBlend = 0.0;
    var speedBlend = 0.0;
    while (remaining > 0) {
      final step = math.min(remaining, 1 / 120);
      seconds += step;
      if (step != previousStep) {
        effortBlend = 1 - math.exp(-step * 4);
        fatigueBlend = 1 - math.exp(-step * (running ? .15 : .7));
        speedBlend = 1 - math.exp(-step * (running ? 2.8 : 1.2));
        previousStep = step;
      }
      final burst =
          math.sin(seconds * 1.3) * .12 + math.sin(seconds * 2.7) * .05;
      final targetEffort = running
          ? (.78 + burst - fatigue * .18).clamp(.3, 1.0)
          : 0.0;
      effort += (targetEffort - effort) * effortBlend;
      final fatigueTarget = running ? (1 - level) * (.35 + effort * .65) : 0.0;
      fatigue += (fatigueTarget - fatigue) * fatigueBlend;
      final targetSpeed = running ? (.85 + effort * .3 - fatigue * .08) : 0.0;
      speed += (targetSpeed - speed) * speedBlend;
      if (running) {
        final previous = phase;
        phase += step * speed * inverseLoop;
        final pulse = math.sin(phase * math.pi * 8);
        wheelAngle +=
            math.pi * (phase - previous) - .035 * (pulse - _stridePulse);
        _stridePulse = pulse;
      }
      remaining -= step;
    }
  }
}

/// Progress-dependent constants are computed only when the slider changes.
class CashflowRaceTiming {
  CashflowRaceTiming(double progress) {
    final level = progress.clamp(0.0, .5);
    loopSeconds = 1.4 + progress.clamp(0.0, 1.0) * 2.6;
    turns = (3 - level * 4).roundToDouble();
    // Give running the majority of the scene before another loss of footing.
    runSeconds = 20 + level * 80;
    rideDuration = turns * 4 * loopSeconds;
    var computedDropAt = rideDuration;
    var computedDropAngle = math.pi * 2 * turns;
    for (var turn = 0; turn < turns; turn++) {
      final angle = math.pi * (2 * turn + 1);
      final fraction = 1 - math.sqrt(1 - angle / (math.pi * 2 * turns));
      final speed = math.pi / loopSeconds * (1 - fraction);
      if (speed * speed * 81 < 220) {
        computedDropAt = fraction * rideDuration;
        computedDropAngle = angle;
        break;
      }
    }
    dropAt = computedDropAt;
    dropAngle = computedDropAngle;
    landedAt = dropAt < rideDuration ? dropAt + .7 : rideDuration;
    wakeAt = landedAt + .5;
    period =
        runSeconds + wakeAt + 2.5 + CashflowPressure(progress).extraStrikeTime;
    final fraction = (landedAt / rideDuration).clamp(0.0, 1.0);
    landingAngle = math.pi * 2 * turns * (2 * fraction - fraction * fraction);
    restartAngle = math.pi / loopSeconds * .14;
    completedAngle = landingAngle + .32 + restartAngle;
  }

  late final double loopSeconds;
  late final double turns;
  late final double runSeconds;
  late final double rideDuration;
  late final double dropAt;
  late final double dropAngle;
  late final double landedAt;
  late final double wakeAt;
  late final double period;
  late final double landingAngle;
  late final double restartAngle;
  late final double completedAngle;
}

/// Visual pressure eases continuously, while strikes become rarer then stop.
class CashflowPressure {
  CashflowPressure(double progress) : level = progress.clamp(0.0, 1.0);
  final double level;
  int get strikeCount =>
      level >= .3 ? 0 : (4 * (1 - level / .3)).ceil().clamp(1, 4);
  double get attackDuration => math.max(.5, strikeCount * .45);
  double get extraStrikeTime => attackDuration - .5;
  double strikePhase(double time) {
    if (time < 0 || strikeCount == 0) return time;
    final index = math.min((time / .45).floor(), strikeCount - 1);
    return time - index * .45;
  }

  double get anger => 1 - level;
  double get strikeStrength => (1 - level / .3).clamp(0.0, 1.0);
  double get voiceForce => (1 - (level - .3) / .6).clamp(0.0, 1.0);
  bool strikesOnVisit(int visit) {
    if (level >= .3) return false;
    final spacing = level < .1
        ? 1
        : level < .2
        ? 2
        : 3;
    return visit % spacing == 0;
  }
}
