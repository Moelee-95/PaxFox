import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'ledger_database.dart';
import 'undo_history.dart';
import 'ledger_store.dart';

const _format = 'paxfox-full-backup';
const _formatVersion = 1;
const _pageSize = 200;
const _maxEntries = 100000;
const _maxExpandedBytes = 2 * 1024 * 1024 * 1024;
const _maxDataBytes = 512 * 1024 * 1024;

class _BackupFormatException extends FormatException {
  const _BackupFormatException(super.message);
}

String _quoted(String name) => '"${name.replaceAll('"', '""')}"';

String _documentPath(String name) {
  final path = name.replaceAll('\\', '/');
  if (!path.startsWith('receipts/') ||
      path.contains(':') ||
      path.contains('%') ||
      path.contains('\u0000') ||
      path
          .split('/')
          .any((part) => part.isEmpty || part == '.' || part == '..')) {
    throw const _BackupFormatException(
      'The backup contains an invalid document path.',
    );
  }
  return path;
}

Future<List<String>> _tables(DatabaseExecutor db) async => [
  for (final row in await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table' "
    "AND name NOT IN ('android_metadata', 'undo_actions') "
    "AND (name NOT LIKE 'sqlite_%' OR name = 'sqlite_sequence') ORDER BY name",
  ))
    row['name'] as String,
];

Future<Map<String, List<String>>> _columns(DatabaseExecutor db) async => {
  for (final table in await _tables(db))
    table: [
      for (final row in await db.rawQuery(
        'PRAGMA table_info(${_quoted(table)})',
      ))
        row['name'] as String,
    ],
};

/// A temporary export. The caller owns its lifetime, including cancelled saves.
class BackupArchive {
  BackupArchive._(this.directory, this.file);
  final Directory directory;
  final File file;
  Future<void> dispose() => directory.delete(recursive: true);
}

/// Validated in a separate database before the user approves replacement.
class PreparedRestore {
  PreparedRestore._(
    this._directory,
    this._database,
    this.createdAt,
    this.accounts,
    this.transactions,
    this.documents,
    this._documentTargets,
  );
  final Directory _directory;
  final Database _database;
  final DateTime createdAt;
  final int accounts;
  final int transactions;
  final int documents;
  final Map<String, String> _documentTargets;
  bool _used = false;

  Future<void> dispose() async {
    await _database.close();
    await _directory.delete(recursive: true);
  }
}

/// Exact, versioned table snapshots plus every referenced invoice attachment.
/// No schema SQL from a backup is ever executed. Compression and checksums run
/// in a worker; SQLite and document copying use bounded batches/streams.
class AppBackup {
  AppBackup(
    this.db, {
    this.supportDirectory,
    this.temporaryDirectory,
    this.databaseFactory,
  });
  final Database db;
  final Directory? supportDirectory;
  final Directory? temporaryDirectory;
  final DatabaseFactory? databaseFactory;

  Future<Directory> _support() async =>
      supportDirectory ?? await getApplicationSupportDirectory();

  Future<Directory> _workspace() async {
    final root = temporaryDirectory ?? await getTemporaryDirectory();
    return root.createTemp('paxfox-backup-');
  }

