import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'art.dart';
import 'art_data.g.dart';
import 'charts.dart';
import 'controls.dart';
import 'fixtures.dart';
import 'format.dart';
import 'instruments.dart';
import 'tokens.dart';

/// Home for the whole garage or one vehicle.
class Dashboard extends StatelessWidget {
  const Dashboard({
    super.key,
    required this.garage,
    required this.vehicle,
    required this.month,
    required this.onMonth,
    required this.onVehicle,
    required this.onCare,
    required this.header,
    required this.controller,
  });

  final Garage garage;

  /// Index into the garage, or null for All vehicles.
  final int? vehicle;
  final int month;
  final ValueChanged<int> onMonth;
  final ValueChanged<int> onVehicle;
  final VoidCallback onCare;
  final Widget header;
  final ScrollController controller;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = math.min(box.maxWidth, 520.0);
      final v = vehicle == null ? null : garage.vehicles[vehicle!];
      final sections = v == null
          ? _garage(context, width)
          : v.spending.isEmpty
          ? _sparse(context, v, width)
          : _vehicle(context, v, width);
      return SingleChildScrollView(
        controller: controller,
        child: Center(
          child: SizedBox(
            width: width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              // Separate layers keep a month change from repainting the dials.
              children: [
                header,
                for (final s in sections) RepaintBoundary(child: s),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      );
    },
  );

  List<Widget> _garage(BuildContext context, double width) {
    final spent = garage.spendingIn(5), km = garage.distanceIn(5);
    final perKm = spent / km, before = garage.previousSpending / garage.previousDistance;
    return [
      for (final v in garage.vehicles)
        if (v.overdue != null) OverdueStrip(v.overdue!, vehicle: v.name, onTap: onCare),
      Instrument(
        width: width,
        aspect: 226 / 340,
        painter: MonthDial(Signal.of(context), garage.days),
        label:
            'Recorded spending by day. Today is $today December, day $today of $daysInMonth. The largest day is 23 December, Rp 1.285.000.',
        // Narrow phones give the dial the full panel and drop the dates, which
        // the note repeats, so the reading stays clear of the day labels.
        dialShare: width < 360 ? 1 : .9,
        faceTop: width < 380 ? .46 * (width - 16) * (width < 360 ? 1 : .9) * 226 / 340 : .35 * ((width - 16) * .9 * 226 / 340 + 88),
        face: [
          Muted(width < 380 ? 'Recorded spending' : 'Recorded spending, 1–$today Dec', size: 13),
          _face(rupiah(spent), width),
          Text('${change(spent, garage.previousSpending)} vs 1–$today Nov', style: sans(13)),
        ],
        left: _cell('Distance', _drum(km, 5), '${change(km, garage.previousDistance)} vs 1–$today Nov'),
        right: _cell('Recorded cost/km', Text(rupiah(perKm.round()), style: reading(22)), '${change(perKm, before)} vs 1–$today Nov'),
      ),
      const Note('Fuel, maintenance and other costs recorded 1–$today Dec. Stems around the dial show each day’s spending.'),
      Section(SpendingTrend(vehicles: garage.vehicles, month: month, onMonth: onMonth)),
      Section(VehicleTable(garage.vehicles, onVehicle: onVehicle)),
      Section(
        _Rows('Upcoming work', [
          for (final v in garage.vehicles)
            for (final w in v.work)
              if (w.status == Due.soon)
                _Row(
                  lamp: Lamp(w.icon, status: w.status),
                  title: w.title,
                  detail: '${v.name}, ${_lower(w.due)}',
                  trailing: StatusText(w.status, w.left),
                ),
        ]),
      ),
      Section(CategoryMix(garage.categories)),
      Section(_Rows('Recent activity', [for (final (v, e) in garage.recent) _entry(garage.vehicles[v].log[e], garage.vehicles[v].name)])),
    ];
  }

  List<Widget> _vehicle(BuildContext context, Vehicle v, double width) {
    final t = Signal.of(context);
    final color = t.vehicles[v.slot];
    final perKm = [for (var i = 0; i < 6; i++) v.spending[i] / v.distance[i]];
    final vs = 'vs 1–$today Nov';
    // The closest distance threshold leads. Dates stay in Upcoming work.
    final next = v.work.first;
    return [
      if (v.overdue != null) OverdueStrip(v.overdue!, onTap: onCare),
      _intervalInstrument(
        context,
        v,
        next,
        width,
        left: _cell('Odometer', _drum(v.odometer!, 6)),
        right: _cell('Plate', Text(v.plate!, style: reading(22))),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 10, 8, 0),
        child: TileGrid([
          Tile('Recorded spending', rupiah(v.spending[5]), '${change(v.spending[5], v.previousSpending)} $vs', v.spending, color),
          Tile(
            'Distance, 1–$today Dec',
            '${number(v.distance[5])} km',
            '${change(v.distance[5], v.previousDistance)} $vs',
            v.distance,
            color,
          ),
          Tile(
            'Fuel efficiency',
            '${number(v.efficiency[5], 1)} km/L',
            '${change(v.efficiency[5], v.efficiency[4])} vs Nov',
            v.efficiency,
            color,
          ),
          Tile(
            'Recorded cost/km',
            rupiah(perKm[5].round()),
            '${change(perKm[5], v.previousSpending / v.previousDistance)} $vs',
            perKm,
            color,
          ),
        ]),
      ),
      const Note('Fuel, maintenance and other costs recorded 1–$today Dec. Sparklines show Jul–Dec 2026 on separate scales.'),
      Section(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Heading('Upcoming work'),
            const SizedBox(height: 9),
            _Dials(v.work, onTap: onCare),
          ],
        ),
      ),
      Section(SpendingTrend(vehicles: [v], month: month, onMonth: onMonth)),
      Section(CategoryMix(v.categories)),
      Section(EfficiencyTrend(vehicle: v, month: month, onMonth: onMonth)),
      Section(_Rows('Recent activity', [for (final e in v.log) _entry(e)])),
    ];
  }

  /// Services only. Nothing here asks for fuel, readings or a fuller profile.
  List<Widget> _sparse(BuildContext context, Vehicle v, double width) => [
    _intervalInstrument(
      context,
      v,
      v.work.first,
      width,
      left: _cell('Recorded this year', Text(rupiah(v.log.fold(0, (a, e) => a + e.amount)), style: reading(22))),
      right: _cell('Services this year', Text('${v.log.length}', style: reading(22))),
    ),
    Note('${v.work.first.due}. Add an odometer reading at each service to see distance and cost per km.'),
    Section(_Rows('Recent activity', [for (final e in v.log) _entry(e)])),
  ];

  Widget _intervalInstrument(BuildContext context, Vehicle v, Work next, double width, {required Widget left, required Widget right}) =>
      Instrument(
        width: width,
        aspect: 246 / 340,
        painter: IntervalDial(Signal.of(context), next, big: true),
        label: '${next.title}, ${next.left} of ${number(next.interval)} ${next.unit}. Open Care.',
        onTap: onCare,
        faceTop: .17 * ((width - 16) * .9 * 246 / 340 + 71),
        face: [
          // The study drew only the XSR here. Longer bodies shrink to stay clear of
          // the dial labels and keep the same ground line.
          SizedBox(
            height: (width - 16) * .36 * 122 / 250,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: ArtView(v.art, width: (width - 16) * (v.slot == 1 ? .36 : .29), label: v.fullName),
            ),
          ),
          const SizedBox(height: 5),
          _face('${number(next.remaining)} ${next.unit}', width),
          Muted('until ${_lower(next.title)}', size: 13),
        ],
        left: left,
        right: right,
      );

  static String _lower(String s) => s[0].toLowerCase() + s.substring(1);

  static Widget _face(String text, double width) => Padding(
    padding: const EdgeInsets.only(top: 1, bottom: 3),
    child: Text(text, style: reading(math.min(42, width * .102), height: 1)),
  );

  static Widget _drum(int value, int digits) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Drum(value, digits: digits),
      const SizedBox(width: 7),
      Text('km', style: sans(13)),
    ],
  );

  static Widget _cell(String label, Widget value, [String? delta]) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Muted(label, size: 13),
        SizedBox(
          height: 30,
          child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: value),
        ),
        if (delta != null) Text(delta, style: sans(13)),
      ],
    ),
  );

  static Widget _entry(Entry e, [String? vehicle]) => _Row(
    lamp: Lamp(e.icon),
    title: e.title,
    detail: '${vehicle == null ? '' : '$vehicle, '}${e.detail}, ${e.date}',
    trailing: Text(rupiah(e.amount), style: reading(19, height: 1.4, columns: true)),
  );
}

