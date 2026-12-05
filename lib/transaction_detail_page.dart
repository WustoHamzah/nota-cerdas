import 'package:flutter/material.dart';

const Color _detailInk = Color(0xFF172033);
const Color _detailMuted = Color(0xFF748099);
const Color _detailPurple = Color(0xFF6558E8);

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

  @override
  void initState() {
    super.initState();
    _item = Map<String, dynamic>.from(widget.transaction);
  }

  String _value(dynamic value, {String fallback = '-'}) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty || text == 'null' ? fallback : text;
  }

  int _amount(dynamic value) => int.tryParse(value?.toString() ?? '') ?? 0;

  String _rupiah(dynamic value) {
    final number = _amount(value);
    final digits = number.abs().toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      buffer.write(digits[i]);
      final remaining = digits.length - i - 1;
      if (remaining > 0 && remaining % 3 == 0) buffer.write('.');
    }
    return '${number < 0 ? '-' : ''}Rp ${buffer.toString()}';
  }

  String _date(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return '-';
    return '${parsed.day.toString().padLeft(2, '0')}/'
        '${parsed.month.toString().padLeft(2, '0')}/'
        '${parsed.year}';
  }

  String _cleanReceiptText(dynamic value) {
    final raw = value?.toString() ?? '';
    return raw
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
        .where((line) => line.isNotEmpty)
        .join('\n');
  }

  String get _category => _value(_item['category_name'], fallback: 'Lainnya');

  String get _syncStatus => _value(_item['sync_status'], fallback: 'synced');

  String get _syncLabel {
    switch (_syncStatus) {
      case 'pending_create':
        return 'Menunggu dikirim ke server';
      case 'pending_update':
        return 'Perubahan menunggu sinkronisasi';
      case 'pending_delete':
        return 'Menunggu penghapusan';
      case 'failed':
        return 'Sinkronisasi perlu diperbaiki';
      default:
        return 'Tersinkron';
    }
  }

  Color get _syncColor {
    if (_syncStatus == 'failed') return const Color(0xFFCB5D67);
    if (_syncStatus != 'synced') return const Color(0xFFCA8128);
    return const Color(0xFF25845C);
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

  Widget _panel({required Widget child}) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: const Color(0xFFEAECF2)),
        ),
        child: child,
      );

  Widget _sectionHeading(String title, {String? subtitle}) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: _detailInk,
              fontSize: 15,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(
                color: _detailMuted,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ],
        ],
      );

  Widget _infoTile(IconData icon, String label, String value) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFF8F8FC),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFEEF0F5)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: _detailPurple, size: 19),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(
                      color: _detailMuted,
                      fontSize: 11,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value,
                    style: const TextStyle(
                      color: _detailInk,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _statusChip(String label, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(30),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 7, color: color),
            const SizedBox(width: 7),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final merchant = _value(_item['merchant_name'], fallback: 'Transaksi');
    final description = _cleanReceiptText(_item['description']);
    final rawOcr = _cleanReceiptText(_item['raw_ocr_text']);
    final showSeparateOcr = rawOcr.isNotEmpty && rawOcr != description;
    final source =
        _item['source']?.toString() == 'scan' ? 'Scan Nota' : 'Input Manual';
    final detectorMode = _value(_item['detector_mode'], fallback: '');
    final confidence = double.tryParse(
          _item['detection_confidence']?.toString() ?? '',
        ) ??
        0;
    final detectorLabel = detectorMode.isEmpty
        ? 'Tidak tersedia'
        : detectorMode.toLowerCase().contains('fallback') ||
                detectorMode.toLowerCase().contains('full_image')
            ? 'Gambar penuh (fallback)'
            : detectorMode;
    final fileType = _value(_item['file_type'], fallback: 'Gambar');
    final syncError = _value(_item['sync_error'], fallback: '');

    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FB),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF5F6FB),
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Detail transaksi',
          style: TextStyle(
            color: _detailInk,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Edit transaksi',
            onPressed: _editing || _deleting ? null : _edit,
            icon: _editing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.edit_outlined, color: _detailPurple),
          ),
          IconButton(
            tooltip: 'Hapus transaksi',
            onPressed: _editing || _deleting ? null : _delete,
            icon: _deleting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(
                    Icons.delete_outline_rounded,
                    color: Color(0xFFCB5D67),
                  ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1040),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
            children: [
              _panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final compact = constraints.maxWidth < 520;
                        final identity = Row(
                          children: [
                            Container(
                              width: 48,
                              height: 48,
                              decoration: BoxDecoration(
                                color: const Color(0xFFECEAFF),
                                borderRadius: BorderRadius.circular(15),
                              ),
                              child: Icon(
                                _categoryIcon(_category),
                                color: _detailPurple,
                                size: 23,
                              ),
                            ),
                            const SizedBox(width: 13),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    merchant,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: _detailInk,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    _category,
                                    style: const TextStyle(
                                      color: _detailMuted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        );
                        if (compact) {
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              identity,
                              const SizedBox(height: 10),
                              _statusChip(_syncLabel, _syncColor),
                            ],
                          );
                        }
                        return Row(
                          children: [
                            Expanded(child: identity),
                            const SizedBox(width: 10),
                            _statusChip(_syncLabel, _syncColor),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 22),
                    const Text(
                      'TOTAL TRANSAKSI',
                      style: TextStyle(
                        color: _detailMuted,
                        fontSize: 10,
                        letterSpacing: 1.0,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      _rupiah(_item['total_rupiah']),
                      style: const TextStyle(
                        color: _detailInk,
                        fontSize: 30,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.7,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 9,
                      runSpacing: 9,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _editing || _deleting ? null : _edit,
                          icon: const Icon(Icons.edit_outlined, size: 17),
                          label: const Text('Edit transaksi'),
                        ),
                        OutlinedButton.icon(
                          onPressed: _editing || _deleting ? null : _delete,
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            size: 17,
                          ),
                          label: const Text('Hapus'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFCB5D67),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              LayoutBuilder(
                builder: (context, constraints) {
                  final wide = constraints.maxWidth > 650;
                  final tiles = [
                    _infoTile(
                      Icons.calendar_month_outlined,
                      'Tanggal transaksi',
                      _date(_item['purchased_at']),
                    ),
                    _infoTile(
                      Icons.category_outlined,
                      'Kategori',
                      _category,
                    ),
                    _infoTile(
                      Icons.input_rounded,
                      'Sumber pencatatan',
                      source,
                    ),
                    _infoTile(
                      Icons.receipt_long_outlined,
                      'ID transaksi lokal',
                      _value(_item['local_id'], fallback: 'Tidak tersedia'),
                    ),
                  ];
                  if (wide) {
                    return GridView.count(
                      crossAxisCount: 2,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      childAspectRatio: 4.0,
                      crossAxisSpacing: 12,
                      mainAxisSpacing: 12,
                      children: tiles,
                    );
                  }
                  return Column(
                    children: [
                      for (var i = 0; i < tiles.length; i++) ...[
                        tiles[i],
                        if (i != tiles.length - 1) const SizedBox(height: 10),
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              _panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sectionHeading(
                      'Keterangan transaksi',
                      subtitle:
                          'Teks yang tersimpan. Perbaiki bila ada hasil pembacaan nota yang keliru.',
                    ),
                    const SizedBox(height: 13),
                    if (description.isEmpty)
                      const Text(
                        'Belum ada keterangan untuk transaksi ini.',
                        style: TextStyle(
                          color: _detailMuted,
                          fontSize: 13,
                        ),
                      )
                    else
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(15),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8F8FC),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFFEEF0F5),
                          ),
                        ),
                        child: SelectionArea(
                          child: Text(
                            description,
                            style: const TextStyle(
                              color: _detailInk,
                              fontSize: 13,
                              height: 1.65,
                            ),
                          ),
                        ),
                      ),
                    if (showSeparateOcr) ...[
                      const SizedBox(height: 10),
                      Theme(
                        data: Theme.of(context).copyWith(
                          dividerColor: Colors.transparent,
                        ),
                        child: ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          childrenPadding: const EdgeInsets.only(bottom: 8),
                          title: const Text(
                            'Lihat teks OCR asli',
                            style: TextStyle(
                              color: _detailPurple,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                          children: [
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(13),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8F8FC),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: const Color(0xFFEEF0F5),
                                ),
                              ),
                              child: SelectionArea(
                                child: Text(
                                  rawOcr,
                                  style: const TextStyle(
                                    color: _detailMuted,
                                    fontSize: 12,
                                    height: 1.55,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (source == 'Scan Nota') ...[
                const SizedBox(height: 14),
                _panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _sectionHeading(
                        'Informasi pemindaian',
                        subtitle:
                            'Informasi teknis dari proses pembacaan nota.',
                      ),
                      const SizedBox(height: 14),
                      _infoTile(
                        Icons.center_focus_strong_outlined,
                        'Mode deteksi',
                        detectorLabel,
                      ),
                      const SizedBox(height: 9),
                      _infoTile(
                        Icons.verified_outlined,
                        'Confidence deteksi',
                        confidence > 0
                            ? '${(confidence * 100).toStringAsFixed(1)}%'
                            : 'Tidak tersedia',
                      ),
                      const SizedBox(height: 9),
                      _infoTile(
                        Icons.insert_drive_file_outlined,
                        'Jenis file',
                        fileType.toUpperCase(),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              _panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sectionHeading('Status penyimpanan'),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Icon(
                          _syncStatus == 'synced'
                              ? Icons.cloud_done_outlined
                              : _syncStatus == 'failed'
                                  ? Icons.cloud_off_outlined
                                  : Icons.cloud_upload_outlined,
                          color: _syncColor,
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            _syncLabel,
                            style: TextStyle(
                              color: _syncColor,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (syncError.isNotEmpty) ...[
                      const SizedBox(height: 9),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF4F3),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          syncError,
                          style: const TextStyle(
                            color: Color(0xFFB93838),
                            fontSize: 12,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