  Future<BackupArchive> create() async {
    final work = await _workspace();
    try {
      final payload = await Directory(p.join(work.path, 'payload')).create();
      final support = await _support();
      final realSupport = await support.resolveSymbolicLinks();
      final documents = <Map<String, String>>[];
      final seen = <String>{};
      final createdAt = DateTime.now().toUtc().toIso8601String();
      late Map<String, List<String>> columns;
      // Copy referenced files while the snapshot is locked, so a concurrent
      // deletion cannot remove an attachment between the row and file copies.
      await db.transaction((txn) async {
        columns = await _columns(txn);
        final sink = File(p.join(payload.path, 'data.ndjson')).openWrite();
        try {
          for (final table in columns.keys) {
            await for (final rows in _pages(txn, table)) {
              sink.writeln(
                jsonEncode({
                  'table': table,
                  'rows': [
                    for (final row in rows)
                      row.map(
                        (key, value) => MapEntry(
                          key,
                          value is Uint8List
                              ? {'blob': base64Encode(value)}
                              : value,
                        ),
                      ),
                  ],
                }),
              );
              await sink.flush();
              if (table == 'receipts' || table == 'scanned_invoices') {
                for (final row in rows) {
                  for (final original in (jsonDecode(
                    row['image_paths'] as String,
                  ) as List).cast<String>()) {
                    final source = _documentPath(original);
                    if (!seen.add(source)) continue;
                    final archive =
                        'documents/${documents.length}${p.posix.extension(source)}';
                    final input = File(p.join(support.path, p.fromUri(source)));
                    if (await FileSystemEntity.type(
                              input.path,
                              followLinks: false,
                            ) !=
                            FileSystemEntityType.file ||
                        !p.isWithin(
                          realSupport,
                          await input.resolveSymbolicLinks(),
                        )) {
                      throw const _BackupFormatException(
                        'An invoice document is missing. The full backup was not created.',
                      );
                    }
                    final output = File(
                      p.join(payload.path, p.fromUri(archive)),
                    );
                    await output.parent.create(recursive: true);
                    await input.copy(output.path);
                    documents.add({'source': source, 'archive': archive});
                  }
                }
              }
            }
          }
        } finally {
          await sink.close();
        }
      });
      final output = p.join(
        work.path,
        'paxfox_backup_${createdAt.replaceAll(RegExp(r'[^0-9]'), '')}.zip',
      );
      await compute(_pack, (
        payload: payload.path,
        output: output,
        manifest: <String, Object?>{
          'format': _format,
          'version': _formatVersion,
          'schema': LedgerDatabase.schemaVersion,
          'created_at': createdAt,
          'tables': columns,
          'documents': documents,
        },
      ));
      return BackupArchive._(work, File(output));
    } catch (_) {
      await work.delete(recursive: true);
      rethrow;
    }
  }

  Future<PreparedRestore> prepare(File file) async {
    final work = await _workspace();
    Database? staged;
    try {
      final input = file.path;
      final output = work.path;
      final manifest = await compute(_unpack, (path: input, output: output));
      staged = await LedgerDatabase.open(
        path: p.join(work.path, 'validated.sqlite'),
        factory: databaseFactory,
      );
      final expected = await _columns(staged);
      final recorded = Map<String, dynamic>.from(manifest['tables'] as Map);
      final legacyPassiveIncome = (manifest['schema'] as int) < 20;
      if (legacyPassiveIncome && recorded['transactions'] is List) {
        recorded['transactions'] = [
          ...recorded['transactions'] as List,
          'is_passive_income',
        ];
      }
      if (recorded.length != expected.length ||
          expected.entries.any((entry) {
            final fields = recorded[entry.key];
            return fields is! List ||
                fields.length != entry.value.length ||
                !fields.toSet().containsAll(entry.value);
          })) {
        throw const _BackupFormatException(
          'This backup has an incompatible database structure.',
        );
      }
      final prefix = 'receipts/restored-${p.basename(work.path)}';
      final targets = <String, String>{};
      final sources = <String, String>{};
      for (final item in (manifest['documents'] as List)) {
        final source = _documentPath(item['source'] as String);
        final archived = item['archive'] as String;
        if (!RegExp(r'^documents/[0-9]+\.[a-zA-Z0-9]+$').hasMatch(archived) ||
            sources.containsKey(source)) {
          throw const _BackupFormatException('Invalid backup document list.');
        }
        sources[source] = '$prefix/${p.posix.basename(archived)}';
        targets[archived] = sources[source]!;
      }
      final used = <String>{};
      var sequenceCleared = false;
      await _replace(staged, (txn) async {
        await for (final line in File(
          p.join(work.path, 'data.ndjson'),
        ).openRead().transform(utf8.decoder).transform(const LineSplitter())) {
          final record = jsonDecode(line) as Map<String, dynamic>;
          final table = record['table'] as String;
          final fields = expected[table];
          if (fields == null) {
            throw const _BackupFormatException('Unknown backup table.');
          }
          if (table == 'sqlite_sequence' && !sequenceCleared) {
            await txn.delete(table);
            sequenceCleared = true;
          }
          final batch = txn.batch();
          for (final raw in record['rows'] as List) {
            final row = Map<String, Object?>.from(raw as Map);
            if (legacyPassiveIncome && table == 'transactions') {
              if (row.containsKey('is_passive_income')) {
                throw const _BackupFormatException(
                  'Invalid legacy backup fields.',
                );
              }
              row['is_passive_income'] = 0;
            }
            if (row.length != fields.length ||
                !row.keys.every(fields.contains)) {
              throw const _BackupFormatException('Invalid backup fields.');
            }
            for (final field in row.keys.toList()) {
              final value = row[field];
              if (value is Map &&
                  value.length == 1 &&
                  value['blob'] is String) {
                row[field] = base64Decode(value['blob'] as String);
              } else if (value != null && value is! num && value is! String) {
                throw const _BackupFormatException('Invalid backup value.');
              }
            }
            if (table == 'receipts' || table == 'scanned_invoices') {
              row['image_paths'] = jsonEncode([
                for (final original in (jsonDecode(
                  row['image_paths'] as String,
                ) as List).cast<String>())
                  () {
                    final key = _documentPath(original);
                    final target = sources[key];
                    if (target == null) {
                      throw const _BackupFormatException(
                        'An invoice document is missing from this backup.',
                      );
                    }
                    used.add(key);
                    return target;
                  }(),
              ]);
            }
            batch.insert(table, row);
          }
          await batch.commit(noResult: true);
        }
        if (legacyPassiveIncome) {
          await LedgerDatabase.backfillPassiveIncome(txn);
        }
      });
      if (used.length != sources.length) {
        throw const _BackupFormatException(
          'The backup contains unmatched documents.',
        );
      }
      // Exercise the same domain decoding as normal startup, before approval.
      final check = LedgerStore(staged);
      try {
        await check.refresh();
      } finally {
        check.dispose();
      }
      Future<int> count(String table) async =>
          (await staged!.rawQuery('SELECT COUNT(*) FROM ${_quoted(table)}'))
                  .first
                  .values
                  .first
              as int;
      return PreparedRestore._(
        work,
        staged,
        DateTime.parse(manifest['created_at'] as String),
        await count('accounts'),
        await count('transactions'),
        sources.length,
        targets,
      );
    } catch (error) {
      await staged?.close();
      await work.delete(recursive: true);
      if (error is _BackupFormatException) rethrow;
      throw const _BackupFormatException(
        'The backup contains invalid saved data.',
      );
    }
  }

