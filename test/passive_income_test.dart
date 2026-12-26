import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneva/core/data/ledger_database.dart';
import 'package:moneva/core/data/transaction_csv.dart';
import 'package:moneva/core/data/app_backup.dart';
import 'package:moneva/core/data/ledger_store.dart';
import 'package:moneva/core/domain/ledger.dart';
import 'package:moneva/core/domain/recurring.dart';
import 'package:moneva/screens/cashflow_screen.dart';
import 'package:moneva/screens/transaction_form.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late LedgerStore store;
  late Directory directory;
  late String path;
  final now = DateTime.now();
  final month = DateTime(now.year, now.month - 1);
  setUp(() async {
    sqfliteFfiInit();
    directory = await Directory.systemTemp.createTemp('paxfox-passive-');
    path = '${directory.path}/ledger.sqlite';
    store = await LedgerStore.open(path: path, factory: databaseFactoryFfi);
    await store.addAccount(
      Account(
        name: 'Bank',
        currency: Currency.eur,
        opening: 100000,
        asOf: month,
        includeOnAsOf: true,
      ),
    );
  });
  tearDown(() async {
    await store.db.close();
    store.dispose();
    await directory.delete(recursive: true);
  });

  Future<void> postAsset() async {
    await store.saveRecurring(
      RecurringRule(
        description: 'Rent',
        amount: 17500,
        category: 'Salary',
        accountId: store.accounts.single.id!,
        day: 1,
        nextDate: month,
        endDate: month,
        type: EntryType.income,
        isAsset: true,
      ),
      today: month,
    );
    await store.processRecurring(today: month);
  }

  test(
    'asset posting saves classification; edits and Undo preserve it',
    () async {
      await postAsset();
      expect(store.entries.single.isPassiveIncome, isTrue);
      final old = store.entries.single;
      await store.saveEntry(
        store.entryFromInput(
          id: old.id,
          type: old.type,
          inputAmount: 18000,
          inputCurrency: Currency.eur,
          date: month,
          description: 'Updated rent',
          category: old.category,
          accountId: old.accountId,
          isPassiveIncome: old.isPassiveIncome,
        ),
      );
      expect(store.entries.single.isPassiveIncome, isTrue);
      await store.saveEntry(
        LedgerEntry.fromMap({
          ...store.entries.single.toMap(),
          'id': old.id,
          'is_passive_income': 0,
        }),
      );
      expect(store.entries.single.isPassiveIncome, isFalse);
      await store.undoLastAction();
      expect(store.entries.single.isPassiveIncome, isTrue);
      await store.db.update('recurring_rules', {'is_asset': 0});
      await store.refresh();
      expect(store.entries.single.isPassiveIncome, isTrue);
    },
  );

  test('v19 migration backfills linked income and keeps Undo usable', () async {
    await postAsset();
    await store.db.close();
    store.dispose();
    final legacy = await databaseFactoryFfi.openDatabase(path);
    await legacy.execute(
      'ALTER TABLE transactions DROP COLUMN is_passive_income',
    );
    for (final action in await legacy.query('undo_actions')) {
      final changes = jsonDecode(action['payload'] as String) as List;
      for (final change in changes) {
        if (change['table'] == 'transactions') {
          for (final key in ['before', 'after']) {
            (change[key] as Map?)?.remove('is_passive_income');
          }
        }
      }
      await legacy.update(
        'undo_actions',
        {'payload': jsonEncode(changes)},
        where: 'id = ?',
        whereArgs: [action['id']],
      );
    }
    await legacy.setVersion(19);
    await legacy.close();
    store = await LedgerStore.open(path: path, factory: databaseFactoryFfi);
    expect(await store.db.getVersion(), LedgerDatabase.schemaVersion);
    expect(store.entries.single.isPassiveIncome, isTrue);
    await store.undoLastAction();
    expect(store.entries, isEmpty);
  });

  test('CSV and full backup preserve the saved passive flag', () async {
    await postAsset();
    final csv = TransactionCsv.encode(store.entries, accounts: store.accounts);
    final preview = TransactionCsv.decode(
      utf8.encode(csv),
      null,
      null,
      accounts: store.accounts,
    );
    expect(preview.errors, isEmpty);
    expect(preview.rows.single.entry.isPassiveIncome, isTrue);
    final backup = AppBackup(
      store.db,
      supportDirectory: directory,
      temporaryDirectory: await Directory('${directory.path}/temp').create(),
      databaseFactory: databaseFactoryFfi,
    );
    final archive = await backup.create();
    final prepared = await backup.prepare(archive.file);
    try {
      await store.replaceFromBackup(() => backup.restore(prepared));
      expect(store.entries.single.isPassiveIncome, isTrue);
    } finally {
      await prepared.dispose();
      await archive.dispose();
    }
  });

  test('schema 19 backup backfills asset income during restore', () async {
    await postAsset();
    final backup = AppBackup(
      store.db,
      supportDirectory: directory,
      temporaryDirectory: await Directory('${directory.path}/temp').create(),
      databaseFactory: databaseFactoryFfi,
    );
    final original = await backup.create();
    final content = {
      for (final file in ZipDecoder().decodeBytes(
        await original.file.readAsBytes(),
      ))
        file.name: file.content,
    };
    final manifest = jsonDecode(
      utf8.decode(content['manifest.json']!),
    ) as Map<String, dynamic>;
    manifest['schema'] = 19;
    (manifest['tables']['transactions'] as List).remove('is_passive_income');
    final data = utf8
        .decode(content['data.ndjson']!)
        .split('\n')
        .where((line) => line.isNotEmpty)
        .map((line) {
          final record = jsonDecode(line) as Map<String, dynamic>;
          if (record['table'] == 'transactions') {
            for (final row in record['rows'] as List) {
              (row as Map).remove('is_passive_income');
            }
          }
          return jsonEncode(record);
        })
        .join('\n');
    content['data.ndjson'] = utf8.encode(data);
    manifest['files']['data.ndjson'] = {
      'size': content['data.ndjson']!.length,
      'sha256': sha256.convert(content['data.ndjson']!).toString(),
    };
    content['manifest.json'] = utf8.encode(jsonEncode(manifest));
    final zip = Archive();
    for (final entry in content.entries) {
      zip.add(ArchiveFile(entry.key, entry.value.length, entry.value));
    }
    final legacy = await File('${directory.path}/legacy.zip')
        .writeAsBytes(ZipEncoder().encode(zip));
    final prepared = await backup.prepare(legacy);
    try {
      await store.replaceFromBackup(() => backup.restore(prepared));
      expect(store.entries.single.isPassiveIncome, isTrue);
    } finally {
      await prepared.dispose();
      await original.dispose();
    }
  });

  test(
    'ordinary income defaults off and expenses reject passive classification',
    () async {
      final entry = store.entryFromInput(
        type: EntryType.income,
        inputAmount: 1000,
        inputCurrency: Currency.eur,
        date: month,
        description: 'Salary',
        category: 'Salary',
        accountId: store.accounts.single.id,
      );
      await store.saveEntry(entry);
      expect(store.entries.single.isPassiveIncome, isFalse);
      await expectLater(
        store.saveEntry(
          LedgerEntry(
            type: EntryType.expense,
            amount: 100,
            currency: Currency.eur,
            date: month,
            description: 'Food',
            category: 'Groceries',
            accountId: entry.accountId,
            isPassiveIncome: true,
          ),
        ),
        throwsArgumentError,
      );
    },
  );

  testWidgets('Cashflow reads previous-month flag without recurring linkage', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await store.saveEntry(
        store.entryFromInput(
          type: EntryType.income,
          inputAmount: 17500,
          inputCurrency: Currency.eur,
          date: month,
          description: 'Independent rent',
          category: 'Salary',
          accountId: store.accounts.single.id,
          isPassiveIncome: true,
        ),
      );
    });
    await tester.runAsync(() async {
      await store.saveEntry(
        store.entryFromInput(
          type: EntryType.expense,
          inputAmount: 35000,
          inputCurrency: Currency.eur,
          date: month,
          description: 'Expenses',
          category: 'Groceries',
          accountId: store.accounts.single.id,
        ),
      );
      await store.saveEntry(
        store.entryFromInput(
          type: EntryType.income,
          inputAmount: 50000,
          inputCurrency: Currency.eur,
          date: now,
          description: 'Current month income',
          category: 'Salary',
          accountId: store.accounts.single.id,
          isPassiveIncome: true,
        ),
      );
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CashflowScreen(store: store)),
      ),
    );
    await tester.pump();
    expect(
      find.text(
        'Previous month passive income: ${Currency.eur.display(17500)}',
      ),
      findsOneWidget,
    );
    expect(find.text('Progress: 50%'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('income editor shows saved passive classification', (
    tester,
  ) async {
    await tester.runAsync(postAsset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TransactionForm(store: store, entry: store.entries.single),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final toggle = find.widgetWithText(SwitchListTile, 'Passive income');
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    await tester.tap(toggle);
    await tester.pump();
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}
