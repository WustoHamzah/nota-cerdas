import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';

class LocalClassifier {
  LocalClassifier._();

  static Map<String, dynamic>? _model;
  static bool _initialized = false;

  static const Map<String, String> _specialFold = {
    'à': 'a',
    'á': 'a',
    'â': 'a',
    'ã': 'a',
    'ä': 'a',
    'å': 'a',
    'ā': 'a',
    'ă': 'a',
    'ą': 'a',
    'æ': 'ae',
    'ç': 'c',
    'ć': 'c',
    'ĉ': 'c',
    'ċ': 'c',
    'č': 'c',
    'ď': 'd',
    'đ': 'd',
    'ð': 'd',
    'è': 'e',
    'é': 'e',
    'ê': 'e',
    'ë': 'e',
    'ē': 'e',
    'ĕ': 'e',
    'ė': 'e',
    'ę': 'e',
    'ě': 'e',
    'ì': 'i',
    'í': 'i',
    'î': 'i',
    'ï': 'i',
    'ĩ': 'i',
    'ī': 'i',
    'ĭ': 'i',
    'į': 'i',
    'ı': 'i',
    'ñ': 'n',
    'ń': 'n',
    'ņ': 'n',
    'ň': 'n',
    'ò': 'o',
    'ó': 'o',
    'ô': 'o',
    'õ': 'o',
    'ö': 'o',
    'ø': 'o',
    'ō': 'o',
    'ŏ': 'o',
    'ő': 'o',
    'œ': 'oe',
    'ŕ': 'r',
    'ŗ': 'r',
    'ř': 'r',
    'ś': 's',
    'ŝ': 's',
    'ş': 's',
    'š': 's',
    'ß': 'ss',
    'ţ': 't',
    'ť': 't',
    'ŧ': 't',
    'þ': 'th',
    'ù': 'u',
    'ú': 'u',
    'û': 'u',
    'ü': 'u',
    'ũ': 'u',
    'ū': 'u',
    'ŭ': 'u',
    'ů': 'u',
    'ű': 'u',
    'ų': 'u',
    'ŵ': 'w',
    'ý': 'y',
    'ÿ': 'y',
    'ŷ': 'y',
    'ź': 'z',
    'ż': 'z',
    'ž': 'z',
  };

  static const Map<String, List<String>> _merchantBrandRules = {
    'Makanan & Minuman': [
      'kfc',
      'starbucks',
      'mcdonalds',
      'mc donalds',
      'mixue',
      'chatime',
      'jco',
      'grabfood',
      'gofood',
      'hokben',
      'solaria',
      'richeese factory',
      'burger king',
      'pizza hut',
      'kopi kenangan',
      'fore coffee',
      'mie gacoan',
      'yoshinoya',
      'aqua',
    ],
    'Transportasi': [
      'grab',
      'gojek',
      'maxim',
      'bluebird',
      'pertamina',
      'shell',
      'transjakarta',
      'kai',
      'damri',
      'mypertamina',
      'grab bike',
      'grabcar',
      'go ride',
      'go car',
    ],
    'Belanja': [
      'indomaret',
      'indomarft',
      'indomarf',
      'alfamart',
      'alfamidi',
      'superindo',
      'hypermart',
      'tokopedia',
      'shopee',
      'lazada',
      'blibli',
      'uniqlo',
      'zara',
      'ruparupa',
      'ace hardware',
      'ace',
      'gramedia',
      'electronic city',
      'matahari',
      'sociolla',
    ],
    'Kesehatan': [
      'kimia farma',
      'guardian',
      'watsons',
      'halodoc',
      'alodokter',
      'apotek',
      'apotik',
      'rumah sakit',
      'klinik',
      'tolak angin',
    ],
    'Tagihan & Utilitas': [
      'pln',
      'pdam',
      'indihome',
      'telkom',
      'telkomsel',
      'biznet',
      'myrepublik',
      'xl center',
      'axis center',
    ],
    'Hiburan': [
      'xxi',
      'cgv',
      'netflix',
      'spotify',
      'youtube premium',
      'steam',
      'playstation',
      'disney plus',
      'vidio',
      'viu',
    ],
    'Pendidikan': [
      'ruangguru',
      'zenius',
      'udemy',
      'coursera',
      'skill academy',
      'gramedia digital education',
    ],
    'Rumah Tangga': [
      'ikea',
      'informa',
      'depo bangunan',
      'mitra10',
      'mr diy',
    ],
    'Lainnya': [
      'fotokopi',
      'notaris',
      'kantor pos',
      'jasa ekspedisi',
      'hair salon',
      'salon kecantikan',
    ],
  };