  Future<void> restore(
    PreparedRestore prepared, {
    LedgerUndoHistory? history,
  }) async {
    if (prepared._used) throw StateError('This restore has already been used.');
    prepared._used = true;
    final support = await _support();
    final created = <File>[];
    final oldDocuments = <String>{};
    try {
      // Fresh paths leave the current database's files intact until commit.
      for (final item in prepared._documentTargets.entries) {
        final target = File(p.join(support.path, p.fromUri(item.value)));
        await target.parent.create(recursive: true);
        if (await target.exists()) {
          throw const _BackupFormatException(
            'Restore destination already exists.',
          );
        }
        created.add(target);
        final sink = target.openWrite();
        try {
          await sink.addStream(
            File(p.join(prepared._directory.path, p.fromUri(item.key)))
                .openRead(),
          );
          await sink.flush();
        } finally {
          await sink.close();
        }
      }
      await _replace(
        db,
        (txn) async {
          for (final table in await _tables(prepared._database)) {
            // AUTOINCREMENT values must follow inserts, which advance sequences.
            if (table == 'sqlite_sequence') continue;
            await _copyTable(prepared._database, txn, table);
          }
          if ((await _tables(prepared._database)).contains('sqlite_sequence')) {
            await txn.delete('sqlite_sequence');
            await _copyTable(prepared._database, txn, 'sqlite_sequence');
          }
        },
        history: history,
        beforeDelete: (txn) async {
          for (final table in ['receipts', 'scanned_invoices']) {
            for (final row in await txn.query(
              table,
              columns: ['image_paths'],
            )) {
              oldDocuments.addAll(
                (jsonDecode(row['image_paths'] as String) as List)
                    .cast<String>(),
              );
            }
          }
        },
      );
    } catch (_) {
      for (final file in created) {
        if (await file.exists()) await file.delete();
      }
      rethrow;
    }
    if (history != null) {
      history.queueImageCleanup(oldDocuments);
      return;
    }
    for (final old in oldDocuments) {
      try {
        final file = File(p.join(support.path, p.fromUri(_documentPath(old))));
        if (await file.exists()) await file.delete();
      } catch (_) {
        /* Open previews may retain a file until later cleanup. */
      }
    }
  }
}

