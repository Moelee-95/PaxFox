import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String _q(String name) => '"${name.replaceAll('"', '""')}"';

class UndoAction {
  const UndoAction(this.id, this.label, this.createdAt);
  final int id;
  final String label;
  final DateTime createdAt;
}

/// Captures only touched rows, including FK cascades and financial triggers.
/// Journal entries commit atomically with the action they describe.
class LedgerUndoHistory extends ChangeNotifier {
  LedgerUndoHistory(this.db);
  final Database db;
  static const limit = 50;
  static const restoreLabel = 'Restore full backup';
  static const _byteLimit = 8 * 1024 * 1024;
  static const tables = [
    'accounts',
    'categories',
    'settings',
    'debts',
    'transactions',
    'recurring_rules',
    'recurring_occurrences',
    'recurring_reminders',
    'receipts',
    'receipt_items',
    'scanned_invoices',
    'scanned_invoice_entries',
    'debt_payments',
    'recurring_debts',
  ];
  final _columns = <String, List<String>>{};
  final _keys = <String, String>{};
  final _garbage = <String>{};
  List<UndoAction> _actions = const [];
  List<UndoAction> get actions => _actions;
  bool busy = false;
  Future<void>? _initializing;
  bool _disposed = false;

  static Future<void> createSchema(DatabaseExecutor db) => db.execute(
    'CREATE TABLE IF NOT EXISTS undo_actions (id INTEGER PRIMARY KEY AUTOINCREMENT, '
    'label TEXT NOT NULL, created_at TEXT NOT NULL, payload TEXT NOT NULL)',
  );

  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    await db.transaction((txn) async {
      await txn.execute(
        'CREATE TEMP TABLE undo_capture (enabled INTEGER NOT NULL)',
      );
      await txn.execute('INSERT INTO undo_capture VALUES (0)');
      await txn.execute(
        'CREATE TEMP TABLE undo_touched (name TEXT PRIMARY KEY)',
      );
      for (final table in tables) {
        final info = await txn.rawQuery('PRAGMA table_info(${_q(table)})');
        final columns = _columns[table] = [
          for (final c in info) c['name'] as String,
        ];
        final key = _keys[table] =
            info.singleWhere((c) => c['pk'] == 1)['name'] as String;
        final quoted = columns.map(_q).join(',');
        final capture = _q('undo_$table');
        final touch =
            "INSERT INTO undo_touched SELECT '$table' WHERE NOT EXISTS (SELECT 1 FROM undo_touched WHERE name = '$table'); ";
        await txn.execute(
          'CREATE TEMP TABLE $capture AS SELECT *, 1 AS undo_present FROM ${_q(table)} WHERE 0',
        );
        await txn.execute(
          'CREATE UNIQUE INDEX ${_q('undo_${table}_key')} ON $capture (${_q(key)})',
        );
        // REPLACE may not fire DELETE triggers; retain its existing row first.
        await txn.execute(
          'CREATE TEMP TRIGGER ${_q('undo_${table}_replace')} BEFORE INSERT ON main.${_q(table)} '
          'WHEN (SELECT enabled FROM undo_capture) = 1 BEGIN $touch'
          'INSERT INTO $capture ($quoted,undo_present) SELECT $quoted,1 FROM ${_q(table)} WHERE ${_q(key)} = NEW.${_q(key)} AND NOT EXISTS (SELECT 1 FROM $capture WHERE ${_q(key)} = NEW.${_q(key)}); END',
        );
        await txn.execute(
          'CREATE TEMP TRIGGER ${_q('undo_${table}_insert')} AFTER INSERT ON main.${_q(table)} '
          'WHEN (SELECT enabled FROM undo_capture) = 1 BEGIN $touch'
          'INSERT INTO $capture (${_q(key)},undo_present) SELECT NEW.${_q(key)},0 WHERE NOT EXISTS (SELECT 1 FROM $capture WHERE ${_q(key)} = NEW.${_q(key)}); END',
        );
        for (final event in ['UPDATE', 'DELETE']) {
          await txn.execute(
            'CREATE TEMP TRIGGER ${_q('undo_${table}_$event')} BEFORE $event ON main.${_q(table)} '
            'WHEN (SELECT enabled FROM undo_capture) = 1 BEGIN $touch'
            'INSERT INTO $capture ($quoted,undo_present) SELECT ${columns.map((c) => 'OLD.${_q(c)}').join(',')},1 WHERE NOT EXISTS (SELECT 1 FROM $capture WHERE ${_q(key)} = OLD.${_q(key)}); END',
          );
        }
      }
    });
    await reload();
  }

  Future<void> _reloadAfterCommit() async {
    try {
      await reload();
    } catch (_) {
      // LedgerStore reload recovery handles reads after a successful commit.
    }
  }

  Future<void> reload() async {
    final rows = await db.query(
      'undo_actions',
      columns: ['id', 'label', 'created_at'],
      orderBy: 'id DESC',
    );
    _actions = List.unmodifiable(
      rows.map(
        (r) => UndoAction(
          r['id'] as int,
          r['label'] as String,
          DateTime.parse(r['created_at'] as String),
        ),
      ),
    );
    if (!_disposed) notifyListeners();
  }

  Future<T> record<T>(
    String label,
    Future<T> Function(Transaction) write,
  ) async {
    await initialize();
    final discarded = <String>{};
    final result = await db.transaction((txn) async {
      await txn.update('undo_capture', {'enabled': 1});
      final result = await write(txn);
      await txn.update('undo_capture', {'enabled': 0});
      final changes = <Map<String, Object?>>[];
      final touched = [
        for (final row in await txn.query('undo_touched'))
          row['name'] as String,
      ];
      for (final table in touched) {
        final columns = _columns[table]!;
        final key = _keys[table]!;
        final rows = await txn.rawQuery(
          'SELECT c.*, ${columns.map((c) => 't.${_q(c)} AS ${_q('after_$c')}').join(',')} '
          'FROM ${_q('undo_$table')} c LEFT JOIN ${_q(table)} t ON c.${_q(key)} = t.${_q(key)}',
        );
        for (final row in rows) {
          final before = row['undo_present'] == 0
              ? null
              : {for (final c in columns) c: row[c]};
          final after = row['after_$key'] == null
              ? null
              : {for (final c in columns) c: row['after_$c']};
          if (!mapEquals(before, after) || label == restoreLabel) {
            changes.add({
              'table': table,
              'key': row[key],
              'before': before,
              'after': after,
            });
          }
        }
      }
      for (final table in touched) {
        await txn.delete('undo_$table');
      }
      await txn.delete('undo_touched');
      if (changes.isNotEmpty) {
        await txn.insert('undo_actions', {
          'label': label,
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'payload': changes.length >= 1000
              ? await compute(jsonEncode, changes)
              : jsonEncode(changes),
        });
        final rows = await txn.rawQuery(
          'SELECT id,length(CAST(payload AS BLOB)) AS bytes FROM undo_actions ORDER BY id DESC',
        );
        var bytes = 0;
        for (var i = 0; i < rows.length; i++) {
          bytes += rows[i]['bytes'] as int;
          // Keep the newest action even when a large import exceeds the budget.
          if (i > 0 && (i >= limit || bytes > _byteLimit)) {
            final removed = await txn.query(
              'undo_actions',
              columns: ['payload'],
              where: 'id = ?',
              whereArgs: [rows[i]['id']],
            );
            discarded.addAll(_images(removed.single['payload'] as String));
            await txn.delete(
              'undo_actions',
              where: 'id = ?',
              whereArgs: [rows[i]['id']],
            );
          }
        }
      }
      return result;
    });
    _garbage.addAll(discarded);
    await _reloadAfterCommit();
    return result;
  }

  Future<String?> undo({
    int? expectedId,
    required Future<void> Function(Transaction) validate,
  }) async {
    if (busy) return null;
    busy = true;
    if (!_disposed) notifyListeners();
    try {
      String? label;
      String? removedPayload;
      await db.transaction((txn) async {
        final rows = await txn.query(
          'undo_actions',
          orderBy: 'id DESC',
          limit: 1,
        );
        if (rows.isEmpty) return;
        final action = rows.single;
        if (expectedId != null && action['id'] != expectedId) {
          throw StateError(
            'A newer change was saved. Open undo history to continue.',
          );
        }
        final changes = (jsonDecode(action['payload'] as String) as List)
            .cast<Map<String, dynamic>>();
        // Background work or another writer must never be silently overwritten.
        for (final change in changes) {
          final table = change['table'] as String;
          if (table == 'recurring_reminders') continue;
          final current = await txn.query(
            table,
            where: '${_q(_keys[table]!)} = ?',
            whereArgs: [change['key']],
          );
          if (!mapEquals(
            current.firstOrNull,
            (change['after'] as Map?)?.cast<String, Object?>(),
          )) {
            throw StateError(
              'Related data changed since this action. It cannot be undone safely.',
            );
          }
        }
        await txn.execute('PRAGMA defer_foreign_keys = ON');
        final restoring = action['label'] == restoreLabel;
        if (restoring) {
          await txn.delete('recurring_reminders');
        } else {
          for (final c in changes.where(
            (c) => c['table'] == 'recurring_rules' && c['before'] == null,
          )) {
            await txn.delete(
              'recurring_reminders',
              where: 'rule_id = ?',
              whereArgs: [c['key']],
            );
          }
        }
        final triggers = await txn.rawQuery(
          "SELECT name,sql FROM sqlite_master WHERE type = 'trigger'",
        );
        for (final trigger in triggers) {
          await txn.execute('DROP TRIGGER ${_q(trigger['name'] as String)}');
        }
        // Remove new children before parents, then restore exact original rows.
        for (final table in tables.reversed) {
          for (final c in changes.where(
            (c) => c['table'] == table && (restoring || c['before'] == null),
          )) {
            await txn.delete(
              table,
              where: '${_q(_keys[table]!)} = ?',
              whereArgs: [c['key']],
            );
          }
        }
        for (final table in tables) {
          for (final c in changes.where(
            (c) => c['table'] == table && c['before'] != null,
          )) {
            final before = (c['before'] as Map).cast<String, Object?>();
            final count = await txn.update(
              table,
              before,
              where: '${_q(_keys[table]!)} = ?',
              whereArgs: [c['key']],
            );
            if (count == 0) await txn.insert(table, before);
          }
        }
        if ((await txn.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
          throw StateError(
            'This change now has linked data and cannot be undone safely.',
          );
        }
        await validate(txn);
        for (final trigger in triggers) {
          await txn.execute(trigger['sql'] as String);
        }
        await txn.delete(
          'undo_actions',
          where: 'id = ?',
          whereArgs: [action['id']],
        );
        label = action['label'] as String;
        removedPayload = action['payload'] as String;
      });
      if (removedPayload != null) _garbage.addAll(_images(removedPayload!));
      await _reloadAfterCommit();
      return label;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  static Set<String> _images(String payload) => {
    for (final change in jsonDecode(payload) as List)
      if (change['table'] == 'receipts' ||
          change['table'] == 'scanned_invoices')
        for (final state in ['before', 'after'])
          if (change[state]?['image_paths'] != null)
            ...(jsonDecode(change[state]['image_paths'] as String) as List)
                .cast<String>(),
  };

  void queueImageCleanup(Iterable<String> paths) => _garbage.addAll(paths);

  /// History owns deleted attachments until the last restoring action expires.
  Future<List<String>> unreferencedImages() async {
    if (_garbage.isEmpty) return const [];
    final unused = await db.transaction((txn) async {
      final referenced = <String>{};
      for (final row in await txn.query('undo_actions', columns: ['payload'])) {
        referenced.addAll(_images(row['payload'] as String));
      }
      for (final table in ['receipts', 'scanned_invoices']) {
        for (final row in await txn.query(table, columns: ['image_paths'])) {
          referenced.addAll(
            (jsonDecode(row['image_paths'] as String) as List).cast<String>(),
          );
        }
      }
      return _garbage.difference(referenced).toList();
    });
    _garbage.clear();
    return unused;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
