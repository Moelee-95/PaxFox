import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

/// Exports an existing private file without buffering its contents in memory.
class FileExport {
  static const _channel = MethodChannel('paxfox/backup_files');

  static Future<bool> save(
    File file, {
    required String title,
    bool document = false,
  }) async {
    if (Platform.isAndroid || Platform.isIOS) {
      return await _channel.invokeMethod<bool>(
            document ? 'saveDocument' : 'save',
            {'path': file.path, 'name': p.basename(file.path)},
          ) ??
          false;
    }
    final folder = await FilePicker.getDirectoryPath(dialogTitle: title);
    if (folder == null) return false;
    final target = File(p.join(folder, p.basename(file.path)));
    if (await target.exists()) {
      throw const FormatException(
        'A file with this name already exists. Choose another folder.',
      );
    }
    await file.copy(target.path);
    return true;
  }
}
