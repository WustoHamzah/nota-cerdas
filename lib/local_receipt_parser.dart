import 'local_classifier.dart';

class LocalReceiptParser {
  static final RegExp _amountPattern = RegExp(
    r'(?<!\d)(?:rp\.?\s*)?(\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{2})?|\d{4,}(?:[.,]\d{2})?|\d{1,3}[.,]\d{2})(?!\d)',
    caseSensitive: false,
  );

  static final List<(RegExp, int)> _totalLabels = [
    (RegExp(r'\bgrand\s+total\b', caseSensitive: false), 100),
    (
      RegExp(r'\btotal\s+(?:belanja|bayar|pembayaran|transaksi)\b',
          caseSensitive: false),
      95
    ),
    (
      RegExp(r'\bjumlah\s+(?:yang\s+)?(?:harus\s+)?dibayar\b',
          caseSensitive: false),
      95
    ),
    (RegExp(r'\bharus\s+dibayar\b', caseSensitive: false), 95),
    (RegExp(r'\bamount\s+due\b', caseSensitive: false), 95),
    (RegExp(r'\bjumlah\s+bayar\b', caseSensitive: false), 90),
    (RegExp(r'\bnett(?:o)?\b', caseSensitive: false), 85),
    (RegExp(r'^\s*total\b', caseSensitive: false), 80),
  ];

  static final RegExp _negativeLabel = RegExp(
    r'\b(?:sub\s*total|subtotal|tunai|cash|paid|kembali|change|diskon|discount|hemat|ppn|pajak|deposit|uang\s+muka)\b',
    caseSensitive: false,
  );

  static final RegExp _paymentTail = RegExp(
    r'\b(?:tunai|cash|paid|kembali|change|diskon|discount|hemat|ppn|pajak|debit|kredit|card|e-money|uang\s+muka)\b',
    caseSensitive: false,
  );

  static int? _parseAmount(String token) {
    var value = token
        .replaceAll(RegExp(r'rp\.?\s*|idr\s*', caseSensitive: false), '')
        .replaceAll(RegExp(r'[^0-9.,]'), '');
    if (value.isEmpty) return null;

    if (value.contains('.') && value.contains(',')) {
      if (value.lastIndexOf(',') > value.lastIndexOf('.')) {
        value = value.substring(0, value.lastIndexOf(',')).replaceAll('.', '');
      } else {
        value = value.substring(0, value.lastIndexOf('.')).replaceAll(',', '');
      }
    } else if (value.contains('.') || value.contains(',')) {
      final separator = value.contains('.') ? '.' : ',';
      final parts = value.split(separator);
      if (parts.length > 1 && parts.last.length == 2) {
        value = parts.take(parts.length - 1).join();
      } else if (parts.length > 1 &&
          parts.skip(1).every((part) => part.length == 3)) {
        value = parts.join();
      } else {
        value = parts.take(parts.length - 1).join();
      }
    }

    final digits = value.replaceAll(RegExp(r'\D'), '');
    final amount = int.tryParse(digits);
    if (amount == null || amount < 100 || amount > 1000000000000) return null;
    return amount;
  }

  static int? _extractTotal(List<String> lines) {
    final candidates = <({int priority, int lineIndex, int amount})>[];

    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      final negative = _negativeLabel.firstMatch(line);
      RegExpMatch? labelMatch;
      var priority = 0;

      for (final candidate in _totalLabels) {
        final match = candidate.$1.firstMatch(line);
        if (match != null) {
          if (negative != null && negative.start <= match.start) break;
          labelMatch = match;
          priority = candidate.$2;
          break;
        }
      }
      if (labelMatch == null) continue;

      var tail = line.substring(labelMatch.end);
      final payment = _paymentTail.firstMatch(tail);
      if (payment != null) tail = tail.substring(0, payment.start);
      final amounts = _amountPattern
          .allMatches(tail)
          .map((match) => _parseAmount(match.group(1)!))
          .whereType<int>()
          .toList();

      if (amounts.isNotEmpty) {
        candidates
            .add((priority: priority, lineIndex: index, amount: amounts.last));
        continue;
      }

      if (index + 1 < lines.length) {
        final nextLine = lines[index + 1];
        if (_negativeLabel.hasMatch(nextLine) ||
            RegExp(r'\b(?:subtotal|tunai|cash|kembali|change|diskon|discount|qty|item)\b',
                    caseSensitive: false)
                .hasMatch(nextLine)) {
          continue;
        }
        final nextAmounts = _amountPattern
            .allMatches(nextLine)
            .map((match) => _parseAmount(match.group(1)!))
            .whereType<int>()
            .toList();
        if (nextAmounts.length == 1) {
          candidates.add((
            priority: priority - 5,
            lineIndex: index,
            amount: nextAmounts.single
          ));
        }
      }
    }

