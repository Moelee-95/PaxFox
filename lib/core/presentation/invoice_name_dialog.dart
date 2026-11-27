import 'package:flutter/material.dart';

import '../data/ledger_store.dart';
import 'async_action.dart';
import 'transaction_list.dart';

Future<void> editInvoiceName(
  BuildContext context,
  LedgerStore store,
  InvoiceGroupInfo group,
) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => _InvoiceNameDialog(store: store, group: group),
);

class _InvoiceNameDialog extends StatefulWidget {
  const _InvoiceNameDialog({required this.store, required this.group});
  final LedgerStore store;
  final InvoiceGroupInfo group;

  @override
  State<_InvoiceNameDialog> createState() => _InvoiceNameDialogState();
}

class _InvoiceNameDialogState extends State<_InvoiceNameDialog> {
  final _form = GlobalKey<FormState>();
  final _action = AsyncAction();
  late final _name = TextEditingController(
    text: widget.group.label
        .replaceFirst('Invoice #${widget.group.id}', '')
        .replaceFirst(RegExp(r'^ - '), ''),
  );

  @override
  void dispose() {
    _name.dispose();
    _action.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final saved = await _action.run(
      () => widget.store.renameInvoice(widget.group.id, _name.text),
      failureMessage: 'Could not rename this invoice. Try again.',
    );
    if (saved && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _action,
    builder: (context, _) => PopScope(
      canPop: !_action.busy,
      child: AlertDialog(
        title: const Text('Edit invoice name'),
        content: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Invoice #${widget.group.id}'),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _name,
                  autofocus: true,
                  enabled: !_action.busy,
                  maxLength: 200,
                  decoration: const InputDecoration(
                    labelText: 'Merchant / payer name',
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a merchant / payer name.'
                      : null,
                  onFieldSubmitted: (_) {
                    if (!_action.busy) _save();
                  },
                ),
                if (_action.error != null)
                  Text(
                    _action.error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _action.busy ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _action.busy ? null : _save,
            child: Text(_action.busy ? 'Saving…' : 'Save'),
          ),
        ],
      ),
    ),
  );
}
