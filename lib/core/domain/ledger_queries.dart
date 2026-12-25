import 'ledger.dart';
import 'transaction_filter.dart';

class LedgerIndex {
  LedgerIndex(Iterable<LedgerEntry> entries)
    : entries = List.unmodifiable(entries) {
    for (final entry in this.entries) {
      (_months[(entry.date.year, entry.date.month)] ??= []).add(entry);
    }
  }

  /// Prepare reports before publishing a new snapshot, outside navigation.
  factory LedgerIndex.prepared(Iterable<LedgerEntry> entries) {
    final index = LedgerIndex(entries);
    for (final key in index._months.keys) {
      final summary = index.forMonth(DateTime(key.$1, key.$2));
      for (final currency in summary.totalsByCurrency.keys) {
        summary.rankedCategories(currency);
      }
    }
    return index;
  }

  final List<LedgerEntry> entries;
  late final categoryNamesByType = {
    for (final type in EntryType.values)
      type: List<String>.unmodifiable(
        entries
            .where((entry) => entry.type == type)
            .map((entry) => entry.category)
            .toSet()
            .toList()
          ..sort(),
      ),
  };
  final _months = <(int, int), List<LedgerEntry>>{};
  final _summaries = <(int, int), MonthlyLedger>{};
  // Most snapshots are used only by Home/Overview. Build normalized text only
  // when a text search needs it, rather than delaying every snapshot reload.
  late final _searchText = [
    for (final entry in entries)
      '${entry.description} ${entry.notes} ${entry.category}'.toLowerCase(),
  ];
  final _filterResults =
      <(EntryType?, int?, String?, TransactionFilter), List<LedgerEntry>>{};
  String? _lastQuery;
  EntryType? _lastType;
  int? _lastAccount;
  String? _lastCategory;
  TransactionFilter? _lastFilter;
  List<LedgerEntry>? _lastResult;

  MonthlyLedger forMonth(DateTime month) {
    final key = (month.year, month.month);
    return _summaries.putIfAbsent(
      key,
      () => MonthlyLedger(_months[key] ?? const []),
    );
  }

  List<LedgerEntry> search({
    String query = '',
    EntryType? type,
    int? accountId,
    String? category,
    TransactionFilter filter = const TransactionFilter.all(),
  }) {
    final normalized = query.toLowerCase();
    if (normalized.isEmpty) {
      if (type == null &&
          accountId == null &&
          category == null &&
          filter.isAll) {
        return entries;
      }
      final key = (type, accountId, category, filter);
      final cached = _filterResults[key];
      if (cached != null) return cached;
      // Bound retained result lists when many filter combinations are used.
      if (_filterResults.length >= 16) {
        _filterResults.remove(_filterResults.keys.first);
      }
      return _filterResults[key] = List.unmodifiable(
        entries.where(
          (entry) =>
              (type == null || entry.type == type) &&
              (category == null || entry.category == category) &&
              filter.matches(entry) &&
              (accountId == null ||
                  entry.accountId == accountId ||
                  entry.destinationId == accountId),
        ),
      );
    }
    if (_lastQuery == normalized &&
        _lastType == type &&
        _lastAccount == accountId &&
        _lastCategory == category &&
        _lastFilter == filter) {
      return _lastResult!;
    }
    _lastQuery = normalized;
    _lastType = type;
    _lastAccount = accountId;
    _lastCategory = category;
    _lastFilter = filter;
    return _lastResult = List.unmodifiable([
      for (var i = 0; i < entries.length; i++)
        if ((type == null || entries[i].type == type) &&
            (category == null || entries[i].category == category) &&
            filter.matches(entries[i]) &&
            (accountId == null ||
                entries[i].accountId == accountId ||
                entries[i].destinationId == accountId) &&
            _searchText[i].contains(normalized))
          entries[i],
    ]);
  }
}

