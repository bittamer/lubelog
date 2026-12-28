import 'art.dart';
import 'art_data.g.dart';

// Deterministic synthetic data. Today is 28 December 2026 in every fixture.
// Totals follow the approved study. Figures for 1–28 November are added so
// month-to-date values compare with the equivalent elapsed period.

const today = 28;
const daysInMonth = 31;
const months = ['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const categoryNames = ['Fuel', 'Maintenance', 'Other'];

enum Due { over, soon, ok }

class Work {
  const Work(
    this.icon,
    this.title,
    this.status,
    this.left,
    this.due, {
    this.short,
    this.remaining = 0,
    this.interval = 1,
    this.unit = 'km',
  });
  final Art icon;
  final String title, left, due, unit;
  final String? short;
  final Due status;
  final int remaining, interval;
  double get fraction => (remaining / interval).clamp(0, 1).toDouble();
}

class Entry {
  const Entry(this.icon, this.title, this.detail, this.date, this.amount);
  final Art icon;
  final String title, detail, date;
  final int amount;
}

class Vehicle {
  const Vehicle({
    required this.name,
    required this.fullName,
    required this.art,
    required this.slot,
    this.plate,
    this.odometer,
    this.spending = const [],
    this.distance = const [],
    this.efficiency = const [],
    this.categories = const [],
    this.previousSpending = 0,
    this.previousDistance = 0,
    this.chartTop = 800000,
    this.efficiencyScale = (43, 46),
    this.overdue,
    required this.work,
    required this.log,
  });

  final String name, fullName;
  final Art art;

  /// Index of the vehicle's colour.
  final int slot;
  final String? plate;
  final int? odometer;

  /// Rupiah and kilometres for each of [months]. December is month to date.
  final List<int> spending, distance;
  final List<double> efficiency;
  final List<int> categories;

  /// Totals for 1–28 November.
  final int previousSpending, previousDistance;
  final int chartTop;
  final (int, int) efficiencyScale;
  final Work? overdue;
  final List<Work> work;
  final List<Entry> log;
}

class Garage {
  const Garage(this.name, this.vehicles, {this.days = const {}, this.recent = const []});
  final String name;
  final List<Vehicle> vehicles;

  /// Recorded spending by day of December.
  final Map<int, int> days;

  /// Vehicle index and entry index of the newest records.
  final List<(int, int)> recent;

  int _sum(int Function(Vehicle) f) => vehicles.fold(0, (a, v) => a + f(v));
  int spendingIn(int month) => _sum((v) => v.spending[month]);
  int distanceIn(int month) => _sum((v) => v.distance[month]);
  int get previousSpending => _sum((v) => v.previousSpending);
  int get previousDistance => _sum((v) => v.previousDistance);
  List<int> get categories => [for (var i = 0; i < 3; i++) _sum((v) => v.categories[i])];
}

final fullGarage = Garage(
  'Rumah Dago garage',
  [
    Vehicle(
      name: 'Avanza',
      fullName: 'Toyota Avanza 1.5 G',
      art: avanza,
      slot: 0,
      plate: 'D 1482 AFK',
      odometer: 48612,
      spending: const [1180000, 1240000, 1010000, 2560000, 1640000, 2390000],
      distance: const [780, 845, 702, 1120, 762, 842],
      efficiency: const [11.2, 11.5, 11.3, 11.9, 11.6, 11.8],
      categories: const [890000, 1285000, 215000],
      previousSpending: 1560000,
      previousDistance: 702,
      chartTop: 4000000,
      efficiencyScale: (10, 13),
      work: [
        Work(iconOil, 'Periodic service', Due.ok, '1.388 km left', 'Due at 50.000 km', remaining: 1388, interval: 6000),
        Work(
          iconTax,
          'Annual vehicle tax (STNK)',
          Due.soon,
          '12 days left',
          'Due 9 Jan 2027',
          short: 'Annual tax (STNK)',
          remaining: 12,
          interval: 365,
          unit: 'days',
        ),
        Work(iconBrake, 'Brake fluid', Due.ok, '214 days left', 'Due 30 Jul 2027', remaining: 214, interval: 730, unit: 'days'),
      ],
      log: [
        Entry(iconFuel, 'Fill-up', '34,8 L Pertamax', '26 Dec', 435000),
        Entry(iconTax, 'Parking and tolls', 'Bandung to Jakarta', '24 Dec', 95000),
        Entry(iconCare, 'Periodic service', 'Auto2000', '23 Dec', 1285000),
      ],
    ),
    Vehicle(
      name: 'XSR 155',
      fullName: 'Yamaha XSR 155',
      art: xsr,
      slot: 1,
      plate: 'D 6137 ZCR',
      odometer: 18742,
      spending: const [340000, 560000, 380000, 590000, 612000, 471000],
      distance: const [540, 602, 488, 655, 570, 618],
      efficiency: const [43.8, 44.6, 44.1, 45.0, 44.7, 45.4],
      categories: const [170000, 265000, 36000],
      previousSpending: 577000,
      previousDistance: 536,
      work: [
        Work(
          iconOil,
          'Engine oil and filter',
          Due.soon,
          '258 km left',
          'Due at 19.000 km',
          short: 'Engine oil',
          remaining: 258,
          interval: 3000,
        ),
        Work(iconChain, 'Chain clean and lube', Due.ok, '382 km left', 'Due at 19.124 km', remaining: 382, interval: 500),
        Work(
          iconTax,
          'Annual vehicle tax (STNK)',
          Due.ok,
          '79 days left',
          'Due 17 Mar 2027',
          short: 'Annual tax (STNK)',
          remaining: 79,
          interval: 365,
          unit: 'days',
        ),
      ],
      log: [
        Entry(iconFuel, 'Fill-up', '3,6 L Pertamax', '27 Dec', 45000),
        Entry(iconCare, 'Front brake pads', 'Yamaha service', '19 Dec', 265000),
        Entry(iconFuel, 'Fill-up', '3,4 L Pertamax', '17 Dec', 42500),
      ],
    ),
    Vehicle(
      name: 'Vario 160',
      fullName: 'Honda Vario 160',
      art: vario,
      slot: 2,
      plate: 'D 2905 UBN',
      odometer: 21904,
      spending: const [200000, 250000, 190000, 260000, 210000, 203000],
      distance: const [352, 401, 338, 420, 370, 386],
      efficiency: const [45.2, 45.5, 45.1, 45.8, 45.7, 46.0],
      categories: const [105000, 78000, 20000],
      previousSpending: 190000,
      previousDistance: 342,
      chartTop: 400000,
      overdue: Work(iconBrake, 'Brake fluid', Due.over, '6 days overdue', 'Due 22 Dec'),
      work: [
        Work(iconOil, 'Engine oil', Due.ok, '596 km left', 'Due at 22.500 km', remaining: 596, interval: 3000),
        Work(iconChain, 'Drive belt', Due.ok, '2.096 km left', 'Due at 24.000 km', remaining: 2096, interval: 8000),
        Work(
          iconTax,
          'Annual vehicle tax (STNK)',
          Due.ok,
          '164 days left',
          'Due 10 Jun 2027',
          short: 'Annual tax (STNK)',
          remaining: 164,
          interval: 365,
          unit: 'days',
        ),
      ],
      log: [
        Entry(iconFuel, 'Fill-up', '4,1 L Pertamax', '20 Dec', 51250),
        Entry(iconTax, 'Parking', 'Monthly pass', '20 Dec', 20000),
        Entry(iconCare, 'Air filter', 'Honda AHASS', '13 Dec', 78000),
      ],
    ),
  ],
  days: const {
    4: 41250, 6: 53750, 8: 455000, 11: 41250, 12: 120000, 13: 78000, 14: 36000, 17: 42500, //
    19: 265000, 20: 71250, 23: 1285000, 24: 95000, 26: 435000, 27: 45000,
  },
  recent: const [(1, 0), (0, 0), (0, 2)],
);

/// Two annual services, no readings, no fuel. See docs/owner-scope.md.
final sparseGarage = Garage('Two services a year', [
  Vehicle(
    name: 'Avanza',
    fullName: 'Toyota Avanza 1.5 G',
    art: avanza,
    slot: 0,
    work: [Work(iconCare, 'Periodic service', Due.ok, '82 days left', 'Due 20 Mar 2027', remaining: 82, interval: 180, unit: 'days')],
    log: [
      Entry(iconCare, 'Periodic service', 'Auto2000', '21 Sep', 1120000),
      Entry(iconCare, 'Periodic service', 'Auto2000', '14 Mar', 850000),
    ],
  ),
]);