class Muted extends StatelessWidget {
  const Muted(this.text, {super.key, this.size = 13, this.height = 1.4});
  final String text;
  final double size, height;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: sans(size, height: height, color: Signal.of(context).muted),
  );
}

class Note extends StatelessWidget {
  const Note(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(16, 7, 16, 0), child: Muted(text));
}

class Section extends StatelessWidget {
  const Section(this.child, {super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.fromLTRB(16, 18, 16, 0), child: child);
}

/// Overdue work, above the gauge, linked to Care.
class OverdueStrip extends StatelessWidget {
  const OverdueStrip(this.work, {super.key, this.vehicle, required this.onTap});
  final Work work;
  final String? vehicle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Signal.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 8),
      child: Press(
        onTap: onTap,
        radius: 12,
        child: Container(
          padding: const EdgeInsets.fromLTRB(8, 7, 8, 7),
          decoration: BoxDecoration(
            color: t.panel,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: t.line),
          ),
          child: Row(
            children: [
              Lamp(work.icon, status: work.status, size: 34),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(work.title, style: sans(15, weight: FontWeight.w600, height: 1.25)),
                    Muted(vehicle == null ? work.due : '$vehicle, ${Dashboard._lower(work.due)}', height: 1.25),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .4),
                child: StatusText(work.status, work.left),
              ),
              const SizedBox(width: 2),
              ArtView(iconRight, width: 18, color: t.muted),
            ],
          ),
        ),
      ),
    );
  }
}

