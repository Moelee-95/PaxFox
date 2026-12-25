import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneva/core/data/ledger_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:moneva/core/presentation/app_theme.dart';
import 'package:moneva/screens/transactions_screen.dart';

void main() {
  testWidgets(
    'three filters fit a 56px toolbar on a narrow large-text screen',
    (tester) async {
      sqfliteFfiInit();
      final store = (await tester.runAsync(
        () => LedgerStore.open(
          path: inMemoryDatabasePath,
          factory: databaseFactoryFfi,
        ),
      ))!;
      addTearDown(() async {
        store.dispose();
        await store.db.close();
      });
      await tester.binding.setSurfaceSize(const Size(320, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 720),
              textScaler: TextScaler.linear(1.8),
            ),
            child: Scaffold(
              body: TransactionsScreen(
                store: store,
                entries: const [],
                search: '',
                onSearchChanged: (_) {},
                onFilterChanged: (_) {},
                onAccountChanged: (_) {},
                tileBuilder: (_) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      );
      expect(
        tester
            .getSize(find.byKey(const ValueKey('transaction-filters')))
            .height,
        56,
      );
      expect(find.byTooltip('Search transactions'), findsOneWidget);
      expect(find.text('Type / category'), findsOneWidget);
      expect(find.text('Account'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(
        find.byKey(const ValueKey('transaction-category-filter')),
      );
      await tester.pumpAndSettle();
      for (final type in ['expense', 'income', 'refund', 'transfer']) {
        expect(find.byKey(ValueKey('category-type-$type')), findsOneWidget);
      }
      final typeRow = find.byKey(const ValueKey('category-type-row'));
      final expense = find.byKey(const ValueKey('category-type-expense'));
      final transfer = find.byKey(const ValueKey('category-type-transfer'));
      expect(tester.getTopLeft(expense).dy, tester.getTopLeft(transfer).dy);
      const hint = 'Long-press a type to select multiple types.';
      expect(find.text(hint), findsNothing);
      expect(find.text('All expense categories'), findsNothing);
      expect(find.byTooltip('All expense categories'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('category-type-help')));
      await tester.pumpAndSettle();
      expect(find.text(hint), findsOneWidget);
      await tester.drag(typeRow, const Offset(-700, 0));
      await tester.pumpAndSettle();
      expect(transfer.hitTestable(), findsOneWidget);
      await tester.ensureVisible(expense);
      await tester.pumpAndSettle();
      await tester.longPress(
        find.byKey(const ValueKey('category-type-expense')),
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('category-type-income')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('category-type-income')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Close').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Search transactions'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(
        tester
            .getSize(find.byKey(const ValueKey('transaction-filters')))
            .height,
        56,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
