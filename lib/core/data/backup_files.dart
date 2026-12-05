import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'file_export.dart';

class PickedBackupFile {
  PickedBackupFile(this.directory, this.file);
  final Directory directory;
  final File file;
  Future<void> dispose() => directory.delete(recursive: true);
}

/// File-based adapters keep large archives off the platform channel and avoid
/// loading the entire ZIP into Dart memory just to save or select it.
class BackupFiles {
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
        await sink.addStream(
          selected.readAsByteStream().map((chunk) {
            length += chunk.length;
            if (length > 2 * 1024 * 1024 * 1024) {
              throw const FormatException('Choose a backup smaller than 2 GB.');
            }
            return chunk;
          }),
        );
      } finally {
        await sink.close();
      }
      return PickedBackupFile(directory, file);
    } catch (_) {
      await directory.delete(recursive: true);
      rethrow;
    }
  }

  static Future<bool> save(File file) =>
      FileExport.save(file, title: 'Choose backup folder');
}