/// The main gauge with two readings below it, sized as in the compact study.
class Instrument extends StatelessWidget {
  const Instrument({
    super.key,
    required this.width,
    required this.aspect,
    required this.painter,
    required this.label,
    required this.faceTop,
    this.dialShare = .9,
    required this.face,
    required this.left,
    required this.right,
    this.onTap,
  });
  final double width, aspect, dialShare;

  /// Offset of the reading from the top of the panel, matching the study.
  final double faceTop;
  final CustomPainter painter;
  final String label;
  final List<Widget> face;
  final Widget left, right;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final edge = Signal.of(context).edge;
    final dial = (width - 16) * dialShare;
    Widget gauge = SizedBox(
      height: dial * aspect,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Semantics(
            image: true,
            label: label,
            child: CustomPaint(size: Size(dial, dial * aspect), painter: painter),
          ),
          Positioned(
            top: faceTop,
            left: 0,
            right: 0,
            // Readings on the dial keep their size. Everything else scales.
            child: MediaQuery.withClampedTextScaling(maxScaleFactor: 1.15, child: Column(children: face)),
          ),
        ],
      ),
    );
    if (onTap != null) gauge = Press(onTap: onTap!, label: label, radius: 16, child: gauge);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
      child: Well(
        child: Column(
          children: [
            gauge,
            Container(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: edge)),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: left),
                    Container(width: 1, color: edge),
                    Expanded(child: right),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class Tile {
  const Tile(this.label, this.value, this.delta, this.values, this.color);
  final String label, value, delta;
  final List<num> values;
  final Color color;
}

class TileGrid extends StatelessWidget {
  const TileGrid(this.tiles, {super.key});
  final List<Tile> tiles;

  @override
  Widget build(BuildContext context) {
    final t = Signal.of(context);
    Widget cell(Tile tile) => Expanded(
      child: Container(
        color: t.panel,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Muted(tile.label),
            Text(tile.value, style: reading(25, height: 1.15)),
            Text(tile.delta, style: sans(13)),
            const SizedBox(height: 5),
            ExcludeSemantics(child: Sparkline(tile.values, color: tile.color)),
          ],
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(1),
      decoration: BoxDecoration(color: t.line, borderRadius: BorderRadius.circular(12)),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: Column(
          spacing: 1,
          children: [
            for (var i = 0; i < tiles.length; i += 2)
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 1, children: [cell(tiles[i]), cell(tiles[i + 1])]),
              ),
          ],
        ),
      ),
    );
  }
}