class MonthlyLedger {
  MonthlyLedger(Iterable<LedgerEntry> entries)
    : entries = List.unmodifiable(entries) {
    final spending = <LedgerEntry>[];
    final income = <LedgerEntry>[];
    final totals = <Currency, Totals>{};
    final categories = <(Currency, String), int>{};
    for (final entry in this.entries) {
      (totals[entry.currency] ??= Totals()).add(entry);
      switch (entry.type) {
        case EntryType.expense || EntryType.refund:
          spending.add(entry);
          final key = (entry.currency, entry.category);
          (_categoryEntries[key] ??= []).add(entry);
          categories.update(
            key,
            (value) => value + _spendingAmount(entry),
            ifAbsent: () => _spendingAmount(entry),
          );
        case EntryType.income:
          income.add(entry);
        case EntryType.transfer:
          break;
      }
    }
    spendingEntries = List.unmodifiable(spending);
    incomeEntries = List.unmodifiable(income);
    totalsByCurrency = Map.unmodifiable(totals);
    spendingByCategory = Map.unmodifiable(categories);
    for (final key in _categoryEntries.keys) {
      _categoryEntries[key] = List.unmodifiable(_categoryEntries[key]!);
    }
  }

  final List<LedgerEntry> entries;
  late final List<LedgerEntry> spendingEntries;
  late final List<LedgerEntry> incomeEntries;
  late final Map<Currency, Totals> totalsByCurrency;
  late final Map<(Currency, String), int> spendingByCategory;
  final _categoryEntries = <(Currency, String), List<LedgerEntry>>{};
  final _rankedCategories =
      <Currency, List<MapEntry<(Currency, String), int>>>{};

  List<LedgerEntry> spendingForCategory(Currency currency, String category) =>
      _categoryEntries[(currency, category)] ?? const [];

  List<MapEntry<(Currency, String), int>> rankedCategories(Currency currency) =>
      _rankedCategories.putIfAbsent(currency, () {
        final ranked =
            spendingByCategory.entries
                .where((item) => item.key.$1 == currency)
                .toList()
              ..sort((a, b) => b.value.compareTo(a.value));
        return List.unmodifiable(ranked);
      });
  Totals totalsFor(Currency currency) => totalsByCurrency[currency] ?? Totals();
  Totals get eurTotals => totalsByCurrency[Currency.eur] ?? Totals();

  static int _spendingAmount(LedgerEntry entry) =>
      entry.type == EntryType.refund ? -entry.amount : entry.amount;
}

class AccountBalances {
  AccountBalances(
    Iterable<Account> accounts,
    Iterable<LedgerEntry> entries,
    DateTime through,
  ) {
    final byId = {for (final account in accounts) account.id: account};
    final starts = {
      for (final account in accounts) account.id: dateOnly(account.asOf),
    };
    final balances = {
      for (final account in accounts)
        if (account.id != null) account.id!: account.opening,
    };
    final end = dateOnly(through);

    for (final entry in entries) {
      if (entry.date.isAfter(end)) continue;
      for (final id in {
        entry.accountId,
        entry.destinationId,
      }.whereType<int>()) {
        final account = byId[id];
        if (account == null) continue;
        final start = starts[id]!;
        if (account.includeOnAsOf
            ? entry.date.isBefore(start)
            : !entry.date.isAfter(start)) {
          continue;
        }
        balances[id] = balances[id]! + entry.changeFor(account);
      }
    }

    byAccount = Map.unmodifiable(balances);
    var totalWealth = 0;
    var totalAvailable = 0;
    for (final account in accounts) {
      final balance = balances[account.id] ?? account.opening;
      totalWealth += account.toBase(balance);
      if (account.available) totalAvailable += account.toBase(balance);
    }
    wealth = totalWealth;
    available = totalAvailable;
  }

  late final Map<int, int> byAccount;
  late final int wealth;
  late final int available;
  int get blocked => wealth - available;
}
