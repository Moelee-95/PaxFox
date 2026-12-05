import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

class PickedBackupFile {
  PickedBackupFile(this.directory, this.file);
  final Directory directory;
  final File file;
  Future<void> dispose() => directory.delete(recursive: true);
}

/// File-based adapters keep large archives off the platform channel and avoid
/// loading the entire ZIP into Dart memory just to save or select it.
class BackupFiles {
  static const _channel = MethodChannel('paxfox/backup_files');

  static Future<PickedBackupFile?> pick() async {
    final selected = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['zip'],
      dialogTitle: 'Restore full app backup',
    );
    if (selected == null) return null;
    final directory = await (await getTemporaryDirectory()).createTemp(
      'paxfox-import-',
    );
    try {
      final file = File(p.join(directory.path, 'backup.zip'));
      final sink = file.openWrite();
      var length = 0;
      try {
        await for (final chunk in selected.readAsByteStream()) {
          length += chunk.length;
          if (length > 2 * 1024 * 1024 * 1024) {
            throw const FormatException('Choose a backup smaller than 2 GB.');
          }
          sink.add(chunk);
          await sink.flush();
        }
      } finally {
        await sink.close();
      }
      return PickedBackupFile(directory, file);
    } catch (_) {
      await directory.delete(recursive: true);
      rethrow;
    }
  }

  static Future<bool> save(File file) async {
    if (Platform.isAndroid || Platform.isIOS) {
      return await _channel.invokeMethod<bool>('save', {
            'path': file.path,
            'name': p.basename(file.path),
          }) ??
          false;
    }
    final directory = await FilePicker.getDirectoryPath(
      dialogTitle: 'Choose backup folder',
    );
    if (directory == null) return false;
    final target = File(p.join(directory, p.basename(file.path)));
    if (await target.exists()) {
      throw const FormatException(
        'A backup with this name already exists. Choose another folder.',
      );
    }
    await file.copy(target.path);
    return true;
  }
}