/// Keyset paging stays linear as the ledger grows. Source documents use one
/// row per page so large extraction JSON never accumulates in a 200-row batch.
Stream<List<Map<String, Object?>>> _pages(
  DatabaseExecutor db,
  String table,
) async* {
  int? after;
  final limit = table == 'receipts' || table == 'scanned_invoices'
      ? 1
      : _pageSize;
  while (true) {
    final rows = await db.rawQuery(
      'SELECT rowid AS __paxfox_rowid, * FROM ${_quoted(table)} '
      '${after == null ? '' : 'WHERE rowid > ? '}ORDER BY rowid LIMIT $limit',
      after == null ? [] : [after],
    );
    if (rows.isEmpty) return;
    after = rows.last['__paxfox_rowid'] as int;
    yield [
      for (final row in rows)
        if (table != 'sqlite_sequence' || row['name'] != 'undo_actions')
          {...row}..remove('__paxfox_rowid'),
    ];
  }
}

Future<void> _copyTable(
  Database source,
  Transaction destination,
  String table,
) async {
  await for (final rows in _pages(source, table)) {
    final batch = destination.batch();
    for (final row in rows) {
      batch.insert(table, row);
    }
    await batch.commit(noResult: true);
  }
}

Future<void> _replace(
  Database db,
  Future<void> Function(Transaction) insert, {
  Future<void> Function(Transaction)? beforeDelete,
  LedgerUndoHistory? history,
}) {
  Future<void> replace(Transaction txn) async {
    await beforeDelete?.call(txn);
    // The local journal is not replaced; its monotonic IDs must not rewind.
    final undoSequence = (await txn.query(
      'sqlite_sequence',
      where: 'name = ?',
      whereArgs: ['undo_actions'],
    )).firstOrNull?['seq'];
    // Defer FK checks until all exact rows are back. Financial triggers must not
    // apply settlements a second time; only trusted installed triggers return.
    await txn.execute('PRAGMA defer_foreign_keys = ON');
    final triggers = await txn.rawQuery(
      "SELECT name, sql FROM sqlite_master WHERE type = 'trigger'",
    );
    for (final trigger in triggers) {
      await txn.execute('DROP TRIGGER ${_quoted(trigger['name'] as String)}');
    }
    for (final table in await _tables(txn)) {
      await txn.delete(table);
    }
    await insert(txn);
    await txn.delete(
      'sqlite_sequence',
      where: 'name = ?',
      whereArgs: ['undo_actions'],
    );
    if (undoSequence != null) {
      await txn.insert('sqlite_sequence', {
        'name': 'undo_actions',
        'seq': undoSequence,
      });
    }
    if ((await txn.rawQuery('PRAGMA foreign_key_check')).isNotEmpty) {
      throw const _BackupFormatException(
        'The backup contains broken data links.',
      );
    }
    for (final trigger in triggers) {
      await txn.execute(trigger['sql'] as String);
    }
  }

  return history == null
      ? db.transaction(replace)
      : history.record(LedgerUndoHistory.restoreLabel, replace);
}

Future<String> _digest(File file) async =>
    (await file.openRead().transform(sha256).first).toString();

Future<void> _pack(
  ({String payload, String output, Map<String, Object?> manifest}) job,
) async {
  final (:payload, :output, :manifest) = job;
  final files = <String, Object?>{};
  var total = 0;
  await for (final entity in Directory(
    payload,
  ).list(recursive: true, followLinks: false)) {
    if (entity is! File) continue;
    final name = p.split(p.relative(entity.path, from: payload)).join('/');
    final size = await entity.length();
    total += size;
    if (total > _maxExpandedBytes ||
        (name == 'data.ndjson' && size > _maxDataBytes) ||
        files.length >= _maxEntries - 1) {
      throw const _BackupFormatException(
        'The full backup exceeds the supported size (2 GB).',
      );
    }
    files[name] = {'size': size, 'sha256': await _digest(entity)};
  }
  await File(p.join(payload, 'manifest.json'))
      .writeAsString(jsonEncode({...manifest, 'files': files}), flush: true);
  final encoder = ZipFileEncoder();
  encoder.create(output);
  try {
    for (final name in ['manifest.json', ...files.keys]) {
      await encoder.addFile(File(p.join(payload, p.fromUri(name))), name);
    }
  } finally {
    await encoder.close();
  }
}

