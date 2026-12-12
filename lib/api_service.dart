import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

class ApiService {
  ApiService._();

  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const String _definedBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const Duration _timeout = Duration(seconds: 25);
  static String? _memoryToken;

  static String get baseUrl {
    if (_definedBaseUrl.trim().isNotEmpty) {
      return _definedBaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    }
    if (kIsWeb) return 'http://127.0.0.1:8000';
    
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        // ⚠️ PENTING UNTUK ANDROID ⚠️
        // Jika pakai EMULATOR Android Studio, gunakan: 'http://10.0.2.2:8000'
        // Jika pakai HP FISIK, ganti dengan IP Address Komputer kamu (contoh di bawah):
        return 'http://192.168.1.5:8000'; 
        
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
      case TargetPlatform.linux:
      case TargetPlatform.fuchsia:
        return 'http://127.0.0.1:8000';
    }
  }

  static Future<String?> getToken() async {
    if (_memoryToken != null && _memoryToken!.isNotEmpty) return _memoryToken;
    try {
      return await _secureStorage.read(key: 'access_token');
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveToken(String token) async {
    _memoryToken = token;
    await _secureStorage.write(key: 'access_token', value: token);
  }

  static Future<void> clearToken() async {
    _memoryToken = null;
    try {
      await _secureStorage.delete(key: 'access_token');
    } catch (_) {}
  }

  static Future<Map<String, String>> _headers({
    bool authenticated = true,
  }) async {
    final headers = <String, String>{'Accept': 'application/json'};
    if (authenticated) {
      final token = await getToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  static String _message(dynamic body, int statusCode) {
    if (body is Map) {
      final detail = body['detail'] ?? body['message'] ?? body['error'];
      if (detail is String && detail.trim().isNotEmpty) return detail;
      if (detail is List) {
        return detail
            .map((e) => e is Map ? (e['msg'] ?? e).toString() : e.toString())
            .join('\n');
      }
    }
    if (statusCode == 401) return 'Sesi berakhir. Silakan login kembali.';
    if (statusCode == 409) return 'Email sudah terdaftar.';
    return 'Permintaan gagal (HTTP $statusCode).';
  }

  static dynamic _decode(String body) {
    if (body.trim().isEmpty) return <String, dynamic>{};
    try {
      return jsonDecode(body);
    } catch (_) {
      return body;
    }
  }

  static Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String>? query,
    bool authenticated = true,
  }) async {
    try {
      final uri = Uri.parse('$baseUrl$path').replace(queryParameters: query);
      final headers = await _headers(authenticated: authenticated);
      headers['Content-Type'] = 'application/json; charset=utf-8';
      late http.Response response;
      
      switch (method) {
        case 'GET':
          response = await http.get(uri, headers: headers).timeout(_timeout);
          break;
        case 'POST':
          response = await http
              .post(uri, headers: headers, body: jsonEncode(body ?? {}))
              .timeout(_timeout);
          break;
        case 'PUT':
          response = await http
              .put(uri, headers: headers, body: jsonEncode(body ?? {}))
              .timeout(_timeout);
          break;
        case 'DELETE':
          response = await http.delete(uri, headers: headers).timeout(_timeout);
          break;
        default:
          return {'success': false, 'message': 'Metode HTTP tidak didukung.'};
      }
      
      final decoded = _decode(response.body);
      final ok = response.statusCode >= 200 && response.statusCode < 300;
      
      return {
        'success': ok,
        'status_code': response.statusCode,
        'data': decoded,
        if (response.statusCode == 401) 'auth_expired': true,
        if (!ok) 'message': _message(decoded, response.statusCode),
      };
    } catch (error) {
      return {
        'success': false,
        'status_code': 0,
        'message':
            'Tidak dapat terhubung ke server. Data lokal tetap aman. ($error)',
      };
    }
  }

  static Future<Map<String, dynamic>> health() =>
      _request('GET', '/health', authenticated: false);

  static Future<Map<String, dynamic>> register({
    required String nama,
    required String email,
    required String password,
  }) async {
    final result = await _request(
      'POST',
      '/api/auth/register',
      authenticated: false,
      body: {'name': nama, 'email': email, 'password': password},
    );
    if (!result['success']) return result;
    final data = Map<String, dynamic>.from(result['data'] as Map);
    return {
      ...result,
      'user': data['user'],
      'access_token': data['access_token'],
      'message': 'Akun berhasil dibuat.'
    };
  }

  static Future<Map<String, dynamic>> login({
    required String email,
    required String password,
    bool rememberMe = true,
  }) async {
    final result = await _request(
      'POST',
      '/api/auth/login',
      authenticated: false,
      body: {'email': email, 'password': password},
    );
    if (!result['success']) return result;
    final data = Map<String, dynamic>.from(result['data'] as Map);
    final token = data['access_token']?.toString();
    if (token == null || token.isEmpty) {
      return {
        'success': false,
        'message': 'Server tidak mengirim token login.'
      };
    }
    if (rememberMe) {
      await saveToken(token);
    } else {
      _memoryToken = token;
      try {
        await _secureStorage.delete(key: 'access_token');
      } catch (_) {}
    }
    final user = Map<String, dynamic>.from(data['user'] as Map);
    return {
      ...result,
      'user': user,
      'access_token': token,
      'message': 'Login berhasil.'
    };
  }

  static Future<Map<String, dynamic>> getMe() =>
      _request('GET', '/api/auth/me');

  static Future<Map<String, dynamic>> getCategories() =>
      _request('GET', '/api/categories');

  static Future<Map<String, dynamic>> getDashboard(String month) =>
      _request('GET', '/api/dashboard', query: {'month': month});

  static Future<Map<String, dynamic>> getTransactions({
    String? month,
    int? categoryId,
    int limit = 500,
    int offset = 0,
  }) {
    final query = <String, String>{
      'limit': limit.toString(),
      'offset': offset.toString(),
    };
    if (month != null && month.isNotEmpty) query['month'] = month;
    if (categoryId != null) query['category_id'] = '$categoryId';
    return _request('GET', '/api/transactions', query: query);
  }

  static Future<Map<String, dynamic>> createTransaction(
          Map<String, dynamic> transaction) =>
      _request('POST', '/api/transactions', body: transaction);

  static Future<Map<String, dynamic>> updateTransaction({
    required int transactionId,
    required Map<String, dynamic> transaction,
  }) =>
      _request('PUT', '/api/transactions/$transactionId', body: transaction);

  static Future<Map<String, dynamic>> deleteTransaction(int transactionId) =>
      _request('DELETE', '/api/transactions/$transactionId');

  static Future<Map<String, dynamic>> classifyText({
    required String merchantName,
    required String description,
  }) =>
      _request('POST', '/api/classify-text', body: {
        'merchant_name': merchantName,
        'description': description,
      });

  static Future<Map<String, dynamic>> detectReceipt({
    required Uint8List bytes,
    required String fileName,
  }) async {
    try {
      final uri = Uri.parse('$baseUrl/api/scan-receipt/detect');
      final request = http.MultipartRequest('POST', uri);
      request.headers.addAll(await _headers());
      request.files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: fileName),
      );
      final streamed =
          await request.send().timeout(const Duration(seconds: 20));
      final response = await http.Response.fromStream(streamed);
      final decoded = _decode(response.body);
      final ok = response.statusCode >= 200 && response.statusCode < 300;
      return {
        'success': ok,
        'status_code': response.statusCode,
        'data': decoded,
        if (response.statusCode == 401) 'auth_expired': true,
        if (!ok) 'message': _message(decoded, response.statusCode),
      };
    } catch (error) {
      return {
        'success': false,
        'status_code': 0,
        'message':
            'Layanan YOLO tidak tersedia. OCR lokal tetap dapat digunakan. ($error)',
      };
    }
  }

  static Future<Map<String, dynamic>> renderPdf({
    required Uint8List bytes,
    required String fileName,
  }) async {
    try {
      final uri = Uri.parse('$baseUrl/api/scan-receipt/render-pdf');
      final request = http.MultipartRequest('POST', uri);
      request.headers.addAll(await _headers());
      request.files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: fileName),
      );
      final streamed =
          await request.send().timeout(const Duration(seconds: 30));
      final response = await http.Response.fromStream(streamed);
      final decoded = _decode(response.body);
      final ok = response.statusCode >= 200 && response.statusCode < 300;
      return {
        'success': ok,
        'status_code': response.statusCode,
        'data': decoded,
        if (response.statusCode == 401) 'auth_expired': true,
        if (!ok) 'message': _message(decoded, response.statusCode),
      };
    } catch (error) {
      return {
        'success': false,
        'status_code': 0,
        'message': 'PDF tidak dapat diproses. Pastikan backend aktif. ($error)',
      };
    }
  }

  static Future<Map<String, dynamic>> scanReceipt({
    required Uint8List bytes,
    required String fileName,
  }) async {
    try {
      final uri = Uri.parse('$baseUrl/api/scan-receipt');
      final request = http.MultipartRequest('POST', uri);
      final headers = await _headers();
      request.headers.addAll(headers);
      request.files
          .add(http.MultipartFile.fromBytes('file', bytes, filename: fileName));
      final streamed =
          await request.send().timeout(const Duration(seconds: 45));
      final response = await http.Response.fromStream(streamed);
      final decoded = _decode(response.body);
      final ok = response.statusCode >= 200 && response.statusCode < 300;
      return {
        'success': ok,
        'status_code': response.statusCode,
        'data': decoded,
        if (response.statusCode == 401) 'auth_expired': true,
        if (!ok) 'message': _message(decoded, response.statusCode),
      };
    } catch (error) {
      return {
        'success': false,
        'status_code': 0,
        'message': 'Scan server tidak tersedia. ($error)'
      };
    }
  }
}