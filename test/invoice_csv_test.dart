import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moneva/core/data/ledger_store.dart';
import 'package:moneva/core/data/transaction_csv.dart';
import 'package:moneva/core/domain/ledger.dart';
import 'package:moneva/features/receipts/invoice.dart';
import 'package:moneva/features/receipts/invoice_source_details.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late LedgerStore source, target;
  late Directory temp;
  var counter = 0;
  Future<LedgerStore> open() async {
    final store = await LedgerStore.open(
      path: '${temp.path}/ledger_${counter++}.sqlite',
      factory: databaseFactoryFfi,
    );
    await store.addAccount(
      Account(
        name: 'Cash',
        currency: Currency.eur,
        opening: 10000,
        asOf: DateTime(2026, 1, 1),
        includeOnAsOf: true,
        kind: AccountKind.cash,
      ),
    );
    return store;
  }

  Future<void> scan(LedgerStore store, String name) => store.saveInvoiceBatch(
    draft: InvoiceDraft(
      merchant: name,
      date: DateTime(2026, 1, 2),
      currency: 'EUR',
      category: 'Groceries',
      total: 250,
      items: const [
        InvoiceItem(
          description: 'Milk',
          quantity: '1',
          total: 300,
          category: 'Groceries',
        ),
        InvoiceItem(
          description: 'Discount',
          quantity: '1',
          total: -50,
          category: 'Groceries',
        ),
      ],
    ),
    accountId: store.accounts.single.id!,
    imagePaths: [],
  );
  CsvPreview decode(String text) => TransactionCsv.decode(
    utf8.encode(text),
    null,
    null,
    accounts: target.accounts,
  );
  String export(LedgerStore store) => TransactionCsv.encode(
    store.entries,
    accounts: store.accounts,
    invoiceGroups: store.invoiceGroups,
  );

  setUp(() async {
    sqfliteFfiInit();
    temp = await Directory.systemTemp.createTemp('paxfox_invoice_csv_');
    source = await open();
    target = await open();
  });
  tearDown(() async {
    await source.db.close();
    source.dispose();
    await target.db.close();
    target.dispose();
    await temp.delete(recursive: true);
  });

  test(
    'invoices round-trip with names, separate groups, refunds and no documents',
    () async {
      await scan(source, 'Market, "North"');
      await scan(source, 'Other shop');
      await source.saveEntry(
        LedgerEntry(
          type: EntryType.income,
          amount: 100,
          currency: Currency.eur,
          date: DateTime(2026, 1, 3),
          description: 'Ordinary',
          category: 'Salary',
          accountId: source.accounts.single.id,
        ),
      );
      // Occupy a local ID: imported references must never join an unrelated invoice.
      await scan(target, 'Existing invoice');
      final parsed = decode(export(source));
      expect(parsed.errors, isEmpty);
      expect(
        parsed.rows.where((r) => r.invoiceReference != null),
        hasLength(4),
      );
      expect(
        parsed.rows
            .singleWhere((r) => r.entry.description == 'Ordinary')
            .invoiceReference,
        isNull,
      );
      final result = await target.importCsv(parsed.rows, skipExisting: false);
      expect(result.imported, 5);
      final groups = target.invoiceGroups.values.toSet();
      expect(groups, hasLength(3));
      expect(groups.map((g) => g.id).toSet(), hasLength(3));
      expect(groups.any((g) => g.label.endsWith('Market, "North"')), isTrue);
      final imported = target.entries
          .where(
            (e) =>
                target.invoiceGroups[e.id]?.label.endsWith('Market, "North"') ??
                false,
          )
          .toList();
      expect(imported, hasLength(2));
      expect(
        imported.any((e) => e.type == EntryType.refund && e.amount == 50),
        isTrue,
      );
      final data = (await target.scannedInvoiceFor(imported.first.id!))!;
      expect(jsonDecode(data['image_paths'] as String), isEmpty);
      expect(data['raw_response'], '');
      final groupId = target.invoiceGroups[imported.first.id]!.id;
      await target.renameInvoice(groupId, 'Renamed imported invoice');
      final again = decode(export(target));
      expect(again.errors, isEmpty);
      expect(
        again.rows.where((r) => r.invoiceName == 'Renamed imported invoice'),
        hasLength(2),
      );
      final duplicate = await target.importCsv(parsed.rows);
      expect(duplicate.imported, 0);
      expect(duplicate.skipped, 5);
      expect((await target.db.query('scanned_invoices')), hasLength(3));
      for (final entry in imported) {
        await target.deleteEntry(entry.id!);
      }
      expect((await target.db.query('scanned_invoices')), hasLength(2));
    },
  );

  test('invoice columns support reordered headers, optional names and reject conflicts', () {
    const head =
        'Invoice name,Invoice reference,Date,Details,Category,Cost,Notes more info,Account,Type,Destination account,Currency\n';
    final parsed = decode(
      '${head}Shop,ref,2.1.26,Milk,Groceries,1,,Cash,expense,,EUR\nShop,ref,2.1.26,Soap,Groceries,1,,Cash,expense,,EUR',
    );
    expect(parsed.errors, isEmpty);
    expect(parsed.rows.map((r) => r.invoiceReference), everyElement('ref'));
    expect(
      decode('${head}Shop,,2.1.26,Milk,Groceries,1,,Cash,expense,,EUR').errors,
      isNotEmpty,
    );
    expect(
      decode(
        '${head}Shop,ref,2.1.26,Milk,Groceries,1,,Cash,expense,,EUR\nDifferent,ref,2.1.26,Soap,Groceries,1,,Cash,expense,,EUR',
      ).errors,
      isNotEmpty,
    );
    expect(
      decode('$head,ref,2.1.26,Milk,Groceries,1,,Cash,expense,,EUR').errors,
      isEmpty,
    );
  });

  test(
    'failed import rolls back invoice metadata with financial writes',
    () async {
      final bad = CsvTransactionRow(
        number: 2,
        invoiceReference: 'ref',
        invoiceName: 'Shop',
        entry: LedgerEntry(
          type: EntryType.expense,
          amount: 20000,
          currency: Currency.eur,
          date: DateTime(2026, 1, 2),
          description: 'Too much',
          category: 'Groceries',
          accountId: target.accounts.single.id,
        ),
      );
      await expectLater(target.importCsv([bad]), throwsFormatException);
      expect(target.entries, isEmpty);
      expect(await target.db.query('scanned_invoices'), isEmpty);
      expect(await target.db.query('scanned_invoice_entries'), isEmpty);
    },
  );

  testWidgets('document-free invoice source remains usable', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: InvoiceSourceDetails(
            source: Future.value({'image_paths': '[]', 'raw_response': ''}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scanned invoice'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'No document attached. Invoice details and transactions are still available.',
      ),
      findsOneWidget,
    );
    expect(find.text('Original extracted data'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
