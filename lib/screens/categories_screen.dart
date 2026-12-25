import 'package:flutter/material.dart';

import '../core/presentation/undo_button.dart';
import '../core/data/ledger_store.dart';
import '../core/domain/category.dart';
import '../core/domain/ledger.dart';
import '../core/presentation/category_colors.dart';
import '../core/presentation/category_icons.dart';
import '../core/presentation/info_button.dart';
import '../core/presentation/ledger_refresh.dart';
import 'category_form.dart';
import 'category_delete_dialog.dart';
import '../core/presentation/outlined_tabs.dart';

class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({
    super.key,
    required this.store,
    this.initialKind = CategoryKind.expense,
  });
  final LedgerStore store;
  final CategoryKind initialKind;

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen>
    with SingleTickerProviderStateMixin {
  late final tabs = TabController(
    length: 2,
    initialIndex: widget.initialKind.index,
    vsync: this,
  );
  final _selected = <int>{};
  late int _selectionTab = widget.initialKind.index;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    tabs.addListener(_tabChanged);
    widget.store.addListener(_pruneSelection);
  }

  void _tabChanged() {
    if (_selectionTab == tabs.index) return;
    _selectionTab = tabs.index;
    if (_selected.isNotEmpty) setState(_selected.clear);
  }

  void _pruneSelection() {
    final existing = widget.store.categories.map((c) => c.id).toSet();
    if (_selected.any((id) => !existing.contains(id))) {
      setState(() => _selected.retainAll(existing));
    }
  }

  void _toggle(LedgerCategory category) {
    if (_busy || category.isSystemDebt) return;
    setState(() {
      if (!_selected.add(category.id)) _selected.remove(category.id);
    });
  }

  Future<void> _deleteSelected() async {
    if (_busy || _selected.isEmpty) return;
    final categories = widget.store.categories
        .where((c) => _selected.contains(c.id))
        .toList();
    final ids = categories.map((c) => c.id).toSet();
    setState(() => _busy = true);
    try {
      final usage = await widget.store.categoriesUsage(ids);
      if (!mounted) return;
      final deleted = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => CategoryDeleteDialog(
          store: widget.store,
          category: categories.first,
          categories: categories,
          usage: usage,
        ),
      );
      if (deleted == true && mounted) setState(_selected.clear);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is ArgumentError
                  ? '${error.message}'
                  : 'Could not check categories. Please retry.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    widget.store.removeListener(_pruneSelection);
    tabs.dispose();
    super.dispose();
  }

  void edit(CategoryKind kind, [LedgerCategory? category]) {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) =>
            CategoryForm(store: widget.store, kind: kind, category: category),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _selected.isEmpty && !_busy,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !_busy) setState(_selected.clear);
    },
    child: Scaffold(
      appBar: AppBar(
        leading: _selected.isEmpty
            ? null
            : IconButton(
                tooltip: 'Cancel selection',
                onPressed: _busy ? null : () => setState(_selected.clear),
                icon: const Icon(Icons.close),
              ),
        title: Text(
          _selected.isEmpty ? 'Categories' : '${_selected.length} selected',
        ),
        centerTitle: true,
        actions: [
          if (_selected.isNotEmpty) ...[
            IconButton(
              tooltip: 'Select all categories',
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _selected.addAll(
                        widget.store.categories
                            .where(
                              (c) =>
                                  c.kind.index == tabs.index && !c.isSystemDebt,
                            )
                            .map((c) => c.id),
                      );
                    }),
              icon: const Icon(Icons.select_all),
            ),
            IconButton(
              tooltip: 'Delete selected categories',
              onPressed: _busy ? null : _deleteSelected,
              icon: const Icon(Icons.delete_outline),
            ),
          ] else ...[
            UndoButton(store: widget.store),
            const InfoButton(
              title: 'About categories',
              message: 'Choose from these categories when adding transactions. Renaming a category also updates its existing transactions. Long-press to select multiple categories, then use the top bar to select all or delete. Used categories require a replacement. The built-in Debt categories are protected. Refunds use expense categories.',
            ),
          ],
          AnimatedBuilder(
            animation: tabs,
            builder: (context, _) => Padding(
              padding: const EdgeInsets.only(right: 16),
              child: IconButton.filled(
                tooltip: tabs.index == 0
                    ? 'Add expense category'
                    : 'Add income category',
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xff7c4dff),
                  foregroundColor: Colors.white,
                ),
                onPressed: () => edit(CategoryKind.values[tabs.index]),
                icon: const Icon(Icons.add),
              ),
            ),
          ),
        ],
      ),
      body: LedgerRefresh(
        store: widget.store,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
              child: OutlinedTabs(
                controller: tabs,
                colors: const [OutlinedTabs.expense, OutlinedTabs.income],
                tabs: const [
                  Tab(text: 'Expenses', height: 52),
                  Tab(text: 'Income', height: 52),
                ],
              ),
            ),
            Expanded(
              child: ListenableBuilder(
                listenable: widget.store,
                builder: (context, _) => TabBarView(
                  controller: tabs,
                  children: [
                    for (final kind in CategoryKind.values)
                      _CategoryList(
                        categories: widget.store.categoriesFor(
                          kind == CategoryKind.expense
                              ? EntryType.expense
                              : EntryType.income,
                        ),
                        kind: kind,
                        selected: _selected,
                        onSelect: _toggle,
                        onEdit: (category) => _selected.isEmpty
                            ? edit(kind, category)
                            : _toggle(category),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _CategoryList extends StatelessWidget {
  const _CategoryList({
    required this.categories,
    required this.kind,
    required this.onEdit,
    required this.selected,
    required this.onSelect,
  });
  final List<LedgerCategory> categories;
  final CategoryKind kind;
  final ValueChanged<LedgerCategory> onEdit;
  final Set<int> selected;
  final ValueChanged<LedgerCategory> onSelect;

  @override
  Widget build(BuildContext context) {
    if (categories.isEmpty) {
      return const Center(child: Text('No categories. Tap + to add one.'));
    }
    return ListView.separated(
      key: PageStorageKey(kind),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: categories.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) => _CategoryCard(
        category: categories[index],
        number: index + 1,
        onTap: () => onEdit(categories[index]),
        onLongPress: () => onSelect(categories[index]),
        selecting: selected.isNotEmpty,
        selected: selected.contains(categories[index].id),
      ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.category,
    required this.number,
    required this.onTap,
    required this.onLongPress,
    required this.selecting,
    required this.selected,
  });
  final LedgerCategory category;
  final int number;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final bool selecting, selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = Color(category.color ?? defaultCategoryColor(category.kind));
    return Tooltip(
      message: selecting && category.isSystemDebt
          ? 'The built-in Debt category is protected'
          : '${selecting ? 'Select' : 'Edit'} ${category.name}',
      child: Material(
        color: selected
            ? colors.primaryContainer
            : colors.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          selected: selected,
          key: ValueKey('category-card-${category.id}'),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 12,
          ),
          minVerticalPadding: 12,
          horizontalTitleGap: 16,
          leading: CircleAvatar(
            radius: 25,
            backgroundColor: color,
            foregroundColor: categoryForeground(color),
            child: categoryGlyph(categoryIconData(category.icon), size: 26),
          ),
          title: Text(
            category.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
          ),
          subtitle: Text(
            category.kind == CategoryKind.expense
                ? 'Expense Category'
                : 'Income Category',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: selecting
              ? Icon(
                  category.isSystemDebt
                      ? Icons.lock_outline
                      : selected
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (MediaQuery.sizeOf(context).width >= 360 ||
                        MediaQuery.textScalerOf(context).scale(14) <= 20)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          child: Text(
                            '#$number',
                            style: TextStyle(color: colors.onSurfaceVariant),
                          ),
                        ),
                      ),
                    const Icon(Icons.chevron_right, size: 20),
                  ],
                ),
          onTap: selecting && category.isSystemDebt ? null : onTap,
          onLongPress: category.isSystemDebt ? null : onLongPress,
        ),
      ),
    );
  }
}
