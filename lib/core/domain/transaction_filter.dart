import 'ledger.dart';

typedef TypedCategory = ({EntryType type, String name});

/// Empty types means all types; no categories for a type means all its categories.
class TransactionFilter {
  const TransactionFilter.all()
    : types = const {},
      categories = const {},
      _namesByType = const {};

  TransactionFilter({
    Iterable<EntryType> types = const [],
    Iterable<TypedCategory> categories = const [],
  }) : types = Set.unmodifiable(types),
       categories = Set.unmodifiable(categories),
       _namesByType = _groupCategories(categories);

  final Set<EntryType> types;
  final Set<TypedCategory> categories;
  final Map<EntryType, Set<String>> _namesByType;
  static Map<EntryType, Set<String>> _groupCategories(
    Iterable<TypedCategory> categories,
  ) {
    final result = <EntryType, Set<String>>{};
    for (final category in categories) {
      (result[category.type] ??= {}).add(category.name);
    }
    return result;
  }

  bool get isAll => types.isEmpty && categories.isEmpty;

  bool matches(LedgerEntry entry) =>
      (types.isEmpty || types.contains(entry.type)) &&
      (_namesByType[entry.type]?.contains(entry.category) ?? true);

  @override
  bool operator ==(Object other) =>
      other is TransactionFilter &&
      types.length == other.types.length &&
      types.containsAll(other.types) &&
      categories.length == other.categories.length &&
      categories.containsAll(other.categories);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(types),
    Object.hashAllUnordered(categories),
  );
}