  static const Map<String, List<String>> _merchantOcrAliases = {
    'Alfamart': [
      'alfamart',
      'attamart',
      'attamart nn',
      'attamart n n',
      'attamart minimarket',
      'attamart mini market',
      'attamartt',
      'attamartt nn',
      'alfamart nn',
      'alfamart n n',
      'alfamartt',
      'alfamartt nn',
      'alfamart minimarket',
      'alfamart mini market',
      'alfamart ritel',
    ],
    'Indomaret': [
      'indomaret',
      'indomarft',
      'indomarf',
      'indomaref',
      'indomarett',
      'indomaret point',
      'indomaret fresh',
    ],
    'Alfamidi': ['alfamidi', 'alfamidy', 'alfamidi supermarket'],
    'Superindo': ['superindo', 'super ind0', 'superindo supermarket'],
    'Hypermart': ['hypermart', 'hyper mart', 'hyperm art'],
  };

  static const Map<String, List<String>> _rules = {
    'Makanan & Minuman': [
      'warteg',
      'restoran',
      'restaurant',
      'rumah makan',
      'cafe',
      'kafe',
      'coffee',
      'kopi',
      'bakso',
      'mie',
      'mi ayam',
      'nasi',
      'ayam geprek',
      'pizza',
      'burger',
      'sate',
      'soto',
      'martabak',
      'roti',
      'minuman',
      'makanan',
      'food',
      'drink',
      'gofood',
      'grabfood',
      'kfc',
      'starbucks',
      'mcdonalds',
      'mixue',
      'chatime',
      'jco',
      'air mineral',
      'es teh',
    ],
    'Transportasi': [
      'pertamina',
      'spbu',
      'bensin',
      'bbm',
      'shell',
      'pertamax',
      'solar',
      'parkir',
      'tol',
      'gojek',
      'grabbike',
      'goride',
      'angkot',
      'bus',
      'kereta',
      'travel',
      'tiket pesawat',
      'transport',
      'bengkel',
      'ojek',
      'taksi',
      'krl',
      'commuter line',
      'e toll',
      'grabcar',
      'bluebird',
    ],
    'Belanja': [
      'indomaret',
      'alfamart',
      'alfamidi',
      'superindo',
      'hypermart',
      'tokopedia',
      'shopee',
      'lazada',
      'blibli',
      'marketplace',
      'uniqlo',
      'zara',
      'minimarket',
      'supermarket',
      'pakaian',
      'sepatu',
      'elektronik',
      'gramedia',
      'electronic city',
      'ruparupa',
      'ace hardware',
    ],
    'Kesehatan': [
      'apotek',
      'apotik',
      'kimia farma',
      'guardian',
      'watsons',
      'rumah sakit',
      'klinik',
      'dokter',
      'laboratorium',
      'obat',
      'medical',
      'kesehatan',
      'vitamin',
      'tolak angin',
      'resep dokter',
    ],
    'Tagihan & Utilitas': [
      'pln',
      'listrik',
      'pdam',
      'indihome',
      'telkom',
      'pulsa',
      'paket data',
      'token listrik',
      'tagihan',
      'iuran bpjs',
      'wifi',
      'wi fi',
      'internet',
      'pascabayar',
      'operator seluler',
    ],
    'Hiburan': [
      'bioskop',
      'cinema',
      'xxi',
      'cgv',
      'netflix',
      'spotify',
      'youtube premium',
      'game',
      'steam',
      'playstation',
      'konser',
      'rekreasi',
      'tiket wisata',
      'hiburan',
      'karaoke',
      'disney plus',
      'billiard',
      'bowling',
    ],
    'Pendidikan': [
      'sekolah',
      'kampus',
      'universitas',
      'kuliah',
      'spp',
      'kursus',
      'bimbel',
      'buku pelajaran',
      'alat tulis sekolah',
      'pendidikan',
      'perpustakaan',
      'sertifikasi',
      'les',
      'praktikum',
      'ujian',
    ],
    'Rumah Tangga': [
      'toko bangunan',
      'material bangunan',
      'furniture',
      'mebel',
      'perabot',
      'gas elpiji',
      'gas lpg',
      'detergen',
      'sabun cuci',
      'peralatan rumah',
      'kebersihan rumah',
      'perlengkapan rumah',
      'peralatan dapur',
    ],
    'Lainnya': [
      'fotokopi',
      'materai',
      'notaris',
      'donasi',
      'sedekah',
      'biaya admin bank',
      'administrasi bank',
      'transfer antarbank',
      'biaya pos',
      'pengurusan surat',
      'salon',
      'hair salon',
    ],
  };

