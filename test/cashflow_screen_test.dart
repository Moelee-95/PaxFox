import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneva/screens/cashflow_screen.dart';

void main() {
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
        for (var frame = 0; frame < 400; frame++) {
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
