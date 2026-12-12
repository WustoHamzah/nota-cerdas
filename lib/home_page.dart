import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  String _scanMessage = 'Ambil foto atau pilih gambar struk untuk mulai membaca nota.';
  bool _scanBusy = false;
  Map<String, dynamic>? _scanDraft;

  Color get bgColor => isDark ? const Color(0xFF121212) : const Color(0xFFF5F5F5);
  Color get surfaceColor => isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get inkColor => isDark ? Colors.white : const Color(0xFF222222);
  Color get mutedColor => isDark ? Colors.grey[400]! : const Color(0xFF888888);
  Color get borderColor => isDark ? Colors.grey[800]! : const Color(0xFFEEEEEE);
  bool get isDark => Theme.of(context).brightness == Brightness.dark;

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
        _message(syncResult.message, error: syncResult.failedCount > 0);
      } else if (!backendOnline) {
        _message('Backend belum dapat dijangkau. Data lokal tetap aman.', error: true);
      }
    }
  }

  Future<void> _showAuthExpiredPrompt() async {
    if (!mounted || _authPromptOpen) return;
    _authPromptOpen = true;
    final shouldLogin = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Sesi perlu diperbarui', style: TextStyle(color: inkColor, fontWeight: FontWeight.w800)),
        content: Text(
          'Token akun sudah kedaluwarsa. Transaksi lokal tetap tersimpan, tetapi sinkronisasi memerlukan login ulang.',
          style: TextStyle(color: mutedColor, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Tetap offline', style: TextStyle(color: mutedColor)),
          ),
          _GradientButton(
            label: 'Login ulang',
            onTap: () => Navigator.pop(ctx, true),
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
      .where((e) => (e['purchased_at'] ?? '').toString().startsWith(_currentMonth))
      .toList();

  int get _monthTotal => _thisMonthTransactions.fold<int>(
        0,
        (sum, item) => sum + (int.tryParse(item['total_rupiah']?.toString() ?? '') ?? 0),
      );

  void _message(String text, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text, style: const TextStyle(fontWeight: FontWeight.w600, color: Colors.white)),
        backgroundColor: error ? _kError : (isDark ? const Color(0xFF333333) : const Color(0xFF222222)),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        margin: const EdgeInsets.all(16),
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
    final v = name.toLowerCase();
    if (v.contains('makan')) return Icons.restaurant_rounded;
    if (v.contains('transport')) return Icons.directions_car_rounded;
    if (v.contains('belanja')) return Icons.shopping_bag_rounded;
    if (v.contains('kesehatan')) return Icons.medical_services_rounded;
    if (v.contains('tagihan')) return Icons.receipt_long_rounded;
    if (v.contains('hiburan')) return Icons.movie_rounded;
    if (v.contains('pendidikan')) return Icons.school_rounded;
    if (v.contains('rumah')) return Icons.home_work_rounded;
    return Icons.category_rounded;
  }

  Color _categoryColor(int index) {
    const colors = [
      Color(0xFFEE4D2D), Color(0xFFFF7339), Color(0xFFF59E0B),
      Color(0xFFEF4444), Color(0xFF10B981), Color(0xFF3B82F6),
      Color(0xFF8B5CF6), Color(0xFFEC4899), Color(0xFF64748B),
    ];
    return colors[index % colors.length];
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        backgroundColor: bgColor,
        body: const Center(child: CircularProgressIndicator(color: _kOrange, strokeWidth: 2)),
      );
    }

    final wide = MediaQuery.sizeOf(context).width >= 900;
    final pages = [_buildDashboard(), _buildScan(), _buildHistory(), _buildReports(), _buildProfile()];

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: _kOrange,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleSpacing: wide ? 28 : 18,
        title: Row(children: [
          Container(
            width: 36, height: 36,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
            child: const Icon(Icons.receipt_long_rounded, color: _kOrange, size: 20),
          ),
          const SizedBox(width: 12),
          const Text('Nota Cerdas', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 20)),
        ]),
        actions: [
          _ConnectionPill(online: _online, pending: _pendingCount),
          const SizedBox(width: 6),
          GestureDetector(
            onTap: _refreshing ? null : () => _refresh(),
            child: Container(
              width: 36, height: 36,
              margin: const EdgeInsets.only(right: 14),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(10)),
              child: _refreshing
                  ? const Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.sync_rounded, color: Colors.white, size: 20),
            ),
          ),
        ],
      ),
      body: wide
          ? Row(children: [
              const SizedBox(width: 8),
              NavigationRail(
                selectedIndex: _tab,
                onDestinationSelected: (v) => setState(() => _tab = v),
                labelType: NavigationRailLabelType.all,
                backgroundColor: Colors.transparent,
                indicatorColor: _kOrange.withValues(alpha: 0.1),
                selectedIconTheme: const IconThemeData(color: _kOrange),
                unselectedIconTheme: IconThemeData(color: mutedColor),
                selectedLabelTextStyle: const TextStyle(color: _kOrange, fontWeight: FontWeight.bold, fontSize: 11),
                unselectedLabelTextStyle: TextStyle(color: mutedColor, fontSize: 11),
                destinations: const [
                  NavigationRailDestination(icon: Icon(Icons.grid_view_rounded), label: Text('Beranda')),
                  NavigationRailDestination(icon: Icon(Icons.document_scanner_rounded), label: Text('Scan')),
                  NavigationRailDestination(icon: Icon(Icons.history_rounded), label: Text('Riwayat')),
                  NavigationRailDestination(icon: Icon(Icons.bar_chart_rounded), label: Text('Laporan')),
                  NavigationRailDestination(icon: Icon(Icons.person_outline_rounded), label: Text('Profil')),
                ],
              ),
              VerticalDivider(width: 1, color: borderColor),
              Expanded(child: _pageFrame(pages[_tab])),
            ])
          : _pageFrame(pages[_tab]),
      bottomNavigationBar: wide
          ? null
          : Container(
              decoration: BoxDecoration(color: surfaceColor, border: Border(top: BorderSide(color: borderColor))),
              child: NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: (v) => setState(() => _tab = v),
                backgroundColor: Colors.transparent,
                elevation: 0,
                indicatorColor: Colors.transparent,
                labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
                destinations: [
                  _navDest(Icons.grid_view_rounded, Icons.grid_view_rounded, 'Beranda'),
                  _navDest(Icons.document_scanner_rounded, Icons.document_scanner_rounded, 'Scan'),
                  _navDest(Icons.history_rounded, Icons.history_rounded, 'Riwayat'),
                  _navDest(Icons.bar_chart_rounded, Icons.bar_chart_rounded, 'Laporan'),
                  _navDest(Icons.person_outline_rounded, Icons.person_rounded, 'Profil'),
                ],
              ),
            ),
      floatingActionButton: (_tab == 0 || _tab == 2) ? _GradientFab(onTap: () => _openEditor()) : null,
    );
  }

  NavigationDestination _navDest(IconData icon, IconData selectedIcon, String label) {
    return NavigationDestination(
      icon: Icon(icon, color: mutedColor),
      selectedIcon: Icon(selectedIcon, color: _kOrange),
      label: label,
    );
  }

  Widget _pageFrame(Widget child) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1320),
          child: Padding(
            padding: EdgeInsets.fromLTRB(MediaQuery.sizeOf(context).width >= 900 ? 30 : 16, 14, MediaQuery.sizeOf(context).width >= 900 ? 30 : 16, 22),
            child: child,
          ),
        ),
      );

  Widget _sectionTitle(String title, {String? subtitle, Widget? trailing}) => Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: inkColor)),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(subtitle, style: TextStyle(color: mutedColor, fontSize: 13, fontWeight: FontWeight.w400)),
                ],
              ],
            ),
          ),
          ?trailing,
        ],
      );

  Widget _panel({required Widget child}) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 10, offset: const Offset(0, 4))],
        ),
        child: child,
      );

  // ─────────────────────────────────────────────────────────
  // DASHBOARD & STATS
  // ─────────────────────────────────────────────────────────
  Widget _buildDashboard() {
    final recent = [..._thisMonthTransactions]
      ..sort((a, b) => (b['purchased_at'] ?? '').toString().compareTo((a['purchased_at'] ?? '').toString()));

    return ListView(
      children: [
        _sectionTitle('Halo, $_name 👋', subtitle: 'Ringkasan pengeluaran bulan ini.'),
        const SizedBox(height: 16),

        LayoutBuilder(builder: (context, constraints) {
          final compact = constraints.maxWidth < 650;
          if (compact) {
            return Column(children: [_heroTotalCard(), const SizedBox(height: 12), _buildCompactStatsRow()]);
          }
          return Row(children: [
            Expanded(flex: 2, child: _heroTotalCard()),
            const SizedBox(width: 12),
            Expanded(child: _statCard('Transaksi bulan ini', '${_thisMonthTransactions.length}', Icons.receipt_rounded, _kOrange)),
            const SizedBox(width: 12),
            Expanded(child: _statCard('Menunggu sinkron', '$_pendingCount', Icons.cloud_upload_outlined, _kWarning)),
          ]);
        }),
        const SizedBox(height: 20),

        _panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _sectionTitle('Aktivitas terbaru', subtitle: 'Transaksi terakhir yang tercatat'),
            const SizedBox(height: 12),
            if (recent.isEmpty)
              const _EmptyState(icon: Icons.receipt_long_outlined, title: 'Belum ada nota', detail: 'Mulai dengan menambahkan transaksi pertama.')
            else
              ...recent.take(10).map(_transactionTile),
            if (recent.isNotEmpty)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => setState(() => _tab = 2),
                  child: const Text('Lihat semua', style: TextStyle(fontWeight: FontWeight.bold, color: _kOrange)),
                ),
              ),
          ]),
        ),
        const SizedBox(height: 16),

        _panel(
          child: Row(children: [
            Container(
              width: 40, height: 40,
              decoration: BoxDecoration(color: _kOrange.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.lightbulb_outline_rounded, color: _kOrange, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Catat pengeluaran secara konsisten', style: TextStyle(color: inkColor, fontWeight: FontWeight.w700, fontSize: 14)),
                const SizedBox(height: 4),
                Text(
                  _online ? 'Data tersimpan di perangkat dan dapat disinkronkan ke akun.' : 'Kamu sedang offline. Nota tetap dapat dibuat dan akan disinkronkan saat server tersedia.',
                  style: TextStyle(color: mutedColor, fontSize: 12, height: 1.4),
                ),
              ]),
            ),
          ]),
        ),
      ],
    );
  }

  Widget _heroTotalCard() => Container(
        constraints: const BoxConstraints(minHeight: 140),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          gradient: _kBtnGradient,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: _kOrange.withValues(alpha: 0.25), blurRadius: 16, offset: const Offset(0, 8))],
        ),
        child: Stack(children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.account_balance_wallet_outlined, color: Colors.white70, size: 16),
              const SizedBox(width: 8),
              const Text('Total pengeluaran bulan ini', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w500, fontSize: 12)),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(20)),
                child: const Text('Bulan Ini', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
              ),
            ]),
            const SizedBox(height: 12),
            Text(_rupiah(_monthTotal), style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text('$_currentMonth • ${_thisMonthTransactions.length} transaksi', style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ]),
        ]),
      );

  Widget _buildCompactStatsRow() {
    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: borderColor),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 10, offset: const Offset(0, 4))],
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Expanded(child: _compactStatItem('${_thisMonthTransactions.length}', 'Transaksi bulan ini', Icons.receipt_rounded, _kOrange)),
            VerticalDivider(width: 1, color: borderColor, indent: 16, endIndent: 16),
            Expanded(child: _compactStatItem('$_pendingCount', 'Menunggu sinkron', Icons.cloud_upload_outlined, _kWarning)),
          ],
        ),
      ),
    );
  }

  Widget _compactStatItem(String value, String label, IconData icon, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: color.withValues(alpha: 0.1), shape: BoxShape.circle), child: Icon(icon, color: color, size: 22)),
          const SizedBox(height: 10),
          Text(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: inkColor)),
          const SizedBox(height: 2),
          Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, color: mutedColor, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  Widget _statCard(String title, String value, IconData icon, Color color) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 10, offset: const Offset(0, 4))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: color.withValues(alpha: 0.1), shape: BoxShape.circle), child: Icon(icon, color: color, size: 16)),
                const SizedBox(width: 8),
                Expanded(child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: mutedColor, fontWeight: FontWeight.w600, height: 1.2))),
              ],
            ),
            const SizedBox(height: 12),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: inkColor))),
          ],
        ),
      );

  // 🔥 KARTU LAPORAN BARU (LEBIH RAPI & TINGGI SAMA RATA)
  Widget _reportStatCard(String title, String value, IconData icon, Color color) => Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 8, offset: const Offset(0, 3))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.max,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.1), shape: BoxShape.circle),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(height: 12),
            Text(title, textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: mutedColor, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: inkColor)),
            ),
          ],
        ),
      );

  // ─────────────────────────────────────────────────────────
  // TRANSACTION TILE
  // ─────────────────────────────────────────────────────────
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
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openTransactionDetail(item),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Row(children: [
            Container(
              width: 44, height: 44,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
              child: Icon(_categoryIcon(category), color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text((item['merchant_name'] ?? 'Transaksi').toString(), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: inkColor, fontWeight: FontWeight.w700, fontSize: 14)),
                const SizedBox(height: 2),
                Text('$category • ${_dateLabel(item['purchased_at'])}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: mutedColor, fontSize: 11.5)),
                if (pending) ...[
                  const SizedBox(height: 4),
                  Row(children: [
                    Icon(failed ? Icons.error_outline : Icons.sync, size: 11, color: failed ? _kError : _kWarning),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(failed ? 'Perlu diperbaiki' : 'Menunggu sinkronisasi', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: failed ? _kError : _kWarning, fontSize: 10, fontWeight: FontWeight.w600)),
                    ),
                  ]),
                ],
              ]),
            ),
            const SizedBox(width: 8),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(_rupiah(item['total_rupiah']), style: TextStyle(color: inkColor, fontWeight: FontWeight.w800, fontSize: 14)),
              const SizedBox(height: 2),
              const Text('Detail', style: TextStyle(color: _kOrange, fontSize: 10.5, fontWeight: FontWeight.bold)),
            ]),
          ]),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────
  // HISTORY
  // ─────────────────────────────────────────────────────────
  Widget _buildHistory() {
    final search = _historySearchCtrl.text.trim().toLowerCase();
    final filtered = _transactions.where((item) {
      final categoryMatches = _historyFilter == 'Semua' || item['category_name'] == _historyFilter;
      final searchText = '${item['merchant_name'] ?? ''} ${item['description'] ?? ''} ${item['category_name'] ?? ''}'.toLowerCase();
      final searchMatches = search.isEmpty || searchText.contains(search);
      final parsedDate = DateTime.tryParse(item['purchased_at']?.toString() ?? '');
      final rangeMatches = _historyRange == null ||
          (parsedDate != null &&
              !parsedDate.isBefore(DateTime(_historyRange!.start.year, _historyRange!.start.month, _historyRange!.start.day)) &&
              !parsedDate.isAfter(DateTime(_historyRange!.end.year, _historyRange!.end.month, _historyRange!.end.day, 23, 59, 59)));
      return categoryMatches && searchMatches && rangeMatches;
    }).toList()
      ..sort((a, b) => (b['purchased_at'] ?? '').toString().compareTo((a['purchased_at'] ?? '').toString()));

    final filteredTotal = filtered.fold<int>(0, (sum, item) => sum + (int.tryParse(item['total_rupiah']?.toString() ?? '') ?? 0));

    return SingleChildScrollView(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _sectionTitle('Riwayat transaksi', subtitle: 'Pilih transaksi untuk melihat rincian, memperbaiki, atau menghapus.'),
        const SizedBox(height: 16),

        TextField(
          controller: _historySearchCtrl,
          onChanged: (_) => setState(() {}),
          style: TextStyle(color: inkColor, fontSize: 14),
          decoration: _fieldDecoration(
            hint: 'Cari nama toko, keterangan, atau kategori',
            icon: Icons.search_rounded,
            suffix: _historySearchCtrl.text.isEmpty ? null : IconButton(
              onPressed: () { _historySearchCtrl.clear(); setState(() {}); },
              icon: Icon(Icons.close_rounded, color: mutedColor, size: 18),
            ),
          ),
        ),
        const SizedBox(height: 12),

        Wrap(spacing: 8, runSpacing: 8, children: [
          _outlineChipButton(
            icon: Icons.date_range_rounded,
            label: _historyRange == null ? 'Rentang tanggal' : '${_dateLabel(_historyRange!.start.toIso8601String())} – ${_dateLabel(_historyRange!.end.toIso8601String())}',
            onTap: _chooseHistoryRange,
          ),
          if (_historyRange != null)
            _textChipButton(icon: Icons.close_rounded, label: 'Hapus tanggal', color: _kError, onTap: () => setState(() => _historyRange = null)),
        ]),
        const SizedBox(height: 12),

        SizedBox(
          height: 38,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [_filterChip('Semua'), ..._categories.map((e) => _filterChip(e['name'].toString()))],
          ),
        ),
        const SizedBox(height: 14),

        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(color: _kOrange.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(12), border: Border.all(color: _kOrange.withValues(alpha: 0.2))),
          child: Row(children: [
            const Icon(Icons.receipt_long_outlined, color: _kOrange, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text('${filtered.length} transaksi ditemukan', style: TextStyle(color: inkColor, fontWeight: FontWeight.w700, fontSize: 13))),
            Text(_rupiah(filteredTotal), style: TextStyle(color: inkColor, fontWeight: FontWeight.w800, fontSize: 14)),
          ]),
        ),
        const SizedBox(height: 14),

        _panel(
          child: filtered.isEmpty
              ? const _EmptyState(icon: Icons.history_rounded, title: 'Tidak ada transaksi yang cocok', detail: 'Ubah kata pencarian atau filter untuk melihat yang lain.')
              : ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: filtered.length,
                  separatorBuilder: (_, _) => Divider(height: 1, color: borderColor),
                  itemBuilder: (_, index) {
                    final item = filtered[index];
                    return Row(children: [
                      Expanded(child: _transactionTile(item)),
                      if (MediaQuery.sizeOf(context).width >= 640) ...[
                        _iconBtn(Icons.visibility_outlined, _kOrange, () => _openTransactionDetail(item)),
                        _iconBtn(Icons.edit_outlined, mutedColor, () => _openEditor(existing: item)),
                        _iconBtn(Icons.delete_outline_rounded, _kError, () => _deleteTransaction(item)),
                      ] else
                        PopupMenuButton<String>(
                          icon: Icon(Icons.more_vert_rounded, color: mutedColor, size: 20),
                          onSelected: (action) {
                            if (action == 'detail') {
                              _openTransactionDetail(item);
                            } else if (action == 'edit') {
                              _openEditor(existing: item);
                            } else if (action == 'delete') {
                              _deleteTransaction(item);
                            }
                          },
                          itemBuilder: (_) => const [
                            PopupMenuItem(value: 'detail', child: Text('Lihat detail')),
                            PopupMenuItem(value: 'edit', child: Text('Edit')),
                            PopupMenuItem(value: 'delete', child: Text('Hapus', style: TextStyle(color: _kError))),
                          ],
                        ),
                    ]);
                  },
                ),
        ),
        const SizedBox(height: 40),
      ]),
    );
  }

  Widget _iconBtn(IconData icon, Color color, VoidCallback onTap) => IconButton(
        icon: Icon(icon, color: color, size: 20),
        onPressed: onTap,
        visualDensity: VisualDensity.compact,
      );

  Future<void> _chooseHistoryRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _historyRange,
      builder: (context, child) => Theme(data: isDark ? ThemeData.dark() : ThemeData.light(), child: child!),
    );
    if (picked != null && mounted) setState(() => _historyRange = picked);
  }

  Widget _filterChip(String label) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: _historyFilter == label ? Colors.white : mutedColor)),
          selected: _historyFilter == label,
          onSelected: (_) => setState(() => _historyFilter = label),
          selectedColor: _kOrange,
          backgroundColor: surfaceColor,
          side: BorderSide(color: _historyFilter == label ? _kOrange : borderColor, width: 1),
          showCheckmark: false,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      );

  // ─────────────────────────────────────────────────────────
  // SCAN (DENGAN UI OCR YANG LEBIH RAPI & FILTER BUG)
  // ─────────────────────────────────────────────────────────
  Widget _buildScan() => ListView(children: [
        _sectionTitle('Scan nota', subtitle: 'Pindai struk dengan kamera atau pilih gambar/PDF.'),
        const SizedBox(height: 18),
        _panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              width: double.infinity, height: 220,
              decoration: BoxDecoration(
                color: isDark ? Colors.white.withValues(alpha: 0.03) : const Color(0xFFF9F9F9),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _scanBytes != null ? _kOrange.withValues(alpha: 0.5) : borderColor, width: _scanBytes != null ? 2 : 1),
              ),
              child: _scanBytes == null
                  ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: _kOrange.withValues(alpha: 0.1), shape: BoxShape.circle), child: const Icon(Icons.document_scanner_outlined, color: _kOrange, size: 40)),
                      const SizedBox(height: 16),
                      Text('Belum ada gambar nota', style: TextStyle(color: inkColor, fontWeight: FontWeight.w700, fontSize: 15)),
                      const SizedBox(height: 6),
                      Text('JPG, PNG, WEBP, atau PDF satu halaman', style: TextStyle(color: mutedColor, fontSize: 12.5)),
                    ])
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(_scanBytes!, fit: BoxFit.cover, width: double.infinity, errorBuilder: (_, _, _) => Center(child: Text('Pratinjau tidak dapat dibuka.', style: TextStyle(color: inkColor)))),
                    ),
            ),
            const SizedBox(height: 18),

            Wrap(spacing: 10, runSpacing: 10, children: [
              if (_supportsCamera)
                _GradientButton(label: kIsWeb ? 'Buka Kamera' : 'Ambil Foto', icon: Icons.camera_alt_outlined, onTap: _scanBusy ? null : () => _pickScanImage(camera: true)),
              _outlineChipButton(icon: Icons.photo_library_outlined, label: 'Pilih Gambar / PDF', onTap: _scanBusy ? null : () => _pickScanImage(camera: false)),
              if (_scanBytes != null && !_scanBusy)
                _textChipButton(
                  icon: Icons.delete_outline_rounded,
                  label: 'Hapus gambar',
                  color: _kError,
                  onTap: () => setState(() {
                    _scanBytes = null;
                    _scanDraft = null;
                    _scanMessage = 'Ambil foto atau pilih gambar struk untuk mulai membaca nota.';
                  }),
                ),
            ]),

            if (_scanMessage.isNotEmpty) ...[
              const SizedBox(height: 14),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (_scanBusy) ...[
                  const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: _kOrange)),
                  const SizedBox(width: 10),
                ],
                Expanded(child: Text(_scanMessage, style: TextStyle(color: mutedColor, fontSize: 13, height: 1.5))),
                if (!_scanBusy && _scanBytes != null && _scanDraft == null)
                  TextButton.icon(
                    onPressed: () => _processSelectedImage(_scanBytes!, fileName: 'retry.jpg', fileType: 'image'),
                    icon: const Icon(Icons.refresh, size: 16, color: _kOrange),
                    label: const Text('Coba Lagi', style: TextStyle(color: _kOrange, fontSize: 12)),
                  ),
              ]),
            ],

            if (_scanDraft != null) ...[
              const SizedBox(height: 24),
              _buildOcrResultCard(),
            ],
          ]),
        ),
        const SizedBox(height: 14),
        _panel(
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.offline_bolt_outlined, color: _kOrange, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Deteksi layout struk memakai YOLO (backend), klasifikasi kategori memakai Naive Bayes + aturan merchant. Pada mobile, OCR berjalan offline via ML Kit. Pada browser, OCR memerlukan backend aktif.',
                style: TextStyle(color: mutedColor, fontSize: 12.5, height: 1.6),
              ),
            ),
          ]),
        ),
      ]);

  Widget _buildOcrResultCard() {
    final draft = _scanDraft!;
    final needsReview = draft['needs_review'] == true;
    final isMerchantEmpty = draft['merchant_name']?.toString().trim().isEmpty ?? true;
    final isDateEmpty = draft['purchased_at']?.toString().trim().isEmpty ?? true;

    final total = int.tryParse(draft['total_rupiah']?.toString() ?? '') ?? 0;
    final isTotalEmpty = total <= 0;

    final classifierMode = draft['classifier_mode']?.toString() ?? 'naive_bayes';
    final detectorMode = draft['detector_mode']?.toString() ?? 'yolo_ocr_full';
    
    // 🔥 Bersihkan teks OCR dari baris yang hanya berisi "Rp" atau "X1", dll.
    final rawOcrText = _cleanOcrDisplay(draft['raw_ocr_text']?.toString() ?? '');

    return Container(
      decoration: BoxDecoration(color: isDark ? Colors.white.withValues(alpha: 0.03) : const Color(0xFFF9F9F9), borderRadius: BorderRadius.circular(12), border: Border.all(color: borderColor)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: needsReview ? _kError.withValues(alpha: 0.1) : _kSuccess.withValues(alpha: 0.1), shape: BoxShape.circle), child: Icon(needsReview ? Icons.auto_fix_high_rounded : Icons.check_circle_rounded, color: needsReview ? _kError : _kSuccess, size: 20)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(alignment: WrapAlignment.spaceBetween, crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
                  Text('Hasil Pembacaan AI', style: TextStyle(color: inkColor, fontWeight: FontWeight.w800, fontSize: 16)),
                  _ReviewPill(needsReview: needsReview),
                ]),
                const SizedBox(height: 4),
                Text(needsReview ? 'Beberapa data perlu dilengkapi.' : 'Semua data berhasil terbaca.', style: TextStyle(color: mutedColor, fontSize: 12.5)),
              ]),
            ),
          ]),
        ),

        Divider(height: 1, color: borderColor),

        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            _ocrInfoRow(Icons.storefront_rounded, 'Merchant', isMerchantEmpty ? 'Belum terbaca' : draft['merchant_name'].toString(), isError: isMerchantEmpty),
            const SizedBox(height: 12),
            _ocrInfoRow(Icons.calendar_month_rounded, 'Tanggal', isDateEmpty ? 'Belum terbaca' : _dateLabel(draft['purchased_at']), isError: isDateEmpty),
            const SizedBox(height: 12),
            _ocrInfoRow(Icons.payments_rounded, 'Total', isTotalEmpty ? 'Belum terbaca' : _rupiah(total), isError: isTotalEmpty),
            const SizedBox(height: 12),
            _ocrInfoRow(Icons.category_rounded, 'Kategori', draft['suggested_category']?.toString() ?? 'Lainnya', isError: false),
            const SizedBox(height: 12),
            _ocrInfoRow(Icons.smart_toy_outlined, 'Mode AI', 'Klasifikasi: $classifierMode • Detektor: $detectorMode', isError: false),
            const SizedBox(height: 12),
            _ocrInfoRow(Icons.center_focus_strong_rounded, 'Akurasi OCR', '${draft['ocr_confidence'] ?? 0}%', isError: false),
          ]),
        ),

        if (rawOcrText.isNotEmpty) ...[
          Divider(height: 1, color: borderColor),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent, splashColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              iconColor: _kOrange,
              collapsedIconColor: mutedColor,
              title: Row(
                children: [
                  const Icon(Icons.text_snippet_rounded, size: 18, color: _kOrange),
                  const SizedBox(width: 8),
                  const Text('Validasi Teks OCR', style: TextStyle(color: _kOrange, fontWeight: FontWeight.w700, fontSize: 13)),
                  const Spacer(),
                  Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), decoration: BoxDecoration(color: _kOrange.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)), child: Text('${rawOcrText.length} Karakter', style: const TextStyle(fontSize: 10, color: _kOrange, fontWeight: FontWeight.bold))),
                ],
              ),
              children: [
                Stack(
                  children: [
                    Container(
                      width: double.infinity,
                      constraints: const BoxConstraints(maxHeight: 250),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(color: isDark ? const Color(0xFF0D1117) : const Color(0xFFF1F5F9), borderRadius: BorderRadius.circular(12), border: Border.all(color: isDark ? Colors.grey[800]! : Colors.grey[300]!)),
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        child: SelectableText(
                          rawOcrText,
                          style: TextStyle(color: isDark ? Colors.grey[300] : const Color(0xFF334155), fontSize: 12, height: 1.6, fontFamily: 'monospace', letterSpacing: 0.2),
                        ),
                      ),
                    ),
                    Positioned(
                      top: 8, right: 8,
                      child: IconButton(
                        tooltip: 'Salin Teks',
                        icon: const Icon(Icons.copy_rounded, size: 18, color: _kOrange),
                        style: IconButton.styleFrom(backgroundColor: isDark ? const Color(0xFF1E1E1E) : Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)), side: BorderSide(color: borderColor)),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: rawOcrText));
                          _message('Teks OCR berhasil disalin!');
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],

        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
          child: SizedBox(width: double.infinity, child: _GradientButton(label: 'Validasi & Simpan Nota', icon: Icons.edit_note_rounded, onTap: _scanBusy ? null : _saveScanDraft, height: 48)),
        ),
      ]),
    );
  }

  Widget _ocrInfoRow(IconData icon, String label, String value, {bool isError = false}) =>
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: isError ? _kError.withValues(alpha: 0.1) : _kOrange.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)), child: Icon(icon, color: isError ? _kError : _kOrange, size: 16)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: TextStyle(color: mutedColor, fontSize: 11, fontWeight: FontWeight.w500)),
            const SizedBox(height: 2),
            Text(value, style: TextStyle(color: isError ? _kError : inkColor, fontSize: 13.5, fontWeight: FontWeight.w700)),
          ]),
        ),
      ]);

  // ─────────────────────────────────────────────────────────
  // REPORTS
  // ─────────────────────────────────────────────────────────
  Widget _buildReports() {
    final transactions = _reportTransactions;
    final totals = <String, int>{};
    final counts = <String, int>{};
    for (final item in transactions) {
      final cat = item['category_name']?.toString() ?? 'Lainnya';
      totals[cat] = (totals[cat] ?? 0) + (int.tryParse(item['total_rupiah']?.toString() ?? '') ?? 0);
      counts[cat] = (counts[cat] ?? 0) + 1;
    }
    final entries = totals.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final total = transactions.fold<int>(0, (sum, item) => sum + (int.tryParse(item['total_rupiah']?.toString() ?? '') ?? 0));
    final average = transactions.isEmpty ? 0 : (total / transactions.length).round();
    final highest = transactions.isEmpty ? null : transactions.reduce((a, b) {
            final amtA = int.tryParse(a['total_rupiah']?.toString() ?? '') ?? 0;
            final amtB = int.tryParse(b['total_rupiah']?.toString() ?? '') ?? 0;
            return amtA >= amtB ? a : b;
          });

    final nbCount = transactions.where((e) => e['classifier_mode'] == 'naive_bayes').length;
    final ruleCount = transactions.length - nbCount;
    final yoloCount = transactions.where((e) => e['detector_mode']?.toString().contains('yolo') == true).length;
    final fullImgCount = transactions.length - yoloCount;

    return ListView(children: [
      _sectionTitle('Laporan pengeluaran', subtitle: 'Analisis transaksi untuk periode $_reportRangeLabel.'),
      const SizedBox(height: 16),

      Wrap(spacing: 10, runSpacing: 10, children: [
        _outlineChipButton(icon: Icons.date_range_rounded, label: _reportRange == null ? 'Pilih periode' : 'Periode: $_reportRangeLabel', onTap: _chooseReportRange),
        if (_reportRange != null)
          _textChipButton(icon: Icons.clear_all_rounded, label: 'Semua tanggal', color: _kError, onTap: () => setState(() => _reportRange = null)),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 10, runSpacing: 10, children: [
        _GradientButton(label: 'Download PDF', icon: Icons.picture_as_pdf_outlined, onTap: _reportExportBusy ? null : () => _exportReport(asPdf: true), loading: _reportExportBusy),
        _outlineChipButton(icon: Icons.table_view_outlined, label: 'Download Excel', onTap: _reportExportBusy ? null : () => _exportReport(asPdf: false)),
      ]),
      const SizedBox(height: 18),

      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(gradient: _kBtnGradient, borderRadius: BorderRadius.circular(16), boxShadow: [BoxShadow(color: _kOrange.withValues(alpha: 0.25), blurRadius: 12, offset: const Offset(0, 6))]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.account_balance_wallet_outlined, color: Colors.white70, size: 18),
            const SizedBox(width: 8),
            const Text('Total pengeluaran pada periode ini', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w500, fontSize: 12)),
            if (_pendingCount > 0) ...[
              const Spacer(),
              Container(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3), decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(10)), child: Text('$_pendingCount pending', style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)))
            ]
          ]),
          const SizedBox(height: 12),
          Text(_rupiah(total), style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('${transactions.length} transaksi • $_reportRangeLabel', style: const TextStyle(color: Colors.white70, fontSize: 12)),
        ]),
      ),
      const SizedBox(height: 12),

      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: _reportStatCard('Total Transaksi', '${transactions.length}', Icons.receipt_long_outlined, _kOrange)),
            const SizedBox(width: 10),
            Expanded(child: _reportStatCard('Rata-rata', _rupiah(average), Icons.calculate_outlined, const Color(0xFF8B5CF6))),
            const SizedBox(width: 10),
            Expanded(child: _reportStatCard('Terbesar', _rupiah(highest?['total_rupiah'] ?? 0), Icons.trending_up_rounded, _kWarning)),
          ],
        ),
      ),
      const SizedBox(height: 12),

      _buildTrendChartPanel(),
      const SizedBox(height: 12),

      _panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sectionTitle('Ringkasan AI', subtitle: 'Identifikasi 2 metode (Naive Bayes & YOLO)'),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: _aiStat('Klasifikasi Kategori', 'Naive Bayes: $nbCount\nAturan Merchant: $ruleCount', Icons.psychology_alt_outlined, _kOrange)),
            const SizedBox(width: 12),
            Expanded(child: _aiStat('Deteksi Layout Struk', 'YOLO: $yoloCount\nFull Image: $fullImgCount', Icons.center_focus_weak_rounded, const Color(0xFF3B82F6))),
          ]),
        ]),
      ),
      const SizedBox(height: 12),

      _panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sectionTitle('Rincian kategori'),
          const SizedBox(height: 16),
          if (entries.isEmpty)
            const _EmptyState(icon: Icons.pie_chart_outline_rounded, title: 'Belum ada data laporan', detail: 'Simpan transaksi untuk membentuk ringkasan pengeluaran.')
          else
            ...entries.asMap().entries.map((e) {
              final index = e.key;
              final item = e.value;
              final percent = total == 0 ? 0.0 : item.value / total;
              final count = counts[item.key] ?? 0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(children: [
                  Row(children: [
                    Container(width: 36, height: 36, decoration: BoxDecoration(color: _categoryColor(index).withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)), child: Icon(_categoryIcon(item.key), color: _categoryColor(index), size: 18)),
                    const SizedBox(width: 12),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(item.key, style: TextStyle(color: inkColor, fontWeight: FontWeight.w700, fontSize: 13)),
                      const SizedBox(height: 2),
                      Text('$count transaksi', style: TextStyle(color: mutedColor, fontSize: 11)),
                    ])),
                    Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(_rupiah(item.value), style: TextStyle(color: inkColor, fontWeight: FontWeight.w800, fontSize: 13)),
                      const SizedBox(height: 2),
                      Text('${(percent * 100).toStringAsFixed(1)}%', style: TextStyle(color: mutedColor, fontSize: 11)),
                    ]),
                  ]),
                  const SizedBox(height: 10),
                  ClipRRect(borderRadius: BorderRadius.circular(10), child: LinearProgressIndicator(value: percent, minHeight: 6, backgroundColor: borderColor, color: _categoryColor(index))),
                ]),
              );
            }),
        ]),
      ),
      const SizedBox(height: 14),
    ]);
  }

  Widget _aiStat(String title, String value, IconData icon, Color color) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.05), borderRadius: BorderRadius.circular(12), border: Border.all(color: color.withValues(alpha: 0.15))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(height: 10),
          Text(title, style: TextStyle(color: inkColor, fontWeight: FontWeight.w700, fontSize: 12)),
          const SizedBox(height: 4),
          Text(value, style: TextStyle(color: mutedColor, fontSize: 11, height: 1.5)),
        ]),
      );

  Widget _buildTrendChartPanel() {
    final transactions = _reportTransactions;
    if (transactions.isEmpty) {
      return _panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _sectionTitle('Tren pengeluaran', subtitle: 'Grafik naik-turun pengeluaran pada periode ini.'),
          const SizedBox(height: 18),
          const _EmptyState(icon: Icons.show_chart_rounded, title: 'Belum ada data tren', detail: 'Simpan transaksi untuk melihat grafik naik-turun pengeluaran.'),
        ]),
      );
    }

    final range = _reportRange;
    final dates = transactions.map((e) => DateTime.tryParse(e['purchased_at']?.toString() ?? '')).whereType<DateTime>().toList();
    final start = range?.start ?? dates.reduce((a, b) => a.isBefore(b) ? a : b);
    final end = range?.end ?? dates.reduce((a, b) => a.isAfter(b) ? a : b);

    final totalDays = end.difference(start).inDays + 1;
    if (totalDays <= 0) return const SizedBox.shrink();

    final dailyMap = <String, int>{};
    for (final t in transactions) {
      final d = DateTime.tryParse(t['purchased_at']?.toString() ?? '');
      if (d == null) continue;
      final key = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      dailyMap[key] = (dailyMap[key] ?? 0) + (int.tryParse(t['total_rupiah']?.toString() ?? '') ?? 0);
    }

    final points = <int>[];
    final labels = <DateTime>[];
    for (var i = 0; i < totalDays; i++) {
      final d = DateTime(start.year, start.month, start.day).add(Duration(days: i));
      final key = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      points.add(dailyMap[key] ?? 0);
      labels.add(d);
    }

    final maxVal = points.fold<int>(0, (m, v) => v > m ? v : m);
    final avgVal = totalDays == 0 ? 0 : (points.reduce((a, b) => a + b) / totalDays).round();

    return _panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _sectionTitle('Tren pengeluaran', subtitle: 'Grafik naik-turun pengeluaran harian pada periode ini.'),
        const SizedBox(height: 18),
        SizedBox(height: 220, child: CustomPaint(size: Size.infinite, painter: _TrendChartPainter(values: points, dates: labels, lineColor: _kOrange, gridColor: borderColor, labelColor: mutedColor, dotFillColor: surfaceColor))),
        const SizedBox(height: 12),
        Wrap(spacing: 16, runSpacing: 6, children: [
          _miniLegend(Icons.trending_up_rounded, 'Tertinggi', _rupiah(maxVal), _kWarning),
          _miniLegend(Icons.timeline_rounded, 'Rata-rata/hari', _rupiah(avgVal), const Color(0xFF3B82F6)),
          _miniLegend(Icons.calendar_today_rounded, 'Durasi', '$totalDays hari', _kSuccess),
        ]),
      ]),
    );
  }

  Widget _miniLegend(IconData icon, String label, String value, Color color) => Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text('$label: ', style: TextStyle(color: mutedColor, fontSize: 11)),
        Text(value, style: TextStyle(color: inkColor, fontSize: 11.5, fontWeight: FontWeight.w700)),
      ]);

  // ─────────────────────────────────────────────────────────
  // PROFILE
  // ─────────────────────────────────────────────────────────
  Widget _buildProfile() => ListView(children: [
        _sectionTitle('Profil akun', subtitle: 'Pengaturan akun dan status penyimpanan Nota Cerdas.'),
        const SizedBox(height: 18),

        _panel(
          child: Row(children: [
            Container(width: 60, height: 60, decoration: BoxDecoration(color: _kOrange.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(16)), child: const Icon(Icons.person_rounded, color: _kOrange, size: 30)),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_name, style: TextStyle(color: inkColor, fontWeight: FontWeight.w800, fontSize: 18)),
                const SizedBox(height: 4),
                Text(_email, style: TextStyle(color: mutedColor, fontSize: 13)),
              ]),
            ),
            const Icon(Icons.verified_user_rounded, color: _kSuccess, size: 24),
          ]),
        ),
        const SizedBox(height: 14),

        _panel(
          child: Column(children: [
            _profileRow(Icons.cloud_outlined, 'Status server', _online ? 'Terhubung' : 'Offline', _online ? _kSuccess : _kWarning),
            Divider(height: 24, color: borderColor),
            _profileRow(Icons.phone_android_rounded, 'Penyimpanan lokal', 'Aktif', _kSuccess),
            Divider(height: 24, color: borderColor),
            _profileRow(Icons.sync_rounded, 'Perubahan tertunda', '$_pendingCount data', _pendingCount == 0 ? _kSuccess : _kWarning),
            Divider(height: 24, color: borderColor),
            _profileRow(Icons.error_outline_rounded, 'Perlu diperbaiki', '${_transactions.where((e) => e['sync_status'] == 'failed').length} data', _transactions.any((e) => e['sync_status'] == 'failed') ? _kError : _kSuccess),
            Divider(height: 24, color: borderColor),
            _profileRow(Icons.storage_rounded, 'Transaksi tersimpan', '${_transactions.length} nota', _kOrange),
          ]),
        ),
        const SizedBox(height: 14),

        _GradientButton(label: 'Sinkronkan Sekarang', icon: Icons.sync_rounded, onTap: _refreshing ? null : () => _refresh(), fullWidth: true, height: 48),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(side: const BorderSide(color: _kError, width: 1), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            onPressed: _logout,
            icon: const Icon(Icons.logout_rounded, color: _kError, size: 18),
            label: const Text('Keluar dari Akun', style: TextStyle(color: _kError, fontWeight: FontWeight.w700, fontSize: 14)),
          ),
        ),
        const SizedBox(height: 20),
        Center(child: Text('Nota Cerdas • Versi 1.7.0', style: TextStyle(color: mutedColor, fontSize: 12))),
      ]);

  Widget _profileRow(IconData icon, String title, String value, Color color) => Row(children: [
        Container(padding: const EdgeInsets.all(6), decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(8)), child: Icon(icon, color: color, size: 16)),
        const SizedBox(width: 12),
        Expanded(child: Text(title, style: TextStyle(color: inkColor, fontWeight: FontWeight.w600, fontSize: 13))),
        Text(value, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13)),
      ]);

  // ─────────────────────────────────────────────────────────
  // HELPER WIDGETS
  // ─────────────────────────────────────────────────────────
  InputDecoration _fieldDecoration({required String hint, required IconData icon, Widget? suffix}) => InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(color: mutedColor, fontSize: 13),
        prefixIcon: Icon(icon, color: mutedColor, size: 20),
        suffixIcon: suffix,
        filled: true,
        fillColor: surfaceColor,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: borderColor, width: 1)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _kOrange, width: 1.5)),
        contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
      );

  Widget _outlineChipButton({required IconData icon, required String label, VoidCallback? onTap}) => OutlinedButton.icon(
        style: OutlinedButton.styleFrom(foregroundColor: inkColor, side: BorderSide(color: borderColor, width: 1), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
        onPressed: onTap,
        icon: Icon(icon, size: 16, color: _kOrange),
        label: Text(label, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
      );

  Widget _textChipButton({required IconData icon, required String label, required Color color, VoidCallback? onTap}) => TextButton.icon(
        style: TextButton.styleFrom(foregroundColor: color, padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
        onPressed: onTap,
        icon: Icon(icon, size: 16, color: color),
        label: Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12)),
      );

  // ─────────────────────────────────────────────────────────
  // AI HELPERS & BUG FIXES
  // ─────────────────────────────────────────────────────────
  
  // 🔥 Bersihkan Teks OCR
  String _cleanOcrDisplay(String rawText) {
    if (rawText.trim().isEmpty) return '';
    final lines = rawText.replaceAll('\r', '\n').split('\n');
    final cleanedLines = <String>[];
    
    for (var line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      
      final lower = trimmed.toLowerCase().replaceAll('.', '').trim();
      
      // 1. Skip standalone "Rp"
      if (lower == 'rp') continue;
      
      // 2. Skip standalone quantity multiplier (X1, x2, X10, dll)
      if (RegExp(r'^x\d+$').hasMatch(lower)) continue;

      cleanedLines.add(trimmed);
    }
    return cleanedLines.join('\n');
  }

  // 🔥 Cerdas Mencari Total dari Teks OCR
  int _tryExtractTotal(String rawText) {
    if (rawText.trim().isEmpty) return 0;

    // 1. Cari angka dengan format ribuan (contoh: 875.000, 900,000)
    final numberPattern = RegExp(r'\b\d{1,3}(?:[.,]\d{3})+\b');
    final matches = numberPattern.allMatches(rawText);
    
    int maxVal = 0;

    for (final m in matches) {
      final digits = (m.group(0) ?? '').replaceAll(RegExp(r'[^0-9]'), '');
      final val = int.tryParse(digits);
      
      // Cari nilai paling besar (biasanya Tunai/Total Belanja)
      if (val != null && val > maxVal && val < 1000000000) {
        maxVal = val;
      }
    }
    
    if (maxVal > 0) return maxVal;

    // 2. Fallback: Cari angka terbesar yang bukan tahun (1900-2100)
    final allNumbers = RegExp(r'\d+').allMatches(rawText);
    for (final m in allNumbers) {
      final val = int.tryParse(m.group(0)!);
      if (val != null && val > maxVal && val < 1000000000) {
        if (val >= 1900 && val <= 2100) continue; // Skip tahun
        maxVal = val;
      }
    }
    return maxVal;
  }

  String _cleanDescription(String raw) {
    if (raw.trim().isEmpty) return raw;
    var cleaned = raw.replaceAll(RegExp(r'[ \t]+'), ' ');
    cleaned = cleaned.replaceAll(RegExp(r'\n[ \t]*\n[ \t]*\n+'), '\n\n');
    return cleaned.trim();
  }

  // ─────────────────────────────────────────────────────────
  // CAMERA / SCAN LOGIC
  // ─────────────────────────────────────────────────────────
  bool get _supportsCamera => kIsWeb || defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

  bool get _supportsLocalOcr => !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> _pickScanImage({required bool camera}) async {
    try {
      if (camera) {
        if (!_supportsCamera) {
          _message('Kamera tidak didukung pada platform ini.', error: true);
          return;
        }
        final bytes = await Navigator.of(context).push<Uint8List>(MaterialPageRoute<Uint8List>(builder: (_) => const CameraCapturePage()));
        if (bytes == null || bytes.isEmpty) return;
        await _processSelectedImage(bytes, fileName: 'nota_${DateTime.now().millisecondsSinceEpoch}.jpg', fileType: 'image');
        return;
      }
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['jpg', 'jpeg', 'png', 'webp', 'pdf']);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        _message('File tidak dapat dibaca dari perangkat.', error: true);
        return;
      }
      final ext = (file.extension ?? file.name.split('.').last).toLowerCase();
      if (ext == 'pdf') {
        await _processPdfDocument(bytes, fileName: file.name);
      } else {
        await _processSelectedImage(bytes, fileName: file.name, fileType: 'image');
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _scanBusy = false;
        _scanMessage = 'Gagal mengambil gambar/file: $error';
      });
    }
  }

  Future<void> _processSelectedImage(Uint8List bytes, {required String fileName, required String fileType}) async {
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
      final draft = await _extractDraftFromImage(bytes, fileName: fileName, fileType: fileType);
      if (!mounted) return;
      setState(() {
        _scanDraft = draft;
        _scanBusy = false;
        _scanMessage = draft['processing_message']?.toString() ?? (draft['needs_review'] == true ? 'Pembacaan belum lengkap. Periksa hasil OCR dan lengkapi data secara manual.' : 'Pembacaan selesai. Tetap periksa hasil sebelum menyimpan.');
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _scanBusy = false;
        _scanMessage = 'Gagal membaca gambar: $error';
      });
    }
  }

  Future<Map<String, dynamic>> _extractDraftFromImage(Uint8List originalBytes, {required String fileName, required String fileType}) async {
    Uint8List ocrBytes = originalBytes;
    Map<String, dynamic> detectorData = {};
    Map<String, dynamic> remote = {'success': false};
    Map<String, dynamic>? localDraft;

    if (_online) {
      final detection = await ApiService.detectReceipt(bytes: originalBytes, fileName: fileName);
      if (detection['auth_expired'] == true && mounted) _showAuthExpiredPrompt();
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

    if (_supportsLocalOcr) {
      final localText = await LocalOcrService.recognizeBytes(ocrBytes);
      if (localText != null && localText.trim().isNotEmpty) {
        localDraft = LocalReceiptParser.parse(localText);
        localDraft['raw_ocr_text'] = localText;
      }
    }

    final localTotal = int.tryParse(localDraft?['total_rupiah']?.toString() ?? '') ?? 0;
    final localIncomplete = localDraft == null || localDraft['merchant_name']?.toString().trim().isEmpty == true || localTotal <= 0;

    if (_online && (!_supportsLocalOcr || localIncomplete)) {
      remote = await ApiService.scanReceipt(bytes: originalBytes, fileName: fileName);
      if (remote['auth_expired'] == true && mounted) _showAuthExpiredPrompt();
    }

    Map<String, dynamic> draft;
    if (remote['success'] == true && remote['data'] is Map) {
      final serverData = Map<String, dynamic>.from(remote['data'] as Map);
      final serverText = serverData['raw_ocr_text']?.toString() ?? '';
      final localText = localDraft?['raw_ocr_text']?.toString() ?? '';
      
      draft = {
        ...serverData,
        if (serverText.length < localText.length) ...?localDraft,
        'raw_ocr_text': serverText.length >= localText.length ? serverText : localText,
      };
    } else {
      draft = localDraft ?? LocalReceiptParser.parse('');
    }

    var finalTotal = int.tryParse(draft['total_rupiah']?.toString() ?? '') ?? 0;
    
    // 🔥 OVERRIDE CERDAS: Jika hasil dari AI terlalu kecil (misal 500) padahal teks punya angka besar
    final extractedTotal = _tryExtractTotal(draft['raw_ocr_text']?.toString() ?? '');
    if (extractedTotal > finalTotal && extractedTotal > 1000) {
      finalTotal = extractedTotal;
    }

    final merchant = LocalClassifier.canonicalizeMerchantName(draft['merchant_name']?.toString() ?? '');
    final rawDescription = (draft['description'] ?? draft['raw_ocr_text'] ?? '').toString();
    final cleanedDesc = _cleanDescription(rawDescription);
    final classification = LocalClassifier.classify(merchant, cleanedDesc);
    
    final finalDetectorMode = detectorData.isNotEmpty ? (detectorData['detector_mode'] ?? 'yolo') : 'full_image';
    final missingRequired = merchant.isEmpty || finalTotal <= 0 || draft['purchased_at']?.toString().isEmpty == true;

    return {
      ...draft,
      ...classification,
      'merchant_name': merchant,
      'description': cleanedDesc,
      'total_rupiah': finalTotal,
      'needs_review': missingRequired,
      'detector_mode': finalDetectorMode,
      'file_type': fileType,
      'image_extension': fileName.contains('.') ? fileName.split('.').last.toLowerCase() : 'jpg',
      if (!_supportsLocalOcr && !_online) 'processing_message': 'Backend belum terhubung. Kamera/gambar berhasil dibaca, tetapi OCR browser memerlukan backend. Silakan coba lagi saat online.',
      if (draft['raw_ocr_text']?.toString().trim().isEmpty == true && remote['success'] != true && localDraft == null) 'processing_message': 'OCR gagal membaca teks. Coba foto lebih terang, lurus, dan dekat.'
    };
  }

  Future<void> _processPdfDocument(Uint8List bytes, {required String fileName}) async {
    if (bytes.length > 8 * 1024 * 1024) {
      _message('Ukuran PDF maksimal 8 MB.', error: true);
      return;
    }
    if (!_online) {
      _message('Pemindaian PDF membutuhkan backend yang aktif.', error: true);
      return;
    }
    setState(() {
      _scanBytes = null;
      _scanBusy = true;
      _scanMessage = 'Membuka dokumen dan menyiapkan halaman nota...';
      _scanDraft = null;
    });
    try {
      final rendered = await ApiService.renderPdf(bytes: bytes, fileName: fileName);
      if (rendered['auth_expired'] == true && mounted) _showAuthExpiredPrompt();
      if (rendered['success'] != true || rendered['data'] is! Map) {
        throw StateError(rendered['message']?.toString() ?? 'PDF tidak dapat diproses.');
      }
      final data = Map<String, dynamic>.from(rendered['data'] as Map);
      final previewEncoded = data['image_base64']?.toString() ?? '';
      final previewBytes = previewEncoded.isEmpty ? null : base64Decode(previewEncoded);
      if (previewBytes != null && mounted) setState(() => _scanBytes = previewBytes);
      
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
        final incomplete = draft['merchant_name']?.toString().trim().isEmpty == true || (int.tryParse(draft['total_rupiah']?.toString() ?? '') ?? 0) <= 0;
        if (incomplete && previewBytes != null) {
          final imageDraft = await _extractDraftFromImage(previewBytes, fileName: '${fileName}_page.jpg', fileType: 'pdf');
          draft = {
            ...imageDraft,
            'raw_ocr_text': imageDraft['raw_ocr_text']?.toString().isNotEmpty == true ? imageDraft['raw_ocr_text'] : rawText,
          };
        }
      } else if (previewBytes != null) {
        draft = await _extractDraftFromImage(previewBytes, fileName: '${fileName}_page.jpg', fileType: 'pdf');
      } else {
        throw StateError('PDF tidak menghasilkan teks atau gambar halaman.');
      }
      if (!mounted) return;
      setState(() {
        _scanDraft = draft;
        _scanBusy = false;
        _scanMessage = draft['needs_review'] == true ? 'Pembacaan PDF belum lengkap. Periksa hasil sebelum menyimpan.' : 'PDF berhasil diproses. Tetap periksa hasil sebelum menyimpan.';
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

    final rawText = (draft['raw_ocr_text'] ?? '').toString();
    final cleanedDesc = _cleanDescription(rawText);

    final savedImagePath = await LocalStore.saveScanImage(_scanBytes, extension: draft['image_extension']?.toString() ?? 'jpg');

    final saved = await _openEditor(
      source: 'scan',
      scanMetadata: {
        'raw_ocr_text': rawText,
        'detector_mode': draft['detector_mode'] ?? 'full_image',
        'detection_confidence': draft['detection_confidence'] ?? 0.0,
        'file_type': draft['file_type'] ?? 'image',
        'image_path': savedImagePath,
      },
      initial: {
        'merchant_name': draft['merchant_name'] ?? '',
        'description': cleanedDesc.length > 5000 ? cleanedDesc.substring(0, 5000) : cleanedDesc,
        'purchased_at': draft['purchased_at'] ?? DateTime.now().toIso8601String().substring(0, 10),
        'total_rupiah': draft['total_rupiah']?.toString() ?? '',
        'category_name': draft['suggested_category'] ?? 'Lainnya',
      },
    );
    if (!saved) await LocalStore.deleteScanImage(savedImagePath);
    if (saved && mounted) {
      setState(() {
        _scanDraft = null;
        _scanBytes = null;
        _scanMessage = 'Nota berhasil disimpan dan disinkronkan.';
      });
    }
  }

  Future<void> _openTransactionDetail(Map<String, dynamic> item) async {
    final localId = item['local_id']?.toString() ?? '';
    await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) => TransactionDetailPage(
            transaction: item,
            onEdit: () async {
              final saved = await _openEditor(existing: item);
              if (!saved) return null;
              await _reloadLocal();
              final index = _transactions.indexWhere((row) => row['local_id']?.toString() == localId);
              return index < 0 ? null : Map<String, dynamic>.from(_transactions[index]);
            },
            onDelete: () async {
              await _deleteTransaction(item);
              await _reloadLocal();
              return !_transactions.any((row) => row['local_id']?.toString() == localId);
            })));
    await _reloadLocal();
  }

  List<Map<String, dynamic>> get _reportTransactions {
    final range = _reportRange;
    final filtered = _transactions.where((item) {
      final date = DateTime.tryParse(item['purchased_at']?.toString() ?? '');
      if (date == null) return false;
      if (range == null) return true;
      final start = DateTime(range.start.year, range.start.month, range.start.day);
      final end = DateTime(range.end.year, range.end.month, range.end.day, 23, 59, 59, 999);
      return !date.isBefore(start) && !date.isAfter(end);
    }).toList();
    filtered.sort((a, b) => (b['purchased_at'] ?? '').toString().compareTo((a['purchased_at'] ?? '').toString()));
    return filtered;
  }

  String get _reportRangeLabel {
    final range = _reportRange;
    if (range == null) return 'Semua tanggal';
    return '${_dateLabel(range.start.toIso8601String())} – ${_dateLabel(range.end.toIso8601String())}';
  }

  Future<void> _chooseReportRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
        context: context, firstDate: DateTime(2000), lastDate: DateTime(now.year, now.month, now.day), initialDateRange: _reportRange, helpText: 'Pilih periode laporan', confirmText: 'Terapkan', cancelText: 'Batal',
        builder: (context, child) => Theme(data: isDark ? ThemeData.dark() : ThemeData.light(), child: child!));
    if (picked != null && mounted) setState(() => _reportRange = picked);
  }

  Future<void> _exportReport({required bool asPdf}) async {
    if (_reportExportBusy) return;
    setState(() => _reportExportBusy = true);
    try {
      final transactions = _reportTransactions;
      final now = DateTime.now();
      final dates = transactions.map((item) => DateTime.tryParse(item['purchased_at']?.toString() ?? '')).whereType<DateTime>().toList();
      final startDate = _reportRange?.start ?? (dates.isEmpty ? DateTime(now.year, now.month, 1) : dates.reduce((a, b) => a.isBefore(b) ? a : b));
      final endDate = _reportRange?.end ?? (dates.isEmpty ? now : dates.reduce((a, b) => a.isAfter(b) ? a : b));
      final saved = asPdf ? await ReportExportService.exportPdf(transactions: transactions, startDate: startDate, endDate: endDate) : await ReportExportService.exportExcel(transactions: transactions, startDate: startDate, endDate: endDate);
      if (mounted) _message(saved ? (asPdf ? 'Laporan PDF berhasil dibuat.' : 'Laporan Excel berhasil dibuat.') : 'Ekspor dibatalkan.');
    } catch (error) {
      if (mounted) _message('Gagal mengekspor laporan: $error', error: true);
    } finally {
      if (mounted) setState(() => _reportExportBusy = false);
    }
  }

  Future<bool> _openEditor({Map<String, dynamic>? existing, Map<String, dynamic>? initial, Map<String, dynamic>? scanMetadata, String source = 'manual'}) async {
    final result = await showModalBottomSheet<Map<String, dynamic>>(context: context, isScrollControlled: true, backgroundColor: Colors.transparent, builder: (_) => TransactionEditor(categories: _categories, existing: existing, initial: initial, source: existing?['source']?.toString() ?? source));
    if (result == null) return false;
    
    final categoryId = int.tryParse(result['category_id']?.toString() ?? '');
    final categoryMatch = _categories.where((e) => e['id'].toString() == result['category_id'].toString()).firstOrNull;
    final categoryName = categoryMatch == null ? 'Lainnya' : categoryMatch['name'].toString();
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
      for (final key in ['raw_ocr_text', 'image_path', 'detector_mode', 'detection_confidence', 'file_type', 'image_extension'])
        if (result[key] == null && existing?[key] != null) key: existing![key]
    };
    if (existing != null) {
      await LocalStore.updateTransaction(_userId, existing['local_id'].toString(), payload);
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
      builder: (ctx) => AlertDialog(
        backgroundColor: surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Hapus transaksi?', style: TextStyle(color: inkColor, fontWeight: FontWeight.w800)),
        content: Text('Transaksi ${item['merchant_name'] ?? 'ini'} akan dihapus dari daftar.', style: TextStyle(color: mutedColor)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Batal', style: TextStyle(color: mutedColor))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: _kError, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))), onPressed: () => Navigator.pop(ctx, true), child: const Text('Hapus'))
        ],
      ),
    );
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

  Future<void> _logout() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Keluar dari akun?', style: TextStyle(color: inkColor, fontWeight: FontWeight.w800)),
        content: Text('Data transaksi lokal tetap disimpan pada perangkat ini.', style: TextStyle(color: mutedColor)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Batal', style: TextStyle(color: mutedColor))),
          FilledButton(style: FilledButton.styleFrom(backgroundColor: _kError, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))), onPressed: () => Navigator.pop(ctx, true), child: const Text('Keluar'))
        ],
      ),
    );
    if (yes != true) return;
    await ApiService.clearToken();
    await LocalStore.clearSession();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const LandingPage()), (route) => false);
  }
}

