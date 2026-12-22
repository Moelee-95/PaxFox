import 'package:flutter_test/flutter_test.dart';
import 'package:moneva/screens/cashflow_motion.dart';

void main() {
  test('pressure eases and strikes become rare before stopping', () {
    final low = CashflowPressure(0);
    final middle = CashflowPressure(.15);
    final better = CashflowPressure(.25);
    int strikes(CashflowPressure pressure) =>
        List.generate(12, (i) => i).where(pressure.strikesOnVisit).length;
    expect(low.strikeCount, 4);
    expect(CashflowPressure(.1).strikeCount, 3);
    expect(CashflowPressure(.2).strikeCount, 2);
    expect(CashflowPressure(.29).strikeCount, 1);
    expect(CashflowPressure(.3).strikeCount, 0);
    expect(low.strikePhase(.65), closeTo(.2, .00001));
    expect(strikes(low), 12);
    expect(strikes(middle), 6);
    expect(strikes(better), 4);
    expect(strikes(CashflowPressure(.3)), 0);
    expect(strikes(CashflowPressure(.95)), 0);
    expect(low.strikeStrength, greaterThan(middle.strikeStrength));
    expect(middle.anger, greaterThan(better.anger));
    expect(
      CashflowPressure(.4).voiceForce,
      greaterThan(CashflowPressure(.8).voiceForce),
    );
    expect(CashflowPressure(.95).voiceForce, 0);
  });

  test('cached mishap timing covers every slider level', () {
    expect(CashflowRaceTiming(0).runSeconds, 20);
    expect(CashflowRaceTiming(.25).runSeconds, 40);
    expect(CashflowRaceTiming(.5).runSeconds, 60);
    for (var level = 0; level <= 100; level++) {
      final timing = CashflowRaceTiming(level / 100);
      expect(timing.period, greaterThan(timing.runSeconds));
      expect(timing.landedAt, lessThanOrEqualTo(timing.rideDuration));
      expect(timing.completedAngle.isFinite, isTrue);
      expect(timing.dropAt, greaterThan(0));
      expect(timing.wakeAt, greaterThan(timing.landedAt));
    }
  });

  test('effort changes speed gradually and fatigue depends on progress', () {
    final tired = CashflowMotion();
    final fit = CashflowMotion();
    for (var i = 0; i < 1800; i++) {
      tired.advance(1 / 60, 0, running: true);
      fit.advance(1 / 60, .95, running: true);
    }
    expect(tired.fatigue, greaterThan(fit.fatigue));
    expect(tired.phase, greaterThan(fit.phase));
    final before = tired.speed;
    tired.advance(1 / 60, 0, running: false);
    expect(tired.speed, lessThan(before));
    expect(tired.speed, greaterThan(before * .9));
    final angle = tired.wheelAngle;
    final fatigue = tired.fatigue;
    for (var i = 0; i < 300; i++) {
      tired.advance(1 / 60, 0, running: false);
    }
    // During a mishap the painter owns the analytical coast, not paw impulses.
    expect(tired.wheelAngle, angle);
    expect(tired.fatigue, lessThan(fatigue));
  });

  test('normal motion remains monotonic and handles delayed frames', () {
    final motion = CashflowMotion();
    var angle = 0.0;
    for (var i = 0; i < 600; i++) {
      motion.advance(1 / 60, .5, running: true);
      expect(motion.wheelAngle, greaterThan(angle));
      angle = motion.wheelAngle;
    }
    final phase = motion.phase;
    motion.advance(30, .5, running: true);
    expect(motion.phase - phase, lessThan(.1));
    motion.advance(-1, .5, running: true);
    expect(motion.phase.isFinite, isTrue);
  });
}