    if (candidates.isEmpty) return null;
    candidates.sort((a, b) {
      final priorityOrder = b.priority.compareTo(a.priority);
      return priorityOrder != 0
          ? priorityOrder
          : a.lineIndex.compareTo(b.lineIndex);
    });
    return candidates.first.amount;
  }

  static String? _extractDate(String text) {
    final ymd =
        RegExp(r'\b(20\d{2})[-/.](\d{1,2})[-/.](\d{1,2})\b').firstMatch(text);
    final dmy =
        RegExp(r'\b(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})\b').firstMatch(text);
    int? year;
    int? month;
    int? day;

    if (ymd != null) {
      year = int.tryParse(ymd.group(1)!);
      month = int.tryParse(ymd.group(2)!);
      day = int.tryParse(ymd.group(3)!);
    } else if (dmy != null) {
      day = int.tryParse(dmy.group(1)!);
      month = int.tryParse(dmy.group(2)!);
      year = int.tryParse(dmy.group(3)!);
      if (year != null && year < 100) year += 2000;
    } else {
      const months = {
        'jan': 1,
        'januari': 1,
        'feb': 2,
        'februari': 2,
        'mar': 3,
        'maret': 3,
        'apr': 4,
        'april': 4,
        'mei': 5,
        'may': 5,
        'jun': 6,
        'juni': 6,
        'jul': 7,
        'juli': 7,
        'agu': 8,
        'agustus': 8,
        'sep': 9,
        'september': 9,
        'okt': 10,
        'oktober': 10,
        'nov': 11,
        'november': 11,
        'des': 12,
        'desember': 12,
      };
      final named = RegExp(r'\b(\d{1,2})\s+([A-Za-z]+)\s+(20\d{2})\b',
              caseSensitive: false)
          .firstMatch(text);
      if (named != null) {
        day = int.tryParse(named.group(1)!);
        month = months[named.group(2)!.toLowerCase()];
        year = int.tryParse(named.group(3)!);
      }
    }

    if (year == null || month == null || day == null) return null;
    try {
      final parsed = DateTime(year, month, day);
      final now = DateTime.now();
      if (parsed.year != year || parsed.month != month || parsed.day != day) {
        return null;
      }
      if (parsed.isAfter(DateTime(now.year, now.month, now.day))) {
        return null;
      }
      return '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> parse(String text) {
    final rawText = text.trim();
    final lines = rawText
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim().replaceAll(RegExp(r'\s+'), ' '))
        .where((line) => line.isNotEmpty)
        .toList();

    var merchant = '';
    String? firstCandidate;
    final ignoredMerchantLine = RegExp(
      r'\b(?:struk|receipt|invoice|nota|tanggal|date|kasir|cashier|telp|no\s*telp|alamat|address|npwp|customer|terima\s+kasih|thank\s+you|total|subtotal|pajak|tax)\b',
      caseSensitive: false,
    );

    // Cari alias merchant yang dikenal di beberapa baris teratas terlebih dahulu.
    // Ini menghindari header generik atau salah baca OCR mengalahkan nama toko.
    for (final line in lines.take(12)) {
      if (ignoredMerchantLine.hasMatch(line)) continue;
      final candidate = line
          .replaceAll(RegExp(r'[^A-Za-z0-9 ]'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (candidate.length < 3 || RegExp(r'^\d+$').hasMatch(candidate)) {
        continue;
      }

      final canonical = LocalClassifier.canonicalizeMerchantName(candidate);
      if (canonical != candidate) {
        merchant = canonical;
        break;
      }
      firstCandidate ??= candidate;
    }

    if (merchant.isEmpty && firstCandidate != null) {
      merchant = LocalClassifier.canonicalizeMerchantName(firstCandidate);
    }

    final total = _extractTotal(lines);
    final purchasedAt = _extractDate(rawText);
    final classification = LocalClassifier.classify(merchant, rawText);
    final description =
        rawText.length > 5000 ? rawText.substring(0, 5000) : rawText;

    return {
      'merchant_name': merchant,
      'description': description,
      // Jangan mengarang tanggal transaksi jika OCR tidak menemukannya.
      'purchased_at': purchasedAt ?? '',
      'total_rupiah': total ?? 0,
      ...classification,
      'needs_review': merchant.isEmpty ||
          total == null ||
          purchasedAt == null ||
          (classification['category_confidence'] as num) < 0.35,
      'raw_ocr_text':
          rawText.length > 12000 ? rawText.substring(0, 12000) : rawText,
    };
  }
}
