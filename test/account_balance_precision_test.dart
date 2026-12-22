import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneva/core/data/ledger_store.dart';
import 'package:moneva/core/domain/ledger.dart';
import 'package:moneva/screens/account_form.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late LedgerStore store;
  setUp(() async {
    sqfliteFfiInit();
    store = await LedgerStore.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    await store.completeSetup([
      Account(
        name: 'Cash',
        currency: Currency.iqd,
        opening: 0,
        asOf: DateTime(2020),
        kind: AccountKind.cash,
      ),
      Account(
        name: 'Bank',
        currency: Currency.iqd,
        opening: 0,
        asOf: DateTime(2020),
      ),
    ], selectedCurrency: Currency.iqd);
    for (final account in store.accounts) {
      await store.saveEntry(
        LedgerEntry(
          type: EntryType.income,
          amount: 100125,
          currency: Currency.iqd,
          date: DateTime(2021),
          description: 'Income',
          category: 'Other',
          accountId: account.id,
        ),
      );
    }
  });
  tearDown(() async {
    await store.db.close();
    store.dispose();
  });
  for (final kind in AccountKind.values) {
    testWidgets('renaming IQD ${kind.name} preserves fractional balance', (
      tester,
    ) async {
      final account = store.accounts.singleWhere((a) => a.kind == kind);
      await tester.pumpWidget(
        MaterialApp(
          home: AccountForm(store: store, account: account),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'Renamed');
      await tester.ensureVisible(find.text('Save account'));
      await tester.tap(find.text('Save account'));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pumpAndSettle();
      final saved = store.accounts.singleWhere((a) => a.id == account.id);
      expect(saved.name, 'Renamed');
      expect(saved.opening, 0);
      expect(store.currentBalances.byAccount[account.id], 100125);
      expect(tester.takeException(), isNull);
    });
  }
}
