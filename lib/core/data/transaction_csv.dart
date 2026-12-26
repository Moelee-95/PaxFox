import 'dart:convert';

import 'package:csv/csv.dart';

import '../domain/ledger.dart';

class CsvTransactionRow {
  const CsvTransactionRow({
    required this.number,
    required this.entry,
    this.invoiceReference,
    this.invoiceName,
  });
  final int number;
  final LedgerEntry entry;
  final String? invoiceReference;
  final String? invoiceName;
}

class CsvPreview {
  const CsvPreview(this.rows, this.errors, {this.hasAssignments = false});
  final List<CsvTransactionRow> rows;
  final List<String> errors;
  final bool hasAssignments;
}

class TransactionCsv {
  static const headers = [
    'Date',
    'Details',
    'Category',
    'Cost',
    'Notes more info',
  ];
  static const invoiceHeaders = ['Invoice reference', 'Invoice name'];
  static const maxBytes = 5 * 1024 * 1024;
  static const maxRows = 5000;
  static const accountHeaders = [
    ...headers,
    'Account',
    'Type',
    'Destination account',
    'Currency',
  ];

  static const fxHeaders = [
    ...accountHeaders,
    'Account currency',
    'Account amount',
    'Destination currency',
    'Destination amount',
    'FX details',
  ];

  static String encode(
    Iterable<LedgerEntry> entries, {
    List<Account>? accounts,
    Map<int, ({int id, String label})> invoiceGroups = const {},
  }) {
    final values = entries.toList();
    final hasPassiveIncome = values.any((e) => e.isPassiveIncome);
    final hasInvoices = values.any((e) => invoiceGroups.containsKey(e.id));
    final byId = {for (final a in accounts ?? <Account>[]) a.id: a};
    final hasFx =
        accounts != null &&
        values.any(
          (e) =>
              e.fx != null ||
              (byId[e.accountId] != null &&
                  byId[e.accountId]!.currency != e.currency) ||
              (byId[e.destinationId] != null &&
                  byId[e.destinationId]!.currency != e.currency),
        );
    if (accounts == null && values.any((e) => e.fx != null)) {
      throw const FormatException(
        'Include accounts when exporting foreign-currency transactions.',
      );
    }
    final nameCounts = <String, int>{};
    for (final a in byId.values) {
      final name = a.name.trim().toLowerCase();
      nameCounts[name] = (nameCounts[name] ?? 0) + 1;
    }
    String accountName(int? id) {
      if (id == null) return '';
      final account = byId[id];
      if (account == null) {
        throw const FormatException('An exported account no longer exists.');
      }
      if (nameCounts[account.name.trim().toLowerCase()] != 1) {
        throw FormatException(
          'Rename duplicate accounts named "${account.name}" before exporting.',
        );
      }
      return account.name;
    }

    return Csv(addBom: true).encode([
      [
        ...(accounts == null
            ? headers
            : hasFx
            ? fxHeaders
            : accountHeaders),
        if (hasInvoices) ...invoiceHeaders,
        if (hasPassiveIncome) 'Passive income',
      ],
      for (final e in values)
        [
          '${e.date.day}.${e.date.month}.${e.date.year >= 2000 && e.date.year <= 2099 ? (e.date.year % 100).toString().padLeft(2, '0') : e.date.year.toString().padLeft(4, '0')}',
          e.description,
          e.category,
          '${e.currency.symbol}${e.currency.format(e.amount)}',
          e.notes,
          if (accounts != null) ...[
            accountName(e.accountId),
            e.type.name,
            accountName(e.destinationId),
            e.currency.code,
            if (hasFx) ...[
              byId[e.accountId]?.currency.code ?? '',
              e.accountId == null
                  ? ''
                  : byId[e.accountId]!.currency.format(
                      e.accountAmount ?? byId[e.accountId]!.fromBase(e.amount),
                    ),
              byId[e.destinationId]?.currency.code ?? '',
              e.destinationId == null
                  ? ''
                  : byId[e.destinationId]!.currency.format(
                      e.destinationAmount ??
                          byId[e.destinationId]!.fromBase(e.amount),
                    ),
              e.fx == null ? '' : jsonEncode(e.fx!.toMap()),
            ],
          ],
          if (hasInvoices) ...[
            invoiceGroups[e.id]?.id.toString() ?? '',
            invoiceGroups[e.id]?.label
                    .replaceFirst('Invoice #${invoiceGroups[e.id]?.id}', '')
                    .replaceFirst(RegExp(r'^ - '), '') ??
                '',
          ],
          if (hasPassiveIncome) e.isPassiveIncome ? '1' : '0',
        ],
    ]);
  }