// ─────────────────────────────────────────────────────────────────
// TRANSACTION EDITOR (bottom sheet)
// ─────────────────────────────────────────────────────────────────
class TransactionEditor extends StatefulWidget {
  final List<Map<String, dynamic>> categories;
  final Map<String, dynamic>? existing;
  final Map<String, dynamic>? initial;
  final String source;

  const TransactionEditor({super.key, required this.categories, this.existing, this.initial, required this.source});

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

  Color get surfaceColor => Theme.of(context).colorScheme.surface;
  Color get inkColor => Theme.of(context).colorScheme.onSurface;
  Color get mutedColor => Theme.of(context).colorScheme.onSurfaceVariant;
  Color get borderColor => Theme.of(context).colorScheme.outlineVariant;
  bool get isDark => Theme.of(context).brightness == Brightness.dark;

  @override
  void initState() {
    super.initState();
    final value = widget.existing ?? widget.initial ?? {};
    _merchant = TextEditingController(text: value['merchant_name']?.toString() ?? '');
    _description = TextEditingController(text: value['description']?.toString() ?? '');
    _amount = TextEditingController(text: (value['total_rupiah'] ?? '').toString() == '0' ? '' : (value['total_rupiah'] ?? '').toString());
    final parsedDate = DateTime.tryParse(value['purchased_at']?.toString() ?? '') ?? DateTime.now();
    final today = DateTime.now();
    _date = parsedDate.isAfter(DateTime(today.year, today.month, today.day)) ? today : parsedDate;
    final categoryName = value['category_name']?.toString() ?? 'Lainnya';
    final matched = widget.categories.where((e) => e['name'] == categoryName).firstOrNull;
    final matchedId = matched?['id']?.toString() ?? '';
    final fallbackId = widget.categories.isEmpty ? '1' : widget.categories.first['id'].toString();
    _categoryId = int.tryParse(value['category_id']?.toString() ?? matchedId) ?? int.tryParse(fallbackId) ?? 1;
  }

