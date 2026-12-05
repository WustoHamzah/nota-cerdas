import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

class LocalFileHelper {
  static Future<String?> saveScanImage(
    Uint8List bytes, {
    required String rootPath,
    required String extension,
  }) async {
    if (bytes.isEmpty) return null;
    try {
      final directory = Directory(p.join(rootPath, 'receipts'));
      await directory.create(recursive: true);
      final safeExtension = extension
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9]'), '');
      final file = File(p.join(
        directory.path,
        'receipt_${DateTime.now().microsecondsSinceEpoch}.${safeExtension.isEmpty ? 'jpg' : safeExtension}',
      ));
      await file.writeAsBytes(bytes, flush: false);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  static Future<void> deleteScanImage(String? path) async {
    if (path == null || path.trim().isEmpty) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
