import 'package:excel/excel.dart';
import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Export laporan NotaCerdas secara lokal.
/// Tidak memerlukan backend dan tidak mengubah data transaksi.
class ReportExportService {
  ReportExportService._();

  static const _brandColor = PdfColor(0.3960784314, 0.3450980392, 0.9098039216);

  static int _amount(dynamic value) =>
      int.tryParse(value?.toString() ?? '') ?? 0;

  static String _text(dynamic value, {String fallback = '-'}) {
    final result = value?.toString().trim() ?? '';
    return result.isEmpty ? fallback : result;
  }

  static String _date(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return '-';
    return '${parsed.day.toString().padLeft(2, '0')}/'
        '${parsed.month.toString().padLeft(2, '0')}/'
        '${parsed.year}';
  }

  static String _period(DateTime start, DateTime end) {
    return '${_date(start.toIso8601String())} - '
        '${_date(end.toIso8601String())}';
  }

  static String formatRupiah(int value) {
    final digits = value.abs().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      buffer.write(digits[i]);
      final remaining = digits.length - i - 1;
      if (remaining > 0 && remaining % 3 == 0) buffer.write('.');
    }
    return '${value < 0 ? '-' : ''}Rp ${buffer.toString()}';
  }

  static Map<String, int> _categoryTotals(
    List<Map<String, dynamic>> transactions,
  ) {
    final totals = <String, int>{};
    for (final item in transactions) {
      final category = _text(item['category_name'], fallback: 'Lainnya');
      totals[category] =
          (totals[category] ?? 0) + _amount(item['total_rupiah']);
    }
    return totals;
  }

  static Map<String, int> _categoryCounts(
    List<Map<String, dynamic>> transactions,
  ) {
    final counts = <String, int>{};
    for (final item in transactions) {
      final category = _text(item['category_name'], fallback: 'Lainnya');
      counts[category] = (counts[category] ?? 0) + 1;
    }
    return counts;
  }

  static String _sourceLabel(dynamic source) =>
      source?.toString() == 'scan' ? 'Scan Nota' : 'Input Manual';

  static String _syncLabel(dynamic status) {
    switch (status?.toString() ?? 'synced') {
      case 'pending_create':
      case 'pending_update':
      case 'pending_delete':
        return 'Menunggu sinkronisasi';
      case 'failed':
        return 'Perlu diperbaiki';
      default:
        return 'Tersinkron';
    }
  }

  static String _singleLine(dynamic value, {int maxLength = 90}) {
    final normalized =
        _text(value, fallback: '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.length <= maxLength) return normalized;
    return '${normalized.substring(0, maxLength - 1)}...';
  }

  static Future<bool> exportPdf({
    required List<Map<String, dynamic>> transactions,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final rows = List<Map<String, dynamic>>.from(transactions)
      ..sort((a, b) => (b['purchased_at'] ?? '')
          .toString()
          .compareTo((a['purchased_at'] ?? '').toString()));

    final total = rows.fold<int>(
      0,
      (sum, item) => sum + _amount(item['total_rupiah']),
    );
    final average = rows.isEmpty ? 0 : (total / rows.length).round();
    final categoryTotals = _categoryTotals(rows);
    final categoryCounts = _categoryCounts(rows);
    final sortedCategories = categoryTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final document = pw.Document(
      title: 'Laporan Pengeluaran NotaCerdas',
      author: 'NotaCerdas',
      subject: 'Laporan pengeluaran ${_period(startDate, endDate)}',
    );

    document.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        maxPages: 100,
        margin: const pw.EdgeInsets.fromLTRB(28, 34, 28, 34),
        header: (context) => pw.Container(
          padding: const pw.EdgeInsets.only(bottom: 9),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.7),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'NOTA CERDAS',
                style: pw.TextStyle(
                  color: _brandColor,
                  fontSize: 10,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.Text(
                'Laporan pengeluaran',
                style: const pw.TextStyle(
                  color: PdfColors.grey700,
                  fontSize: 9,
                ),
              ),
            ],
          ),
        ),
        footer: (context) => pw.Container(
          padding: const pw.EdgeInsets.only(top: 8),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              top: pw.BorderSide(color: PdfColors.grey300, width: 0.6),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Dibuat ${_date(DateTime.now().toIso8601String())} melalui NotaCerdas',
                style: const pw.TextStyle(
                  color: PdfColors.grey600,
                  fontSize: 8,
                ),
              ),
              pw.Text(
                'Halaman ${context.pageNumber} dari ${context.pagesCount}',
                style: const pw.TextStyle(
                  color: PdfColors.grey600,
                  fontSize: 8,
                ),
              ),
            ],
          ),
        ),
        build: (context) => [
          pw.SizedBox(height: 12),
          pw.Text(
            'LAPORAN PENGELUARAN',
            style: pw.TextStyle(
              fontSize: 20,
              color: PdfColors.grey900,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            'Periode: ${_period(startDate, endDate)}',
            style: const pw.TextStyle(
              fontSize: 10,
              color: PdfColors.grey700,
            ),
          ),
          pw.SizedBox(height: 16),
          pw.Row(
            children: [
              _metricCard('Total pengeluaran', formatRupiah(total)),
              pw.SizedBox(width: 10),
              _metricCard('Jumlah transaksi', rows.length.toString()),
              pw.SizedBox(width: 10),
              _metricCard('Rata-rata transaksi', formatRupiah(average)),
            ],
          ),
          pw.SizedBox(height: 22),
          pw.Text(
            'RINGKASAN PER KATEGORI',
            style: pw.TextStyle(
              fontSize: 11,
              color: PdfColors.grey900,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 8),
          pw.TableHelper.fromTextArray(
            headers: const [
              'Kategori',
              'Jumlah transaksi',
              'Total pengeluaran'
            ],
            data: sortedCategories
                .map((entry) => [
                      entry.key,
                      (categoryCounts[entry.key] ?? 0).toString(),
                      formatRupiah(entry.value),
                    ])
                .toList(),
            headerStyle: pw.TextStyle(
              color: PdfColors.white,
              fontSize: 8.5,
              fontWeight: pw.FontWeight.bold,
            ),
            headerDecoration: const pw.BoxDecoration(color: _brandColor),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellPadding: const pw.EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 6,
            ),
            border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
            cellAlignments: const {
              1: pw.Alignment.center,
              2: pw.Alignment.centerRight,
            },
            columnWidths: const {
              0: pw.FlexColumnWidth(2),
              1: pw.FixedColumnWidth(110),
              2: pw.FixedColumnWidth(145),
            },
          ),
          pw.SizedBox(height: 22),
          pw.Text(
            'RINCIAN TRANSAKSI',
            style: pw.TextStyle(
              fontSize: 11,
              color: PdfColors.grey900,
              fontWeight: pw.FontWeight.bold,
            ),
          ),
          pw.SizedBox(height: 8),
          if (rows.isEmpty)
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                color: PdfColors.grey100,
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Text(
                'Tidak ada transaksi pada periode ini.',
                style: const pw.TextStyle(fontSize: 9),
              ),
            )
          else
            pw.TableHelper.fromTextArray(
              headers: const [
                'Tanggal',
                'Nama toko',
                'Kategori',
                'Keterangan (ringkas)',
                'Total',
              ],
              data: rows
                  .map((item) => [
                        _date(item['purchased_at']),
                        _singleLine(item['merchant_name'], maxLength: 35),
                        _singleLine(item['category_name'], maxLength: 24),
                        _singleLine(item['description'], maxLength: 70),
                        formatRupiah(_amount(item['total_rupiah'])),
                      ])
                  .toList(),
              headerStyle: pw.TextStyle(
                color: PdfColors.white,
                fontSize: 8,
                fontWeight: pw.FontWeight.bold,
              ),
              headerDecoration: const pw.BoxDecoration(color: _brandColor),
              cellStyle: const pw.TextStyle(fontSize: 7.5),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 5,
              ),
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.45),
              cellAlignments: const {4: pw.Alignment.centerRight},
              columnWidths: const {
                0: pw.FixedColumnWidth(62),
                1: pw.FlexColumnWidth(1.15),
                2: pw.FlexColumnWidth(1),
                3: pw.FlexColumnWidth(2),
                4: pw.FixedColumnWidth(88),
              },
            ),
        ],
      ),
    );

    final bytes = Uint8List.fromList(await document.save());
    return _saveBytes(
      name: 'Laporan_NotaCerdas_${_fileDate(startDate)}_${_fileDate(endDate)}',
      bytes: bytes,
      extension: 'pdf',
      mimeType: MimeType.pdf,
    );
  }

  static pw.Widget _metricCard(String label, String value) {
    return pw.Expanded(
      child: pw.Container(
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(
          color: PdfColors.grey100,
          borderRadius: pw.BorderRadius.circular(7),
          border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
        ),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              label,
              style: const pw.TextStyle(
                fontSize: 8,
                color: PdfColors.grey700,
              ),
            ),
            pw.SizedBox(height: 5),
            pw.Text(
              value,
              style: pw.TextStyle(
                fontSize: 13,
                color: PdfColors.grey900,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Future<bool> exportExcel({
    required List<Map<String, dynamic>> transactions,
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final rows = List<Map<String, dynamic>>.from(transactions)
      ..sort((a, b) => (b['purchased_at'] ?? '')
          .toString()
          .compareTo((a['purchased_at'] ?? '').toString()));

    final total = rows.fold<int>(
      0,
      (sum, item) => sum + _amount(item['total_rupiah']),
    );
    final average = rows.isEmpty ? 0 : (total / rows.length).round();
    final categoryTotals = _categoryTotals(rows);
    final categoryCounts = _categoryCounts(rows);
    final sortedCategories = categoryTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    final workbook = Excel.createExcel();
    workbook.rename('Sheet1', 'Ringkasan');
    final summary = workbook['Ringkasan'];

    summary.appendRow([TextCellValue('LAPORAN PENGELUARAN NOTACERDAS')]);
    summary.appendRow(
        [TextCellValue('Periode'), TextCellValue(_period(startDate, endDate))]);
    summary
        .appendRow([TextCellValue('Total pengeluaran'), IntCellValue(total)]);
    summary.appendRow(
        [TextCellValue('Jumlah transaksi'), IntCellValue(rows.length)]);
    summary.appendRow(
        [TextCellValue('Rata-rata transaksi'), IntCellValue(average)]);
    summary.appendRow([TextCellValue('')]);
    summary.appendRow([
      TextCellValue('Kategori'),
      TextCellValue('Jumlah transaksi'),
      TextCellValue('Total pengeluaran (Rupiah)'),
      TextCellValue('Persentase'),
    ]);

    for (final entry in sortedCategories) {
      final count = categoryCounts[entry.key] ?? 0;
      final percentage = total == 0 ? 0.0 : entry.value / total;
      summary.appendRow([
        TextCellValue(entry.key),
        IntCellValue(count),
        IntCellValue(entry.value),
        TextCellValue('${(percentage * 100).toStringAsFixed(1)}%'),
      ]);
    }

    final summaryHeaderRow = 6;
    for (var column = 0; column < 4; column++) {
      summary
          .cell(CellIndex.indexByColumnRow(
            columnIndex: column,
            rowIndex: summaryHeaderRow,
          ))
          .cellStyle = _excelHeaderStyle();
    }
    summary.setColumnWidth(0, 28.0);
    summary.setColumnWidth(1, 20.0);
    summary.setColumnWidth(2, 30.0);
    summary.setColumnWidth(3, 16.0);

    final detail = workbook['Transaksi'];
    detail.appendRow([
      TextCellValue('No.'),
      TextCellValue('Tanggal'),
      TextCellValue('Nama toko'),
      TextCellValue('Kategori'),
      TextCellValue('Keterangan lengkap'),
      TextCellValue('Total (Rupiah)'),
      TextCellValue('Sumber'),
      TextCellValue('Status sinkronisasi'),
    ]);

    for (var index = 0; index < rows.length; index++) {
      final item = rows[index];
      detail.appendRow([
        IntCellValue(index + 1),
        TextCellValue(_date(item['purchased_at'])),
        TextCellValue(_text(item['merchant_name'], fallback: 'Transaksi')),
        TextCellValue(_text(item['category_name'], fallback: 'Lainnya')),
        TextCellValue(_text(item['description'], fallback: '')),
        IntCellValue(_amount(item['total_rupiah'])),
        TextCellValue(_sourceLabel(item['source'])),
        TextCellValue(_syncLabel(item['sync_status'])),
      ]);
    }

    for (var column = 0; column < 8; column++) {
      detail
          .cell(CellIndex.indexByColumnRow(
            columnIndex: column,
            rowIndex: 0,
          ))
          .cellStyle = _excelHeaderStyle();
    }
    detail.setColumnWidth(0, 8.0);
    detail.setColumnWidth(1, 15.0);
    detail.setColumnWidth(2, 25.0);
    detail.setColumnWidth(3, 22.0);
    detail.setColumnWidth(4, 55.0);
    detail.setColumnWidth(5, 20.0);
    detail.setColumnWidth(6, 16.0);
    detail.setColumnWidth(7, 24.0);

    final encoded = workbook.encode();
    if (encoded == null || encoded.isEmpty) {
      throw StateError('Workbook Excel gagal dibuat.');
    }

    return _saveBytes(
      name: 'Laporan_NotaCerdas_${_fileDate(startDate)}_${_fileDate(endDate)}',
      bytes: Uint8List.fromList(encoded),
      extension: 'xlsx',
      mimeType: MimeType.microsoftExcel,
    );
  }

  static Future<bool> _saveBytes({
    required String name,
    required Uint8List bytes,
    required String extension,
    required MimeType mimeType,
  }) async {
    final useDirectSave = kIsWeb ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.fuchsia;
    if (useDirectSave) {
      await FileSaver.instance.saveFile(
        name: name,
        bytes: bytes,
        fileExtension: extension,
        mimeType: mimeType,
      );
      return true;
    } else {
      final savedPath = await FileSaver.instance.saveAs(
        name: name,
        bytes: bytes,
        fileExtension: extension,
        mimeType: mimeType,
      );
      return savedPath != null;
    }
  }

  static CellStyle _excelHeaderStyle() => CellStyle(
        bold: true,
        fontColorHex: ExcelColor.fromHexString('#FFFFFF'),
        backgroundColorHex: ExcelColor.fromHexString('#6558E8'),
        horizontalAlign: HorizontalAlign.Center,
        verticalAlign: VerticalAlign.Center,
        textWrapping: TextWrapping.WrapText,
      );

  static String _fileDate(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}'
      '${value.month.toString().padLeft(2, '0')}'
      '${value.day.toString().padLeft(2, '0')}';
}
