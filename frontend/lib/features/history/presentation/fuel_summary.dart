import 'package:decimal/decimal.dart';

import '../../../core/api/generated/odometrix_api.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_database.dart';

/// Show the original unit and precision, including fractions smaller than a currency's display unit.
String fuelSummary(LocalRecord record, Fuel fuel, Strings s, Formats formats, {bool detailed = false}) {
  final unit = fuel.unit == UnitEnum.litre ? 'L' : 'gal';
  String exact(String raw) => formats.write(Decimal.parse(raw));
  String amount(String value, CalculatedEnum field) =>
      field == fuel.calculated ? '$value (${s.fuelCalculated})' : value;
  return [
    if (fuel.grade.isNotEmpty) fuel.grade,
    if (record.totalAmount case final total?) amount('${record.currency} ${exact(total)}', CalculatedEnum.total),
    if (fuel.volume case final volume?) amount('${exact(volume)} $unit', CalculatedEnum.volume),
    if (detailed && fuel.unitPrice != null)
      amount('${record.currency} ${exact(fuel.unitPrice!)}/$unit', CalculatedEnum.unitPrice),
    if (detailed) ...[
      switch (fuel.fill) {
        FillEnum.full => s.fillFull,
        FillEnum.partial => s.fillPartial,
        _ => s.fillUnknown,
      },
      if (fuel.missed) s.fuelMissed,
      if (fuel.station.isNotEmpty) fuel.station,
    ],
  ].join(' · ');
}