  static CsvPreview decode(
    List<int> bytes,
    EntryType? type,
    int? accountId, {
    Currency currency = Currency.eur,
    List<Account> accounts = const [],
  }) {
    if (bytes.length > maxBytes) {
      throw const FormatException('Choose a CSV smaller than 5 MB.');
    }
    String text;
    try {
      text = utf8.decode(bytes).replaceFirst(RegExp(r'^\uFEFF'), '');
    } on FormatException {
      throw const FormatException(
        'Save the CSV with UTF-8 encoding and try again.',
      );
    }
    // The decoder tolerates an unterminated quoted field. Reject that case
    // explicitly rather than silently combining several transactions.
    var quoted = false;
    for (var i = 0; i < text.length; i++) {
      if (text[i] != '"') continue;
      if (quoted && i + 1 < text.length && text[i + 1] == '"') {
        i++;
      } else {
        quoted = !quoted;
      }
    }
    if (quoted) {
      throw const FormatException(
        'A quoted CSV field is not closed. Check the quotation marks.',
      );
    }
    final records = Csv(skipEmptyLines: false).decode(text);
    if (records.isEmpty) throw const FormatException('The CSV is empty.');
    final header = records.first
        .map((v) => v.toString().trim().toLowerCase())
        .toList();
    final hasAssignments =
        header.contains('account') || header.contains('type');
    final hasFx = header.contains('account amount');
    final hasPassiveIncome = header.contains('passive income');
    final hasInvoices = invoiceHeaders.any(
      (h) => header.contains(h.toLowerCase()),
    );
    final baseHeaders = hasAssignments
        ? (hasFx ? fxHeaders : accountHeaders)
        : headers;
    final expected = [
      ...baseHeaders,
      if (hasInvoices) ...invoiceHeaders,
      if (hasPassiveIncome) 'Passive income',
    ];
    if (header.length != expected.length ||
        header.toSet().length != header.length ||
        expected.any((h) => !header.contains(h.toLowerCase()))) {
      throw FormatException('Expected columns: ${expected.join(', ')}.');
    }
    if (!hasAssignments && type == EntryType.transfer) {
      throw const FormatException(
        'Transfers need Account, Type, Destination account and Currency columns.',
      );
    }
    final indices = expected
        .map((h) => header.indexOf(h.toLowerCase()))
        .toList();
    final accountsByName = <String, List<Account>>{};
    for (final a in accounts) {
      (accountsByName[a.name.trim().toLowerCase()] ??= []).add(a);
    }
    int? resolveAccount(String name) {
      if (name.trim().isEmpty) return null;
      final matches = accountsByName[name.trim().toLowerCase()] ?? const [];
      if (matches.length != 1) {
        throw FormatException(
          matches.isEmpty
              ? 'Account "$name" was not found. Add it in Accounts first.'
              : 'Account "$name" is ambiguous. Give the accounts different names.',
        );
      }
      if (matches.single.reportingCurrency != currency) {
        throw const FormatException('Account must use the app currency.');
      }
      return matches.single.id;
    }

    if (records.length > maxRows + 2) {
      throw const FormatException('Import up to 5,000 rows at a time.');
    }
    final rows = <CsvTransactionRow>[];
    final errors = <String>[];
    final invoiceNames = <String, String>{};
    for (var i = 1; i < records.length; i++) {
      final record = records[i];
      if (record.every((v) => v.toString().trim().isEmpty)) continue;
      if (rows.length + errors.length >= maxRows) {
        throw const FormatException('Import up to 5,000 rows at a time.');
      }
      try {
        if (record.length != expected.length) {
          throw FormatException(
            'Expected ${expected.length} columns. Quote prices containing commas.',
          );
        }
        final fields = indices.map((j) => record[j].toString()).toList();
        if (fields[1].trim().isEmpty) {
          throw const FormatException('Details are required.');
        }
        final rowType = hasAssignments
            ? EntryType.values
                  .where((t) => t.name == fields[6].trim().toLowerCase())
                  .firstOrNull
            : type ?? EntryType.expense;
        if (rowType == null) {
          throw const FormatException(
            'Type must be expense, income, refund or transfer.',
          );
        }
        if (hasAssignments && fields[8].trim().toUpperCase() != currency.code) {
          throw FormatException(
            'Currency must be ${currency.code}; amounts are not converted.',
          );
        }
        final sourceId = hasAssignments ? resolveAccount(fields[5]) : accountId;
        final destinationId = hasAssignments ? resolveAccount(fields[7]) : null;
        if (rowType == EntryType.transfer &&
            (sourceId == null ||
                destinationId == null ||
                sourceId == destinationId)) {
          throw const FormatException(
            'Transfers require two different accounts.',
          );
        }
        if (rowType != EntryType.transfer && destinationId != null) {
          throw const FormatException(
            'Only transfers have a destination account.',
          );
        }
        if (rowType != EntryType.transfer && fields[2].trim().isEmpty) {
          throw const FormatException('Category is required.');
        }
        int? nativeAmount(int? id, int currencyIndex, int amountIndex) {
          if (id == null) {
            if (fields[currencyIndex].isNotEmpty ||
                fields[amountIndex].isNotEmpty) {
              throw const FormatException(
                'Unassigned entries cannot have native account amounts.',
              );
            }
            return null;
          }
          final account = accounts.firstWhere((a) => a.id == id);
          if (fields[currencyIndex].trim().toUpperCase() !=
              account.currency.code) {
            throw const FormatException(
              'Native account currency differs from this CSV. Check account settings first.',
            );
          }
          return parseCost(fields[amountIndex], currency: account.currency);
        }

        FxSnapshot? snapshot;
        if (hasFx && fields[13].isNotEmpty) {
          try {
            snapshot = FxSnapshot.fromMap(
              jsonDecode(fields[13]) as Map<String, dynamic>,
            );
            ExchangeRate.parse(snapshot.sourceRate);
            if (snapshot.targetRate != null) {
              ExchangeRate.parse(snapshot.targetRate!);
            }
            for (final value in [
              snapshot.inputAmount,
              snapshot.sourceAmount,
              snapshot.targetAmount,
            ].whereType<int>()) {
              if (value <= 0 || value > 9000000000000000) {
                throw const FormatException('Invalid FX amount.');
              }
            }
          } catch (_) {
            throw const FormatException('Invalid FX details.');
          }
        }
        final reference = hasInvoices ? fields[baseHeaders.length].trim() : '';
        final invoiceName = hasInvoices
            ? fields[baseHeaders.length + 1].trim()
            : '';
        if (reference.length > 200 ||
            invoiceName.length > 200 ||
            (reference.isEmpty && invoiceName.isNotEmpty)) {
          throw const FormatException(
            'Invoice reference and name must be at most 200 characters; a name requires a reference.',
          );
        }
        if (reference.isNotEmpty) {
          if (rowType == EntryType.transfer) {
            throw const FormatException(
              'Transfers cannot belong to an invoice.',
            );
          }
          final previous = invoiceNames[reference];
          if (previous != null && previous != invoiceName) {
            throw const FormatException(
              'Rows with the same invoice reference must have the same invoice name.',
            );
          }
          invoiceNames[reference] = invoiceName;
        }
        final passiveValue = hasPassiveIncome ? fields.last.trim() : '0';
        if (!{'0', '1'}.contains(passiveValue) ||
            (passiveValue == '1' && rowType != EntryType.income)) {
          throw const FormatException(
            'Passive income must be 0 or 1 and applies only to income.',
          );
        }
        rows.add(
          CsvTransactionRow(
            number: i + 1,
            invoiceReference: reference.isEmpty ? null : reference,
            invoiceName: reference.isEmpty ? null : invoiceName,
            entry: LedgerEntry(
              type: rowType,
              isPassiveIncome: passiveValue == '1',
              amount: parseCost(fields[3], currency: currency),
              currency: currency,
              date: parseDate(fields[0]),
              description: fields[1].trim(),
              category: rowType == EntryType.transfer
                  ? 'Transfer'
                  : fields[2].trim(),
              accountId: sourceId,
              destinationId: destinationId,
              notes: fields[4],
              accountAmount: hasFx ? nativeAmount(sourceId, 9, 10) : null,
              destinationAmount: hasFx
                  ? nativeAmount(destinationId, 11, 12)
                  : null,
              fx: snapshot,
            ),
          ),
        );
      } on FormatException catch (e) {
        errors.add('Row ${i + 1}: ${e.message}');
      }
    }
    if (rows.isEmpty && errors.isEmpty) {
      errors.add('The CSV contains no transactions.');
    }
    return CsvPreview(rows, errors, hasAssignments: hasAssignments);
  }

