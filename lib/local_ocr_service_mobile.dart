import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

class LocalOcrService {
  static bool get _supported =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  static Future<String?> recognizeFile(String path) async {
    if (!_supported || path.trim().isEmpty) return null;
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final image = InputImage.fromFilePath(path);
      final result = await recognizer.processImage(image);
      final text = result.text.trim();
      return text.isEmpty ? null : text;
    } catch (_) {
      return null;
    } finally {
      await recognizer.close();
    }
  }

  /// ML Kit's file-path input accepts compressed JPEG/PNG/WebP reliably.
  /// Write a bounded temporary file instead of decoding a full image in Dart.
  static Future<String?> recognizeBytes(Uint8List bytes) async {
    if (!_supported || bytes.isEmpty) return null;
    File? temporaryFile;
    try {
      final directory = Directory.systemTemp;
      temporaryFile = File(
        '${directory.path}${Platform.pathSeparator}nota_${DateTime.now().microsecondsSinceEpoch}.img',
      );
      await temporaryFile.writeAsBytes(bytes, flush: false);
      return await recognizeFile(temporaryFile.path);
    } catch (_) {
      return null;
    } finally {
      try {
        if (temporaryFile != null && await temporaryFile.exists()) {
          await temporaryFile.delete();
        }
      } catch (_) {}
    }
  }
}
