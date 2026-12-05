import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'invoice_images.dart';

class InvoiceDocument {
  const InvoiceDocument.stored(String path) : storedPath = path, file = null;
  const InvoiceDocument.local(File this.file) : storedPath = null;
  final String? storedPath;
  final File? file;
  Future<File> resolve() async =>
      file ?? await InvoiceImages().resolve(storedPath!);
}

typedef InvoiceDocumentPage = ({ImageProvider image, int pages});

class InvoiceDocuments {
  static const _renderer = MethodChannel('paxfox/invoice_documents');
  static const _exporter = MethodChannel('paxfox/backup_files');

  static Future<InvoiceDocumentPage> load(File file, int page) async {
    if (p.extension(file.path).toLowerCase() == '.pdf') {
      final result = await _renderer.invokeMapMethod<String, dynamic>(
        'renderPdf',
        {'path': file.path, 'page': page},
      );
      if (result == null ||
          result['bytes'] is! Uint8List ||
          result['pages'] is! int ||
          (result['pages'] as int) <= page) {
        throw const FormatException('This PDF could not be opened.');
      }
      return (
        image: MemoryImage(result['bytes'] as Uint8List),
        pages: result['pages'] as int,
      );
    }
    // Read dimensions before decoding pixels. Bound large local camera images
    // as well as saved scans, preserving aspect ratio and limiting memory.
    final buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
    ui.ImageDescriptor? descriptor;
    try {
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final ratio = math.min(
        1.0,
        math.min(
          4096 / math.max(descriptor.width, descriptor.height),
          math.sqrt(4000000 / (descriptor.width * descriptor.height)),
        ),
      );
      return (
        image: ResizeImage(
          FileImage(file),
          width: math.max(1, (descriptor.width * ratio).round()),
          height: math.max(1, (descriptor.height * ratio).round()),
        ),
        pages: 1,
      );
    } finally {
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  static Future<bool> save(File original, int index) async {
    final extension = p.extension(original.path).toLowerCase();
    if (!['.jpg', '.jpeg', '.png', '.webp', '.pdf'].contains(extension)) {
      throw const FormatException('This document type cannot be saved.');
    }
    final directory = await (await getTemporaryDirectory()).createTemp(
      'paxfox-document-',
    );
    try {
      final name =
          'paxfox_invoice_${DateTime.now().microsecondsSinceEpoch}_document_${index + 1}$extension';
      final copy = await original.copy(p.join(directory.path, name));
      if (Platform.isAndroid || Platform.isIOS) {
        return await _exporter.invokeMethod<bool>('saveDocument', {
              'path': copy.path,
              'name': name,
            }) ??
            false;
      }
      // Reuse the desktop directory picker without buffering the original.
      final folder = await FilePicker.getDirectoryPath(
        dialogTitle: 'Save invoice document',
      );
      if (folder == null) return false;
      await copy.copy(p.join(folder, name));
      return true;
    } finally {
      await directory.delete(recursive: true);
    }
  }
}