  static const List<String> _categoryOrder = [
    'Makanan & Minuman',
    'Transportasi',
    'Belanja',
    'Kesehatan',
    'Tagihan & Utilitas',
    'Hiburan',
    'Pendidikan',
    'Rumah Tangga',
    'Lainnya',
  ];

  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final raw = await rootBundle.loadString(
        'assets/models/expense_nb_model.json',
      );
      final decoded = jsonDecode(raw);
      if (decoded is Map &&
          decoded['model_version'] == 'multinomial_nb_v1' &&
          decoded['vocabulary'] is Map &&
          decoded['classes'] is List &&
          decoded['feature_log_prob'] is List) {
        _model = Map<String, dynamic>.from(decoded);
      }
    } catch (_) {
      // Aplikasi tetap berfungsi dengan fallback aturan bila aset model gagal dibaca.
      _model = null;
    }
  }

  static String _normalize(String input) {
    var value = input.toLowerCase().replaceAll('&', ' and ');
    value = value.replaceAll(RegExp("[’'‘ʼ＇`´]"), '');

    final buffer = StringBuffer();
    for (final rune in value.runes) {
      final character = String.fromCharCode(rune);
      buffer.write(_specialFold[character] ?? character);
    }

    return buffer
        .toString()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static String canonicalizeMerchantName(String merchant) {
    final cleaned = merchant.trim().replaceAll(RegExp(r'\s+'), ' ');
    var normalized = _normalize(cleaned);
    if (normalized.isEmpty) return '';

    for (final prefix in ['toko', 'minimarket', 'market']) {
      if (normalized.startsWith('$prefix ')) {
        normalized = normalized.substring(prefix.length + 1).trim();
        break;
      }
    }

    for (final entry in _merchantOcrAliases.entries) {
      for (final alias in entry.value) {
        final candidate = _normalize(alias);
        if (normalized == candidate || normalized.startsWith('$candidate ')) {
          return entry.key;
        }
      }
    }

    return cleaned.length > 200 ? cleaned.substring(0, 200) : cleaned;
  }

  static List<String> _tokens(String text) {
    final normalized = _normalize(text);
    if (normalized.isEmpty) return const [];
    final words = normalized.split(' ');
    final result = <String>[...words];
    for (var index = 0; index + 1 < words.length; index++) {
      result.add('${words[index]}_${words[index + 1]}');
    }
    return result;
  }

  static bool _containsPhrase(String text, String phrase) {
    final normalizedText = _normalize(text);
    final normalizedPhrase = _normalize(phrase);
    if (normalizedText.isEmpty || normalizedPhrase.isEmpty) return false;
    return ' $normalizedText '.contains(' $normalizedPhrase ');
  }

  static Map<String, dynamic> classify(String merchant, String description) {
    final canonicalMerchant = canonicalizeMerchantName(merchant);
    final merchantMatch = _classifyMerchantBrand(canonicalMerchant);
    if (merchantMatch != null) return merchantMatch;

    final model = _model;
    if (model != null) {
      final result = _classifyWithModel(
        model,
        canonicalMerchant,
        description,
      );
      if (result != null) return result;
    }
    return _classifyWithRules(canonicalMerchant, description);
  }

  static Map<String, dynamic>? _classifyMerchantBrand(String merchant) {
    for (final entry in _merchantBrandRules.entries) {
      if (entry.value.any((brand) => _containsPhrase(merchant, brand))) {
        return {
          'suggested_category': entry.key,
          'category_confidence': 0.97,
          'classifier_mode': 'merchant_brand_rules_v2',
        };
      }
    }
    return null;
  }

  static Map<String, dynamic>? _classifyWithModel(
    Map<String, dynamic> model,
    String merchant,
    String description,
  ) {
    try {
      final vocabulary = Map<String, dynamic>.from(model['vocabulary'] as Map);
      final classes =
          (model['classes'] as List).map((e) => e.toString()).toList();
      final priors = (model['class_log_prior'] as List)
          .map((e) => (e as num).toDouble())
          .toList();
      final featureLogProb = (model['feature_log_prob'] as List)
          .map(
              (row) => (row as List).map((e) => (e as num).toDouble()).toList())
          .toList();

      if (classes.isEmpty ||
          priors.length != classes.length ||
          featureLogProb.length != classes.length) {
        return null;
      }

      final counts = <int, int>{};
      for (final token in _tokens('$merchant $description')) {
        final index = vocabulary[token];
        if (index is int) counts[index] = (counts[index] ?? 0) + 1;
      }
      if (counts.isEmpty) return null;

      final scores = <double>[];
      for (var classIndex = 0; classIndex < classes.length; classIndex++) {
        var score = priors[classIndex];
        for (final entry in counts.entries) {
          if (entry.key >= 0 && entry.key < featureLogProb[classIndex].length) {
            score += entry.value * featureLogProb[classIndex][entry.key];
          }
        }
        scores.add(score);
      }

      var maxScore = scores.first;
      for (final score in scores.skip(1)) {
        if (score > maxScore) maxScore = score;
      }
      final exponentials =
          scores.map((score) => math.exp(score - maxScore)).toList();
      final denominator =
          exponentials.fold<double>(0, (sum, value) => sum + value);
      if (denominator <= 0) return null;
      final probabilities =
          exponentials.map((value) => value / denominator).toList();

      var bestIndex = 0;
      for (var index = 1; index < probabilities.length; index++) {
        if (probabilities[index] > probabilities[bestIndex]) {
          bestIndex = index;
        }
      }

      return {
        'suggested_category': classes[bestIndex],
        'category_confidence':
            double.parse(probabilities[bestIndex].toStringAsFixed(4)),
        'classifier_mode':
            model['model_version']?.toString() ?? 'multinomial_nb_v1',
      };
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> _classifyWithRules(
    String merchant,
    String description,
  ) {
    final normalizedText = _normalize('$merchant $description');
    final padded = ' $normalizedText ';
    final merchantWords = _normalize(merchant).split(' ').toSet();

    final scores = <String, int>{};
    for (final entry in _rules.entries) {
      var score = 0;
      for (final phrase in entry.value) {
        final normalizedPhrase = _normalize(phrase);
        if (normalizedPhrase.isNotEmpty &&
            padded.contains(' $normalizedPhrase ')) {
          score += normalizedPhrase.split(' ').length == 1 &&
                  merchantWords.contains(normalizedPhrase)
              ? 3
              : 2;
        }
      }
      if (score > 0) scores[entry.key] = score;
    }

    if (scores.isEmpty) {
      return {
        'suggested_category': 'Lainnya',
        'category_confidence': 0.20,
        'classifier_mode': 'rule_fallback_v3',
      };
    }

    final ranked = scores.entries.toList()
      ..sort((a, b) {
        final scoreOrder = b.value.compareTo(a.value);
        if (scoreOrder != 0) return scoreOrder;
        return _categoryOrder
            .indexOf(a.key)
            .compareTo(_categoryOrder.indexOf(b.key));
      });
    final best = ranked.first;
    final second = ranked.length > 1 ? ranked[1].value : 0;
    var confidence = (0.50 + best.value * 0.08).clamp(0.0, 0.90).toDouble();
    if (second > 0 && best.value - second <= 1) {
      confidence = math.min(confidence, 0.58).toDouble();
    }

    return {
      'suggested_category': best.key,
      'category_confidence': double.parse(confidence.toStringAsFixed(2)),
      'classifier_mode': 'rule_fallback_v3',
    };
  }
}
