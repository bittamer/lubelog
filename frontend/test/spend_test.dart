import 'dart:convert';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix/core/l10n/formats.dart';
import 'package:odometrix/core/l10n/units.dart';
import 'package:odometrix/features/statistics/domain/spend.dart';

void main() {
  const formats = Formats('en', Units());
  final cases = jsonDecode(File('../fixtures/calculations/spend.json').readAsStringSync()) as List<dynamic>;
  for (final c in cases.cast<Map<String, dynamic>>()) {
    test(c['name'] as String, () {
      final costs = RecordedCosts();
      for (final row in (c['records'] as List<dynamic>).cast<Map<String, dynamic>>()) {
        costs.add(row['type'] as String, row['amount'] as String?);
      }
      expect(costs.values.map((v) => v?.toString()), c['totals']);
      final km = Decimal.parse(c['km'] as String);
      expect(costs.rates(formats, 'IDR', km, covered: c['covered'] as bool), [
        for (final rate in c['rates'] as List<dynamic>)
          rate == null ? null : '${formats.money(Decimal.parse(rate as String), 'IDR')}/km',
      ]);
    });
  }
}
