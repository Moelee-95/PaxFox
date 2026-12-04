import 'package:flutter_test/flutter_test.dart';
import 'package:moneva/core/data/ledger_store.dart';
import 'package:moneva/core/domain/ledger.dart';
import 'package:moneva/core/domain/recurring.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late LedgerStore store;
  setUp(() async {
    sqfliteFfiInit();
    store = await LedgerStore.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    for (final name in ['Bank', 'Other']) {
      await store.addAccount(
        Account(
          name: name,
          currency: Currency.eur,
          opening: 100000,
          asOf: DateTime(2020),
          includeOnAsOf: true,
        ),
      );
    }
  });
  tearDown(() async {
    await store.db.close();
    store.dispose();
  });

  test('display omits whole currency fractions and all IQD fractions', () {
    expect(Currency.eur.formatGrouped(200), '2');
    expect(Currency.eur.formatGrouped(201), '2.01');
    expect(Currency.iqd.formatGrouped(272000999), '272,000');
    expect(Currency.iqd.format(272000999), '272000.999');
  });

  for (final type in EntryType.values) {
    for (final reverse in [true, false]) {
      test('delete $type reverse=$reverse handles native balances', () async {
        final a = store.accounts.first;
        final b = store.accounts.last;
        final entry = LedgerEntry(
          type: type,
          amount: 200,
          currency: Currency.eur,
          date: DateTime(2026, 1, 2),
          description: 'Payment',
          category: type == EntryType.transfer
              ? 'Transfer'
              : store.categoriesFor(type).first.name,
          accountId: a.id,
          destinationId: type == EntryType.transfer ? b.id : null,
        );
        await store.saveEntry(entry);
        final saved = store.entries.single;
        await store.deleteEntry(saved.id!, reverseAccountMovement: reverse);
        expect(store.entries, isEmpty);
        for (final account in store.accounts) {
          expect(
            accountBalance(account, store.entries, DateTime(2026, 2)),
            100000 + (reverse ? 0 : saved.changeFor(account)),
          );
        }
      });
    }
  }

  test(
    'edited pending recurrence uses new amount and can skip one occurrence',
    () async {
      final today = DateTime(2026, 1, 2);
      RecurringRule rule(int amount, {int? id}) => RecurringRule(
        id: id,
        description: 'Recurring',
        type: EntryType.income,
        amount: amount,
        category: store.categoriesFor(EntryType.income).first.name,
        accountId: store.accounts.first.id!,
        day: 2,
        interval: 1,
        nextDate: today,
        automatic: false,
        currency: Currency.eur,
      );
      await store.saveRecurring(rule(100), today: today);
      final id = store.recurringRules.single.id!;
      await store.saveRecurring(rule(200, id: id), today: today);
      expect(store.recurringOccurrences.single.amount, 200);
      await store.retryRecurring(
        store.recurringOccurrences.single.id,
        paidOn: today,
      );
      expect(store.entries.single.amount, 200);
      await store.processRecurring(today: DateTime(2026, 2, 2));
      final pending = store.recurringOccurrences.firstWhere(
        (o) => o.status == 'failed',
      );
      await store.skipRecurring(pending.id);
      expect(
        store.recurringOccurrences.firstWhere((o) => o.id == pending.id).status,
        'skipped',
      );
      expect(store.recurringRules.single.active, isTrue);
      expect(store.entries.length, 1);
    },
  );
}
