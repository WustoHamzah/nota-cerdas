import 'api_service.dart';
import 'local_store.dart';

class SyncResult {
  final bool online;
  final int syncedCount;
  final int pendingCount;
  final int failedCount;
  final bool authExpired;
  final String message;

  const SyncResult({
    required this.online,
    required this.syncedCount,
    required this.pendingCount,
    required this.message,
    this.failedCount = 0,
    this.authExpired = false,
  });
}

class SyncService {
  static final Set<int> _activeUsers = <int>{};
  static const int _pageSize = 500;
  static const int _maxRemoteTransactions = 50000;

  static Future<Map<String, dynamic>> _fetchAllRemoteTransactions() async {
    final all = <Map<String, dynamic>>[];
    for (var offset = 0; offset < _maxRemoteTransactions; offset += _pageSize) {
      final result =
          await ApiService.getTransactions(limit: _pageSize, offset: offset);
      if (result['success'] != true || result['data'] is! List) return result;
      final page = (result['data'] as List)
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
      all.addAll(page);
      if (page.length < _pageSize) {
        return {'success': true, 'data': all};
      }
    }
    return {
      'success': false,
      'status_code': 413,
      'message': 'Jumlah transaksi melebihi batas sinkronisasi satu sesi.',
    };
  }

  static SyncResult _authExpired(int pendingCount) => SyncResult(
        online: true,
        syncedCount: 0,
        pendingCount: pendingCount,
        authExpired: true,
        message:
            'Sesi server telah berakhir. Login kembali untuk sinkronisasi; data lokal tetap aman.',
      );

