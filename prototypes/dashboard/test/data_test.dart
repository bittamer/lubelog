import 'package:flutter_test/flutter_test.dart';
import 'package:odometrix_dashboard_prototype/fixtures.dart';
import 'package:odometrix_dashboard_prototype/format.dart';
import 'package:odometrix_dashboard_prototype/perf.dart';

void main() {
  test('December totals reconcile by vehicle, category and day', () {
    final g = fullGarage;
    expect(g.spendingIn(5), 3064000);
    expect(g.distanceIn(5), 1846);
    expect(g.categories, [1165000, 1628000, 271000]);
    expect(g.days.values.reduce((a, b) => a + b), g.spendingIn(5));
    for (final v in g.vehicles) {
      expect(v.categories.reduce((a, b) => a + b), v.spending[5], reason: v.name);
    }
  });

  test('month to date is compared with the same days last month', () {
    for (final v in fullGarage.vehicles) {
      expect(v.previousSpending, lessThanOrEqualTo(v.spending[4]), reason: v.name);
      expect(v.previousDistance, lessThan(v.distance[4]), reason: v.name);
    }
    expect(change(3064000, fullGarage.previousSpending), '+32%');
  });

  test('due text agrees with odometers and intervals', () {
    int digits(String s) => int.parse(s.replaceAll(RegExp('[^0-9]'), ''));
    for (final v in fullGarage.vehicles) {
      for (final w in v.work.where((w) => w.unit == 'km')) {
        expect(digits(w.due) - v.odometer!, w.remaining, reason: w.title);
        expect(digits(w.left), w.remaining, reason: w.title);
      }
      for (final w in v.work) {
        expect(w.status, w.fraction <= .1 ? Due.soon : Due.ok, reason: '${v.name} ${w.title}');
      }
    }
  });

  test('numbers use Indonesian grouping', () {
    expect(rupiah(3064000), 'Rp 3.064.000');
    expect(number(45.4, 1), '45,4');
    expect(change(471, 612), '−23%');
    expect(change(5, 5), '0%');
  });

  test('late frames are counted against the display interval', () {
    final p = Phase('x', const [1], const [1], const [16.7, 16.6, 16.7, 50, 16.7]);
    expect(p.late, 1);
    expect(p.interval, closeTo(16.7, .1));
    expect(Phase('empty', const [], const [], const []).fps, 0);
  });
}
