import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'camera_capture_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_service.dart';
import 'landing_page.dart';
import 'local_classifier.dart';
import 'local_ocr_service.dart';
import 'local_receipt_parser.dart';
import 'local_store.dart';
import 'sync_service.dart';
import 'report_export_service.dart';
import 'transaction_detail_page.dart';

const Color _ink = Color(0xFF172033);
const Color _muted = Color(0xFF748099);
const Color _purple = Color(0xFF6558E8);
const Color _surface = Colors.white;

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _tab = 0;
  int _userId = 0;
  String _name = 'Pengguna';
  String _email = '';
  bool _loading = true;
  bool _refreshing = false;
  bool _online = false;
  int _pendingCount = 0;
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _transactions = [];
  String _historyFilter = 'Semua';
  final TextEditingController _historySearchCtrl = TextEditingController();
  DateTimeRange? _historyRange;
  DateTimeRange? _reportRange;
  bool _reportExportBusy = false;
  bool _authPromptOpen = false;
  Uint8List? _scanBytes;
  String _scanMessage =
      'Ambil foto atau pilih gambar struk untuk mulai membaca nota.';
  bool _scanBusy = false;
  Map<String, dynamic>? _scanDraft;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _reportRange = DateTimeRange(
      start: DateTime(now.year, now.month, 1),
      end: DateTime(now.year, now.month, now.day),
    );
    _initialize();
  }

  @override
  void dispose() {
    _historySearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _userId = prefs.getInt('user_id') ?? 0;
    _name = prefs.getString('nama') ?? 'Pengguna';
    _email = prefs.getString('email') ?? '';
    _categories = await LocalStore.getCategories();
    await _reloadLocal();
    if (mounted) setState(() => _loading = false);
    await _refresh(sync: true, quiet: true);
  }

  Future<void> _reloadLocal() async {
    if (_userId <= 0) return;
    final categories = await LocalStore.getCategories();
    final transactions = await LocalStore.getTransactions(_userId);
    final pending = await LocalStore.getPendingCount(_userId);
    if (!mounted) return;
    setState(() {
      _categories = categories;
      _transactions = transactions;
      _pendingCount = pending;
    });
  }

  Future<void> _refresh({bool sync = true, bool quiet = false}) async {
    if (_userId <= 0) return;
    if (!quiet && mounted) setState(() => _refreshing = true);

    // Status server dipisahkan dari status autentikasi/sinkronisasi.
    // Server tetap ditandai Online meskipun token perlu login ulang.
    final health = await ApiService.health();
    final backendOnline = health['success'] == true;
    SyncResult? syncResult;

    if (sync && backendOnline) {
      syncResult = await SyncService.syncNow(_userId);
      if (syncResult.authExpired) _showAuthExpiredPrompt();
    }

    await _reloadLocal();
    if (!mounted) return;
    setState(() {
      _online = backendOnline;
      _refreshing = false;
    });

    if (!quiet) {
      if (syncResult != null) {
        _message(
          syncResult.message,
          error: syncResult.failedCount > 0,
        );
      } else if (!backendOnline) {
        _message(
          'Backend belum dapat dijangkau. Data lokal tetap aman.',
          error: true,
        );
      }
    }
  }

  Future<void> _showAuthExpiredPrompt() async {
    if (!mounted || _authPromptOpen) return;
    _authPromptOpen = true;
    final shouldLogin = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sesi perlu diperbarui'),
        content: const Text(
          'Token akun sudah kedaluwarsa. Transaksi lokal tetap tersimpan, tetapi sinkronisasi memerlukan login ulang.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Tetap offline'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Login ulang'),
          ),
        ],
      ),
    );
    _authPromptOpen = false;
    if (shouldLogin == true) {
      await ApiService.clearToken();
      await LocalStore.clearSession();
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LandingPage()),
        (route) => false,
      );
    }
  }

  String get _currentMonth {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}';
  }

  List<Map<String, dynamic>> get _thisMonthTransactions => _transactions
      .where(
          (e) => (e['purchased_at'] ?? '').toString().startsWith(_currentMonth))
      .toList();

  int get _monthTotal => _thisMonthTransactions.fold<int>(
        0,
        (sum, item) =>
            sum + (int.tryParse(item['total_rupiah']?.toString() ?? '') ?? 0),
      );

  void _message(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text),
        backgroundColor:
            error ? const Color(0xFFB93838) : const Color(0xFF26334D),
        behavior: SnackBarBehavior.floating,
      ));
  }

  String _rupiah(dynamic value) {
    final number = int.tryParse(value?.toString() ?? '') ?? 0;
    final digits = number.toString();
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      buffer.write(digits[i]);
      final remaining = digits.length - i - 1;
      if (remaining > 0 && remaining % 3 == 0) buffer.write('.');
    }
    return 'Rp ${buffer.toString()}';
  }

  String _dateLabel(dynamic value) {
    final parsed = DateTime.tryParse(value?.toString() ?? '');
    if (parsed == null) return '-';
    return '${parsed.day.toString().padLeft(2, '0')}/${parsed.month.toString().padLeft(2, '0')}/${parsed.year}';
  }

  IconData _categoryIcon(String name) {
    final value = name.toLowerCase();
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

  Color _categoryColor(int index) {
    const colors = [
      Color(0xFF6D5CE8),
      Color(0xFF2196A6),
      Color(0xFFEE9A43),
      Color(0xFFE16D83),
      Color(0xFF5887D9),
      Color(0xFF8B69C6),
      Color(0xFF4A9A75),
      Color(0xFFB28A45),
      Color(0xFF8791A5),
    ];
    return colors[index % colors.length];
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
          body: Center(child: CircularProgressIndicator(color: _purple)));
    }
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final pages = [
      _buildDashboard(),
      _buildScan(),
      _buildHistory(),
      _buildReports(),
      _buildProfile()
    ];
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6FB),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF5F6FB),
        surfaceTintColor: Colors.transparent,
        titleSpacing: wide ? 28 : 18,
        title: Row(children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
                color: _purple, borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.receipt_long_rounded,
                color: Colors.white, size: 22),
          ),
          const SizedBox(width: 11),
          const Text('Nota Cerdas',
              style: TextStyle(
                  color: _ink, fontWeight: FontWeight.w800, fontSize: 19)),
        ]),
        actions: [
          _ConnectionPill(online: _online, pending: _pendingCount),
          const SizedBox(width: 10),
          IconButton(
            tooltip: 'Sinkronkan data',
            onPressed: _refreshing ? null : () => _refresh(),
            icon: _refreshing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.sync_rounded, color: _ink),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: wide
          ? Row(children: [
              const SizedBox(width: 16),
              NavigationRail(
                selectedIndex: _tab,
                onDestinationSelected: (value) => setState(() => _tab = value),
                labelType: NavigationRailLabelType.all,
                backgroundColor: Colors.transparent,
                indicatorColor: const Color(0xFFE9E7FF),
                destinations: const [
                  NavigationRailDestination(
                      icon: Icon(Icons.grid_view_rounded),
                      label: Text('Dashboard')),
                  NavigationRailDestination(
                      icon: Icon(Icons.document_scanner_rounded),
                      label: Text('Scan Nota')),
                  NavigationRailDestination(
                      icon: Icon(Icons.history_rounded),
                      label: Text('Riwayat')),
                  NavigationRailDestination(
                      icon: Icon(Icons.bar_chart_rounded),
                      label: Text('Laporan')),
                  NavigationRailDestination(
                      icon: Icon(Icons.person_outline_rounded),
                      label: Text('Profil')),
                ],
              ),
              const VerticalDivider(width: 1, color: Color(0xFFE9EBF2)),
              Expanded(child: _pageFrame(pages[_tab])),
            ])
          : _pageFrame(pages[_tab]),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (value) => setState(() => _tab = value),
              backgroundColor: Colors.white,
              indicatorColor: const Color(0xFFE9E7FF),
              destinations: const [
                NavigationDestination(
                    icon: Icon(Icons.grid_view_rounded), label: 'Beranda'),
                NavigationDestination(
                    icon: Icon(Icons.document_scanner_rounded), label: 'Scan'),
                NavigationDestination(
                    icon: Icon(Icons.history_rounded), label: 'Riwayat'),
                NavigationDestination(
                    icon: Icon(Icons.bar_chart_rounded), label: 'Laporan'),
                NavigationDestination(
                    icon: Icon(Icons.person_outline_rounded), label: 'Profil'),
              ],
            ),
      floatingActionButton: _tab == 0 || _tab == 2
          ? FloatingActionButton.extended(
              onPressed: () => _openEditor(),
              backgroundColor: _purple,
              foregroundColor: Colors.white,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Tambah Nota'),
            )
          : null,
    );
  }

  Widget _pageFrame(Widget child) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
                MediaQuery.sizeOf(context).width >= 900 ? 30 : 18,
                14,
                MediaQuery.sizeOf(context).width >= 900 ? 30 : 18,
                22),
            child: child,
          ),
        ),
      );

  Widget _sectionTitle(String title, {String? subtitle, Widget? trailing}) =>
      Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title,
                    style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: _ink)),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle,
                      style: const TextStyle(color: _muted, fontSize: 12.5)),
                ],
              ])),
          if (trailing != null) trailing,
        ],
      );

  Widget _buildDashboard() {
    final recent = [..._thisMonthTransactions]..sort((a, b) =>
        (b['purchased_at'] ?? '')
            .toString()
            .compareTo((a['purchased_at'] ?? '').toString()));
    final totals = <String, int>{};
    for (final item in _thisMonthTransactions) {
      final name = item['category_name']?.toString() ?? 'Lainnya';
      totals[name] = (totals[name] ?? 0) +
          (int.tryParse(item['total_rupiah']?.toString() ?? '') ?? 0);
    }
    final sortedCategories = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    return ListView(
      children: [
        _sectionTitle('Halo, $_name',
            subtitle: 'Berikut ringkasan pengeluaranmu bulan ini.'),
        const SizedBox(height: 20),
        LayoutBuilder(builder: (context, constraints) {
          final compact = constraints.maxWidth < 650;
          if (compact) {
            return Column(children: [
              _heroTotalCard(),
              const SizedBox(height: 12),
              _statCard(
                  'Transaksi bulan ini',
                  '${_thisMonthTransactions.length}',
                  Icons.receipt_rounded,
                  const Color(0xFF2196A6)),
              const SizedBox(height: 12),
              _statCard('Menunggu sinkron', '$_pendingCount',
                  Icons.cloud_upload_outlined, const Color(0xFFEE9A43)),
            ]);
          }
          return Row(children: [
            Expanded(flex: 2, child: _heroTotalCard()),
            const SizedBox(width: 14),
            Expanded(
                child: _statCard(
                    'Transaksi bulan ini',
                    '${_thisMonthTransactions.length}',
                    Icons.receipt_rounded,
                    const Color(0xFF2196A6))),
            const SizedBox(width: 14),
            Expanded(
                child: _statCard('Menunggu sinkron', '$_pendingCount',
                    Icons.cloud_upload_outlined, const Color(0xFFEE9A43))),
          ]);
        }),
        const SizedBox(height: 24),
        LayoutBuilder(builder: (context, constraints) {
          final wide = constraints.maxWidth > 760;
          final categoryPanel = _panel(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _sectionTitle('Pengeluaran per kategori',
                  subtitle: 'Distribusi pengeluaran bulan $_currentMonth'),
              const SizedBox(height: 18),
              if (sortedCategories.isEmpty)
                const _EmptyState(
                    icon: Icons.insert_chart_outlined_rounded,
                    title: 'Belum ada pengeluaran',
                    detail: 'Nota yang kamu simpan akan muncul di sini.')
              else
                ...sortedCategories
                    .take(6)
                    .toList()
                    .asMap()
                    .entries
                    .map((entry) {
                  final item = entry.value;
                  final percent =
                      _monthTotal == 0 ? 0.0 : item.value / _monthTotal;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 15),
                    child: Column(children: [
                      Row(children: [
                        Expanded(
                            child: Text(item.key,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600, color: _ink))),
                        Text(_rupiah(item.value),
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, color: _ink)),
                      ]),
                      const SizedBox(height: 8),
                      ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: LinearProgressIndicator(
                              value: percent,
                              minHeight: 9,
                              backgroundColor: const Color(0xFFF0F1F6),
                              color: _categoryColor(entry.key))),
                    ]),
                  );
                }),
            ]),
          );
          final recentPanel = _panel(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _sectionTitle('Aktivitas terbaru',
                  subtitle: 'Transaksi terakhir yang tercatat'),
              const SizedBox(height: 12),
              if (recent.isEmpty)
                const _EmptyState(
                    icon: Icons.receipt_long_outlined,
                    title: 'Belum ada nota',
                    detail: 'Mulai dengan menambahkan transaksi pertama.')
              else
                ...recent.take(5).map(_transactionTile),
              if (recent.isNotEmpty)
                Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                        onPressed: () => setState(() => _tab = 2),
                        child: const Text('Lihat semua riwayat'))),
            ]),
          );
          if (wide) {
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(flex: 3, child: categoryPanel),
              const SizedBox(width: 16),
              Expanded(flex: 2, child: recentPanel),
            ]);
          }
          return Column(children: [
            categoryPanel,
            const SizedBox(height: 16),
            recentPanel
          ]);
        }),
        const SizedBox(height: 18),
        _panel(
          child: Row(children: [
            Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                    color: const Color(0xFFECEAFF),
                    borderRadius: BorderRadius.circular(15)),
                child: const Icon(Icons.lightbulb_outline_rounded,
                    color: _purple)),
            const SizedBox(width: 14),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  const Text('Catat pengeluaran secara konsisten',
                      style:
                          TextStyle(color: _ink, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(
                      _online
                          ? 'Data tersimpan di perangkat dan dapat disinkronkan ke akun.'
                          : 'Kamu sedang offline. Nota tetap dapat dibuat dan akan disinkronkan saat server tersedia.',
                      style: const TextStyle(color: _muted, fontSize: 12.5)),
                ])),
          ]),
        ),
      ],
    );
  }

  Widget _heroTotalCard() => Container(
        constraints: const BoxConstraints(minHeight: 142),
        padding: const EdgeInsets.all(22),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
              colors: [Color(0xFF5145C9), Color(0xFF8173F0)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
                color: _purple.withValues(alpha: 0.18),
                blurRadius: 24,
                offset: const Offset(0, 10))
          ],
        ),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(children: [
                const Icon(Icons.account_balance_wallet_outlined,
                    color: Colors.white70, size: 18),
                const SizedBox(width: 8),
                const Text('Total pengeluaran bulan ini',
                    style: TextStyle(
                        color: Colors.white70, fontWeight: FontWeight.w600)),
                const Spacer(),
                const Icon(Icons.trending_up_rounded, color: Colors.white70)
              ]),
              const SizedBox(height: 14),
              Text(_rupiah(_monthTotal),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 27,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5)),
              const SizedBox(height: 5),
              Text(
                  '$_currentMonth • ${_thisMonthTransactions.length} transaksi',
                  style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ]),
      );

  Widget _statCard(String title, String value, IconData icon, Color color) =>
      Container(
        constraints: const BoxConstraints(minHeight: 142),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0xFFEAECF2))),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12)),
                  child: Icon(icon, color: color, size: 20)),
              const SizedBox(height: 13),
              Text(value,
                  style: const TextStyle(
                      fontSize: 24, fontWeight: FontWeight.w900, color: _ink)),
              const SizedBox(height: 3),
              Text(title,
                  style: const TextStyle(fontSize: 11.5, color: _muted)),
            ]),
      );

  Widget _panel({required Widget child}) => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            color: _surface,
            borderRadius: BorderRadius.circular(23),
            border: Border.all(color: const Color(0xFFEAECF2))),
        child: child,
      );

  Widget _transactionTile(Map<String, dynamic> item) {
    final category = item['category_name']?.toString() ?? 'Lainnya';
    final index = _categories.indexWhere((e) => e['name'] == category);
    final color = _categoryColor(index < 0 ? 8 : index);
    final syncStatus = item['sync_status']?.toString() ?? 'synced';
    final pending = syncStatus != 'synced';
    final failed = syncStatus == 'failed';

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openTransactionDetail(item),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(_categoryIcon(category), color: color, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (item['merchant_name'] ?? 'Transaksi').toString(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '$category • ${_dateLabel(item['purchased_at'])}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _muted, fontSize: 10.5),
                    ),
                    if (pending) ...[
                      const SizedBox(height: 3),
                      Text(
                        failed ? 'Perlu diperbaiki' : 'Menunggu sinkronisasi',
                        style: TextStyle(
                          color: failed
                              ? const Color(0xFFCB5D67)
                              : const Color(0xFFCA8128),
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _rupiah(item['total_rupiah']),
                    style: const TextStyle(
                      color: _ink,
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                  const SizedBox(height: 3),
                  const Text(
                    'Lihat detail',
                    style: TextStyle(color: _muted, fontSize: 10),
                  ),
                ],
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFF9AA3B4),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHistory() {
    final search = _historySearchCtrl.text.trim().toLowerCase();
    final filtered = _transactions.where((item) {
      final categoryMatches =
          _historyFilter == 'Semua' || item['category_name'] == _historyFilter;
      final searchText =
          '${item['merchant_name'] ?? ''} ${item['description'] ?? ''} ${item['category_name'] ?? ''}'
              .toLowerCase();
      final searchMatches = search.isEmpty || searchText.contains(search);
      final parsedDate =
          DateTime.tryParse(item['purchased_at']?.toString() ?? '');
      final rangeMatches = _historyRange == null ||
          (parsedDate != null &&
              !parsedDate.isBefore(DateTime(
                _historyRange!.start.year,
                _historyRange!.start.month,
                _historyRange!.start.day,
              )) &&
              !parsedDate.isAfter(DateTime(
                _historyRange!.end.year,
                _historyRange!.end.month,
                _historyRange!.end.day,
                23,
                59,
                59,
              )));
      return categoryMatches && searchMatches && rangeMatches;
    }).toList()
      ..sort((a, b) => (b['purchased_at'] ?? '')
          .toString()
          .compareTo((a['purchased_at'] ?? '').toString()));

    final filteredTotal = filtered.fold<int>(
      0,
      (sum, item) =>
          sum + (int.tryParse(item['total_rupiah']?.toString() ?? '') ?? 0),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(
          'Riwayat transaksi',
          subtitle:
              'Pilih transaksi untuk melihat rincian, memperbaiki data, atau menghapusnya.',
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _historySearchCtrl,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Cari nama toko, keterangan, atau kategori',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _historySearchCtrl.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Hapus pencarian',
                    onPressed: () {
                      _historySearchCtrl.clear();
                      setState(() {});
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Color(0xFFE5E7EF)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Color(0xFFE5E7EF)),
            ),
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _chooseHistoryRange,
              icon: const Icon(Icons.date_range_rounded, size: 17),
              label: Text(
                _historyRange == null
                    ? 'Rentang tanggal'
                    : '${_dateLabel(_historyRange!.start.toIso8601String())} – ${_dateLabel(_historyRange!.end.toIso8601String())}',
              ),
            ),
            if (_historyRange != null)
              TextButton.icon(
                onPressed: () => setState(() => _historyRange = null),
                icon: const Icon(Icons.close_rounded, size: 16),
                label: const Text('Hapus tanggal'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 42,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _filterChip('Semua'),
              ..._categories.map(
                (item) => _filterChip(item['name'].toString()),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: const Color(0xFFECEAFF),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.receipt_long_outlined,
                color: _purple,
                size: 18,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  '${filtered.length} transaksi ditemukan',
                  style: const TextStyle(
                    color: _ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
              Text(
                _rupiah(filteredTotal),
                style: const TextStyle(
                  color: _ink,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: _panel(
            child: filtered.isEmpty
                ? const _EmptyState(
                    icon: Icons.history_rounded,
                    title: 'Tidak ada transaksi yang cocok',
                    detail:
                        'Ubah kata pencarian atau filter untuk melihat transaksi lain.',
                  )
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (context, index) =>
                        const Divider(height: 14, color: Color(0xFFF0F1F5)),
                    itemBuilder: (context, index) {
                      final item = filtered[index];
                      return Row(
                        children: [
                          Expanded(child: _transactionTile(item)),
                          if (MediaQuery.sizeOf(context).width >= 640) ...[
                            IconButton(
                              tooltip: 'Lihat detail',
                              onPressed: () => _openTransactionDetail(item),
                              icon: const Icon(
                                Icons.visibility_outlined,
                                color: _purple,
                                size: 19,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Edit transaksi',
                              onPressed: () => _openEditor(existing: item),
                              icon: const Icon(
                                Icons.edit_outlined,
                                color: _muted,
                                size: 19,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Hapus transaksi',
                              onPressed: () => _deleteTransaction(item),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                color: Color(0xFFCB5D67),
                                size: 19,
                              ),
                            ),
                          ] else
                            PopupMenuButton<String>(
                              tooltip: 'Aksi transaksi',
                              onSelected: (action) {
                                if (action == 'detail') {
                                  _openTransactionDetail(item);
                                } else if (action == 'edit') {
                                  _openEditor(existing: item);
                                } else if (action == 'delete') {
                                  _deleteTransaction(item);
                                }
                              },
                              itemBuilder: (context) => const [
                                PopupMenuItem(
                                  value: 'detail',
                                  child: Text('Lihat detail'),
                                ),
                                PopupMenuItem(
                                  value: 'edit',
                                  child: Text('Edit transaksi'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Hapus transaksi'),
                                ),
                              ],
                            ),
                        ],
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Future<void> _chooseHistoryRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _historyRange,
    );
    if (picked != null && mounted) setState(() => _historyRange = picked);
  }

  Widget _filterChip(String label) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label,
              style: TextStyle(
                  fontSize: 11.5,
                  color: _historyFilter == label ? Colors.white : _ink)),
          selected: _historyFilter == label,
          onSelected: (_) => setState(() => _historyFilter = label),
          selectedColor: _purple,
          backgroundColor: Colors.white,
          side: BorderSide(
              color:
                  _historyFilter == label ? _purple : const Color(0xFFE5E7EF)),
          showCheckmark: false,
        ),
      );

  Widget _buildReports() {
    final transactions = _reportTransactions;
    final totals = <String, int>{};
    final counts = <String, int>{};

    for (final item in transactions) {
      final category = item['category_name']?.toString() ?? 'Lainnya';
      totals[category] = (totals[category] ?? 0) +
          (int.tryParse(item['total_rupiah']?.toString() ?? '') ?? 0);
      counts[category] = (counts[category] ?? 0) + 1;
    }

    final entries = totals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final total = transactions.fold<int>(
      0,
      (sum, item) =>
          sum + (int.tryParse(item['total_rupiah']?.toString() ?? '') ?? 0),
    );
    final average =
        transactions.isEmpty ? 0 : (total / transactions.length).round();
    final highest = transactions.isEmpty
        ? null
        : transactions.reduce((a, b) {
            final amountA =
                int.tryParse(a['total_rupiah']?.toString() ?? '') ?? 0;
            final amountB =
                int.tryParse(b['total_rupiah']?.toString() ?? '') ?? 0;
            return amountA >= amountB ? a : b;
          });
    final topCategory = entries.isEmpty ? null : entries.first;

    return ListView(
      children: [
        _sectionTitle(
          'Laporan pengeluaran',
          subtitle: 'Analisis transaksi untuk periode $_reportRangeLabel.',
        ),
        const SizedBox(height: 15),
        Wrap(
          spacing: 9,
          runSpacing: 9,
          children: [
            OutlinedButton.icon(
              onPressed: _chooseReportRange,
              icon: const Icon(Icons.date_range_rounded, size: 17),
              label: Text(_reportRange == null
                  ? 'Pilih periode'
                  : 'Ubah periode: $_reportRangeLabel'),
            ),
            if (_reportRange != null)
              TextButton.icon(
                onPressed: () => setState(() => _reportRange = null),
                icon: const Icon(Icons.clear_all_rounded, size: 17),
                label: const Text('Semua tanggal'),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            FilledButton.icon(
              onPressed:
                  _reportExportBusy ? null : () => _exportReport(asPdf: true),
              icon: _reportExportBusy
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.picture_as_pdf_outlined, size: 18),
              label: const Text('Download PDF'),
              style: FilledButton.styleFrom(
                backgroundColor: _purple,
                foregroundColor: Colors.white,
              ),
            ),
            OutlinedButton.icon(
              onPressed:
                  _reportExportBusy ? null : () => _exportReport(asPdf: false),
              icon: const Icon(Icons.table_view_outlined, size: 18),
              label: const Text('Download Excel'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(22),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF5145C9), Color(0xFF8173F0)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(23),
            boxShadow: [
              BoxShadow(
                color: _purple.withValues(alpha: 0.16),
                blurRadius: 22,
                offset: const Offset(0, 9),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.account_balance_wallet_outlined,
                    color: Colors.white70,
                    size: 18,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Total pengeluaran pada periode ini',
                    style: TextStyle(
                      color: Colors.white70,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 13),
              Text(
                _rupiah(total),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 29,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -0.6,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                '${transactions.length} transaksi • $_reportRangeLabel',
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 11.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 650;
            final cards = [
              _statCard(
                'Jumlah transaksi',
                '${transactions.length}',
                Icons.receipt_long_outlined,
                const Color(0xFF2196A6),
              ),
              _statCard(
                'Rata-rata transaksi',
                _rupiah(average),
                Icons.calculate_outlined,
                const Color(0xFF5887D9),
              ),
              _statCard(
                'Transaksi terbesar',
                _rupiah(highest?['total_rupiah'] ?? 0),
                Icons.trending_up_rounded,
                const Color(0xFFEE9A43),
              ),
            ];
            if (compact) {
              return Column(
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    cards[i],
                    if (i != cards.length - 1) const SizedBox(height: 10),
                  ],
                ],
              );
            }
            return Row(
              children: [
                for (var i = 0; i < cards.length; i++) ...[
                  Expanded(child: cards[i]),
                  if (i != cards.length - 1) const SizedBox(width: 12),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 15),
        _panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle(
                'Rincian kategori',
                subtitle: 'Nilai dan porsi setiap kategori dalam periode ini.',
              ),
              const SizedBox(height: 18),
              if (entries.isEmpty)
                const _EmptyState(
                  icon: Icons.pie_chart_outline_rounded,
                  title: 'Belum ada data laporan',
                  detail:
                      'Simpan transaksi untuk membentuk ringkasan pengeluaran.',
                )
              else
                ...entries.asMap().entries.map((entry) {
                  final index = entry.key;
                  final item = entry.value;
                  final percent = total == 0 ? 0.0 : item.value / total;
                  final count = counts[item.key] ?? 0;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 18),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: _categoryColor(index)
                                    .withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: Icon(
                                _categoryIcon(item.key),
                                color: _categoryColor(index),
                                size: 18,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.key,
                                    style: const TextStyle(
                                      color: _ink,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '$count transaksi',
                                    style: const TextStyle(
                                      color: _muted,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  _rupiah(item.value),
                                  style: const TextStyle(
                                    color: _ink,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12.5,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${(percent * 100).toStringAsFixed(1)}%',
                                  style: const TextStyle(
                                    color: _muted,
                                    fontSize: 10.5,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 9),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(20),
                          child: LinearProgressIndicator(
                            value: percent,
                            minHeight: 8,
                            backgroundColor: const Color(0xFFF0F1F6),
                            color: _categoryColor(index),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle(
                'Sorotan periode',
                subtitle: 'Kategori dan transaksi dengan nilai tertinggi.',
              ),
              const SizedBox(height: 13),
              _draftLine(
                'Kategori terbesar',
                topCategory == null
                    ? 'Belum tersedia'
                    : '${topCategory.key} • ${_rupiah(topCategory.value)}',
              ),
              _draftLine(
                'Transaksi terbesar',
                highest == null
                    ? 'Belum tersedia'
                    : '${highest['merchant_name'] ?? 'Transaksi'} • ${_rupiah(highest['total_rupiah'])}',
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle(
                'Rincian transaksi',
                subtitle:
                    'Buka salah satu transaksi untuk melihat isi nota atau mengedit datanya.',
              ),
              const SizedBox(height: 12),
              if (transactions.isEmpty)
                const _EmptyState(
                  icon: Icons.receipt_long_outlined,
                  title: 'Belum ada transaksi pada periode ini',
                  detail: 'Pilih periode lain atau tambahkan nota baru.',
                )
              else
                ...transactions.asMap().entries.map((entry) => Column(
                      children: [
                        _transactionTile(entry.value),
                        if (entry.key != transactions.length - 1)
                          const Divider(
                            height: 12,
                            color: Color(0xFFF0F1F5),
                          ),
                      ],
                    )),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _panel(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.info_outline_rounded, color: _purple),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Laporan dihitung dari transaksi lokal yang tersimpan, termasuk perubahan yang belum tersinkron. File PDF dan Excel dibuat dari periode yang sedang dipilih.',
                  style: TextStyle(
                    color: _muted,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildScan() => ListView(
        children: [
          _sectionTitle(
            'Scan nota',
            subtitle: 'Pindai struk dengan kamera atau pilih gambar/PDF.',
          ),
          const SizedBox(height: 18),
          _panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  height: 280,
                  decoration: BoxDecoration(
                    color: const Color(0xFFF5F4FF),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: const Color(0xFFE5E2FF)),
                  ),
                  child: _scanBytes == null
                      ? const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.document_scanner_outlined,
                              color: _purple,
                              size: 58,
                            ),
                            SizedBox(height: 12),
                            Text(
                              'Belum ada gambar nota',
                              style: TextStyle(
                                color: _ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(height: 5),
                            Text(
                              'JPG, PNG, WEBP, atau PDF satu halaman',
                              style: TextStyle(color: _muted, fontSize: 12),
                            ),
                          ],
                        )
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Image.memory(
                            _scanBytes!,
                            fit: BoxFit.contain,
                            width: double.infinity,
                            errorBuilder: (_, __, ___) => const Center(
                              child:
                                  Text('Pratinjau gambar tidak dapat dibuka.'),
                            ),
                          ),
                        ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    if (_supportsCamera)
                      FilledButton.icon(
                        onPressed: _scanBusy
                            ? null
                            : () => _pickScanImage(camera: true),
                        icon: const Icon(Icons.camera_alt_outlined),
                        label: Text(kIsWeb ? 'Buka Kamera' : 'Ambil Foto'),
                      ),
                    OutlinedButton.icon(
                      onPressed: _scanBusy
                          ? null
                          : () => _pickScanImage(camera: false),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Pilih Gambar / PDF'),
                    ),
                    if (_scanBytes != null && !_scanBusy)
                      TextButton.icon(
                        onPressed: () {
                          setState(() {
                            _scanBytes = null;
                            _scanDraft = null;
                            _scanMessage =
                                'Ambil foto atau pilih gambar struk untuk mulai membaca nota.';
                          });
                        },
                        icon: const Icon(Icons.delete_outline_rounded),
                        label: const Text('Hapus gambar'),
                      ),
                  ],
                ),
                const SizedBox(height: 13),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (_scanBusy) ...[
                      const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                      const SizedBox(width: 9),
                    ],
                    Expanded(
                      child: Text(
                        _scanMessage,
                        style: const TextStyle(
                          color: _muted,
                          fontSize: 12,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_scanDraft != null) ...[
                  const SizedBox(height: 18),
                  const Divider(color: Color(0xFFEAECF2)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Hasil pembacaan awal',
                          style: TextStyle(
                            color: _ink,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      _ReviewPill(
                          needsReview: _scanDraft!['needs_review'] == true),
                    ],
                  ),
                  const SizedBox(height: 10),
                  _draftLine(
                    'Merchant',
                    _scanDraft!['merchant_name']
                                ?.toString()
                                .trim()
                                .isNotEmpty ==
                            true
                        ? _scanDraft!['merchant_name'].toString()
                        : 'Belum terbaca',
                  ),
                  _draftLine(
                    'Tanggal',
                    (_scanDraft!['purchased_at']?.toString().isNotEmpty == true)
                        ? _dateLabel(_scanDraft!['purchased_at'])
                        : 'Belum terbaca',
                  ),
                  _draftLine(
                    'Total',
                    (int.tryParse(_scanDraft!['total_rupiah']?.toString() ??
                                    '') ??
                                0) >
                            0
                        ? _rupiah(_scanDraft!['total_rupiah'])
                        : 'Belum terbaca',
                  ),
                  _draftLine(
                    'Kategori',
                    _scanDraft!['suggested_category']?.toString() ?? 'Lainnya',
                  ),
                  if (_scanDraft!['ocr_confidence'] != null)
                    _draftLine(
                      'Akurasi OCR',
                      '${_scanDraft!['ocr_confidence']}%',
                    ),
                  if (_scanDraft!['detector_mode'] != null)
                    _draftLine(
                      'Deteksi nota',
                      _scanDraft!['detector_mode'].toString(),
                    ),
                  if ((_scanDraft!['raw_ocr_text'] ?? '')
                      .toString()
                      .trim()
                      .isNotEmpty)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      childrenPadding: const EdgeInsets.only(bottom: 10),
                      title: const Text(
                        'Lihat teks OCR mentah',
                        style: TextStyle(
                          color: _purple,
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                      children: [
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF7F7FA),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: SelectableText(
                            _scanDraft!['raw_ocr_text'].toString(),
                            style: const TextStyle(
                              color: _ink,
                              fontSize: 11,
                              height: 1.45,
                            ),
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _scanBusy ? null : _saveScanDraft,
                      icon: const Icon(Icons.edit_note_rounded),
                      label: const Text('Periksa, Koreksi, dan Simpan Nota'),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          _panel(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.offline_bolt_outlined,
                    color: _purple, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Kamera dapat digunakan di browser (localhost/HTTPS) dan Android. '
                    'Pada Android, OCR lokal memakai Google ML Kit. Pada browser/desktop, '
                    'OCR memakai backend Tesseract. Jika backend tidak tersedia, data '
                    'yang sudah terbaca tetap dapat diperiksa dan disimpan secara lokal.',
                    style: const TextStyle(
                      color: _muted,
                      fontSize: 12.5,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );

  Widget _draftLine(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          SizedBox(
              width: 86,
              child: Text(label,
                  style: const TextStyle(color: _muted, fontSize: 12))),
          Expanded(
              child: Text(value,
                  style: const TextStyle(
                      color: _ink,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700)))
        ]),
      );

  bool get _supportsCamera =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  bool get _supportsLocalOcr =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> _pickScanImage({required bool camera}) async {
    try {
      if (camera) {
        if (!_supportsCamera) {
          _message('Kamera tidak didukung pada platform ini.', error: true);
          return;
        }
        final bytes = await Navigator.of(context).push<Uint8List>(
          MaterialPageRoute<Uint8List>(
            builder: (_) => const CameraCapturePage(),
          ),
        );
        if (bytes == null || bytes.isEmpty) return;
        await _processSelectedImage(
          bytes,
          fileName: 'nota_${DateTime.now().millisecondsSinceEpoch}.jpg',
          fileType: 'image',
        );
        return;
      }

      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
      );
      if (file == null) return;

      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        _message('File tidak dapat dibaca dari perangkat.', error: true);
        return;
      }

      final extension =
          (file.extension ?? file.name.split('.').last).toLowerCase();
      if (extension == 'pdf') {
        await _processPdfDocument(bytes, fileName: file.name);
      } else {
        await _processSelectedImage(
          bytes,
          fileName: file.name,
          fileType: 'image',
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _scanBusy = false;
        _scanMessage = 'Gagal mengambil gambar/file: $error';
      });
    }
  }

  Future<void> _processSelectedImage(
    Uint8List bytes, {
    required String fileName,
    required String fileType,
  }) async {
    if (bytes.isEmpty) return;
    if (bytes.length > 8 * 1024 * 1024) {
      _message('Ukuran gambar maksimal 8 MB.', error: true);
      return;
    }
    setState(() {
      _scanBytes = bytes;
      _scanBusy = true;
      _scanMessage = 'Mendeteksi area nota dan membaca teks...';
      _scanDraft = null;
    });
    try {
      final draft = await _extractDraftFromImage(
        bytes,
        fileName: fileName,
        fileType: fileType,
      );
      if (!mounted) return;
      setState(() {
        _scanDraft = draft;
        _scanBusy = false;
        _scanMessage = draft['processing_message']?.toString() ??
            (draft['needs_review'] == true
                ? (draft['raw_ocr_text']?.toString().isNotEmpty == true
                    ? 'Pembacaan belum lengkap. Periksa hasil OCR dan lengkapi data secara manual.'
                    : 'OCR belum menghasilkan teks yang dapat dibaca. Isi data transaksi secara manual.')
                : 'Pembacaan selesai. Tetap periksa hasil sebelum menyimpan.');
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _scanBusy = false;
        _scanMessage = 'Gagal membaca gambar: $error';
      });
    }
  }

  Future<Map<String, dynamic>> _extractDraftFromImage(
    Uint8List originalBytes, {
    required String fileName,
    required String fileType,
  }) async {
    Uint8List ocrBytes = originalBytes;
    Map<String, dynamic> detectorData = {};
    Map<String, dynamic> remote = {'success': false};
    Map<String, dynamic>? localDraft;

    // Android/iOS: deteksi crop di server (jika tersedia), lalu OCR lokal ML Kit.
    if (_supportsLocalOcr) {
      if (_online) {
        final detection = await ApiService.detectReceipt(
          bytes: originalBytes,
          fileName: fileName,
        );
        if (detection['auth_expired'] == true && mounted) {
          _showAuthExpiredPrompt();
        }
        if (detection['success'] == true && detection['data'] is Map) {
          detectorData = Map<String, dynamic>.from(detection['data'] as Map);
          final encoded = detectorData['crop_image_base64']?.toString() ?? '';
          if (encoded.isNotEmpty) {
            try {
              ocrBytes = base64Decode(encoded);
            } catch (_) {
              ocrBytes = originalBytes;
            }
          }
        }
      }

      final localText = await LocalOcrService.recognizeBytes(ocrBytes);
      if (localText != null && localText.trim().isNotEmpty) {
        localDraft = LocalReceiptParser.parse(localText);
        localDraft['raw_ocr_text'] = localText;
        localDraft['description'] = localText;
      }
    }

    final localMerchant = localDraft?['merchant_name']?.toString().trim() ?? '';
    final localTotal =
        int.tryParse(localDraft?['total_rupiah']?.toString() ?? '') ?? 0;
    final localDate = localDraft?['purchased_at']?.toString() ?? '';
    final localIncomplete = localDraft == null ||
        localMerchant.isEmpty ||
        localTotal <= 0 ||
        localDate.isEmpty;

    // Browser/desktop memakai OCR server. Android/iOS juga memakai server
    // sebagai fallback jika OCR lokal belum berhasil membaca field penting.
    if (_online && (!_supportsLocalOcr || localIncomplete)) {
      remote = await ApiService.scanReceipt(
        bytes: originalBytes,
        fileName: fileName,
      );
      if (remote['auth_expired'] == true && mounted) {
        _showAuthExpiredPrompt();
      }
    }

    Map<String, dynamic> draft;
    if (remote['success'] == true && remote['data'] is Map) {
      final serverData = Map<String, dynamic>.from(remote['data'] as Map);
      final serverMerchant =
          serverData['merchant_name']?.toString().trim() ?? '';
      final localCanonical =
          LocalClassifier.canonicalizeMerchantName(localMerchant);
      final serverCanonical =
          LocalClassifier.canonicalizeMerchantName(serverMerchant);
      final localMerchantKnown = localCanonical.isNotEmpty &&
          LocalClassifier.classify(localCanonical, '')['classifier_mode'] ==
              'merchant_brand_rules_v2';
      final serverMerchantKnown = serverCanonical.isNotEmpty &&
          LocalClassifier.classify(serverCanonical, '')['classifier_mode'] ==
              'merchant_brand_rules_v2';
      final merchant = serverMerchantKnown && !localMerchantKnown
          ? serverCanonical
          : (localCanonical.isNotEmpty ? localCanonical : serverCanonical);
      final serverDate = serverData['purchased_at']?.toString() ?? '';
      final purchasedAt = localDate.isNotEmpty ? localDate : serverDate;
      final serverTotal =
          int.tryParse(serverData['total_rupiah']?.toString() ?? '') ?? 0;
      final serverTotalConsistent = serverData['total_consistent'] == true;
      final total = serverTotal > 0 && serverTotalConsistent
          ? serverTotal
          : (localTotal > 0 ? localTotal : serverTotal);
      final localText = localDraft?['raw_ocr_text']?.toString().trim() ?? '';
      final serverText = serverData['raw_ocr_text']?.toString().trim() ?? '';
      final rawText =
          localText.length >= serverText.length ? localText : serverText;
      final description = rawText.isNotEmpty
          ? rawText
          : (localDraft?['description'] ?? serverData['description'] ?? '')
              .toString();
      final canonicalMerchant =
          LocalClassifier.canonicalizeMerchantName(merchant);
      final classification =
          LocalClassifier.classify(canonicalMerchant, description);
      final serverOcrConfidence =
          double.tryParse(serverData['ocr_confidence']?.toString() ?? '') ?? 0;
      final missingRequired =
          canonicalMerchant.isEmpty || purchasedAt.isEmpty || total <= 0;
      final serverQualityNeedsReview = serverData['needs_review'] == true &&
          (serverData['receipt_detected'] == false ||
              serverTotalConsistent == false ||
              serverOcrConfidence < 60);

      draft = {
        ...serverData,
        ...?localDraft,
        'merchant_name': canonicalMerchant,
        'purchased_at': purchasedAt,
        'total_rupiah': total,
        'description': description,
        'raw_ocr_text': rawText,
        ...classification,
        'ocr_confidence':
            serverData['ocr_confidence'] ?? localDraft?['ocr_confidence'],
        'total_consistent':
            serverData['total_consistent'] ?? localDraft?['total_consistent'],
        'needs_review': missingRequired || serverQualityNeedsReview,
      };
    } else {
      draft = localDraft ?? LocalReceiptParser.parse('');
      final merchant = LocalClassifier.canonicalizeMerchantName(
        draft['merchant_name']?.toString() ?? '',
      );
      final description =
          (draft['description'] ?? draft['raw_ocr_text'] ?? '').toString();
      draft = {
        ...draft,
        'merchant_name': merchant,
        ...LocalClassifier.classify(merchant, description),
        if (!_supportsLocalOcr && !_online)
          'processing_message':
              'Backend belum terhubung. Kamera dan gambar berhasil dibaca, tetapi OCR browser memerlukan backend yang aktif.',
        if (!_supportsLocalOcr && _online && remote['success'] != true)
          'processing_message': remote['message']?.toString() ??
              'OCR server gagal memproses gambar. Coba foto yang lebih terang dan tidak miring.',
        if (_supportsLocalOcr && localDraft == null)
          'processing_message':
              'OCR lokal belum berhasil membaca teks. Coba foto lebih terang, lurus, dan dekat.',
      };
    }

    final finalMerchant = LocalClassifier.canonicalizeMerchantName(
      draft['merchant_name']?.toString() ?? '',
    );
    final finalDescription =
        (draft['description'] ?? draft['raw_ocr_text'] ?? '').toString();
    final classification =
        LocalClassifier.classify(finalMerchant, finalDescription);

    return {
      ...draft,
      ...classification,
      'merchant_name': finalMerchant,
      'detector_mode': detectorData['detector_mode'] ??
          draft['detector_mode'] ??
          'server_ocr_full_image',
      'detection_confidence':
          detectorData['confidence'] ?? draft['detection_confidence'] ?? 0.0,
      'file_type': fileType,
      'image_extension': fileName.contains('.')
          ? fileName.split('.').last.toLowerCase()
          : 'jpg',
    };
  }

  Future<void> _processPdfDocument(
    Uint8List bytes, {
    required String fileName,
  }) async {
    if (bytes.length > 8 * 1024 * 1024) {
      _message('Ukuran PDF maksimal 8 MB.', error: true);
      return;
    }
    if (!_online) {
      _message(
          'Pemindaian PDF membutuhkan backend yang aktif. Hubungkan perangkat ke jaringan server lalu coba kembali.',
          error: true);
      return;
    }
    setState(() {
      _scanBytes = null;
      _scanBusy = true;
      _scanMessage = 'Membuka dokumen dan menyiapkan halaman nota...';
      _scanDraft = null;
    });
    try {
      final rendered =
          await ApiService.renderPdf(bytes: bytes, fileName: fileName);
      if (rendered['auth_expired'] == true && mounted) {
        _showAuthExpiredPrompt();
      }
      if (rendered['success'] != true || rendered['data'] is! Map) {
        throw StateError(
            rendered['message']?.toString() ?? 'PDF tidak dapat diproses.');
      }

      final data = Map<String, dynamic>.from(rendered['data'] as Map);
      final previewEncoded = data['image_base64']?.toString() ?? '';
      final previewBytes =
          previewEncoded.isEmpty ? null : base64Decode(previewEncoded);
      if (previewBytes != null && mounted) {
        setState(() => _scanBytes = previewBytes);
      }

      Map<String, dynamic> draft;
      final rawText = data['raw_text']?.toString() ?? '';
      if (data['is_text_pdf'] == true && rawText.trim().isNotEmpty) {
        draft = LocalReceiptParser.parse(rawText);
        draft['raw_ocr_text'] = rawText;
        draft['description'] = rawText;
        draft['detector_mode'] = 'not_required_text_pdf';
        draft['detection_confidence'] = 0.0;
        draft['file_type'] = 'pdf';
        draft['image_extension'] = 'jpg';

        final incomplete = draft['merchant_name']?.toString().trim().isEmpty ==
                true ||
            (int.tryParse(draft['total_rupiah']?.toString() ?? '') ?? 0) <= 0;
        if (incomplete && previewBytes != null) {
          final imageDraft = await _extractDraftFromImage(
            previewBytes,
            fileName: '${fileName}_page.jpg',
            fileType: 'pdf',
          );
          draft = {
            ...imageDraft,
            'raw_ocr_text':
                imageDraft['raw_ocr_text']?.toString().isNotEmpty == true
                    ? imageDraft['raw_ocr_text']
                    : rawText,
          };
        }
      } else if (previewBytes != null) {
        draft = await _extractDraftFromImage(
          previewBytes,
          fileName: '${fileName}_page.jpg',
          fileType: 'pdf',
        );
      } else {
        throw StateError('PDF tidak menghasilkan teks atau gambar halaman.');
      }

      if (!mounted) return;
      setState(() {
        _scanDraft = draft;
        _scanBusy = false;
        _scanMessage = draft['needs_review'] == true
            ? 'Pembacaan PDF belum lengkap. Periksa hasil sebelum menyimpan.'
            : 'PDF berhasil diproses. Tetap periksa hasil sebelum menyimpan.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _scanBusy = false;
        _scanMessage = 'Gagal memproses PDF: $error';
      });
    }
  }

  Future<void> _saveScanDraft() async {
    final draft = _scanDraft;
    if (draft == null) return;
    final savedImagePath = await LocalStore.saveScanImage(
      _scanBytes,
      extension: draft['image_extension']?.toString() ?? 'jpg',
    );
    final saved = await _openEditor(
      source: 'scan',
      scanMetadata: {
        'raw_ocr_text': draft['raw_ocr_text'] ?? draft['description'] ?? '',
        'detector_mode': draft['detector_mode'] ?? 'unknown',
        'detection_confidence': draft['detection_confidence'] ?? 0.0,
        'file_type': draft['file_type'] ?? 'image',
        'image_path': savedImagePath,
      },
      initial: {
        'merchant_name': draft['merchant_name'] ?? '',
        'description': ((draft['description'] ?? draft['raw_ocr_text'] ?? '')
                        .toString())
                    .length >
                5000
            ? (draft['description'] ?? draft['raw_ocr_text'] ?? '')
                .toString()
                .substring(0, 5000)
            : (draft['description'] ?? draft['raw_ocr_text'] ?? '').toString(),
        'purchased_at': draft['purchased_at'] ??
            DateTime.now().toIso8601String().substring(0, 10),
        'total_rupiah': draft['total_rupiah'] ?? 0,
        'category_name': draft['suggested_category'] ?? 'Lainnya',
      },
    );
    if (!saved) {
      await LocalStore.deleteScanImage(savedImagePath);
    }
    if (saved && mounted) {
      setState(() {
        _scanDraft = null;
        _scanBytes = null;
        _scanMessage = 'Nota berhasil disimpan.';
      });
    }
  }

  Widget _buildProfile() => ListView(children: [
        _sectionTitle('Profil akun',
            subtitle: 'Pengaturan akun dan status penyimpanan NotaCerdas.'),
        const SizedBox(height: 18),
        _panel(
            child: Row(children: [
          Container(
              width: 58,
              height: 58,
              decoration: BoxDecoration(
                  color: const Color(0xFFECEAFF),
                  borderRadius: BorderRadius.circular(18)),
              child:
                  const Icon(Icons.person_rounded, color: _purple, size: 30)),
          const SizedBox(width: 14),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_name,
                  style: const TextStyle(
                      color: _ink, fontWeight: FontWeight.w800, fontSize: 17)),
              const SizedBox(height: 4),
              Text(_email, style: const TextStyle(color: _muted, fontSize: 12))
            ]),
          ),
          const Icon(Icons.verified_user_outlined, color: Color(0xFF299C70)),
        ])),
        const SizedBox(height: 14),
        _panel(
            child: Column(children: [
          _profileRow(
              Icons.cloud_outlined,
              'Status server',
              _online ? 'Terhubung' : 'Offline',
              _online ? const Color(0xFF269B70) : const Color(0xFFD08B2C)),
          const Divider(height: 22, color: Color(0xFFF0F1F5)),
          _profileRow(Icons.phone_android_rounded, 'Penyimpanan lokal', 'Aktif',
              const Color(0xFF269B70)),
          const Divider(height: 22, color: Color(0xFFF0F1F5)),
          _profileRow(
              Icons.sync_rounded,
              'Perubahan tertunda',
              '$_pendingCount data',
              _pendingCount == 0
                  ? const Color(0xFF269B70)
                  : const Color(0xFFD08B2C)),
          const Divider(height: 22, color: Color(0xFFF0F1F5)),
          _profileRow(
              Icons.error_outline_rounded,
              'Transaksi perlu diperbaiki',
              '${_transactions.where((item) => item['sync_status'] == 'failed').length} data',
              _transactions.any((item) => item['sync_status'] == 'failed')
                  ? const Color(0xFFCB5D67)
                  : const Color(0xFF269B70)),
          const Divider(height: 22, color: Color(0xFFF0F1F5)),
          _profileRow(Icons.storage_rounded, 'Transaksi tersimpan',
              '${_transactions.length} nota', _purple),
        ])),
        const SizedBox(height: 14),
        SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
                onPressed: _refreshing ? null : () => _refresh(),
                icon: const Icon(Icons.sync_rounded),
                label: const Text('Sinkronkan Sekarang'))),
        const SizedBox(height: 10),
        SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
                onPressed: _logout,
                icon:
                    const Icon(Icons.logout_rounded, color: Color(0xFFCB5D67)),
                label: const Text('Keluar dari Akun',
                    style: TextStyle(color: Color(0xFFCB5D67))))),
        const SizedBox(height: 16),
        const Center(
            child: Text('NotaCerdas • Versi 1.5.0',
                style: TextStyle(color: _muted, fontSize: 11))),
      ]);

  Widget _profileRow(IconData icon, String title, String value, Color color) =>
      Row(children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 12),
        Expanded(
            child: Text(title,
                style:
                    const TextStyle(color: _ink, fontWeight: FontWeight.w600))),
        Text(value,
            style: TextStyle(
                color: color, fontWeight: FontWeight.w700, fontSize: 12))
      ]);

  Future<void> _logout() async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Keluar dari akun?'),
              content: const Text(
                  'Data transaksi lokal tetap disimpan pada perangkat ini.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Batal')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Keluar'))
              ],
            ));
    if (yes != true) return;
    await ApiService.clearToken();
    await LocalStore.clearSession();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LandingPage()),
        (route) => false);
  }

  Future<void> _openTransactionDetail(
    Map<String, dynamic> item,
  ) async {
    final localId = item['local_id']?.toString() ?? '';
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TransactionDetailPage(
          transaction: item,
          onEdit: () async {
            final saved = await _openEditor(existing: item);
            if (!saved) return null;
            await _reloadLocal();
            final index = _transactions.indexWhere(
              (row) => row['local_id']?.toString() == localId,
            );
            return index < 0
                ? null
                : Map<String, dynamic>.from(_transactions[index]);
          },
          onDelete: () async {
            await _deleteTransaction(item);
            await _reloadLocal();
            return !_transactions.any(
              (row) => row['local_id']?.toString() == localId,
            );
          },
        ),
      ),
    );
    await _reloadLocal();
  }

  List<Map<String, dynamic>> get _reportTransactions {
    final range = _reportRange;
    final filtered = _transactions.where((item) {
      final date = DateTime.tryParse(item['purchased_at']?.toString() ?? '');
      if (date == null) return false;
      if (range == null) return true;
      final start =
          DateTime(range.start.year, range.start.month, range.start.day);
      final end = DateTime(
        range.end.year,
        range.end.month,
        range.end.day,
        23,
        59,
        59,
        999,
      );
      return !date.isBefore(start) && !date.isAfter(end);
    }).toList();

    filtered.sort((a, b) => (b['purchased_at'] ?? '')
        .toString()
        .compareTo((a['purchased_at'] ?? '').toString()));
    return filtered;
  }

  String get _reportRangeLabel {
    final range = _reportRange;
    if (range == null) return 'Semua tanggal';
    return '${_dateLabel(range.start.toIso8601String())} – '
        '${_dateLabel(range.end.toIso8601String())}';
  }

  Future<void> _chooseReportRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _reportRange,
      helpText: 'Pilih periode laporan',
      confirmText: 'Terapkan',
      cancelText: 'Batal',
    );
    if (picked != null && mounted) {
      setState(() => _reportRange = picked);
    }
  }

  Future<void> _exportReport({required bool asPdf}) async {
    if (_reportExportBusy) return;
    setState(() => _reportExportBusy = true);

    try {
      final transactions = _reportTransactions;
      final now = DateTime.now();
      final dates = transactions
          .map((item) =>
              DateTime.tryParse(item['purchased_at']?.toString() ?? ''))
          .whereType<DateTime>()
          .toList();
      final startDate = _reportRange?.start ??
          (dates.isEmpty
              ? DateTime(now.year, now.month, 1)
              : dates.reduce((a, b) => a.isBefore(b) ? a : b));
      final endDate = _reportRange?.end ??
          (dates.isEmpty ? now : dates.reduce((a, b) => a.isAfter(b) ? a : b));

      final saved = asPdf
          ? await ReportExportService.exportPdf(
              transactions: transactions,
              startDate: startDate,
              endDate: endDate,
            )
          : await ReportExportService.exportExcel(
              transactions: transactions,
              startDate: startDate,
              endDate: endDate,
            );

      if (mounted) {
        _message(
          saved
              ? (asPdf
                  ? 'Laporan PDF berhasil dibuat.'
                  : 'Laporan Excel berhasil dibuat.')
              : 'Ekspor dibatalkan.',
        );
      }
    } catch (error) {
      if (mounted) {
        _message(
          'Gagal mengekspor laporan: $error',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _reportExportBusy = false);
    }
  }

  Future<bool> _openEditor(
      {Map<String, dynamic>? existing,
      Map<String, dynamic>? initial,
      Map<String, dynamic>? scanMetadata,
      String source = 'manual'}) async {
    final result = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TransactionEditor(
          categories: _categories,
          existing: existing,
          initial: initial,
          source: existing?['source']?.toString() ?? source),
    );
    if (result == null) return false;
    final categoryId = int.tryParse(result['category_id']?.toString() ?? '');
    final categoryMatch = _categories
        .where((e) => e['id'].toString() == result['category_id'].toString())
        .firstOrNull;
    final categoryName =
        categoryMatch == null ? 'Lainnya' : categoryMatch['name'].toString();
    if (categoryId == null) {
      _message('Kategori belum dipilih.', error: true);
      return false;
    }
    final payload = {
      ...result,
      'category_id': categoryId,
      'category_name': categoryName,
      'source': result['source'] == 'scan' ? 'scan' : 'manual',
      if (result['source'] == 'scan' && scanMetadata != null) ...scanMetadata,
      for (final key in [
        'raw_ocr_text',
        'image_path',
        'detector_mode',
        'detection_confidence',
        'file_type',
        'image_extension'
      ])
        if (result[key] == null && existing?[key] != null) key: existing![key],
    };
    if (existing != null) {
      await LocalStore.updateTransaction(
          _userId, existing['local_id'].toString(), payload);
    } else {
      await LocalStore.addTransaction(_userId, payload);
    }
    await _reloadLocal();
    final sync = await SyncService.syncNow(_userId);
    final health = await ApiService.health();
    if (mounted) {
      setState(() => _online = health['success'] == true);
      _message(sync.message, error: sync.failedCount > 0);
      if (sync.authExpired) _showAuthExpiredPrompt();
    }
    await _reloadLocal();
    return true;
  }

  Future<void> _deleteTransaction(Map<String, dynamic> item) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('Hapus transaksi?'),
              content: Text(
                  'Transaksi ${item['merchant_name'] ?? 'ini'} akan dihapus dari daftar.'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('Batal')),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('Hapus'))
              ],
            ));
    if (yes != true) return;
    await LocalStore.deleteTransaction(_userId, item['local_id'].toString());
    await _reloadLocal();
    final sync = await SyncService.syncNow(_userId);
    final health = await ApiService.health();
    if (mounted) {
      setState(() => _online = health['success'] == true);
      _message(sync.message, error: sync.failedCount > 0);
      if (sync.authExpired) _showAuthExpiredPrompt();
    }
    await _reloadLocal();
  }
}

class TransactionEditor extends StatefulWidget {
  final List<Map<String, dynamic>> categories;
  final Map<String, dynamic>? existing;
  final Map<String, dynamic>? initial;
  final String source;

  const TransactionEditor(
      {super.key,
      required this.categories,
      this.existing,
      this.initial,
      required this.source});

  @override
  State<TransactionEditor> createState() => _TransactionEditorState();
}

class _TransactionEditorState extends State<TransactionEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _merchant;
  late final TextEditingController _description;
  late final TextEditingController _amount;
  late DateTime _date;
  late int _categoryId;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final value = widget.existing ?? widget.initial ?? {};
    _merchant =
        TextEditingController(text: value['merchant_name']?.toString() ?? '');
    _description =
        TextEditingController(text: value['description']?.toString() ?? '');
    _amount = TextEditingController(
        text: (value['total_rupiah'] ?? '').toString() == '0'
            ? ''
            : (value['total_rupiah'] ?? '').toString());
    final parsedDate =
        DateTime.tryParse(value['purchased_at']?.toString() ?? '') ??
            DateTime.now();
    final today = DateTime.now();
    _date = parsedDate.isAfter(DateTime(today.year, today.month, today.day))
        ? today
        : parsedDate;
    final categoryName = value['category_name']?.toString() ?? 'Lainnya';
    final matched =
        widget.categories.where((e) => e['name'] == categoryName).firstOrNull;
    final matchedId = matched == null ? '' : matched['id'].toString();
    final fallbackId = widget.categories.isEmpty
        ? '1'
        : widget.categories.first['id'].toString();
    _categoryId = int.tryParse(value['category_id']?.toString() ?? matchedId) ??
        int.tryParse(fallbackId) ??
        1;
  }

  @override
  void dispose() {
    _merchant.dispose();
    _description.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _suggestCategory() async {
    final localName = LocalClassifier.classify(
            _merchant.text, _description.text)['suggested_category']
        .toString();
    final localMatch =
        widget.categories.where((e) => e['name'] == localName).firstOrNull;
    if (localMatch != null) {
      setState(() => _categoryId = int.parse(localMatch['id'].toString()));
    }

    final online = await ApiService.classifyText(
      merchantName: _merchant.text.trim(),
      description: _description.text.trim(),
    );
    if (online['success'] == true && online['data'] is Map && mounted) {
      final remoteName =
          (online['data'] as Map)['suggested_category']?.toString();
      final remoteMatch =
          widget.categories.where((e) => e['name'] == remoteName).firstOrNull;
      if (remoteMatch != null) {
        setState(() => _categoryId = int.parse(remoteMatch['id'].toString()));
      }
    }
  }

  Future<void> _chooseDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    final amount = int.parse(_amount.text.replaceAll(RegExp(r'[^0-9]'), ''));
    final date =
        '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';
    if (!mounted) return;
    Navigator.pop(context, {
      'category_id': _categoryId,
      'merchant_name':
          _merchant.text.trim().isEmpty ? 'Transaksi' : _merchant.text.trim(),
      'description': _description.text.trim(),
      'purchased_at': date,
      'total_rupiah': amount,
      'source': widget.source,
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(20, 18, 20, bottom + 20),
      decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      child: SafeArea(
          top: false,
          child: SingleChildScrollView(
              child: Form(
            key: _formKey,
            child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                      child: Container(
                          width: 42,
                          height: 4,
                          decoration: BoxDecoration(
                              color: const Color(0xFFD9DCE5),
                              borderRadius: BorderRadius.circular(8)))),
                  const SizedBox(height: 18),
                  Text(
                      widget.existing == null
                          ? 'Tambah transaksi'
                          : 'Edit transaksi',
                      style: const TextStyle(
                          color: _ink,
                          fontWeight: FontWeight.w900,
                          fontSize: 20)),
                  const SizedBox(height: 16),
                  TextFormField(
                      controller: _merchant,
                      decoration: const InputDecoration(
                          labelText: 'Nama toko / merchant',
                          prefixIcon: Icon(Icons.storefront_outlined),
                          border: OutlineInputBorder()),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? 'Nama merchant wajib diisi.'
                          : null),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _description,
                    minLines: 5,
                    maxLines: 10,
                    maxLength: 5000,
                    keyboardType: TextInputType.multiline,
                    textAlignVertical: TextAlignVertical.top,
                    decoration: const InputDecoration(
                      labelText: 'Keterangan / rincian nota',
                      hintText:
                          'Periksa nama barang, jumlah, dan rincian transaksi yang terbaca dari nota.',
                      helperText:
                          'Teks ini dapat diperbaiki. Hasil OCR asli tetap disimpan sebagai data pemindaian.',
                      alignLabelWithHint: true,
                      prefixIcon: Icon(Icons.notes_rounded),
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.fromLTRB(14, 16, 14, 16),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                          onPressed: _suggestCategory,
                          icon: const Icon(Icons.auto_awesome, size: 17),
                          label: const Text('Saran kategori otomatis'))),
                  DropdownButtonFormField<int>(
                    initialValue: _categoryId,
                    decoration: const InputDecoration(
                        labelText: 'Kategori',
                        prefixIcon: Icon(Icons.category_outlined),
                        border: OutlineInputBorder()),
                    items: widget.categories
                        .map((e) => DropdownMenuItem<int>(
                            value: int.parse(e['id'].toString()),
                            child: Text(e['name'].toString())))
                        .toList(),
                    onChanged: (value) {
                      if (value != null) setState(() => _categoryId = value);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                      controller: _amount,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                          labelText: 'Total (Rupiah)',
                          prefixText: 'Rp ',
                          prefixIcon: Icon(Icons.payments_outlined),
                          border: OutlineInputBorder()),
                      validator: (v) {
                        final amount = int.tryParse(
                            (v ?? '').replaceAll(RegExp(r'[^0-9]'), ''));
                        return amount == null || amount <= 0
                            ? 'Masukkan nominal lebih dari nol.'
                            : null;
                      }),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                      onPressed: _chooseDate,
                      icon: const Icon(Icons.calendar_month_outlined),
                      label: Text(
                          'Tanggal: ${_date.day.toString().padLeft(2, '0')}/${_date.month.toString().padLeft(2, '0')}/${_date.year}')),
                  const SizedBox(height: 14),
                  SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                          onPressed: _busy ? null : _save,
                          icon: const Icon(Icons.save_rounded),
                          label: const Text('Simpan Transaksi'))),
                ]),
          ))),
    );
  }
}

