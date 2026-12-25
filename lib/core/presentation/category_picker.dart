import 'package:flutter/material.dart';

import '../data/ledger_store.dart';
import '../domain/category.dart';
import '../domain/ledger.dart';
import '../domain/transaction_filter.dart';
import '../../screens/category_form.dart';
import '../../screens/categories_screen.dart';
import 'app_sheet.dart';
import 'category_colors.dart';
import 'category_icons.dart';
import 'entry_type_picker.dart';

typedef CategorySelection = ({EntryType type, String? name});
Future<CategorySelection?> showCategoryPicker(
  BuildContext context, {
  required LedgerStore store,
  required EntryType type,
  String? selected,
  List<EntryType>? types,
}) async {
  final original = store.categoryFor(selected ?? '', type);
  final result = await showAppSheet<CategorySelection>(
    context,
    builder: (_) => TypeCategoryPickerSheet(
      store: store,
      type: type,
      selected: selected,
      types: types ?? [type],
    ),
  );
  // A category rename is already saved independently. Keep an open editor's
  // selection attached to that category's stable ID even if the picker closes.
  if (result == null && original != null) {
    final renamed = store.categories
        .where((c) => c.id == original.id)
        .firstOrNull;
    if (renamed != null && renamed.name != original.name) {
      return (type: type, name: renamed.name);
    }
  }
  return result;
}

Future<TransactionFilter?> showTransactionFilterPicker(
  BuildContext context, {
  required LedgerStore store,
  required TransactionFilter selected,
}) => showAppSheet<TransactionFilter>(
  context,
  builder: (_) => TypeCategoryPickerSheet(
    store: store,
    type: selected.types.firstOrNull ?? EntryType.expense,
    selected: null,
    types: EntryType.values,
    filter: selected,
  ),
);

/// Shared type tabs and lazy category grid for single editing or staged filtering.
class TypeCategoryPickerSheet extends StatefulWidget {
  const TypeCategoryPickerSheet({
    super.key,
    required this.store,
    required this.type,
    required this.selected,
    required this.types,
    this.filter,
  });
  final LedgerStore store;
  final EntryType type;
  final String? selected;
  final List<EntryType> types;
  final TransactionFilter? filter;
  @override
  State<TypeCategoryPickerSheet> createState() =>
      _TypeCategoryPickerSheetState();
}

