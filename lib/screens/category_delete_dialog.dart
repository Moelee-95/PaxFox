import 'package:flutter/material.dart';

import '../core/data/ledger_store.dart';
import '../core/domain/category.dart';
import '../core/presentation/async_action.dart';
import '../core/presentation/busy_label.dart';

class CategoryDeleteDialog extends StatefulWidget {
  const CategoryDeleteDialog({
    super.key,
    required this.store,
    required this.category,
    required this.usage,
    this.categories,
  });

  final LedgerStore store;
  final LedgerCategory category;
  final ({int transactions, int other}) usage;
  final List<LedgerCategory>? categories;

  @override
  State<CategoryDeleteDialog> createState() => _CategoryDeleteDialogState();
}

class _CategoryDeleteDialogState extends State<CategoryDeleteDialog> {
  late final _action = AsyncAction()..addListener(() => setState(() {}));
  int? _replacement;
  late final _categories = widget.categories ?? [widget.category];
  late final _ids = _categories.map((c) => c.id).toSet();

  bool get _used => widget.usage.transactions + widget.usage.other > 0;

  @override
  void dispose() {
    _action.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final deleted = await _action.run(
      () => widget.store.deleteCategories(_ids, replacementId: _replacement),
      failureMessage: 'Could not delete category. Please retry.',
    );
    if (deleted && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_action.busy,
    child: AlertDialog(
      title: Text(
        _ids.length == 1
            ? 'Delete ${widget.category.name}?'
            : 'Delete ${_ids.length} categories?',
      ),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _used
                ? '${_ids.length == 1 ? 'This category is' : 'These categories are'} used by ${widget.usage.transactions} transaction${widget.usage.transactions == 1 ? '' : 's'}. '
                      'Choose another ${widget.category.kind.name} category before deleting. '
                      'Linked transactions, recurring payments and saved invoice items will move to it.'
                : _ids.length == 1
                ? 'This category is unused and can be deleted.'
                : 'These categories are unused and can be deleted.',
          ),
          if (_used) ...[
            const SizedBox(height: 16),
            DropdownButtonFormField<int>(
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Move to category'),
              items: [
                for (final category in widget.store.categories)
                  if (category.kind == widget.category.kind &&
                      !_ids.contains(category.id))
                    DropdownMenuItem(
                      value: category.id,
                      child: Text(
                        category.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
              ],
              onChanged: _action.busy
                  ? null
                  : (value) => setState(() => _replacement = value),
            ),
          ],
          if (_action.error != null) ...[
            const SizedBox(height: 12),
            Text(
              _action.error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _action.busy ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _action.busy || (_used && _replacement == null)
              ? null
              : _delete,
          child: BusyLabel(
            busy: _action.busy,
            label: _ids.length == 1 ? 'Delete category' : 'Delete categories',
          ),
        ),
      ],
    ),
  );
}
