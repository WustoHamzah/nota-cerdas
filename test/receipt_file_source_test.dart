import 'package:flutter_test/flutter_test.dart';
import 'package:nota_cerdas/receipt_file_source.dart';

void main() {
  group('ReceiptFileSource', () {
    test('Web tidak menggunakan file path', () {
      expect(
        ReceiptFileSource.usablePath(
          path: r'C:\fake\receipt.png',
          isWeb: true,
        ),
        isNull,
      );
    });

    test('Desktop dan mobile menggunakan path lokal yang valid', () {
      expect(
        ReceiptFileSource.usablePath(
          path: r'C:\receipts\nota.png',
          isWeb: false,
        ),
        r'C:\receipts\nota.png',
      );
    });

    test('Path null atau kosong diperlakukan sebagai sumber bytes', () {
      expect(ReceiptFileSource.usablePath(path: null, isWeb: false), isNull);
      expect(ReceiptFileSource.usablePath(path: '   ', isWeb: false), isNull);
    });
  });
}
