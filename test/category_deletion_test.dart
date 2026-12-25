import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:moneva/core/data/ledger_store.dart';
import 'package:moneva/core/data/undo_history.dart';
import 'package:moneva/core/domain/category.dart';
import 'package:moneva/core/domain/ledger.dart';
import 'package:moneva/core/domain/recurring.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late LedgerStore store;
  final day = DateTime(2026, 1, 1);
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
        opening: 10000,
        asOf: day,
        includeOnAsOf: true,
      ),
    ]);
  });
  tearDown(() async {
    store.dispose();
    await store.db.close();
  });

  LedgerCategory category(
    String name, [
    CategoryKind kind = CategoryKind.expense,
  ]) => store.categories.singleWhere((c) => c.name == name && c.kind == kind);
  Future<Map<String, Object?>> snapshot() async => {
    for (final table in LedgerUndoHistory.tables)
      table: await store.db.query(table, orderBy: 'rowid'),
  };
  Future<void> entry(EntryType type) => store.saveEntry(
    LedgerEntry(
      type: type,
      amount: 100,
      currency: Currency.eur,
      date: day,
      description: type.name,
      category: 'Groceries',
      accountId: store.accounts.single.id,
    ),
  );
  Future<void> invoice(CategoryKind kind) =>
      store.db.insert('scanned_invoices', {
        'draft': jsonEncode({
          'entry_type': kind.name,
          'category': 'Groceries',
          'items': [
            {'category': 'Groceries', 'extra': 'preserve'},
          ],
          'unknown': 42,
        }),
        'image_paths': '[]',
        'raw_response': 'original extraction',
        'created_at': day.toIso8601String(),
      });

  test('bulk deletion validates all categories and undoes together', () async {
    await entry(EntryType.expense);
    final ids = {category('Dining out').id, category('Groceries').id};
    final before = await snapshot();
    final count = store.history.actions.length;
    expect((await store.categoriesUsage(ids)).transactions, 1);
    await expectLater(store.deleteCategories(ids), throwsArgumentError);
    await expectLater(
      store.deleteCategories(ids, replacementId: ids.first),
      throwsArgumentError,
    );
    await expectLater(
      store.deleteCategories({...ids, category('Debt').id}),
      throwsArgumentError,
    );
    expect(await snapshot(), before);
    expect(store.history.actions.length, count);
    await store.deleteCategories(ids, replacementId: category('Other').id);
    expect(store.categories.any((c) => ids.contains(c.id)), isFalse);
    expect(store.entries.single.category, 'Other');
    expect(store.history.actions.length, count + 1);
    await store.undoLastAction();
    expect(await snapshot(), before);
  });

  test(
    'unused category deletes directly and undo restores its stable ID',
    () async {
      final before = await snapshot();
      final source = category('Groceries');
      expect(await store.categoryUsage(source.id), (transactions: 0, other: 0));
      await store.deleteCategory(source.id);
      expect(store.categories.any((c) => c.id == source.id), isFalse);
      await store.undoLastAction();
      expect(await snapshot(), before);
    },
  );

  test('replacement moves all matching references, preserves money and undoes exactly', () async {
    await store.saveCategory(kind: CategoryKind.income, name: 'Groceries');
    for (final type in [
      EntryType.expense,
      EntryType.refund,
      EntryType.income,
    ]) {
      await entry(type);
    }
    await store.saveRecurring(
      RecurringRule(
        description: 'Food',
        amount: 100,
        category: 'Groceries',
        accountId: store.accounts.single.id!,
        day: 1,
        nextDate: day,
        automatic: false,
      ),
      today: day,
    );
    final transactionId = store.entries
        .firstWhere((e) => e.type == EntryType.expense)
        .id;
    await store.db.insert('receipts', {
      'transaction_id': transactionId,
      'total': 100,
      'draft': jsonEncode({
        'category': 'Groceries',
        'items': [
          {'category': 'Groceries'},
        ],
      }),
      'image_paths': '[]',
      'raw_response': 'raw',
      'scanned_at': day.toIso8601String(),
    });
    await store.db.insert('receipt_items', {
      'transaction_id': transactionId,
      'description': 'Item',
      'quantity': '1',
      'total': 100,
      'category': 'Groceries',
      'edited': 0,
      'position': 0,
    });
    await invoice(CategoryKind.expense);
    await invoice(CategoryKind.income);
    final before = await snapshot();
    final balances = store.currentBalances.wealth;
    final source = category('Groceries');
    final target = category('Other');
    expect((await store.categoryUsage(source.id)).transactions, 2);
    await expectLater(store.deleteCategory(source.id), throwsArgumentError);
    expect(await snapshot(), before);
    await store.deleteCategory(source.id, replacementId: target.id);
    expect(
      store.entries
          .where((e) => e.type != EntryType.income)
          .every((e) => e.category == 'Other'),
      isTrue,
    );
    expect(
      store.entries.singleWhere((e) => e.type == EntryType.income).category,
      'Groceries',
    );
    expect(store.currentBalances.wealth, balances);
    for (final table in [
      'recurring_rules',
      'recurring_occurrences',
      'receipt_items',
    ]) {
      final rows = await store.db.query(table);
      expect(rows, isNotEmpty);
      expect(rows.every((r) => r['category'] == 'Other'), isTrue);
    }
    final drafts = await store.db.query('scanned_invoices', orderBy: 'id');
    final expense = jsonDecode(drafts.first['draft'] as String);
    expect(expense['category'], 'Other');
    expect(expense['items'].single['category'], 'Other');
    expect(expense['unknown'], 42);
    expect(jsonDecode(drafts.last['draft'] as String)['category'], 'Groceries');
    expect(
      jsonDecode(
        (await store.db.query('receipts')).single['draft'] as String,
      )['category'],
      'Other',
    );
    await store.undoLastAction();
    expect(await snapshot(), before);
  });

  test(
    'income draft-only use requires a valid replacement and protects Debt',
    () async {
      await store.saveCategory(kind: CategoryKind.income, name: 'Groceries');
      await invoice(CategoryKind.income);
      final source = category('Groceries', CategoryKind.income);
      final before = await snapshot();
      for (final replacement in [null, source.id, category('Other').id, -1]) {
        await expectLater(
          store.deleteCategory(source.id, replacementId: replacement),
          throwsArgumentError,
        );
        expect(await snapshot(), before);
      }
      for (final kind in CategoryKind.values) {
        await expectLater(
          store.deleteCategory(category('Debt', kind).id),
          throwsArgumentError,
        );
      }
      final target = store.categories.firstWhere(
        (c) => c.kind == CategoryKind.income && c.id != source.id,
      );
      await store.deleteCategory(source.id, replacementId: target.id);
      expect(
        jsonDecode(
          (await store.db.query('scanned_invoices')).single['draft'] as String,
        )['category'],
        target.name,
      );
    },
  );

  test(
    'failed deletion rolls back moved references and undo history',
    () async {
      await entry(EntryType.expense);
      final before = await snapshot();
      final historyLength = store.history.actions.length;
      await store.db.execute(
        "CREATE TRIGGER reject_category_delete BEFORE DELETE ON categories BEGIN SELECT RAISE(ABORT, 'test failure'); END",
      );
      await expectLater(
        store.deleteCategory(
          category('Groceries').id,
          replacementId: category('Other').id,
        ),
        throwsA(isA<DatabaseException>()),
      );
      expect(await snapshot(), before);
      expect(store.history.actions.length, historyLength);
    },
  );
}
