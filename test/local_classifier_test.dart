import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nota_cerdas/local_classifier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<dynamic> cases;

  setUpAll(() async {
    await LocalClassifier.init();
    final file = File('test/golden/classifier_cases.json');
    cases = jsonDecode(await file.readAsString()) as List<dynamic>;
  });

  test('model dan aturan merek memproses minimal 60 golden cases', () {
    expect(cases.length, greaterThanOrEqualTo(60));
    final failures = <String>[];

    for (var index = 0; index < cases.length; index++) {
      final item = Map<String, dynamic>.from(cases[index] as Map);
      final result = LocalClassifier.classify(
        item['merchant_name'].toString(),
        item['description'].toString(),
      );
      final expected = item['expected_category'].toString();
      final actual = result['suggested_category'].toString();
      if (actual != expected) {
        failures.add(
          '#${index + 1} ${item['case']}: expected=$expected actual=$actual',
        );
      }
    }

    expect(failures, isEmpty, reason: failures.join('\n'));
  });

  test('nama merchant mengalahkan deskripsi item yang berbeda kategori', () {
    final result = LocalClassifier.classify(
      'INDOMARET',
      'nasi ayam, susu, roti dan air mineral',
    );
    expect(result['suggested_category'], 'Belanja');
    expect(result['classifier_mode'], 'merchant_brand_rules_v2');
    expect(result['category_confidence'], greaterThanOrEqualTo(0.95));
  });
}