class _TypeCategoryPickerSheetState extends State<TypeCategoryPickerSheet> {
  late EntryType type =
      !filtering &&
          widget.type == EntryType.transfer &&
          widget.types.contains(EntryType.expense)
      ? EntryType.expense
      : widget.type;
  late final selectedTypes = {...?widget.filter?.types};
  late final selectedCategories = {...?widget.filter?.categories};
  late bool multipleTypes = selectedTypes.length > 1;
  final _activeTypeKey = GlobalKey();
  final _typeHintKey = GlobalKey<TooltipState>();
  bool get filtering => widget.filter != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final active = _activeTypeKey.currentContext;
      if (mounted && active != null) {
        Scrollable.ensureVisible(active, alignment: .5);
      }
    });
  }

  void selectType(EntryType option, {bool longPress = false}) {
    if (!filtering && option == EntryType.transfer) {
      Navigator.pop(context, (type: option, name: null));
      return;
    }
    setState(() {
      if (filtering) {
        if (longPress) {
          multipleTypes = true;
          selectedTypes.add(option);
        } else if (multipleTypes) {
          if (type == option && selectedTypes.contains(option)) {
            selectedTypes.remove(option);
          } else {
            selectedTypes.add(option);
          }
        } else {
          selectedTypes
            ..clear()
            ..add(option);
          selectedCategories.removeWhere((category) => category.type != option);
        }
      }
      type = option;
    });
  }

  List<LedgerCategory> categoriesForType() {
    if (!filtering) return widget.store.categoriesFor(type);
    final saved = type == EntryType.transfer
        ? <LedgerCategory>[]
        : widget.store.categoriesFor(type);
    final names = saved.map((category) => category.name).toSet();
    final extra = widget.store
        .transactionCategoriesFor(type)
        .where((name) => !names.contains(name))
        .toList();
    return [
      ...saved,
      for (var i = 0; i < extra.length; i++)
        LedgerCategory(
          id: -i - 1,
          name: extra[i],
          kind: categoryKind(type),
          icon: type == EntryType.transfer
              ? CategoryIcon.transfer
              : CategoryIcon.general,
        ),
    ];
  }

  Future<void> edit([LedgerCategory? category]) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => CategoryForm(
          store: widget.store,
          kind: categoryKind(type),
          category: category,
          lockKind: widget.types.map(categoryKind).toSet().length == 1,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.store,
    builder: (context, _) {
      final categories = categoriesForType();
      final colors = Theme.of(context).colorScheme;
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      return SelectionSheet(
        title: filtering ? 'Filter type & category' : 'Select Category',
        footer: filtering
            ? Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    TextButton(
                      onPressed: () => setState(() {
                        selectedTypes.clear();
                        selectedCategories.clear();
                        multipleTypes = false;
                      }),
                      child: const Text('Reset'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.pop(
                          context,
                          TransactionFilter(
                            types: selectedTypes,
                            categories: selectedCategories.where(
                              (c) => selectedTypes.contains(c.type),
                            ),
                          ),
                        ),
                        child: const Text('Apply filters'),
                      ),
                    ),
                  ],
                ),
              )
            : null,
        toolbar: Row(
          children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(32),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width =
                        ((constraints.maxWidth -
                                    4 * (widget.types.length - 1)) /
                                widget.types.length)
                            .clamp(104.0 * scale, double.infinity);
                    return SingleChildScrollView(
                      key: const ValueKey('category-type-row'),
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final option in widget.types)
                            Padding(
                              padding: EdgeInsets.only(
                                right: option == widget.types.last ? 0 : 4,
                              ),
                              child: SizedBox(
                                key: option == type ? _activeTypeKey : null,
                                width: width,
                                child: Tooltip(
                                  message: entryTypeLabel(option),
                                  child: TextButton(
                                    key: ValueKey(
                                      'category-type-${option.name}',
                                    ),
                                    style: TextButton.styleFrom(
                                      minimumSize: const Size(0, 44),
                                      side: filtering && type == option
                                          ? BorderSide(
                                              color: colors.primary,
                                              width: 2,
                                            )
                                          : BorderSide.none,
                                      foregroundColor:
                                          (filtering
                                              ? selectedTypes.contains(option)
                                              : type == option)
                                          ? Colors.white
                                          : colors.onSurface,
                                      backgroundColor:
                                          (filtering
                                              ? selectedTypes.contains(option)
                                              : type == option)
                                          ? entryTypeColor(option)
                                          : Colors.transparent,
                                    ),
                                    onPressed: () => selectType(option),
                                    onLongPress: filtering
                                        ? () => selectType(
                                            option,
                                            longPress: true,
                                          )
                                        : null,
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        if (filtering &&
                                            selectedTypes.contains(option)) ...[
                                          const Icon(Icons.check, size: 16),
                                          const SizedBox(width: 4),
                                        ],
                                        Flexible(
                                          child: Text(
                                            entryTypeLabel(option),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
            if (filtering) ...[
              IconButton.filledTonal(
                key: const ValueKey('category-filter-all'),
                tooltip: 'All ${entryTypeLabel(type).toLowerCase()} categories',
                isSelected:
                    selectedTypes.contains(type) &&
                    !selectedCategories.any(
                      (category) => category.type == type,
                    ),
                onPressed: () => setState(() {
                  selectedTypes.add(type);
                  selectedCategories.removeWhere(
                    (category) => category.type == type,
                  );
                }),
                icon: const Icon(Icons.select_all, size: 20),
                selectedIcon: const Icon(Icons.done_all, size: 20),
              ),
              Tooltip(
                key: _typeHintKey,
                triggerMode: TooltipTriggerMode.manual,
                showDuration: const Duration(seconds: 5),
                message: multipleTypes
                    ? 'Tap a type to browse; tap it again to deselect.'
                    : 'Long-press a type to select multiple types.',
                child: IconButton(
                  key: const ValueKey('category-type-help'),
                  onPressed: () =>
                      _typeHintKey.currentState?.ensureTooltipVisible(),
                  icon: const Icon(
                    Icons.info_outline,
                    size: 18,
                    semanticLabel: 'Type selection help',
                  ),
                ),
              ),
            ] else ...[
              IconButton.filledTonal(
                tooltip: 'Edit categories',
                onPressed: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => CategoriesScreen(
                      store: widget.store,
                      initialKind: categoryKind(type),
                    ),
                  ),
                ),
                icon: const Icon(Icons.edit_outlined),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                style: IconButton.styleFrom(
                  backgroundColor: const Color(0xff7c4dff),
                  foregroundColor: Colors.white,
                ),
                tooltip: 'Add category',
                onPressed: () => edit(),
                icon: const Icon(Icons.add),
              ),
            ],
          ],
        ),
        child: categories.isEmpty
            ? Center(
                child: Text(
                  filtering
                      ? 'No categories for this type.'
                      : 'No categories. Tap + to add one.',
                ),
              )
            : LayoutBuilder(
                builder: (context, constraints) => GridView.builder(
                  key: ValueKey(('type-category-grid', type)),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: scale > 1.4
                        ? 2
                        : constraints.maxWidth >= 360
                        ? 4
                        : 3,
                    mainAxisExtent: 76 + 40 * scale,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 8,
                  ),
                  itemCount: categories.length,
                  itemBuilder: (context, index) {
                    final category = categories[index];
                    final color = Color(
                      category.color ?? defaultCategoryColor(category.kind),
                    );
                    final typedCategory = (type: type, name: category.name);
                    final selected = filtering
                        ? selectedTypes.contains(type) &&
                              selectedCategories.contains(typedCategory)
                        : category.name == widget.selected &&
                              type == widget.type;
                    return Semantics(
                      selected: selected,
                      button: true,
                      child: InkWell(
                        key: ValueKey('pick-category-${category.id}'),
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          if (filtering) {
                            setState(() {
                              selectedTypes.add(type);
                              if (!selectedCategories.add(typedCategory)) {
                                selectedCategories.remove(typedCategory);
                              }
                            });
                          } else {
                            Navigator.pop(context, (
                              type: type,
                              name: category.name,
                            ));
                          }
                        },
                        child: Column(
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                CircleAvatar(
                                  radius: 27,
                                  backgroundColor: color,
                                  foregroundColor: categoryForeground(color),
                                  child: categoryGlyph(
                                    categoryIconData(category.icon),
                                    size: 26,
                                  ),
                                ),
                                if (selected)
                                  Positioned(
                                    right: -4,
                                    bottom: -2,
                                    child: Icon(
                                      Icons.check_circle,
                                      color: colors.primary,
                                      size: 22,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              category.name,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
      );
    },
  );
}

class CategoryPickerField extends StatelessWidget {
  const CategoryPickerField({
    super.key,
    required this.store,
    required this.type,
    required this.value,
    required this.onChanged,
    this.types,
    this.label = 'Category',
    this.header = false,
    this.enabled = true,
  });
  final LedgerStore store;
  final EntryType type;
  final String? value;
  final ValueChanged<CategorySelection> onChanged;
  final List<EntryType>? types;
  final String label;
  final bool header, enabled;
  @override
  Widget build(BuildContext context) {
    final category = store.categoryFor(value ?? '', type);
    return FormField<String>(
      key: ValueKey('category-field-$type-$value'),
      initialValue: category?.name,
      validator: (_) => type != EntryType.transfer && category == null
          ? 'Select a category.'
          : null,
      builder: (field) => InkWell(
        key: const ValueKey('category-picker'),
        borderRadius: BorderRadius.circular(16),
        onTap: !enabled
            ? null
            : () async {
                final result = await showCategoryPicker(
                  context,
                  store: store,
                  type: type,
                  selected: value,
                  types: types,
                );
                if (result != null && context.mounted) {
                  field.didChange(result.name);
                  onChanged(result);
                }
              },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: header ? null : label,
            border: header ? InputBorder.none : null,
            enabledBorder: header ? InputBorder.none : null,
            errorText: field.errorText,
            errorStyle: header ? const TextStyle(color: Colors.white) : null,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
          ),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: category?.color == null
                    ? (header
                          ? Colors.white24
                          : Theme.of(context).colorScheme.secondaryContainer)
                    : Color(category!.color!),
                child: categoryGlyph(
                  categoryIconData(category?.icon ?? CategoryIcon.general),
                  color: category?.color != null
                      ? categoryForeground(Color(category!.color!))
                      : header
                      ? Colors.white
                      : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      type == EntryType.transfer
                          ? 'Transfer'
                          : category?.name ?? 'Select category',
                      maxLines: header ? 1 : null,
                      overflow: header ? TextOverflow.ellipsis : null,
                      style: TextStyle(
                        color: header ? Colors.white : null,
                        fontSize:
                            header &&
                                MediaQuery.viewInsetsOf(context).bottom == 0
                            ? 20
                            : 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (header && MediaQuery.viewInsetsOf(context).bottom == 0)
                      Text(
                        entryTypeLabel(type),
                        style: const TextStyle(color: Colors.white70),
                      ),
                  ],
                ),
              ),
              Icon(Icons.expand_more, color: header ? Colors.white : null),
            ],
          ),
        ),
      ),
    );
  }
}
