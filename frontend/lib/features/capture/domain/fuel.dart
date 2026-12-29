import 'package:decimal/decimal.dart';

import '../../../core/api/generated/odometrix_api.dart';

/// The pump and receipt are authoritative. Only a missing number can be calculated.
class FuelAmounts {
  const FuelAmounts._(this.volume, this.price, this.total, this.calculated);

  final Decimal? volume, price, total;
  final CalculatedEnum calculated;

  static Decimal _divide(Decimal a, Decimal b) => Decimal.fromBigInt((a.shift(6) / b).round()).shift(-6);

  static FuelAmounts? calculate({Decimal? volume, Decimal? price, Decimal? total}) {
    if (volume == null && total == null) return null;
    if (volume != null && volume <= Decimal.zero) return null;
    var calculated = CalculatedEnum.none;
    if (volume != null && price != null && total == null) {
      total = (volume * price).round(scale: 3);
      calculated = CalculatedEnum.total;
    } else if (volume != null && total != null && price == null) {
      price = _divide(total, volume);
      calculated = CalculatedEnum.unitPrice;
    } else if (price != null && total != null && volume == null) {
      if (price == Decimal.zero) return null;
      volume = _divide(total, price);
      calculated = CalculatedEnum.volume;
    }
    if (volume != null && (volume <= Decimal.zero || volume.scale > 6 || volume >= Decimal.one.shift(8))) return null;
    if (price != null && (price < Decimal.zero || price.scale > 6 || price >= Decimal.one.shift(14))) return null;
    if (total != null && (total < Decimal.zero || total.scale > 3 || total >= Decimal.one.shift(14))) return null;
    return FuelAmounts._(volume, price, total, calculated);
  }
}