  static Future<SyncResult> syncNow(int userId) async {
    if (userId <= 0) {
      return const SyncResult(
        online: false,
        syncedCount: 0,
        pendingCount: 0,
        message: 'ID akun tidak ditemukan. Data lokal tetap aman.',
      );
    }

    final pendingBefore = await LocalStore.getPendingCount(userId);
    if (_activeUsers.contains(userId)) {
      return SyncResult(
        online: false,
        syncedCount: 0,
        pendingCount: pendingBefore,
        message: 'Sinkronisasi sedang berjalan.',
      );
    }

    final token = await ApiService.getToken();
    if (token == null || token.isEmpty) {
      return SyncResult(
        online: false,
        syncedCount: 0,
        pendingCount: pendingBefore,
        message: 'Belum ada sesi online. Data lokal tetap tersimpan.',
      );
    }

    _activeUsers.add(userId);
    try {
      final health = await ApiService.health();
      if (health['success'] != true) {
        return SyncResult(
          online: false,
          syncedCount: 0,
          pendingCount: pendingBefore,
          message: 'Server belum dapat dijangkau. Data lokal tetap aman.',
        );
      }

      final categoryResult = await ApiService.getCategories();
      if (categoryResult['auth_expired'] == true) {
        return _authExpired(pendingBefore);
      }
      if (categoryResult['success'] == true && categoryResult['data'] is List) {
        final categories = (categoryResult['data'] as List)
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        await LocalStore.saveCategories(categories);
      }
      final categories = await LocalStore.getCategories();

      final initialRemote = await _fetchAllRemoteTransactions();
      if (initialRemote['auth_expired'] == true ||
          initialRemote['status_code'] == 401) {
        return _authExpired(pendingBefore);
      }
      if (initialRemote['success'] != true || initialRemote['data'] is! List) {
        return SyncResult(
          online: false,
          syncedCount: 0,
          pendingCount: pendingBefore,
          message: initialRemote['message']?.toString() ??
              'Gagal mengambil transaksi server.',
        );
      }
      await LocalStore.mergeRemoteTransactions(
        userId,
        (initialRemote['data'] as List).cast<Map<String, dynamic>>(),
      );

      var synced = 0;
      var failed = 0;
      final pending = await LocalStore.getPendingTransactions(userId);

      for (final item in pending) {
        final localId = item['local_id']?.toString() ?? '';
        if (localId.isEmpty) continue;
        final state = item['sync_status']?.toString() ?? 'pending_create';
        if (state == 'failed') {
          failed++;
          continue;
        }

        final attemptedRevision =
            int.tryParse(item['local_revision']?.toString() ?? '') ?? 1;
        final serverId = int.tryParse(item['server_id']?.toString() ?? '');

        if (state == 'pending_delete') {
          if (serverId == null) {
            await LocalStore.removeTransaction(localId, userId);
            synced++;
            continue;
          }

          final deleted = await ApiService.deleteTransaction(serverId);
          if (deleted['success'] == true || deleted['status_code'] == 404) {
            await LocalStore.removeTransaction(localId, userId);
            synced++;
            continue;
          }
          if (deleted['auth_expired'] == true ||
              deleted['status_code'] == 401) {
            return _authExpired(await LocalStore.getPendingCount(userId));
          }
          if ((deleted['status_code'] as int? ?? 0) >= 400 &&
              (deleted['status_code'] as int? ?? 0) < 500) {
            await LocalStore.markFailed(
              userId: userId,
              localId: localId,
              attemptedRevision: attemptedRevision,
              error: deleted['message']?.toString() ??
                  'Penghapusan ditolak server.',
            );
            failed++;
            continue;
          }
          break;
        }

        final categoryName = item['category_name']?.toString() ?? 'Lainnya';
        Map<String, dynamic>? remoteCategory;
        for (final category in categories) {
          if ((category['name']?.toString() ?? '').toLowerCase() ==
              categoryName.toLowerCase()) {
            remoteCategory = category;
            break;
          }
        }
        final categoryId = int.tryParse(remoteCategory?['id']?.toString() ??
            item['category_id']?.toString() ??
            '');
        if (categoryId == null || categoryId <= 0) {
          await LocalStore.markFailed(
            userId: userId,
            localId: localId,
            attemptedRevision: attemptedRevision,
            error:
                'Kategori tidak ditemukan pada server. Periksa kategori transaksi.',
          );
          failed++;
          continue;
        }

        final description = (item['description'] ?? '').toString();
        final payload = <String, dynamic>{
          'category_id': categoryId,
          'merchant_name': (item['merchant_name'] ?? 'Transaksi').toString(),
          'description': description.length > 5000
              ? description.substring(0, 5000)
              : description,
          'purchased_at':
              (item['purchased_at'] ?? DateTime.now().toIso8601String())
                  .toString()
                  .substring(0, 10),
          'total_rupiah':
              int.tryParse(item['total_rupiah']?.toString() ?? '') ?? 0,
          'source': item['source'] == 'scan' ? 'scan' : 'manual',
          'client_id': item['client_id']?.toString() ?? localId,
        };
        if ((payload['total_rupiah'] as int) <= 0) {
          await LocalStore.markFailed(
            userId: userId,
            localId: localId,
            attemptedRevision: attemptedRevision,
            error: 'Nominal transaksi harus lebih dari nol.',
          );
          failed++;
          continue;
        }

        final result = state == 'pending_update' && serverId != null
            ? await ApiService.updateTransaction(
                transactionId: serverId, transaction: payload)
            : await ApiService.createTransaction(payload);

        if (result['success'] == true && result['data'] is Map) {
          await LocalStore.markSynced(
            userId: userId,
            localId: localId,
            syncedRevision: attemptedRevision,
            serverTransaction: Map<String, dynamic>.from(result['data'] as Map),
          );
          synced++;
          continue;
        }

        final statusCode = result['status_code'] as int? ?? 0;
        if (result['auth_expired'] == true || statusCode == 401) {
          return _authExpired(await LocalStore.getPendingCount(userId));
        }
        if (statusCode >= 400 && statusCode < 500) {
          await LocalStore.markFailed(
            userId: userId,
            localId: localId,
            attemptedRevision: attemptedRevision,
            error: result['message']?.toString() ??
                'Data ditolak server (HTTP $statusCode).',
          );
          failed++;
          // Kesalahan satu transaksi tidak boleh menghentikan item lain yang valid.
          continue;
        }
        // Kegagalan jaringan atau server 5xx: hentikan sementara agar antrean tidak membuang request.
        break;
      }

      final finalRemote = await _fetchAllRemoteTransactions();
      if (finalRemote['success'] == true && finalRemote['data'] is List) {
        await LocalStore.mergeRemoteTransactions(
          userId,
          (finalRemote['data'] as List).cast<Map<String, dynamic>>(),
        );
      } else if (finalRemote['auth_expired'] == true ||
          finalRemote['status_code'] == 401) {
        return _authExpired(await LocalStore.getPendingCount(userId));
      }

      final remaining = await LocalStore.getPendingCount(userId);
      final allPending = await LocalStore.getPendingTransactions(userId);
      failed =
          allPending.where((item) => item['sync_status'] == 'failed').length;

      String message;
      if (remaining == 0) {
        message = 'Semua perubahan sudah tersinkron.';
      } else if (failed > 0) {
        message =
            '$synced data tersinkron. $failed transaksi perlu diperbaiki; perubahan lain tetap menunggu sinkronisasi.';
      } else {
        message =
            '$synced data tersinkron. $remaining perubahan menunggu koneksi berikutnya.';
      }

      return SyncResult(
        online: true,
        syncedCount: synced,
        pendingCount: remaining,
        failedCount: failed,
        message: message,
      );
    } catch (error) {
      return SyncResult(
        online: false,
        syncedCount: 0,
        pendingCount: await LocalStore.getPendingCount(userId),
        message: 'Sinkronisasi tertunda. Data lokal tetap aman. ($error)',
      );
    } finally {
      _activeUsers.remove(userId);
    }
  }
}