  @override
  void dispose() {
    _merchant.dispose();
    _description.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _suggestCategory() async {
    final localName = LocalClassifier.classify(_merchant.text, _description.text)['suggested_category'].toString();
    final localMatch = widget.categories.where((e) => e['name'] == localName).firstOrNull;
    if (localMatch != null) {
      setState(() => _categoryId = int.parse(localMatch['id'].toString()));
    }
    final online = await ApiService.classifyText(merchantName: _merchant.text.trim(), description: _description.text.trim());
    if (online['success'] == true && online['data'] is Map && mounted) {
      final remoteName = (online['data'] as Map)['suggested_category']?.toString();
      final remoteMatch = widget.categories.where((e) => e['name'] == remoteName).firstOrNull;
      if (remoteMatch != null) {
        setState(() => _categoryId = int.parse(remoteMatch['id'].toString()));
      }
    }
  }

  Future<void> _chooseDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2000), lastDate: DateTime(now.year, now.month, now.day), builder: (context, child) => Theme(data: isDark ? ThemeData.dark() : ThemeData.light(), child: child!));
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    final amount = int.parse(_amount.text.replaceAll(RegExp(r'[^0-9]'), ''));
    final date = '${_date.year}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';
    if (!mounted) return;
    Navigator.pop(context, {
      'category_id': _categoryId,
      'merchant_name': _merchant.text.trim().isEmpty ? 'Transaksi' : _merchant.text.trim(),
      'description': _description.text.trim(),
      'purchased_at': date,
      'total_rupiah': amount,
      'source': widget.source,
    });
  }

  InputDecoration _field({required String label, String? hint, IconData? icon, String? prefixText, String? helperText, bool alignLabel = false}) => InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: mutedColor, fontWeight: FontWeight.w500, fontSize: 13),
        hintText: hint,
        hintStyle: TextStyle(color: mutedColor.withValues(alpha: 0.7), fontSize: 13),
        helperText: helperText,
        helperMaxLines: 2,
        helperStyle: TextStyle(color: mutedColor, fontSize: 11),
        prefixText: prefixText,
        prefixStyle: TextStyle(color: inkColor, fontWeight: FontWeight.bold, fontSize: 16),
        prefixIcon: icon != null ? Icon(icon, color: _kOrange, size: 20) : null,
        alignLabelWithHint: alignLabel,
        filled: true,
        fillColor: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF9F9F9),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: borderColor, width: 1)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: borderColor, width: 1)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: _kOrange, width: 1.5)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      );

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Container(
      padding: EdgeInsets.fromLTRB(20, 16, 20, bottom + 24),
      decoration: BoxDecoration(color: surfaceColor, borderRadius: const BorderRadius.vertical(top: Radius.circular(20))),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(child: Container(width: 44, height: 4, decoration: BoxDecoration(color: borderColor, borderRadius: BorderRadius.circular(8)))),
                const SizedBox(height: 22),
                Text(widget.existing == null ? 'Tambah Transaksi' : 'Edit Transaksi', style: TextStyle(color: inkColor, fontWeight: FontWeight.w800, fontSize: 20)),
                const SizedBox(height: 22),
                TextFormField(
                  controller: _merchant,
                  style: TextStyle(color: inkColor, fontSize: 14, fontWeight: FontWeight.w600),
                  decoration: _field(label: 'Nama Toko / Merchant', icon: Icons.storefront_rounded),
                  validator: (v) => v == null || v.trim().isEmpty ? 'Nama merchant wajib diisi.' : null,
                ),
                const SizedBox(height: 18),
                TextFormField(
                  controller: _description,
                  style: TextStyle(color: inkColor, fontSize: 13, height: 1.5),
                  minLines: 3,
                  maxLines: 6,
                  scrollPhysics: const BouncingScrollPhysics(),
                  maxLength: 5000,
                  keyboardType: TextInputType.multiline,
                  textAlignVertical: TextAlignVertical.top,
                  decoration: _field(label: 'Keterangan / Rincian Nota', hint: 'Periksa rincian barang belanjaan di sini...', helperText: 'Teks dari OCR bisa diedit jika ada yang salah.', alignLabel: true).copyWith(contentPadding: const EdgeInsets.all(16)),
                  onChanged: (_) => setState(() {}),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: ActionChip(
                    avatar: const Icon(Icons.auto_awesome, size: 15, color: _kOrange),
                    label: const Text('Saran kategori otomatis', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11.5)),
                    labelStyle: const TextStyle(color: _kOrange),
                    backgroundColor: _kOrange.withValues(alpha: 0.1),
                    side: BorderSide.none,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    onPressed: _suggestCategory,
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<int>(
                  initialValue: _categoryId,
                  dropdownColor: surfaceColor,
                  style: TextStyle(color: inkColor, fontWeight: FontWeight.w600, fontSize: 14),
                  decoration: _field(label: 'Kategori Transaksi', icon: Icons.category_rounded),
                  items: widget.categories.map((e) => DropdownMenuItem<int>(value: int.parse(e['id'].toString()), child: Text(e['name'].toString(), style: TextStyle(fontWeight: FontWeight.w600, color: inkColor)))).toList(),
                  onChanged: (v) { if (v != null) setState(() => _categoryId = v); },
                ),
                const SizedBox(height: 18),
                TextFormField(
                  controller: _amount,
                  style: TextStyle(color: inkColor, fontSize: 20, fontWeight: FontWeight.w800),
                  keyboardType: TextInputType.number,
                  decoration: _field(label: 'Total Pengeluaran', prefixText: 'Rp ', icon: Icons.payments_rounded),
                  validator: (v) {
                    final amount = int.tryParse((v ?? '').replaceAll(RegExp(r'[^0-9]'), ''));
                    return amount == null || amount <= 0 ? 'Masukkan nominal lebih dari nol.' : null;
                  },
                ),
                const SizedBox(height: 18),
                GestureDetector(
                  onTap: _chooseDate,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                    decoration: BoxDecoration(color: isDark ? Colors.white.withValues(alpha: 0.05) : const Color(0xFFF9F9F9), borderRadius: BorderRadius.circular(10), border: Border.all(color: borderColor, width: 1)),
                    child: Row(children: [
                      const Icon(Icons.calendar_month_rounded, color: _kOrange, size: 20),
                      const SizedBox(width: 12),
                      Expanded(child: Text('Tanggal: ${_date.day.toString().padLeft(2, '0')}/${_date.month.toString().padLeft(2, '0')}/${_date.year}', style: TextStyle(color: inkColor, fontWeight: FontWeight.w600, fontSize: 14))),
                      Icon(Icons.arrow_drop_down_rounded, color: mutedColor),
                    ]),
                  ),
                ),
                const SizedBox(height: 28),
                _GradientButton(label: 'Simpan Transaksi', icon: Icons.save_rounded, onTap: _busy ? null : _save, loading: _busy, fullWidth: true, height: 48),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────
// TREND CHART PAINTER
// ─────────────────────────────────────────────────────────────────
class _TrendChartPainter extends CustomPainter {
  final List<int> values;
  final List<DateTime> dates;
  final Color lineColor;
  final Color gridColor;
  final Color labelColor;
  final Color dotFillColor;

  _TrendChartPainter({required this.values, required this.dates, required this.lineColor, required this.gridColor, required this.labelColor, required this.dotFillColor});

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;

    const left = 8.0;
    const right = 8.0;
    const top = 14.0;
    const bottom = 28.0;
    final w = size.width - left - right;
    final h = size.height - top - bottom;
    if (w <= 0 || h <= 0) return;

    final maxV = values.reduce((a, b) => a > b ? a : b);
    final safeMax = maxV == 0 ? 1 : maxV;

    final gridPaint = Paint()..color = gridColor..strokeWidth = 0.6;
    for (var i = 0; i <= 4; i++) {
      final y = top + (h / 4) * i;
      canvas.drawLine(Offset(left, y), Offset(left + w, y), gridPaint);
    }

    if (values.length == 1) {
      final y = top + h - (values[0] / safeMax) * h;
      canvas.drawCircle(Offset(left + w / 2, y), 5, Paint()..color = lineColor);
      return;
    }

    final stepX = w / (values.length - 1);
    final linePath = Path();
    for (var i = 0; i < values.length; i++) {
      final x = left + i * stepX;
      final y = top + h - (values[i] / safeMax) * h;
      if (i == 0) {
        linePath.moveTo(x, y);
      } else {
        linePath.lineTo(x, y);
      }
    }

    final fillPath = Path.from(linePath);
    fillPath.lineTo(left + w, top + h);
    fillPath.lineTo(left, top + h);
    fillPath.close();

    final fillPaint = Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [lineColor.withValues(alpha: 0.2), lineColor.withValues(alpha: 0.0)]).createShader(Rect.fromLTRB(left, top, left + w, top + h));
    canvas.drawPath(fillPath, fillPaint);

    final linePaint = Paint()..color = lineColor..strokeWidth = 2.0..style = PaintingStyle.stroke..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
    canvas.drawPath(linePath, linePaint);

    final dotBorder = Paint()..color = dotFillColor;
    final dotInner = Paint()..color = lineColor;
    final labelInterval = (values.length / 5).ceil().clamp(1, values.length);

    for (var i = 0; i < values.length; i++) {
      final x = left + i * stepX;
      final y = top + h - (values[i] / safeMax) * h;

      if (values[i] > 0) {
        canvas.drawCircle(Offset(x, y), 4.5, dotBorder);
        canvas.drawCircle(Offset(x, y), 3.0, dotInner);
      }

      if (i % labelInterval == 0 || i == values.length - 1) {
        final d = dates[i];
        final tp = TextPainter(
          text: TextSpan(text: '${d.day}/${d.month}', style: TextStyle(color: labelColor, fontSize: 9, fontWeight: FontWeight.w600)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(x - tp.width / 2, top + h + 8));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TrendChartPainter old) => old.values != values || old.lineColor != lineColor;
}

// ─────────────────────────────────────────────────────────────────
// SHARED WIDGETS
// ─────────────────────────────────────────────────────────────────
class _GradientButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final bool loading;
  final bool fullWidth;
  final double height;

  const _GradientButton({required this.label, this.icon, this.onTap, this.loading = false, this.fullWidth = false, this.height = 46});

  @override
  Widget build(BuildContext context) {
    Widget inner = loading
        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
        : Row(mainAxisSize: MainAxisSize.min, children: [if (icon != null) ...[Icon(icon, color: Colors.white, size: 18), const SizedBox(width: 8)], Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14))]);

    final decoration = BoxDecoration(
      gradient: onTap == null ? const LinearGradient(colors: [Color(0xFFCCCCCC), Color(0xFF999999)]) : _kBtnGradient,
      borderRadius: BorderRadius.circular(12),
      boxShadow: onTap == null ? null : [BoxShadow(color: _kOrange.withValues(alpha: 0.3), blurRadius: 8, offset: const Offset(0, 4))],
    );

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: fullWidth ? double.infinity : null,
        height: height,
        padding: fullWidth ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 20),
        decoration: decoration,
        child: Center(child: inner),
      ),
    );
  }
}

