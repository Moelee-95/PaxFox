import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneva/screens/cashflow_screen.dart';
import 'package:moneva/screens/cashflow_motion.dart';

import 'helpers/preview_fonts.dart';

void main() {
  setUpAll(() => loadPreviewFonts(testAliases: true));
  testWidgets(
    'liability labels accept app lists, replacements and empty input',
    (tester) async {
      Widget screen(List<String> labels) => MaterialApp(
        home: Scaffold(body: CashflowScreen(liabilityLabels: labels)),
      );
      await tester.pumpWidget(screen(['Rent', 'Installments']));
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Semantics &&
              widget.properties.value == 'Rent, Installments',
        ),
        findsOneWidget,
      );
      tester.widget<Slider>(find.byType(Slider)).onChanged!(0);
      await tester.pump();
      for (var i = 0; i < 430; i++) {
        await tester.pump(const Duration(milliseconds: 80));
      }
      await tester.pumpWidget(
        screen([
          'Rent',
          'Loan payment',
          'Very long liability label that should stay bounded',
        ]),
      );
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(screen([]));
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('theme caches refresh and hidden/background clocks pause', (
    tester,
  ) async {
    final settings = ValueNotifier((enabled: true, dark: false));
    addTearDown(settings.dispose);
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: settings,
        builder: (context, value, child) => MaterialApp(
          theme: value.dark ? ThemeData.dark() : ThemeData.light(),
          home: TickerMode(
            enabled: value.enabled,
            child: const Scaffold(body: CashflowScreen()),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    settings.value = (enabled: true, dark: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
    settings.value = (enabled: false, dark: true);
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.transientCallbackCount, 0);
    settings.value = (enabled: true, dark: true);
    await tester.pump();
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.binding.transientCallbackCount, 0);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'continuous motion and recovery render across full animation cycles',
    (tester) async {
      final capture = const bool.fromEnvironment('CAPTURE_CASHFLOW');
      final benchmark = Stopwatch()..start();
      var renderedFrames = 0;
      final boundary = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          home: RepaintBoundary(
            key: boundary,
            child: const Scaffold(body: CashflowScreen()),
          ),
        ),
      );
      for (final level in [0.0, 25.0, 50.0, 75.0, 99.0]) {
        tester.widget<Slider>(find.byType(Slider)).onChanged!(level);
        await tester.pump();
        final frames = level <= 50
            ? ((CashflowRaceTiming(level / 100).period + 2) / .08).ceil()
            : 500;
        final timing = CashflowRaceTiming(level / 100);
        final impactFrame = ((timing.runSeconds + timing.wakeAt + .65) / .08)
            .round();
        for (var frame = 0; frame < frames; frame++) {
          renderedFrames++;
          await tester.pump(const Duration(milliseconds: 80));
          expect(tester.takeException(), isNull);
          if (capture &&
              (frame == impactFrame ||
                  frame == impactFrame + 15 ||
                  [
                    10,
                    110,
                    120,
                    130,
                    136,
                    140,
                    143,
                    150,
                    170,
                    190,
                    210,
                    230,
                  ].contains(frame))) {
            final render =
                boundary.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            await tester.runAsync(() async {
              final image = await render.toImage();
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await Directory('build/cashflow_preview').create(recursive: true);
              await File(
                'build/cashflow_preview/level_${level.toInt()}_$frame.png',
              ).writeAsBytes(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }
        }
      }
      if (const bool.fromEnvironment('BENCHMARK_CASHFLOW')) {
        debugPrint(
          'Cashflow $renderedFrames-frame widget workload: ${benchmark.elapsedMilliseconds} ms',
        );
      }
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'mishaps paint across zero through fifty percent and reset above fifty',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: CashflowScreen())),
      );
      tester.widget<Slider>(find.byType(Slider)).onChanged!(0);
      await tester.pump();
      expect(tester.widget<Slider>(find.byType(Slider)).max, 100);
      for (final level in [0.0, 25.0, 50.0, 51.0]) {
        tester.widget<Slider>(find.byType(Slider)).onChanged!(level);
        await tester.pump();
        final frames = ((CashflowRaceTiming(level / 100).period + 2) / .1)
            .ceil();
        for (var frame = 0; frame < frames; frame++) {
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull);
        }
        expect(find.text('Test progress: ${level.round()}%'), findsOneWidget);
      }
      tester.widget<Slider>(find.byType(Slider)).onChanged!(10);
      await tester.pump();
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Test progress: 10%'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'escape sequence paints through transformation and replays after returning below target',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: CashflowScreen())),
      );
      for (final target in [100.0, 100.0, 80.0, 100.0]) {
        tester.widget<Slider>(find.byType(Slider)).onChanged!(target);
        await tester.pump();
        for (var frame = 0; frame < 50; frame++) {
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull);
        }
        expect(
          find.text(
            target >= 100 ? 'Free from the race!' : 'Running toward freedom',
          ),
          findsOneWidget,
        );
      }
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'slider controls progress and freedom threshold in both directions',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: CashflowScreen())),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Test progress: 50%'), findsOneWidget);
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        .5,
      );
      for (final value in [0.0, 25.0, 50.0, 51.0, 99.0, 100.0, 30.0]) {
        tester.widget<Slider>(find.byType(Slider)).onChanged!(value);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.text('Test progress: ${value.round()}%'), findsOneWidget);
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator),
              )
              .value,
          (value / 100).clamp(0.0, 1.0),
        );
        expect(
          find.text(
            value >= 100 ? 'Free from the race!' : 'Running toward freedom',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'narrow dark large-text layout supports reduced motion and dancing',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: const MediaQuery(
            data: MediaQueryData(
              size: Size(320, 640),
              disableAnimations: true,
              textScaler: TextScaler.linear(1.8),
            ),
            child: Scaffold(body: CashflowScreen()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      tester.widget<Slider>(find.byType(Slider)).onChanged!(100);
      await tester.pumpAndSettle();
      expect(find.text('Free from the race!'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