class _Dials extends StatelessWidget {
  const _Dials(this.work, {required this.onTap});
  final List<Work> work;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Signal.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        // Three dials need about 100 px each at normal text size.
        final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
        final columns = box.maxWidth / scale < 270 ? 2 : 3;
        final width = (box.maxWidth - 7 * (columns - 1)) / columns;
        Widget dial(Work w) => Press(
          onTap: onTap,
          radius: 12,
          child: Container(
            width: width,
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 3),
            decoration: BoxDecoration(
              color: t.well,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: t.edge),
            ),
            child: DefaultTextStyle.merge(
              textAlign: TextAlign.center,
              style: TextStyle(color: t.wellInk),
              child: Column(
                children: [
                  CustomPaint(size: Size(width - 10, (width - 10) * 88 / 120), painter: IntervalDial(t, w)),
                  Transform.translate(
                    offset: const Offset(0, -7),
                    child: Column(
                      children: [
                        Text('${number(w.remaining)} ${w.unit}', style: reading(22, height: 1)),
                        const SizedBox(height: 5),
                        Text(w.short ?? w.title, style: sans(13.5, weight: FontWeight.w600, height: 1.2)),
                        Muted('of ${number(w.interval)} ${w.unit}', height: 1.25),
                        const SizedBox(height: 4),
                        StatusText(w.status, w.status == Due.soon ? 'Due soon' : 'On track', size: 13),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 7,
          children: [
            for (var i = 0; i < work.length; i += columns)
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 7,
                  children: [for (final w in work.skip(i).take(columns)) dial(w)],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Compact comparison. Narrow screens drop the silhouettes, then the arrows,
/// then the odometer, which the selector and vehicle dashboard also show.
class VehicleTable extends StatelessWidget {
  const VehicleTable(this.vehicles, {super.key, required this.onVehicle});
  final List<Vehicle> vehicles;
  final ValueChanged<int> onVehicle;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final t = Signal.of(context);
      final scale = MediaQuery.textScalerOf(context).scale(10) / 10;
      // Breakpoints from the study, less the section padding.
      final room = box.maxWidth / scale;
      final art = room > 340, tight = room <= 290, odometer = room > 265;
      final rule = BoxDecoration(
        border: Border(top: BorderSide(color: t.line)),
      );
      Widget head(String s, {bool first = false}) => Padding(
        padding: EdgeInsets.only(left: first ? 0 : 6, bottom: 5),
        child: Text(
          s,
          softWrap: false,
          textAlign: first ? TextAlign.left : TextAlign.right,
          style: sans(12.5, color: t.muted),
        ),
      );
      Widget cell(Widget child, {double gap = 6}) => Container(
        height: 50,
        alignment: Alignment.centerRight,
        padding: EdgeInsets.only(left: tight ? gap - 2 : gap),
        child: child,
      );
      Widget value(String s, {double gap = 6}) =>
          cell(Text(s, softWrap: false, style: reading(tight ? 16 : 17, height: 1, columns: true)), gap: gap);
      final drum = tight ? 12.5 : 14.0;
      final table = Table(
        // Spare width goes between the numeric columns.
        defaultColumnWidth: const IntrinsicColumnWidth(flex: 1),
        columnWidths: const {0: IntrinsicColumnWidth()},
        children: [
          TableRow(children: [head('Vehicle', first: true), if (odometer) head('Odometer'), head('km'), head('km/L'), head('Spent, Rp')]),
          for (final (i, v) in vehicles.indexed)
            TableRow(
              decoration: rule,
              children: [
                Press(
                  onTap: () => onVehicle(i),
                  label: 'Open ${v.fullName} dashboard',
                  child: SizedBox(
                    height: 50,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 4,
                          height: 26,
                          decoration: BoxDecoration(color: t.vehicles[v.slot], borderRadius: BorderRadius.circular(2)),
                        ),
                        const SizedBox(width: 5),
                        if (art) ...[ArtView(v.art, width: 42), const SizedBox(width: 5)],
                        Text(v.name, softWrap: false, style: sans(tight ? 14 : 15, weight: FontWeight.w600, height: 1.1)),
                        if (!tight) ...[const SizedBox(width: 1), ArtView(iconRight, width: 13, color: t.action, strokeWidth: 2.4)],
                      ],
                    ),
                  ),
                ),
                if (odometer) cell(MediaQuery.withNoTextScaling(child: Drum(v.odometer!, size: drum))),
                value(number(v.distance[5])),
                value(number(v.efficiency[5], 1)),
                value(number(v.spending[5]), gap: 11),
              ],
            ),
        ],
      );
      // Large text can outgrow a phone. Scroll the table rather than clip it.
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: box.maxWidth),
          child: IntrinsicWidth(child: table),
        ),
      );
    },
  );
}

class _Rows extends StatelessWidget {
  const _Rows(this.title, this.rows);
  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Heading(title), const SizedBox(height: 8), ...rows]);
}

class _Row extends StatelessWidget {
  const _Row({required this.lamp, required this.title, required this.detail, required this.trailing});
  final Widget lamp, trailing;
  final String title, detail;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Signal.of(context).line)),
      ),
      child: Row(
        spacing: 11,
        children: [
          lamp,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: sans(15, weight: FontWeight.w600, height: 1.25)),
                Muted(detail),
              ],
            ),
          ),
          trailing,
        ],
      ),
    ),
  );
}