class _ReviewPill extends StatelessWidget {
  final bool needsReview;
  const _ReviewPill({required this.needsReview});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color:
              needsReview ? const Color(0xFFFFF1E8) : const Color(0xFFE5F6EF),
          borderRadius: BorderRadius.circular(30),
        ),
        child: Text(
          needsReview ? 'Perlu diperiksa' : 'Terbaca',
          style: TextStyle(
            color:
                needsReview ? const Color(0xFFB75B2B) : const Color(0xFF21875E),
            fontSize: 10,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
}

class _ConnectionPill extends StatelessWidget {
  final bool online;
  final int pending;
  const _ConnectionPill({required this.online, required this.pending});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
            color: online ? const Color(0xFFE5F6EF) : const Color(0xFFFFF2DC),
            borderRadius: BorderRadius.circular(30)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(online ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
              size: 14,
              color:
                  online ? const Color(0xFF21875E) : const Color(0xFFB77821)),
          const SizedBox(width: 5),
          Text(
              online
                  ? (pending > 0 ? '$pending pending' : 'Online')
                  : 'Offline',
              style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  color: online
                      ? const Color(0xFF21875E)
                      : const Color(0xFFB77821))),
        ]),
      );
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String detail;
  const _EmptyState(
      {required this.icon, required this.title, required this.detail});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Center(
            child: Column(children: [
          Icon(icon, color: const Color(0xFFB6B9C7), size: 38),
          const SizedBox(height: 10),
          Text(title,
              style: const TextStyle(color: _ink, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text(detail,
              textAlign: TextAlign.center,
              style: const TextStyle(color: _muted, fontSize: 11.5)),
        ])),
      );
}

extension _HomeFirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
