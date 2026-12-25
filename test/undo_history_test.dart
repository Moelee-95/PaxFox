import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneva/core/data/ledger_store.dart';
import 'package:moneva/core/data/undo_history.dart';
import 'package:moneva/core/domain/category.dart';
import 'package:moneva/core/domain/currency_exchange.dart';
import 'package:moneva/core/domain/ledger.dart';
import 'package:moneva/core/domain/recurring.dart';
import 'package:moneva/core/presentation/undo_button.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers/wait_for_store.dart';

void main() {
  late LedgerStore store;
  final today = dateOnly(DateTime.now());
  setUp(() async {
    sqfliteFfiInit();
    store = await LedgerStore.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    await store.completeSetup([
      Account(
        name: 'Cash',
        kind: AccountKind.cash,
        currency: Currency.eur,
        opening: 100000,
        asOf: DateTime(2020),
        includeOnAsOf: true,
      ),
    ]);
  });
  tearDown(() async {
    await store.db.close();
    store.dispose();
  });

  LedgerEntry entry({int amount = 1000}) => LedgerEntry(
    type: EntryType.expense,
    amount: amount,
    currency: Currency.eur,
    date: today,
    description: 'Groceries',
    category: 'Groceries',
    accountId: store.accounts.single.id,
  );
  Future<Map<String, Object?>> snapshot() async => {
    for (final table in LedgerUndoHistory.tables)
      table: await store.db.query(table, orderBy: 'rowid'),
  };

  test(
    'add, edit and balance-preserving delete restore exact rows in order',
    () async {
      final initial = await snapshot();
      await store.saveEntry(entry());
      final added = await snapshot();
      await store.saveEntry(
        LedgerEntry.fromMap({
          ...store.entries.single.toMap(),
          'id': store.entries.single.id,
          'description': 'Changed',
        }),
      );
      final edited = await snapshot();
      await store.deleteEntry(
        store.entries.single.id!,
        reverseAccountMovement: false,
      );
      expect(store.currentBalances.wealth, 99000);
      await store.undoLastAction();
      expect(await snapshot(), edited);
      await store.undoLastAction();
      expect(await snapshot(), added);
      await store.undoLastAction();
      expect(await snapshot(), initial);
      expect(store.history.actions, isEmpty);
    },
  );

  test('failed and no-op writes do not record history', () async {
    await expectLater(
      store.saveEntry(entry(amount: 200000)),
      throwsArgumentError,
    );
    expect(store.history.actions, isEmpty);
    expect(store.entries, isEmpty);
    await store.saveNotificationsEnabled(true);
    final count = store.history.actions.length;
    await store.saveNotificationsEnabled(true);
    expect(store.history.actions.length, count);
    await store.processRecurring();
    expect(store.history.actions.length, count);
  });

  test(
    'settings REPLACE preserves the original value and missing keys',
    () async {
      final initial = await snapshot();
      await store.saveProfile(name: 'First', email: '');
      final first = await snapshot();
      await store.saveProfile(name: 'Second', email: 'second@example.com');
      await store.undoLastAction();
      expect(await snapshot(), first);
      await store.undoLastAction();
      expect(await snapshot(), initial);
    },
  );

  test('category rename restores all related labels and appearance', () async {
    await store.saveEntry(entry());
    final before = await snapshot();
    final category = store.categoryFor('Groceries', EntryType.expense)!;
    await store.saveCategory(
      id: category.id,
      kind: CategoryKind.expense,
      name: 'Food',
      icon: category.icon,
      color: 0xff123456,
    );
    await store.undoLastAction();
    expect(await snapshot(), before);
  });

  test('settlement and cascaded deletion restore debt and fee exactly once', () async {
    await store.saveDebt(
      const Debt(name: 'Loan', amount: 10000, currency: Currency.usd),
    );
    final before = await snapshot();
    await store.settleDebt(
      debtId: store.debts.single.id!,
      principal: 2000,
      rate: ConversionRate.parse('0.9'),
      accountId: store.accounts.single.id!,
      fee: 100,
      date: today,
    );
    final settled = await snapshot();
    final principal = store.entries.singleWhere((e) => e.category == 'Debt');
    await store.deleteEntry(principal.id!);
    await store.undoLastAction();
    expect(await snapshot(), settled);
    await store.undoLastAction();
    expect(await snapshot(), before);
    // Installed financial triggers must still work after restoring exact rows.
    await store.settleDebt(
      debtId: store.debts.single.id!,
      principal: 1000,
      fee: 0,
      rate: ConversionRate.parse('0.9'),
      accountId: store.accounts.single.id!,
      date: today,
    );
    expect(store.debts.single.amount, 9000);
    expect(await store.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  });

  test('recurring save and immediate posting form one undo action', () async {
    final before = await snapshot();
    await store.saveRecurring(
      RecurringRule(
        description: 'Rent',
        type: EntryType.expense,
        amount: 500,
        category: 'Groceries',
        accountId: store.accounts.single.id!,
        day: today.day,
        interval: 1,
        nextDate: today,
        active: true,
        automatic: true,
      ),
      today: today,
    );
    expect(store.entries, hasLength(1));
    expect(store.history.actions, hasLength(1));
    await store.undoLastAction();
    expect(await snapshot(), before);
  });

  test(
    'stale hints and externally changed rows cannot undo the wrong data',
    () async {
      await store.saveEntry(entry());
      final id = store.history.actions.first.id;
      await store.saveProfile(name: 'New', email: '');
      await expectLater(store.undoLastAction(expectedId: id), throwsStateError);
      await store.undoLastAction();
      await store.db.update('transactions', {'description': 'External change'});
      await expectLater(store.undoLastAction(), throwsStateError);
      expect(store.history.actions.first.id, id);
      expect(
        (await store.db.query('transactions')).single['description'],
        'External change',
      );
    },
  );

  test(
    'history is bounded and repeated undo stops at the retained boundary',
    () async {
      for (var i = 0; i < LedgerUndoHistory.limit + 2; i++) {
        await store.saveProfile(name: 'User $i', email: '');
      }
      expect(store.history.actions, hasLength(LedgerUndoHistory.limit));
      for (var i = 0; i < LedgerUndoHistory.limit; i++) {
        await store.undoLastAction();
      }
      expect(store.profileName, 'User 1');
      expect(await store.undoLastAction(), isNull);
    },
  );

  test('history survives closing and reopening storage', () async {
    final directory = await Directory.systemTemp.createTemp('paxfox-undo-');
    final path = '${directory.path}/ledger.sqlite';
    final first = await LedgerStore.open(
      path: path,
      factory: databaseFactoryFfi,
    );
    await first.saveProfile(name: 'Saved', email: '');
    await first.db.close();
    first.dispose();
    final reopened = await LedgerStore.open(
      path: path,
      factory: databaseFactoryFfi,
    );
    try {
      expect(reopened.history.actions, hasLength(1));
      await reopened.undoLastAction();
      expect(reopened.profileName, '');
    } finally {
      await reopened.db.close();
      reopened.dispose();
      await directory.delete(recursive: true);
    }
  });

  test(
    'undo removes derived phone reminders for a newly created rule',
    () async {
      await store.saveRecurring(
        RecurringRule(
          description: 'Reminder',
          amount: 100,
          category: 'Groceries',
          accountId: store.accounts.single.id!,
          day: today.day,
          nextDate: today,
          automatic: false,
        ),
      );
      await store.db.insert('recurring_reminders', {
        'rule_id': store.recurringRules.single.id,
        'due_date': dayKey(today),
      });
      await store.undoLastAction();
      expect(store.recurringRules, isEmpty);
      expect(await store.db.query('recurring_reminders'), isEmpty);
    },
  );

  test(
    'validation failure rolls back undo and restores installed triggers',
    () async {
      await store.saveEntry(entry());
      final before = await snapshot();
      await expectLater(
        store.history.undo(
          validate: (_) async {
            throw StateError('Forced validation failure');
          },
        ),
        throwsStateError,
      );
      expect(await snapshot(), before);
      expect(store.history.actions, hasLength(1));
      await expectLater(
        store.db.delete('categories', where: "name = 'Debt'"),
        throwsA(isA<DatabaseException>()),
      );
      await store.undoLastAction();
      expect(store.entries, isEmpty);
    },
  );

  testWidgets('expired hint leaves compact history usable on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final messenger = GlobalKey<ScaffoldMessengerState>();
    await tester.pumpWidget(
      MaterialApp(
        scaffoldMessengerKey: messenger,
        builder: (context, child) =>
            UndoFeedback(store: store, messengerKey: messenger, child: child!),
        home: Scaffold(
          appBar: AppBar(
            title: const Text('PaxFox'),
            actions: [UndoButton(store: store)],
          ),
        ),
      ),
    );
    await tester.runAsync(() => store.saveProfile(name: 'Test', email: ''));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Undo'), findsOneWidget);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.text('Undo'), findsNothing);
    await tester.tap(find.byTooltip('Undo & history'));
    await tester.pumpAndSettle();
    expect(find.text('Update profile'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.runAsync(
      () => waitForStore(store, () => store.profileName.isEmpty),
    );
    await tester.pumpAndSettle();
    expect(find.text('No changes to undo yet.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('the temporary hint undoes through the root messenger', (
    tester,
  ) async {
    final messenger = GlobalKey<ScaffoldMessengerState>();
    await tester.pumpWidget(
      MaterialApp(
        scaffoldMessengerKey: messenger,
        builder: (context, child) =>
            UndoFeedback(store: store, messengerKey: messenger, child: child!),
        home: const Scaffold(body: Text('Ready')),
      ),
    );
    await tester.runAsync(() => store.saveProfile(name: 'Saved', email: ''));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.runAsync(
      () => waitForStore(store, () => store.profileName.isEmpty),
    );
    await tester.pumpAndSettle();
    expect(store.history.actions, isEmpty);
    expect(find.text('Undid: Update profile'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
