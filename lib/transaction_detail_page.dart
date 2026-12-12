import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// ─────────────────────────────────────────────────────────────
// DESIGN TOKENS — Shopee Theme (Orange & White)
// ─────────────────────────────────────────────────────────────
const Color _kOrange    = Color(0xFFEE4D2D);
const Color _kOrangeLight = Color(0xFFFF7339);
const Color _kError     = Color(0xFFEF4444);
const Color _kSuccess   = Color(0xFF10B981);
const Color _kWarning   = Color(0xFFFBBF24);

const LinearGradient _kBtnGradient = LinearGradient(
  colors: [_kOrange, _kOrangeLight],
  begin: Alignment.centerLeft,
  end: Alignment.centerRight,
);

class TransactionDetailPage extends StatefulWidget {
  final Map<String, dynamic> transaction;
  final Future<Map<String, dynamic>?> Function() onEdit;
  final Future<bool> Function() onDelete;

  const TransactionDetailPage({
    super.key,
    required this.transaction,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  State<TransactionDetailPage> createState() => _TransactionDetailPageState();
}

class _TransactionDetailPageState extends State<TransactionDetailPage> {
  late Map<String, dynamic> _item;
  bool _editing = false;
  bool _deleting = false;

  Color get bgColor => isDark ? const Color(0xFF121212) : const Color(0xFFF5F5F5);
  Color get surfaceColor => isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get inkColor => isDark ? Colors.white : const Color(0xFF222222);
  Color get mutedColor => isDark ? Colors.grey[400]! : const Color(0xFF888888);
  Color get borderColor => isDark ? Colors.grey[800]! : const Color(0xFFEEEEEE);
  bool get isDark => Theme.of(context).brightness == Brightness.dark;

  @override
  void initState() {
    super.initState();
    _item = Map<String, dynamic>.from(widget.transaction);
  }

  String _value(dynamic value, {String fallback = '-'}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty || text == 'null' ? fallback : text;
  }

  String _rupiah(dynamic value) {
    final number = int.tryParse(value?.toString() ?? '') ?? 0;
    final digits = number.abs().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      buffer.write(digits[i]);
      final remaining = digits.length - i - 1;
      if (remaining > 0 && remaining % 3 == 0) buffer.write('.');
    }
    return '${number < 0 ? '-' : ''}Rp ${buffer.toString()}';
  }

  String _dateLabel(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return '-';
    final days = ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'];
    final months = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Ags', 'Sep', 'Okt', 'Nov', 'Des'];
    return '${days[parsed.weekday - 1]}, ${parsed.day} ${months[parsed.month - 1]} ${parsed.year}';
  }

  String _cleanReceiptText(dynamic value) {
    final raw = value?.toString() ?? '';
    return raw
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
        .where((line) {
          final lower = line.toLowerCase().replaceAll('.', '').trim();
          return line.isNotEmpty && lower != 'rp';
        })
        .join('\n');
  }

  IconData _categoryIcon(String category) {
    final value = category.toLowerCase();
    if (value.contains('makan')) return Icons.restaurant_rounded;
    if (value.contains('transport')) return Icons.directions_car_rounded;
    if (value.contains('belanja')) return Icons.shopping_bag_rounded;
    if (value.contains('kesehatan')) return Icons.medical_services_rounded;
    if (value.contains('tagihan')) return Icons.receipt_long_rounded;
    if (value.contains('hiburan')) return Icons.movie_rounded;
    if (value.contains('pendidikan')) return Icons.school_rounded;
    if (value.contains('rumah')) return Icons.home_work_rounded;
    return Icons.category_rounded;
  }

  Future<void> _edit() async {
    if (_editing) return;
    setState(() => _editing = true);
    try {
      final updated = await widget.onEdit();
      if (updated != null && mounted) {
        setState(() => _item = Map<String, dynamic>.from(updated));
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Perubahan transaksi berhasil disimpan.'),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Color(0xFF222222),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  Future<void> _delete() async {
    if (_deleting) return;
    setState(() => _deleting = true);
    try {
      final deleted = await widget.onDelete();
      if (deleted && mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Widget _buildDetailRow(String label, String value, IconData icon, {bool isMultiline = false}) {
    return Row(
      crossAxisAlignment: isMultiline ? CrossAxisAlignment.start : CrossAxisAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: _kOrange.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 16, color: _kOrange),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: TextStyle(color: mutedColor, fontSize: 11, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(color: inkColor, fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.4),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Bersihkan nama merchant jika terlalu panjang atau berantakan
    String merchant = _value(_item['merchant_name'], fallback: 'Transaksi');
    if (merchant.length > 50 && merchant.contains('http')) {
      merchant = 'Merchant (Link Terdeteksi)';
    }

    final category = _value(_item['category_name'], fallback: 'Lainnya');
    final description = _cleanReceiptText(_item['description']);
    final rawOcr = _cleanReceiptText(_item['raw_ocr_text']);
    final source = _item['source']?.toString() == 'scan' ? 'Scan Nota' : 'Input Manual';
    
    // Status
    final syncStatus = _value(_item['sync_status'], fallback: 'synced');
    final isPending = syncStatus != 'synced';
    final isFailed = syncStatus == 'failed';

    // Gambar
    final imagePath = _item['image_path']?.toString() ?? '';
    final hasImage = source == 'Scan Nota' && imagePath.isNotEmpty && !kIsWeb;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_rounded, color: inkColor),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Detail Transaksi',
          style: TextStyle(color: inkColor, fontWeight: FontWeight.w800, fontSize: 18),
        ),
        actions: [
          IconButton(
            icon: Icon(Icons.edit_outlined, color: _kOrange),
            tooltip: 'Edit Transaksi',
            onPressed: _editing ? null : _edit,
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline_rounded, color: _kError),
            tooltip: 'Hapus Transaksi',
            onPressed: _deleting ? null : () async {
              final yes = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  backgroundColor: surfaceColor,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  title: Text('Hapus transaksi?', style: TextStyle(color: inkColor, fontWeight: FontWeight.w800)),
                  content: Text('Transaksi ini akan dihapus secara permanen.', style: TextStyle(color: mutedColor, height: 1.5)),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Batal', style: TextStyle(color: mutedColor))),
                    FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: _kError, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Hapus'),
                    ),
                  ],
                ),
              );
              if (yes == true) await _delete();
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 🔥 HERO CARD (Nominal & Merchant)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: _kBtnGradient,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(color: _kOrange.withValues(alpha: 0.3), blurRadius: 20, offset: const Offset(0, 10)),
                ],
              ),
              child: Column(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(_categoryIcon(category), color: Colors.white, size: 14),
                        const SizedBox(width: 6),
                        Text(category, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    merchant,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _rupiah(_item['total_rupiah']),
                    style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.w900, letterSpacing: -1),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.calendar_today_rounded, size: 14, color: Colors.white.withValues(alpha: 0.8)),
                      const SizedBox(width: 6),
                      Text(
                        _dateLabel(_item['purchased_at']),
                        style: TextStyle(color: Colors.white.withValues(alpha: 0.8), fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // STATUS SINKRONISASI
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: isFailed ? _kError.withValues(alpha: 0.1) : (isPending ? _kWarning.withValues(alpha: 0.1) : _kSuccess.withValues(alpha: 0.1)),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: isFailed ? _kError.withValues(alpha: 0.3) : (isPending ? _kWarning.withValues(alpha: 0.3) : _kSuccess.withValues(alpha: 0.3))),
              ),
              child: Row(
                children: [
                  Icon(
                    isFailed ? Icons.error_outline_rounded : (isPending ? Icons.sync_rounded : Icons.cloud_done_rounded),
                    color: isFailed ? _kError : (isPending ? _kWarning : _kSuccess),
                    size: 24,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isFailed ? 'Gagal Sinkronisasi' : (isPending ? 'Menunggu Sinkronisasi' : 'Tersinkronisasi'),
                          style: TextStyle(color: isFailed ? _kError : (isPending ? _kWarning : _kSuccess), fontWeight: FontWeight.w800, fontSize: 14),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isFailed ? 'Terjadi kesalahan saat menyimpan ke server.' : (isPending ? 'Data aman di perangkat, akan diunggah saat online.' : 'Data sudah tersimpan aman di server.'),
                          style: TextStyle(color: mutedColor, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // RINCIAN TRANSAKSI (Teks Deskripsi dibungkus ExpansionTile agar rapi)
            Text('Rincian Transaksi', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: inkColor)),
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: surfaceColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: _buildDetailRow('Sumber Data', source, Icons.source_rounded),
                  ),
                  if (_item['detector_mode'] != null) ...[
                    Divider(height: 1, color: borderColor),
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: _buildDetailRow('Detektor AI', _item['detector_mode'].toString().toUpperCase(), Icons.smart_toy_rounded),
                    ),
                  ],
                  Divider(height: 1, color: borderColor),
                  // ExpansionTile untuk Keterangan agar tidak memakan layar
                  Theme(
                    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      title: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(color: _kOrange.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                            child: const Icon(Icons.notes_rounded, size: 16, color: _kOrange),
                          ),
                          const SizedBox(width: 14),
                          Text('Keterangan / Rincian Nota', style: TextStyle(color: inkColor, fontSize: 13.5, fontWeight: FontWeight.w700)),
                        ],
                      ),
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: isDark ? Colors.black26 : const Color(0xFFF9F9F9),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: borderColor),
                          ),
                          child: SelectableText(
                            description.isEmpty ? 'Tidak ada keterangan.' : description,
                            style: TextStyle(color: inkColor, fontSize: 13, height: 1.6),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // GAMBAR STRUK ASLI
            if (hasImage) ...[
              Text('Gambar Nota Asli', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: inkColor)),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(maxHeight: 350),
                  decoration: BoxDecoration(color: isDark ? Colors.black : Colors.grey[200], border: Border.all(color: borderColor)),
                  child: Image.file(
                    File(imagePath),
                    fit: BoxFit.contain,
                    errorBuilder: (_, _, _) => Padding(
                      padding: const EdgeInsets.all(20),
                      child: Center(child: Text('Gambar nota tidak dapat dimuat.', style: TextStyle(color: mutedColor))),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],

            // TEKS OCR MENTAH (Dibungkus ExpansionTile)
            if (source == 'Scan Nota' && rawOcr.isNotEmpty) ...[
              Container(
                decoration: BoxDecoration(
                  color: surfaceColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: borderColor),
                ),
                child: Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: ExpansionTile(
                    tilePadding: const EdgeInsets.symmetric(horizontal: 16),
                    childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    title: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(color: _kOrange.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                          child: const Icon(Icons.text_snippet_rounded, size: 16, color: _kOrange),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text('Teks OCR (Validasi)', style: TextStyle(color: inkColor, fontSize: 13.5, fontWeight: FontWeight.w700)),
                        ),
                        IconButton(
                          icon: const Icon(Icons.copy_rounded, size: 18, color: _kOrange),
                          tooltip: 'Salin Teks',
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: rawOcr));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Teks OCR disalin ke clipboard'),
                                behavior: SnackBarBehavior.floating,
                                backgroundColor: Color(0xFF222222),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    children: [
                      Container(
                        width: double.infinity,
                        constraints: const BoxConstraints(maxHeight: 300),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF0D1117) : const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: isDark ? Colors.grey[800]! : Colors.grey[300]!),
                        ),
                        child: SingleChildScrollView(
                          physics: const BouncingScrollPhysics(),
                          child: SelectableText(
                            rawOcr,
                            style: TextStyle(
                              color: isDark ? Colors.grey[300] : const Color(0xFF334155),
                              fontSize: 12,
                              height: 1.6,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }
}