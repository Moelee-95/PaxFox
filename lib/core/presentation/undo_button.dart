import 'package:flutter/material.dart';

import '../data/ledger_store.dart';

Future<void> undoAction(
  BuildContext context,
  LedgerStore store, {
  int? id,
  ValueChanged<String>? onError,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  messenger.hideCurrentSnackBar();
  try {
    final label = await store.undoLastAction(expectedId: id);
    if (context.mounted && label != null) {
      messenger.showSnackBar(SnackBar(content: Text('Undid: $label')));
    }
  } catch (error) {
    if (context.mounted) {
      final message = error is StateError
          ? error.message
          : 'Could not undo this change. Please retry.';
      if (onError != null) {
        onError(message);
      } else {
        messenger.showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }
}

/// A fixed 48px target, shared by the shell and management screens.
class UndoButton extends StatelessWidget {
  const UndoButton({super.key, required this.store});
  final LedgerStore store;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: store.history,
    builder: (context, _) => IconButton(
      tooltip: 'Undo & history',
      icon: Badge(
        isLabelVisible: store.history.actions.isNotEmpty,
        child: const Icon(Icons.undo_rounded),
      ),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => _HistorySheet(store: store),
      ),
    ),
  );
}

class _HistorySheet extends StatefulWidget {
  const _HistorySheet({required this.store});
  final LedgerStore store;

  @override
  State<_HistorySheet> createState() => _HistorySheetState();
}

class _HistorySheetState extends State<_HistorySheet> {
  LedgerStore get store => widget.store;
  String? _error;

  Future<void> _undo(int id) async {
    setState(() => _error = null);
    await undoAction(
      context,
      store,
      id: id,
      onError: (message) {
        if (mounted) setState(() => _error = message);
      },
    );
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .65,
      child: ListenableBuilder(
        listenable: Listenable.merge([store, store.history]),
        builder: (context, _) {
          final actions = store.history.actions;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                title: Text(
                  'Undo history',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                trailing: IconButton(
                  tooltip: 'Close history',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  'Undo the newest change first. Up to 50 saved changes stay available after restarting the app; large changes may shorten history.',
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ),
              Expanded(
                child: actions.isEmpty
                    ? const Center(child: Text('No changes to undo yet.'))
                    : ListView.builder(
                        itemCount: actions.length,
                        itemBuilder: (context, i) {
                          final action = actions[i];
                          final time = action.createdAt.toLocal();
                          final localizations = MaterialLocalizations.of(
                            context,
                          );
                          return ListTile(
                            leading: Icon(
                              i == 0 ? Icons.undo_rounded : Icons.history,
                            ),
                            title: Text(action.label),
                            subtitle: Text(
                              '${localizations.formatShortDate(time)} · ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(time))}',
                            ),
                            trailing: i == 0
                                ? TextButton(
                                    onPressed:
                                        store.history.busy ||
                                            store.snapshotNeedsRefresh ||
                                            store.restoringBackup
                                        ? null
                                        : () => _undo(action.id),
                                    child: store.history.busy
                                        ? const SizedBox.square(
                                            dimension: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Text('Undo'),
                                  )
                                : null,
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

/// Uses the root messenger so saved changes get a hint on every route.
class UndoFeedback extends StatefulWidget {
  const UndoFeedback({
    super.key,
    required this.store,
    required this.messengerKey,
    required this.child,
  });
  final LedgerStore store;
  final GlobalKey<ScaffoldMessengerState> messengerKey;
  final Widget child;

  @override
  State<UndoFeedback> createState() => _UndoFeedbackState();
}

class _UndoFeedbackState extends State<UndoFeedback> {
  late int _lastSeen;

  @override
  void initState() {
    super.initState();
    _lastSeen = widget.store.history.actions.firstOrNull?.id ?? 0;
    widget.store.addListener(_changed);
  }

  void _changed() {
    final action = widget.store.history.actions.firstOrNull;
    if (action == null || action.id <= _lastSeen) return;
    _lastSeen = action.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.store.setupCompleted) return;
      final messenger = widget.messengerKey.currentState;
      messenger?.clearSnackBars();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(action.label),
          duration: const Duration(seconds: 5),
          persist: false,
          action: SnackBarAction(
            label: 'Undo',
            onPressed: () {
              undoAction(context, widget.store, id: action.id);
            },
          ),
        ),
      );
    });
  }

  @override
  void dispose() {
    widget.store.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
