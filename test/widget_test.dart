import 'package:flutter_test/flutter_test.dart';
import 'package:nota_cerdas/local_classifier.dart';
import 'package:nota_cerdas/local_receipt_parser.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await LocalClassifier.init();
  });

  test('model lokal mengenali transaksi makanan', () {
    final result =
        LocalClassifier.classify('Warteg Sederhana', 'Nasi ayam dan teh');
    expect(result['suggested_category'], 'Makanan & Minuman');
    expect(result['classifier_mode'], 'multinomial_nb_v1');
  });

  test('klasifikasi tidak salah karena substring', () {
    expect(LocalClassifier.classify('Fotokopi', '')['suggested_category'],
        'Lainnya');
    expect(
        LocalClassifier.classify(
            'Tolak Angin', 'obat masuk angin')['suggested_category'],
        'Kesehatan');
    expect(
        LocalClassifier.classify(
            'Hair Salon', 'potong rambut')['suggested_category'],
        'Lainnya');
    expect(LocalClassifier.classify('Business', '')['suggested_category'],
        'Lainnya');
    expect(LocalClassifier.classify('Uniqlo', 'kaos')['suggested_category'],
        'Belanja');
    expect(
        LocalClassifier.classify('Gas LPG', 'isi ulang')['suggested_category'],
        'Rumah Tangga');
  });

  test('parser membaca merchant dan total tanpa mengambil uang tunai', () {
    final result = LocalReceiptParser.parse('''
INDOMARET
25/11/2026 14:32
SABUN 12.500
SUBTOTAL 30.000
TOTAL 25.500
TUNAI 50.000
KEMBALI 24.500
''');
    expect(result['merchant_name'], 'Indomaret');
    expect(result['total_rupiah'], 25500);
  });

  test('parser menormalkan salah baca OCR Attamart menjadi Alfamart', () {
    final result = LocalReceiptParser.parse('''
ATTAMART NN
03/12/2026 15:30
TOTAL 38.000
TUNAI 50.000
KEMBALI 12.000
''');
    expect(result['merchant_name'], 'Alfamart');
    expect(result['suggested_category'], 'Belanja');
    expect(result['total_rupiah'], 38000);
    expect(result['purchased_at'], '2026-12-03');
  });

  test('parser tidak mengarang tanggal jika tanggal struk tidak terbaca', () {
    final result = LocalReceiptParser.parse('''
INDOMARET
TOTAL 25.500
''');
    expect(result['purchased_at'], '');
    expect(result['needs_review'], true);
  });

  test('parser membaca nominal dengan dua desimal', () {
    final result = LocalReceiptParser.parse('''
TOKO UJI
25/11/2026
TOTAL 45.500,00
TUNAI 50.000
''');
    expect(result['total_rupiah'], 45500);
  });

  test(
      'parser tidak menebak total dari nilai terbesar jika label total tidak ada',
      () {
    final result = LocalReceiptParser.parse('''
TOKO UJI
25/11/2026
SUBTOTAL 25.500
TUNAI 50.000
KEMBALI 24.500
''');
    expect(result['total_rupiah'], 0);
    expect(result['needs_review'], true);
  });
}
