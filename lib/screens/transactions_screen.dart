import 'package:flutter/material.dart';

import '../core/data/ledger_store.dart';
import '../core/domain/ledger.dart';
import '../core/domain/transaction_filter.dart';
import '../core/presentation/category_picker.dart';
import '../core/presentation/transaction_list.dart';
import '../core/presentation/entry_type_picker.dart';

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({
    super.key,
    required this.entries,
    required this.store,
    required this.search,
    required this.onSearchChanged,
    required this.onFilterChanged,
    required this.tileBuilder,
    this.accounts = const [],
    this.accountId,
    this.onAccountChanged,
    this.filter = const TransactionFilter.all(),
    this.invoiceGroups = const {},
    this.onEditInvoice,
  });

  final List<Account> accounts;
  final int? accountId;
  final ValueChanged<int?>? onAccountChanged;
  final LedgerStore store;
  final TransactionFilter filter;
  final ValueChanged<TransactionFilter> onFilterChanged;
  final List<LedgerEntry> entries;
  final String search;
  final ValueChanged<String> onSearchChanged;
  final Widget Function(LedgerEntry) tileBuilder;
  final Map<int, InvoiceGroupInfo> invoiceGroups;
  final ValueChanged<InvoiceGroupInfo>? onEditInvoice;

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  late final _search = TextEditingController(text: widget.search);
  late bool _searchOpen = widget.search.isNotEmpty;

  String get _filterLabel {
    if (widget.filter.isAll) return 'Type / category';
    final types = widget.filter.types;
    final categories = widget.filter.categories;
    final typeLabel = types.length == 1
        ? entryTypeLabel(types.single)
        : '${types.length} types';
    if (categories.isEmpty) return typeLabel;
    return '$typeLabel · ${categories.length == 1 ? categories.single.name : '${categories.length} categories'}';
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          key: const ValueKey('transaction-filters'),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: SizedBox(
            height: 48,
            child: _searchOpen
                ? TextField(
                    controller: _search,
                    autofocus: true,
                    style: Theme.of(context).textTheme.bodyMedium,
                    decoration: InputDecoration(
                      hintText: 'Search description, category or notes',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                      ),
                      prefixIcon: IconButton(
                        tooltip: 'Show filters',
                        icon: const Icon(Icons.arrow_back),
                        onPressed: () {
                          FocusManager.instance.primaryFocus?.unfocus();
                          setState(() => _searchOpen = false);
                        },
                      ),
                      suffixIcon: IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _search.clear();
                          widget.onSearchChanged('');
                        },
                      ),
                    ),
                    onChanged: widget.onSearchChanged,
                  )
                : Row(
                    children: [
                      IconButton(
                        tooltip: widget.search.isEmpty
                            ? 'Search transactions'
                            : 'Search: ${widget.search}',
                        onPressed: () => setState(() => _searchOpen = true),
                        icon: Badge(
                          isLabelVisible: widget.search.isNotEmpty,
                          child: const Icon(Icons.search),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Tooltip(
                          message: _filterLabel,
                          child: InkWell(
                            key: const ValueKey('transaction-category-filter'),
                            borderRadius: BorderRadius.circular(12),
                            onTap: () async {
                              final result = await showTransactionFilterPicker(
                                context,
                                store: widget.store,
                                selected: widget.filter,
                              );
                              if (result != null && mounted) {
                                widget.onFilterChanged(result);
                              }
                            },
                            child: _FilterLabel(
                              label: _filterLabel,
                              active: !widget.filter.isAll,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _FilterMenu<int>(
                          label: 'Account',
                          value: widget.accountId,
                          options: [
                            (value: null, label: 'All accounts'),
                            for (final account in widget.accounts)
                              (value: account.id, label: account.name),
                          ],
                          onChanged: widget.onAccountChanged,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
        Expanded(
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                sliver: SliverTransactionList(
                  entries: widget.entries,
                  tileBuilder: widget.tileBuilder,
                  invoiceGroups: widget.invoiceGroups,
                  onEditInvoice: widget.onEditInvoice,
                  emptyMessage: 'No matching transactions.',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

typedef _FilterOption<T> = ({T? value, String label});

class _FilterMenu<T> extends StatelessWidget {
  const _FilterMenu({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final T? value;
  final List<_FilterOption<T>> options;
  final ValueChanged<T?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final selected = options
        .where((option) => option.value == value)
        .firstOrNull;
    final selectedLabel = selected?.label ?? value?.toString() ?? label;
    return PopupMenuButton<_FilterOption<T>>(
      tooltip: '$label: $selectedLabel',
      enabled: onChanged != null,
      initialValue: selected,
      onSelected: (option) => onChanged?.call(option.value),
      itemBuilder: (_) => [
        for (final option in options)
          CheckedPopupMenuItem(
            key: ValueKey<Object>(('transaction-filter', label, option.value)),
            value: option,
            checked: option.value == value,
            child: Text(option.label),
          ),
      ],
      child: _FilterLabel(
        label: value == null ? label : selectedLabel,
        active: value != null,
      ),
    );
  }
}

class _FilterLabel extends StatelessWidget {
  const _FilterLabel({required this.label, required this.active});
  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      decoration: BoxDecoration(
        color: active ? colors.primaryContainer : colors.surfaceContainerLow,
        border: Border.all(
          color: active ? colors.primary : colors.outlineVariant,
        ),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: active ? colors.onPrimaryContainer : colors.onSurface,
              ),
            ),
          ),
          const Icon(Icons.expand_more, size: 12),
        ],
      ),
    );
  }
}
