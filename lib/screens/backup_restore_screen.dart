import 'dart:io';

import 'package:flutter/material.dart';

import '../core/data/app_backup.dart';
import '../core/data/backup_files.dart';
import '../core/data/ledger_store.dart';
import '../core/data/recurring_notifications.dart';
import '../core/domain/number_format.dart';
import '../core/presentation/info_button.dart';
import 'csv_screen.dart';

class BackupRestoreScreen extends StatefulWidget {
  const BackupRestoreScreen({
    super.key,
    required this.store,
    this.backup,
    this.pickFile = BackupFiles.pick,
    this.saveFile = BackupFiles.save,
  });
  final LedgerStore store;
  final AppBackup? backup;
  final Future<PickedBackupFile?> Function() pickFile;
  final Future<bool> Function(File) saveFile;

  @override
  State<BackupRestoreScreen> createState() => _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends State<BackupRestoreScreen> {
  late final backup = widget.backup ?? AppBackup(widget.store.db);
  bool busy = false;
  String? progress;
  String? error;
  String? result;

  Future<void> run(String label, Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      progress = label;
      error = null;
      result = null;
    });
    try {
      await action();
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message.toString());
    } catch (_) {
      if (mounted) {
        setState(
          () =>
              error = 'Could not complete the backup operation. Please retry.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          progress = null;
        });
      }
    }
  }

  Future<void> create() => run('Creating full backup…', () async {
    final archive = await backup.create();
    try {
      if (!mounted) return;
      setState(() => progress = 'Choose where to save your backup…');
      final saved = await widget.saveFile(archive.file);
      if (mounted && saved) {
        setState(
          () => result =
              'Full backup saved, including invoice pictures and PDFs.',
        );
      }
    } finally {
      await archive.dispose();
    }
  });

  Future<void> restore() => run('Checking full backup…', () async {
    final picked = await widget.pickFile();
    if (picked == null) return;
    PreparedRestore? prepared;
    try {
      prepared = await backup.prepare(picked.file);
      if (!mounted) return;
      final ready = prepared;
      final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Replace all app data?'),
          scrollable: true,
          content: Text(
            'Backup from ${MaterialLocalizations.of(context).formatMediumDate(ready.createdAt.toLocal())}.\n\n'
            '${formatInteger(ready.accounts)} ${ready.accounts == 1 ? 'account' : 'accounts'}, ${formatInteger(ready.transactions)} ${ready.transactions == 1 ? 'transaction' : 'transactions'} and ${formatInteger(ready.documents)} invoice ${ready.documents == 1 ? 'document' : 'documents'}.\n\n'
            'This replaces all current accounts, transactions, recurring payments, debts, settings and invoice documents. Save a full backup first if you want to keep the current data.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Replace & restore'),
            ),
          ],
        ),
      );
      if (approved != true || !mounted) return;
      setState(() => progress = 'Restoring full backup…');
      Future<void> replace() =>
          widget.store.replaceFromBackup(() => backup.restore(ready));
      final reminders = RecurringNotifications.instance;
      if (reminders == null) {
        await replace();
      } else {
        await reminders.duringRestore(replace);
      }
    } finally {
      await prepared?.dispose();
      await picked.dispose();
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Full backup restored.')));
      Navigator.popUntil(context, (route) => route.isFirst);
    }
  });

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Backup & restore')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (busy) ...[
            const SizedBox(height: 16),
            const LinearProgressIndicator(),
            const SizedBox(height: 8),
            Text(progress!, semanticsLabel: progress),
          ],
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (result != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Text(result!),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.backup_outlined),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Full app backup',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      const InfoButton(
                        title: 'Full app backup',
                        message: 'One compressed ZIP includes all saved accounts, balances, transactions, categories, recurring rules and history, debts, settings, profile and invoice pictures/PDFs. This includes saved scanner keys. ZIP files are not encrypted; keep your backup private. Restore replaces current app data after validating the archive. Phone permissions and temporary unsaved scans are not part of a backup.',
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'All saved app data and invoice pictures/PDFs in one compressed file.',
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: busy ? null : create,
                    icon: const Icon(Icons.save_alt),
                    label: const Text('Create full backup'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: busy ? null : restore,
                    icon: const Icon(Icons.restore),
                    label: const Text('Restore full backup'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'CSV transactions',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Import or export selected transactions as CSV. For pictures, settings and all other data, use a full app backup.',
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => CsvScreen(store: widget.store),
                            ),
                          ),
                    icon: const Icon(Icons.table_view_outlined),
                    label: const Text('Open CSV tools'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
