import 'dart:convert';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix/features/capture/domain/fuel.dart';

void main() {
  for (final example in jsonDecode(File('../fixtures/calculations/fuel.json').readAsStringSync()) as List<dynamic>) {
    test('calculate ${example["calculated"]} from $example', () {
      Decimal? input(String name) => example["calculated"] == name ? null : Decimal.parse(example[name] as String);
      final amounts = FuelAmounts.calculate(
        volume: input("volume"),
        price: input("unit_price"),
        total: input("total"),
      )!;
      expect(amounts.calculated.value, example["calculated"]);
      expect(amounts.volume.toString(), example["volume"]);
      expect(amounts.price.toString(), example["unit_price"]);
      expect(amounts.total.toString(), example["total"]);
    });
  }
}
