import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import 'local_file_helper.dart';

class LocalStore {
  LocalStore._();

  static const List<Map<String, dynamic>> _defaultCategories = [
    {'id': 1, 'name': 'Makanan & Minuman'},
    {'id': 2, 'name': 'Transportasi'},
    {'id': 3, 'name': 'Belanja'},
    {'id': 4, 'name': 'Kesehatan'},
    {'id': 5, 'name': 'Tagihan & Utilitas'},
    {'id': 6, 'name': 'Hiburan'},
    {'id': 7, 'name': 'Pendidikan'},
    {'id': 8, 'name': 'Rumah Tangga'},
    {'id': 9, 'name': 'Lainnya'},
  ];

  static final Map<int, Future<void>> _writeQueues = {};
  static Database? _database;
  static final Set<int> _migratedUsers = {};

  static bool get _supportsSqlite =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  static Future<void> init() async {
    await SharedPreferences.getInstance();
    if (!_supportsSqlite || _database != null) return;
    try {
      final root = await getDatabasesPath();
      _database = await openDatabase(
        p.join(root, 'notacerdas_local.db'),
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE transactions (
              user_id INTEGER NOT NULL,
              local_id TEXT NOT NULL,
              purchased_at TEXT,
              created_local_at TEXT,
              sync_status TEXT,
              payload_json TEXT NOT NULL,
              PRIMARY KEY (user_id, local_id)
            )
          ''');
          await db.execute(
              'CREATE INDEX idx_transactions_user_date ON transactions(user_id, purchased_at)');
          await db.execute('''
            CREATE TABLE scan_details (
              user_id INTEGER NOT NULL,
              local_id TEXT NOT NULL,
              image_path TEXT,
              ocr_text TEXT,
              detection_confidence REAL,
              detector_mode TEXT,
              file_type TEXT,
              payload_json TEXT NOT NULL,
              PRIMARY KEY (user_id, local_id)
            )
          ''');
          await db.execute(
              'CREATE TABLE categories (id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE)');
          await db.execute(
              'CREATE TABLE store_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
        },
      );
    } catch (_) {
      // Retain the SharedPreferences fallback if SQLite cannot initialize.
      _database = null;
    }
  }

  static Future<String?> saveScanImage(
    Uint8List? bytes, {
    String extension = 'jpg',
  }) async {
    if (_database == null || bytes == null || bytes.isEmpty) return null;
    try {
      final root = await getDatabasesPath();
      return await LocalFileHelper.saveScanImage(
        bytes,
        rootPath: root,
        extension: extension,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> deleteScanImage(String? path) =>
      LocalFileHelper.deleteScanImage(path);

  static Future<void> _ensureLegacyMigration(int userId) async {
    final db = _database;
    if (db == null || _migratedUsers.contains(userId)) return;
    final migrationKey = 'legacy_migrated_$userId';
    final meta = await db.query('store_meta',
        where: 'key = ?', whereArgs: [migrationKey], limit: 1);
    if (meta.isNotEmpty) {
      _migratedUsers.add(userId);
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_transactionKey(userId));
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw) as List;
        await db.transaction((txn) async {
          for (final item in decoded) {
            final row = Map<String, dynamic>.from(item as Map);
            final localId =
                (row['local_id'] ?? row['id'] ?? _newLocalId()).toString();
            row['local_id'] = localId;
            await txn.insert(
                'transactions',
                {
                  'user_id': userId,
                  'local_id': localId,
                  'purchased_at': row['purchased_at']?.toString(),
                  'created_local_at': row['created_local_at']?.toString(),
                  'sync_status': row['sync_status']?.toString() ?? 'synced',
                  'payload_json': jsonEncode(row),
                },
                conflictAlgorithm: ConflictAlgorithm.replace);
            if (row['source'] == 'scan' || row['raw_ocr_text'] != null) {
              await txn.insert(
                  'scan_details',
                  {
                    'user_id': userId,
                    'local_id': localId,
                    'image_path': row['image_path']?.toString(),
                    'ocr_text':
                        (row['raw_ocr_text'] ?? row['description'] ?? '')
                            .toString(),
                    'detection_confidence': double.tryParse(
                        row['detection_confidence']?.toString() ?? ''),
                    'detector_mode': row['detector_mode']?.toString(),
                    'file_type': row['file_type']?.toString(),
                    'payload_json': jsonEncode(row),
                  },
                  conflictAlgorithm: ConflictAlgorithm.replace);
            }
          }
        });
      } catch (_) {
        // Leave malformed legacy JSON untouched for manual recovery.
      }
    }
    await db.insert('store_meta', {'key': migrationKey, 'value': '1'},
        conflictAlgorithm: ConflictAlgorithm.replace);
    _migratedUsers.add(userId);
  }

  static String _transactionKey(int userId) =>
      'notacerdas_transactions_$userId';
  static const String _categoriesKey = 'notacerdas_categories';

  static Future<T> _serialize<T>(int userId, Future<T> Function() action) {
    final previous = _writeQueues[userId] ?? Future<void>.value();
    final completer = Completer<T>();
    final next = previous.then<void>((_) async {
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    _writeQueues[userId] = next.then<void>((_) {},
        onError: (Object error, StackTrace stackTrace) {});
    return completer.future;
  }

  static Future<void> saveSession({
    required int userId,
    required String name,
    required String email,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('isLoggedIn', true);
    await prefs.setInt('user_id', userId);
    await prefs.setString('nama', name);
    await prefs.setString('email', email);
  }

  static Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('isLoggedIn');
    await prefs.remove('user_id');
    await prefs.remove('nama');
    await prefs.remove('email');
  }

  static Future<List<Map<String, dynamic>>> getCategories() async {
    final db = _database;
    if (db != null) {
      final rows = await db.query('categories', orderBy: 'id ASC');
      if (rows.isEmpty) {
        final prefs = await SharedPreferences.getInstance();
        final legacy = prefs.getString(_categoriesKey);
        List<Map<String, dynamic>> initial = [];
        if (legacy != null) {
          try {
            initial = (jsonDecode(legacy) as List)
                .map((item) => Map<String, dynamic>.from(item as Map))
                .toList();
          } catch (_) {}
        }
        if (initial.isEmpty) {
          initial = _defaultCategories
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        await saveCategories(initial);
        return initial;
      }
      return rows.map((row) => Map<String, dynamic>.from(row)).toList();
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_categoriesKey);
    if (raw == null) {
      return _defaultCategories
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }
    try {
      final decoded = jsonDecode(raw) as List;
      final categories = decoded
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      return categories.isEmpty
          ? _defaultCategories
              .map((item) => Map<String, dynamic>.from(item))
              .toList()
          : categories;
    } catch (_) {
      return _defaultCategories
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }
  }

  static Future<void> saveCategories(
      List<Map<String, dynamic>> categories) async {
    final db = _database;
    if (db != null) {
      await db.transaction((txn) async {
        await txn.delete('categories');
        for (final item in categories) {
          final id = int.tryParse(item['id']?.toString() ?? '');
          final name = item['name']?.toString().trim() ?? '';
          if (id == null || name.isEmpty) continue;
          await txn.insert('categories', {'id': id, 'name': name},
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      });
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_categoriesKey, jsonEncode(categories));
  }

  static Future<List<Map<String, dynamic>>> _readAll(int userId) async {
    final db = _database;
    if (db != null) {
      await _ensureLegacyMigration(userId);
      final rows = await db
          .query('transactions', where: 'user_id = ?', whereArgs: [userId]);
      final result = <Map<String, dynamic>>[];
      for (final row in rows) {
        try {
          result.add(Map<String, dynamic>.from(
              jsonDecode(row['payload_json'] as String) as Map));
        } catch (_) {}
      }
      return result;
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_transactionKey(userId));
    if (raw == null) return [];
    try {
      final decoded = jsonDecode(raw) as List;
      return decoded
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _writeAll(
      int userId, List<Map<String, dynamic>> rows) async {
    final db = _database;
    if (db != null) {
      await db.transaction((txn) async {
        await txn
            .delete('transactions', where: 'user_id = ?', whereArgs: [userId]);
        await txn
            .delete('scan_details', where: 'user_id = ?', whereArgs: [userId]);
        for (final row in rows) {
          final localId = (row['local_id'] ?? row['id'] ?? '').toString();
          if (localId.isEmpty) continue;
          await txn.insert(
              'transactions',
              {
                'user_id': userId,
                'local_id': localId,
                'purchased_at': row['purchased_at']?.toString(),
                'created_local_at': row['created_local_at']?.toString(),
                'sync_status': row['sync_status']?.toString() ?? 'synced',
                'payload_json': jsonEncode(row),
              },
              conflictAlgorithm: ConflictAlgorithm.replace);
          if (row['source'] == 'scan' || row['raw_ocr_text'] != null) {
            await txn.insert(
                'scan_details',
                {
                  'user_id': userId,
                  'local_id': localId,
                  'image_path': row['image_path']?.toString(),
                  'ocr_text': (row['raw_ocr_text'] ?? row['description'] ?? '')
                      .toString(),
                  'detection_confidence': double.tryParse(
                      row['detection_confidence']?.toString() ?? ''),
                  'detector_mode': row['detector_mode']?.toString(),
                  'file_type': row['file_type']?.toString(),
                  'payload_json': jsonEncode(row),
                },
                conflictAlgorithm: ConflictAlgorithm.replace);
          }
        }
      });
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_transactionKey(userId), jsonEncode(rows));
  }

  static Future<List<Map<String, dynamic>>> getTransactions(int userId) async {
    final rows = await _readAll(userId);
    final visible =
        rows.where((row) => row['sync_status'] != 'pending_delete').toList();
    visible.sort((a, b) {
      final dateOrder = (b['purchased_at'] ?? '')
          .toString()
          .compareTo((a['purchased_at'] ?? '').toString());
      if (dateOrder != 0) return dateOrder;
      return (b['created_local_at'] ?? '')
          .toString()
          .compareTo((a['created_local_at'] ?? '').toString());
    });
    return visible;
  }

  static Future<List<Map<String, dynamic>>> getPendingTransactions(
      int userId) async {
    final rows = await _readAll(userId);
    final pending = rows
        .where((row) => (row['sync_status'] ?? 'synced') != 'synced')
        .toList();
    pending.sort((a, b) => (a['created_local_at'] ?? '')
        .toString()
        .compareTo((b['created_local_at'] ?? '').toString()));
    return pending;
  }

  static Future<int> getPendingCount(int userId) async =>
      (await getPendingTransactions(userId)).length;

  static String _newLocalId() {
    final random = Random.secure().nextInt(0x7fffffff).toRadixString(16);
    return 'local_${DateTime.now().microsecondsSinceEpoch}_$random';
  }

  static Future<String> addTransaction(
      int userId, Map<String, dynamic> values) {
    return _serialize(userId, () async {
      final rows = await _readAll(userId);
      final localId = _newLocalId();
      final description = (values['description'] ?? '').toString();
      rows.add({
        ...values,
        'description': description.length > 5000
            ? description.substring(0, 5000)
            : description,
        'id': localId,
        'local_id': localId,
        'server_id': null,
        'client_id': localId,
        'local_revision': 1,
        'sync_status': 'pending_create',
        'sync_attempts': 0,
        'sync_error': null,
        'created_local_at': DateTime.now().toIso8601String(),
      });
      await _writeAll(userId, rows);
      return localId;
    });
  }

  static Future<void> updateTransaction(
      int userId, String localId, Map<String, dynamic> values) {
    return _serialize(userId, () async {
      final rows = await _readAll(userId);
      final index = rows.indexWhere((row) => row['local_id'] == localId);
      if (index < 0) return;
      final current = rows[index];
      final revision =
          (int.tryParse(current['local_revision']?.toString() ?? '') ?? 1) + 1;
      final description = (values['description'] ?? '').toString();
      rows[index] = {
        ...current,
        ...values,
        'description': description.length > 5000
            ? description.substring(0, 5000)
            : description,
        'local_revision': revision,
        'sync_status':
            current['server_id'] == null ? 'pending_create' : 'pending_update',
        'sync_error': null,
      };
      await _writeAll(userId, rows);
    });
  }

  static Future<void> deleteTransaction(int userId, String localId) {
    return _serialize(userId, () async {
      final rows = await _readAll(userId);
      final index = rows.indexWhere((row) => row['local_id'] == localId);
      if (index < 0) return;
      final current = rows[index];
      rows[index] = {
        ...current,
        'local_revision':
            (int.tryParse(current['local_revision']?.toString() ?? '') ?? 1) +
                1,
        'sync_status': 'pending_delete',
        'sync_error': null,
      };
      await _writeAll(userId, rows);
    });
  }

  static Future<void> removeTransaction(String localId, int userId) {
    return _serialize(userId, () async {
      final rows = await _readAll(userId);
      final removed =
          rows.where((row) => row['local_id'] == localId).firstOrNull;
      await deleteScanImage(removed?['image_path']?.toString());
      rows.removeWhere((row) => row['local_id'] == localId);
      await _writeAll(userId, rows);
    });
  }

  static Future<void> markSynced({
    required int userId,
    required String localId,
    required int syncedRevision,
    required Map<String, dynamic> serverTransaction,
  }) {
    return _serialize(userId, () async {
      final rows = await _readAll(userId);
      final index = rows.indexWhere((row) => row['local_id'] == localId);
      // Jangan menghidupkan kembali item yang memang sudah tidak ada di penyimpanan lokal.
      if (index < 0) return;

      final current = rows[index];
      final currentRevision =
          int.tryParse(current['local_revision']?.toString() ?? '') ?? 1;
      final currentStatus = current['sync_status']?.toString() ?? 'synced';
      final serverId = serverTransaction['id'] ?? current['server_id'];
      final clientId =
          serverTransaction['client_id'] ?? current['client_id'] ?? localId;

      if (currentStatus == 'pending_delete') {
        // Pengguna menghapus item ketika request create/update masih berjalan.
        // Simpan server_id agar putaran sync berikutnya dapat menghapusnya di server.
        rows[index] = {
          ...current,
          'id': serverId ?? current['id'],
          'server_id': serverId,
          'client_id': clientId,
          'sync_status': 'pending_delete',
          'sync_error': null,
        };
      } else if (currentRevision != syncedRevision) {
        // Item berubah ketika request berjalan. Jangan timpa nilai lokal yang lebih baru.
        rows[index] = {
          ...current,
          'id': serverId ?? current['id'],
          'server_id': serverId,
          'client_id': clientId,
          'sync_status': serverId == null ? 'pending_create' : 'pending_update',
          'sync_error': null,
        };
      } else {
        rows[index] = {
          ...serverTransaction,
          for (final key in [
            'raw_ocr_text',
            'image_path',
            'detector_mode',
            'detection_confidence',
            'file_type'
          ])
            if (serverTransaction[key] == null && current[key] != null)
              key: current[key],
          'id': serverId ?? current['id'],
          'local_id': localId,
          'server_id': serverId,
          'client_id': clientId,
          'local_revision': currentRevision,
          'sync_status': 'synced',
          'sync_error': null,
        };
      }
      await _writeAll(userId, rows);
    });
  }

  static Future<void> markFailed({
    required int userId,
    required String localId,
    required int attemptedRevision,
    required String error,
  }) {
    return _serialize(userId, () async {
      final rows = await _readAll(userId);
      final index = rows.indexWhere((row) => row['local_id'] == localId);
      if (index < 0) return;
      final current = rows[index];
      final currentRevision =
          int.tryParse(current['local_revision']?.toString() ?? '') ?? 1;
      if (currentRevision != attemptedRevision) return;
      rows[index] = {
        ...current,
        'sync_status': 'failed',
        'sync_attempts':
            (int.tryParse(current['sync_attempts']?.toString() ?? '') ?? 0) + 1,
        'sync_error': error,
      };
      await _writeAll(userId, rows);
    });
  }

  static Future<void> mergeRemoteTransactions(
    int userId,
    List<Map<String, dynamic>> remoteRows,
  ) {
    return _serialize(userId, () async {
      final localRows = await _readAll(userId);
      final pendingRows = localRows
          .where((row) => (row['sync_status'] ?? 'synced') != 'synced')
          .toList();
      final syncedRows = <Map<String, dynamic>>[];

      for (final remote in remoteRows) {
        final remoteId = remote['id']?.toString();
        final clientId = remote['client_id']?.toString();
        final pendingMatch = pendingRows
            .where((row) =>
                (remoteId != null &&
                    row['server_id']?.toString() == remoteId) ||
                (clientId != null && row['client_id']?.toString() == clientId))
            .firstOrNull;
        if (pendingMatch != null) continue;

        final old = localRows
            .where((row) => row['server_id']?.toString() == remoteId)
            .firstOrNull;
        final localId = old?['local_id']?.toString() ?? 'server_$remoteId';
        syncedRows.add({
          ...remote,
          for (final key in [
            'raw_ocr_text',
            'image_path',
            'detector_mode',
            'detection_confidence',
            'file_type'
          ])
            if (remote[key] == null && old?[key] != null) key: old![key],
          'id': remote['id'],
          'local_id': localId,
          'server_id': remote['id'],
          'client_id': remote['client_id'] ?? localId,
          'local_revision': old?['local_revision'] ?? 1,
          'sync_status': 'synced',
          'sync_error': null,
        });
      }

      await _writeAll(userId, [...syncedRows, ...pendingRows]);
    });
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