Future<Map<String, dynamic>> _unpack(({String path, String output}) job) async {
  final (:path, :output) = job;
  if (await File(path).length() > _maxExpandedBytes) {
    throw const _BackupFormatException(
      'This backup is too large (2 GB limit).',
    );
  }
  final input = InputFileStream(path);
  try {
    final directory = ZipDirectory()..read(input);
    final names = <String>{};
    var total = 0;
    if (directory.fileHeaders.length > _maxEntries) {
      throw const _BackupFormatException('Too many files in this backup.');
    }
    for (final header in directory.fileHeaders) {
      final name = header.filename;
      final valid =
          name == 'manifest.json' ||
          name == 'data.ndjson' ||
          RegExp(r'^documents/[0-9]+\.[a-zA-Z0-9]+$').hasMatch(name);
      // Reject links, duplicates, encrypted entries and all non-format paths
      // before decoding (ZipDecoder would otherwise collapse duplicate names).
      if (!valid ||
          !names.add(name) ||
          header.file?.filename != name ||
          (header.file!.flags & 1) != 0 ||
          ![
            CompressionType.none,
            CompressionType.deflate,
          ].contains(header.file!.compressionMethod) ||
          (header.externalFileAttributes >> 16 & 0xf000) == 0xa000 ||
          header.generalPurposeBitFlag & 1 != 0 ||
          ![0, 8].contains(header.compressionMethod)) {
        throw const _BackupFormatException(
          'This is not a valid PaxFox full backup.',
        );
      }
      total += header.uncompressedSize;
      if (total > _maxExpandedBytes ||
          (name == 'data.ndjson' && header.uncompressedSize > _maxDataBytes) ||
          (name == 'manifest.json' &&
              header.uncompressedSize > 16 * 1024 * 1024)) {
        throw const _BackupFormatException('The expanded backup is too large.');
      }
    }
    if (!names.containsAll(['manifest.json', 'data.ndjson'])) {
      throw const _BackupFormatException('The backup is incomplete.');
    }
    input.setPosition(0);
    final archive = ZipDecoder().decodeStream(input);
    if (archive.length != names.length ||
        archive.any(
          (entry) =>
              !names.contains(entry.name) ||
              !entry.isFile ||
              entry.isSymbolicLink,
        )) {
      throw const _BackupFormatException('Invalid backup archive entries.');
    }
    for (final entry in archive) {
      final target = File(p.join(output, p.fromUri(entry.name)));
      await target.parent.create(recursive: true);
      final stream = OutputFileStream(target.path);
      try {
        entry.writeContent(stream);
      } finally {
        stream.closeSync();
      }
    }
    final manifest = jsonDecode(
      await File(p.join(output, 'manifest.json')).readAsString(),
    ) as Map<String, dynamic>;
    if (manifest['format'] != _format ||
        manifest['version'] != _formatVersion ||
        !{18, 19, LedgerDatabase.schemaVersion}.contains(manifest['schema'])) {
      throw const _BackupFormatException(
        'This backup is incompatible. Use the same app version or update PaxFox.',
      );
    }
    final files = manifest['files'] as Map<String, dynamic>;
    if (files.length != names.length - 1 ||
        !files.keys.every(
          (name) => names.contains(name) && name != 'manifest.json',
        )) {
      throw const _BackupFormatException('The backup file list is incomplete.');
    }
    for (final item in files.entries) {
      final file = File(p.join(output, p.fromUri(item.key)));
      if (await file.length() != item.value['size'] ||
          await _digest(file) != item.value['sha256']) {
        throw const _BackupFormatException(
          'The backup is damaged or incomplete.',
        );
      }
    }
    final documents = manifest['documents'] as List;
    final listed = documents.map((d) => d['archive'] as String).toSet();
    if (listed.length != documents.length ||
        !listed.containsAll(names.where((n) => n.startsWith('documents/'))) ||
        !listed.every((n) => names.contains(n) && n.startsWith('documents/'))) {
      throw const _BackupFormatException(
        'The backup document list is incomplete.',
      );
    }
    return manifest;
  } on _BackupFormatException {
    rethrow;
  } catch (_) {
    throw const _BackupFormatException(
      'This is not a readable PaxFox full backup.',
    );
  } finally {
    input.closeSync();
  }
}