class _GradientFab extends StatelessWidget {
  final VoidCallback onTap;
  const _GradientFab({required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        decoration: BoxDecoration(
          gradient: _kBtnGradient,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: _kOrange.withValues(alpha: 0.35), blurRadius: 12, offset: const Offset(0, 6))],
        ),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.add_rounded, color: Colors.white, size: 22), SizedBox(width: 8), Text('Tambah Nota', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14))]),
      ),
    );
  }
}

class _ReviewPill extends StatelessWidget {
  final bool needsReview;
  const _ReviewPill({required this.needsReview});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: needsReview ? (isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFEF2F2)) : (isDark ? const Color(0xFF064E3B) : const Color(0xFFECFDF5)),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: needsReview ? (isDark ? const Color(0xFFF87171) : const Color(0xFFFCA5A5)) : (isDark ? _kSuccess : const Color(0xFF6EE7B7))),
      ),
      child: Text(
        needsReview ? 'Perlu diperiksa' : 'Terbaca',
        style: TextStyle(
          color: needsReview ? (isDark ? const Color(0xFFFECACA) : const Color(0xFFB91C1C)) : (isDark ? const Color(0xFFA7F3D0) : const Color(0xFF047857)),
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ConnectionPill extends StatelessWidget {
  final bool online;
  final int pending;
  const _ConnectionPill({required this.online, required this.pending});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(online ? Icons.cloud_done_rounded : Icons.cloud_off_rounded, size: 14, color: Colors.white),
        const SizedBox(width: 4),
        Text(online ? (pending > 0 ? '$pending pending' : 'Online') : 'Offline', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Colors.white)),
      ]),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String detail;
  const _EmptyState({required this.icon, required this.title, required this.detail});

  @override
  Widget build(BuildContext context) {
    final inkColor = Theme.of(context).colorScheme.onSurface;
    final mutedColor = Theme.of(context).colorScheme.onSurfaceVariant;
    final bgColor = Theme.of(context).scaffoldBackgroundColor;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: bgColor, shape: BoxShape.circle), child: Icon(icon, color: mutedColor, size: 40)),
          const SizedBox(height: 14),
          Text(title, style: TextStyle(color: inkColor, fontWeight: FontWeight.w700, fontSize: 15)),
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(detail, textAlign: TextAlign.center, style: TextStyle(color: mutedColor, fontSize: 12.5, height: 1.4)),
          ),
        ]),
      ),
    );
  }
}

extension _HomeFirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}