  static DateTime parseDate(String text) {
    final value = text.trim();
    final local = RegExp(r'^(\d{1,2})\.(\d{1,2})\.(\d{2}|\d{4})$')
        .firstMatch(value);
    final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
    if (local == null && iso == null) {
      throw const FormatException(
        'Date must be D.M.YY, D.M.YYYY or YYYY-MM-DD.',
      );
    }
    final day = int.parse(local?[1] ?? iso![3]!);
    final month = int.parse(local?[2] ?? iso![2]!);
    var year = int.parse(local?[3] ?? iso![1]!);
    if (local != null && local[3]!.length == 2) year += 2000;
    final date = DateTime(year, month, day);
    if (year < 1900 ||
        year > 9999 ||
        date.year != year ||
        date.month != month ||
        date.day != day) {
      throw const FormatException('Date is not a valid calendar date.');
    }
    return date;
  }

  static int parseCost(String text, {Currency currency = Currency.eur}) {
    var value = text
        .trim()
        .replaceFirst(
          RegExp(
            '^(?:${RegExp.escape(currency.symbol.trim())}|${currency.code})\\s*',
            caseSensitive: false,
          ),
          '',
        )
        .replaceFirst(
          RegExp(
            '\\s*(?:${RegExp.escape(currency.symbol.trim())}|${currency.code})\$',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    // Accept plain decimals and explicitly grouped German/English amounts.
    if (RegExp('^\\d{1,3}(?:\\.\\d{3})+,\\d{1,${currency.exponent}}\$')
        .hasMatch(value)) {
      value = value.replaceAll('.', '').replaceAll(',', '.');
    } else if (RegExp('^\\d{1,3}(?:,\\d{3})+\\.\\d{1,${currency.exponent}}\$')
        .hasMatch(value)) {
      value = value.replaceAll(',', '');
    }
    try {
      final amount = currency.parse(value);
      if (amount > 0) return amount;
    } on FormatException {
      // Use the same field-specific message for malformed and zero values.
    }
    throw FormatException('Cost must be a positive ${currency.code} amount.');
  }
}
