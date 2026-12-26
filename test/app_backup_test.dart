import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneva/core/data/app_backup.dart';
import 'package:moneva/core/data/ledger_store.dart';
import 'package:moneva/core/domain/ledger.dart';
import 'package:moneva/core/domain/recurring.dart';
import 'package:moneva/features/receipts/invoice.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory root, support, temporary;
  late LedgerStore store;
  late AppBackup service;

  setUp(() async {
    sqfliteFfiInit();
    root = await Directory.systemTemp.createTemp('paxfox-backup-test-');
    support = await Directory(p.join(root.path, 'support')).create();
    temporary = await Directory(p.join(root.path, 'temp')).create();
    store = await LedgerStore.open(
      path: p.join(support.path, 'ledger.sqlite'),
      factory: databaseFactoryFfi,
    );
    service = AppBackup(
      store.db,
      supportDirectory: support,
      temporaryDirectory: temporary,
      databaseFactory: databaseFactoryFfi,
    );
    await store.completeSetup([
      Account(
        name: 'Bank',
        kind: AccountKind.cash,
        currency: Currency.eur,
        opening: 1000000,
        asOf: DateTime(2020),
        includeOnAsOf: true,
      ),
    ]);
  });
  tearDown(() async {
    await store.db.close();
    store.dispose();
    await root.delete(recursive: true);
  });

  Future<void> seed() async {
    await store.saveProfile(name: 'Local name', email: 'person@example.com');
    await store.saveInvoiceSettings(
      seconds: 120,
      configUrl: store.geminiConfigUrl,
      useManualKey: true,
      manualKey: 'saved-private-scanner-token',
    );
    await store.saveExchangeRates({'eur_iqd': '1772'});
    await store.saveDebt(
      Debt(
        name: 'Loan',
        amount: 10000,
        currency: Currency.eur,
        deadline: DateTime(2026, 12, 31, 9),
      ),
    );
    await store.payDebt(
      store.debts.single.id!,
      LedgerEntry(
        type: EntryType.expense,
        amount: 2500,
        currency: Currency.eur,
        date: DateTime(2026, 1, 2),
        description: 'Loan payment',
        category: store.debtCategory(EntryType.expense),
        accountId: store.accounts.single.id,
      ),
    );
    final today = dateOnly(DateTime.now());
    await store.saveRecurring(
      RecurringRule(
        description: 'Reminder',
        amount: 100,
        category: store.categoriesFor(EntryType.income).first.name,
        type: EntryType.income,
        accountId: store.accounts.single.id!,
        day: today.day,
        nextDate: today,
        automatic: false,
      ),
    );
    await store.db.insert('recurring_reminders', {
      'id': 87,
      'rule_id': store.recurringRules.single.id,
      'due_date': dayKey(today),
    });
    await store.db.delete('recurring_reminders'); // sequence must survive too
    await Directory(p.join(support.path, 'receipts')).create();
    await File(p.join(support.path, 'receipts', 'photo.jpg'))
        .writeAsBytes([255, 216, 1, 2, 255, 217]);
    await File(p.join(support.path, 'receipts', 'scan.pdf'))
        .writeAsString('%PDF-1.7 invoice');
    InvoiceDraft draft(String merchant) => InvoiceDraft(
      merchant: merchant,
      date: DateTime(2026, 1, 2),
      currency: 'EUR',
      category: 'Groceries',
      total: 200,
      raw: '{"original":"extraction"}',
      items: const [
        InvoiceItem(
          description: 'Same description',
          quantity: '1',
          total: 100,
          category: 'Groceries',
        ),
        InvoiceItem(
          description: 'Same description',
          quantity: '1',
          total: 100,
          category: 'Groceries',
        ),
      ],
    );
    await store.saveInvoiceBatch(
      draft: draft('Shop'),
      accountId: store.accounts.single.id!,
      imagePaths: ['receipts/photo.jpg', 'receipts/scan.pdf'],
    );
    await store.saveInvoice(
      draft: draft('Legacy invoice'),
      accountId: store.accounts.single.id!,
      imagePaths: [r'receipts\photo.jpg'],
    );
  }

  Future<Map<String, List<Map<String, Object?>>>> snapshot({
    bool stripPaths = false,
  }) async {
    final tables = await store.db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name != 'undo_actions' ORDER BY name",
    );
    return {
      for (final table in tables)
        table['name'] as String: [
          for (final row in await store.db.query(
            table['name'] as String,
            orderBy: 'rowid',
          ))
            if (table['name'] == 'sqlite_sequence' &&
                row['name'] == 'undo_actions')
              ...<Map<String, Object?>>[]
            else if (stripPaths &&
                ['receipts', 'scanned_invoices'].contains(table['name']))
              {...row}..remove('image_paths')
            else
              row,
        ],
    };
  }

  Future<File> rewrite(
    File input, {
    void Function(Map<String, dynamic>)? manifestChange,
    String Function(String)? dataChange,
    String? extraName,
    bool repairHash = true,
  }) async {
    final decoded = ZipDecoder().decodeBytes(await input.readAsBytes());
    final content = {for (final file in decoded) file.name: file.content};
    final manifest = jsonDecode(
      utf8.decode(content['manifest.json']!),
    ) as Map<String, dynamic>;
    if (dataChange != null) {
      content['data.ndjson'] = utf8.encode(
        dataChange(utf8.decode(content['data.ndjson']!)),
      );
      if (repairHash) {
        manifest['files']['data.ndjson'] = {
          'size': content['data.ndjson']!.length,
          'sha256': sha256.convert(content['data.ndjson']!).toString(),
        };
      }
    }
    manifestChange?.call(manifest);
    final archive = Archive();
    for (final entry in content.entries) {
      final bytes = entry.key == 'manifest.json'
          ? utf8.encode(jsonEncode(manifest))
          : entry.value;
      archive.add(ArchiveFile(entry.key, bytes.length, bytes));
    }
    if (extraName != null) archive.add(ArchiveFile(extraName, 1, [1]));
    return File(p.join(root.path, 'changed.zip'))
        .writeAsBytes(ZipEncoder().encode(archive));
  }

  test('full round trip preserves every table, secrets, debt principal, history and attachment bytes', () async {
    await seed();
    final original = await snapshot(stripPaths: true);
    final archive = await service.create();
    final prepared = await service.prepare(archive.file);
    try {
      expect(prepared.accounts, 1);
      expect(prepared.transactions, 4);
      expect(prepared.documents, 2);
      // Current data is independent from the selected snapshot until restore.
      await store.saveProfile(name: 'Changed', email: '');
      await store.replaceFromBackup(() => service.restore(prepared));
      expect(await snapshot(stripPaths: true), original);
      expect(store.profileName, 'Local name');
      expect(store.geminiManualKey, 'saved-private-scanner-token');
      expect(store.debts.single.amount, 7500); // no double settlement
      expect(store.restoreRevision.value, 1);
      final rows = [
        ...await store.db.query('receipts'),
        ...await store.db.query('scanned_invoices'),
      ];
      final paths = <String>{};
      for (final row in rows) {
        paths.addAll(
          (jsonDecode(row['image_paths'] as String) as List).cast<String>(),
        );
      }
      expect(paths.length, 2);
      for (final path in paths) {
        final bytes = await File(p.join(support.path, p.fromUri(path)))
            .readAsBytes();
        expect(path.startsWith('receipts/restored-'), isTrue);
        expect(
          bytes,
          path.endsWith('.pdf')
              ? utf8.encode('%PDF-1.7 invoice')
              : [255, 216, 1, 2, 255, 217],
        );
      }
      expect(await store.db.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      // Financial and protected-category triggers were restored, not imported.
      await store.deleteEntry(store.debtPaymentLinks.keys.single);
      expect(store.debts.single.amount, 10000);
      await expectLater(
        store.db.delete('categories', where: "name = 'Debt'"),
        throwsA(isA<DatabaseException>()),
      );
    } finally {
      await prepared.dispose();
      await archive.dispose();
    }
  });

  test(
    'backup replacement can be undone with documents and prior history intact',
    () async {
      await seed();
      final archive = await service.create();
      await store.saveProfile(name: 'Before restore', email: '');
      final before = await snapshot(stripPaths: true);
      final oldId = store.history.actions.first.id;
      final prepared = await service.prepare(archive.file);
      try {
        await store.replaceFromBackup(
          () => service.restore(prepared, history: store.history),
        );
        expect(store.profileName, 'Local name');
        expect(store.history.actions.first.label, 'Restore full backup');
        await store.undoLastAction();
        final after = await snapshot(stripPaths: true);
        // Journal and notification AUTOINCREMENT counters deliberately never rewind.
        after.remove('sqlite_sequence');
        before.remove('sqlite_sequence');
        expect(after, before);
        expect(store.history.actions.first.id, oldId);
        expect(
          await File(p.join(support.path, 'receipts', 'photo.jpg')).exists(),
          isTrue,
        );
        await store.undoLastAction();
        expect(store.profileName, 'Local name');
      } finally {
        await prepared.dispose();
        await archive.dispose();
      }
    },
  );

  test(
    'schema 18 archives remain compatible after adding local undo history',
    () async {
      final archive = await service.create();
      try {
        final legacy = await rewrite(
          archive.file,
          manifestChange: (m) {
            m['schema'] = 18;
            (m['tables']['transactions'] as List).remove('is_passive_income');
          },
          dataChange: (data) => data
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
              .join('\n'),
        );
        final prepared = await service.prepare(legacy);
        await prepared.dispose();
      } finally {
        await archive.dispose();
      }
    },
  );

  test(
    'restore keeps local action IDs monotonic after history is emptied',
    () async {
      await store.saveProfile(name: 'First', email: '');
      final archive = await service.create();
      await store.saveProfile(name: 'Second', email: '');
      final lastId = store.history.actions.first.id;
      await store.undoLastAction();
      await store.undoLastAction();
      final prepared = await service.prepare(archive.file);
      try {
        await store.replaceFromBackup(
          () => service.restore(prepared, history: store.history),
        );
        expect(store.history.actions.first.id, greaterThan(lastId));
      } finally {
        await prepared.dispose();
        await archive.dispose();
      }
    },
  );

  test(
    'archive restores into a different installation and survives reopening',
    () async {
      await seed();
      final before = await snapshot(stripPaths: true);
      final archive = await service.create();
      final destination = await Directory(p.join(root.path, 'new-installation'))
          .create();
      final path = p.join(destination.path, 'ledger.sqlite');
      final other = await LedgerStore.open(
        path: path,
        factory: databaseFactoryFfi,
      );
      final target = AppBackup(
        other.db,
        supportDirectory: destination,
        temporaryDirectory: temporary,
        databaseFactory: databaseFactoryFfi,
      );
      final prepared = await target.prepare(archive.file);
      try {
        await other.replaceFromBackup(() => target.restore(prepared));
        expect(other.profileName, 'Local name');
        expect(other.currentBalances.wealth, store.currentBalances.wealth);
        for (final table in before.keys) {
          final rows = await other.db.query(table, orderBy: 'rowid');
          expect([
            for (final row in rows)
              if (table == 'sqlite_sequence' && row['name'] == 'undo_actions')
                ...<Map<String, Object?>>[]
              else if (['receipts', 'scanned_invoices'].contains(table))
                {...row}..remove('image_paths')
              else
                row,
          ], before[table]);
        }
      } finally {
        await prepared.dispose();
        await other.db.close();
        other.dispose();
        await archive.dispose();
      }
      final reopened = await LedgerStore.open(
        path: path,
        factory: databaseFactoryFfi,
      );
      try {
        expect(reopened.profileName, 'Local name');
        expect(reopened.geminiManualKey, 'saved-private-scanner-token');
        final invoice = (await reopened.db.query('scanned_invoices')).single;
        for (final name in (jsonDecode(
          invoice['image_paths'] as String,
        ) as List).cast<String>()) {
          expect(
            await File(p.join(destination.path, p.fromUri(name))).exists(),
            isTrue,
          );
        }
      } finally {
        await reopened.db.close();
        reopened.dispose();
      }
    },
  );

  test(
    'rejects a local ZIP header path that differs from its central directory',
    () async {
      await seed();
      final archive = await service.create();
      try {
        final bytes = await archive.file.readAsBytes();
        final original = utf8.encode('manifest.json');
        final replacement = utf8.encode('../escape.zip');
        var offset = -1;
        for (var i = 0; i <= bytes.length - original.length; i++) {
          if (List.generate(
            original.length,
            (j) => bytes[i + j] == original[j],
          ).every((same) => same)) {
            offset = i;
            break;
          }
        }
        expect(offset, greaterThanOrEqualTo(0));
        bytes.setRange(offset, offset + replacement.length, replacement);
        final damaged = await File(p.join(root.path, 'header-mismatch.zip'))
            .writeAsBytes(bytes);
        await expectLater(service.prepare(damaged), throwsFormatException);
        expect(
          await File(p.join(temporary.path, 'escape.zip')).exists(),
          isFalse,
        );
      } finally {
        await archive.dispose();
      }
    },
  );

  test('cancelled preview does not touch database or invoice files; re-exporting restored data works', () async {
    await seed();
    final before = await snapshot();
    final archive = await service.create();
    final prepared = await service.prepare(archive.file);
    await prepared.dispose();
    expect(await snapshot(), before);
    expect(
      await File(p.join(support.path, 'receipts/photo.jpg')).exists(),
      isTrue,
    );
    final next = await service.prepare(archive.file);
    await store.replaceFromBackup(() => service.restore(next));
    await next.dispose();
    final second = await service.create();
    final again = await service.prepare(second.file);
    expect(again.documents, 2);
    await again.dispose();
    await second.dispose();
    await archive.dispose();
  });

  test(
    'missing invoice attachment fails backup without silently omitting it',
    () async {
      await seed();
      await File(p.join(support.path, 'receipts/photo.jpg')).delete();
      await expectLater(service.create(), throwsFormatException);
      expect(await temporary.list().toList(), isEmpty);
    },
  );

  test('rejects damaged data, wrong versions, traversal, extra files and broken foreign keys before replacement', () async {
    await seed();
    final before = await snapshot();
    final archive = await service.create();
    try {
      final cases = <Future<File> Function()>[
        () => rewrite(
          archive.file,
          dataChange: (data) => '$data ',
          repairHash: false,
        ),
        () => rewrite(archive.file, manifestChange: (m) => m['schema'] = 999),
        () => rewrite(archive.file, extraName: '../escaped.jpg'),
        () => rewrite(archive.file, extraName: 'unexpected.txt'),
        () => rewrite(
          archive.file,
          dataChange: (data) => data
              .split('\n')
              .map((line) {
                if (line.isEmpty) return line;
                final part = jsonDecode(line) as Map<String, dynamic>;
                if (part['table'] == 'transactions') {
                  for (final row in part['rows']) {
                    row['account_id'] = 999999;
                  }
                }
                return jsonEncode(part);
              })
              .join('\n'),
        ),
      ];
      for (final change in cases) {
        await expectLater(
          service.prepare(await change()),
          throwsA(anyOf(isA<FormatException>(), isA<DatabaseException>())),
        );
        expect(await snapshot(), before);
      }
      expect(await File(p.join(root.path, 'escaped.jpg')).exists(), isFalse);
    } finally {
      await archive.dispose();
    }
  });

  test(
    'failed final replacement rolls back rows, triggers and new attachments',
    () async {
      await seed();
      final archive = await service.create();
      final prepared = await service.prepare(archive.file);
      // Simulate a destination-side write failure after validation.
      final duplicate = store.entries
          .where((e) => e.description == 'Same description')
          .first;
      await store.deleteEntry(duplicate.id!);
      await store.db.execute(
        'CREATE UNIQUE INDEX test_write_failure ON transactions(description)',
      );
      final before = await snapshot();
      final existingFiles = await Directory(p.join(support.path, 'receipts'))
          .list(recursive: true)
          .where((e) => e is File)
          .length;
      try {
        await expectLater(
          store.replaceFromBackup(() => service.restore(prepared)),
          throwsA(isA<DatabaseException>()),
        );
        expect(await snapshot(), before);
        expect(store.restoreRevision.value, 0);
        expect(store.restoringBackup, isFalse);
        expect(
          await Directory(p.join(support.path, 'receipts'))
              .list(recursive: true)
              .where((e) => e is File)
              .length,
          existingFiles,
        );
        await expectLater(
          store.db.delete('categories', where: "name = 'Debt'"),
          throwsA(isA<DatabaseException>()),
        );
      } finally {
        await prepared.dispose();
        await archive.dispose();
      }
    },
  );

  test(
    'batches more than one page without losing rows or unused settings',
    () async {
      final batch = store.db.batch();
      for (var i = 0; i < 451; i++) {
        batch.insert('settings', {
          'key': 'future-setting-$i',
          'value': 'value-$i',
        });
      }
      await batch.commit(noResult: true);
      final before = await snapshot();
      final archive = await service.create();
      final prepared = await service.prepare(archive.file);
      try {
        await store.replaceFromBackup(() => service.restore(prepared));
        expect(await snapshot(), before);
      } finally {
        await prepared.dispose();
        await archive.dispose();
      }
    },
  );
}
