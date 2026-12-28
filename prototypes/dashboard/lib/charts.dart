import 'package:flutter/widgets.dart';

import 'controls.dart';
import 'fixtures.dart';
import 'format.dart';
import 'tokens.dart';

// Chart geometry in the study's viewBox units.
const _width = 340.0, _left = 34.0;
const _slot = (_width - _left) / 6;

/// Six months of bars or points with a full-height button over each month.
class _MonthChart extends StatelessWidget {
  const _MonthChart({required this.height, required this.painter, required this.month, required this.onMonth, required this.describe});
  final double height;
  final CustomPainter Function(double selected) painter;
  final int month;
  final ValueChanged<int> onMonth;
  final String Function(int) describe;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final k = box.maxWidth / _width;
      return SizedBox(
        height: height * k,
        child: Stack(
          children: [
            Positioned.fill(
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: month.toDouble()),
                duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 150),
                curve: Curves.easeOut,
                builder: (_, selected, _) => CustomPaint(painter: painter(selected)),
              ),
            ),
            for (var i = 0; i < 6; i++)
              Positioned(
                left: (_left + _slot * i + 1) * k,
                width: (_slot - 2) * k,
                top: 0,
                bottom: 0,
                child: Press(onTap: () => onMonth(i), selected: i == month, label: describe(i), radius: 4, child: const SizedBox.expand()),
              ),
          ],
        ),
      );
    },
  );
}

abstract class _ChartPainter extends CustomPainter {
  _ChartPainter(this.t, this.selected);
  final Signal t;

  /// Animated month position. Emphasis fades between neighbours.
  final double selected;

  double emphasis(int i) => (1 - (selected - i).abs()).clamp(0, 1).toDouble();

  void text(Canvas c, String s, double x, double baseline, {bool end = false, double strong = 0}) {
    final p = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontFamily: 'Barlow',
          fontSize: 12.5,
          fontWeight: strong > .5 ? FontWeight.w600 : FontWeight.w400,
          color: Color.lerp(t.muted, t.ink1, strong),
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    p.paint(c, Offset(end ? x - p.width : x - p.width / 2, baseline - p.computeDistanceToActualBaseline(TextBaseline.alphabetic)));
    p.dispose();
  }

  void rule(Canvas c, double y) => c.drawLine(
    Offset(_left, y),
    Offset(_width, y),
    Paint()
      ..color = t.line
      ..strokeWidth = 1,
  );

  void draw(Canvas c);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / _width);
    draw(canvas);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ChartPainter old) => old.t != t || old.selected != selected;
}

class _SpendingPainter extends _ChartPainter {
  _SpendingPainter(super.t, super.selected, this.vehicles, this.top);
  final List<Vehicle> vehicles;
  final int top;

  @override
  void draw(Canvas c) {
    const h = 96.0, bar = 24.0;
    for (var i = 0; i <= 2; i++) {
      final v = top * i ~/ 2;
      final y = 8 + h - i / 2 * h;
      rule(c, y);
      text(
        c,
        v == 0
            ? '0'
            : v >= 1000000
            ? '${v ~/ 1000000}M'
            : '${v ~/ 1000}K',
        _left - 7,
        y + 4,
        end: true,
      );
    }
    for (var i = 0; i < 6; i++) {
      final x = _left + _slot * i + (_slot - bar) / 2;
      final on = emphasis(i);
      var y = 8 + h;
      for (final (q, v) in vehicles.indexed) {
        final height = v.spending[i] / top * h;
        // The 2-unit gap comes off the bottom so each top edge stays on its value.
        final rect = Rect.fromLTRB(x, y - height, x + bar, q > 0 ? y - 2 : y);
        final r = Radius.circular(q == vehicles.length - 1 ? 4 : 0);
        c.drawRRect(
          RRect.fromRectAndCorners(rect, topLeft: r, topRight: r).scaleRadii(),
          Paint()..color = t.vehicles[v.slot].withValues(alpha: .5 + .5 * on),
        );
        y -= height;
      }
      text(c, months[i], x + bar / 2, h + 26, strong: on);
    }
  }

  @override
  bool shouldRepaint(_SpendingPainter old) => super.shouldRepaint(old) || old.vehicles != vehicles || old.top != top;
}

class _EfficiencyPainter extends _ChartPainter {
  _EfficiencyPainter(super.t, super.selected, this.vehicle);
  final Vehicle vehicle;

  @override
  void draw(Canvas c) {
    const h = 78.0;
    final (low, high) = vehicle.efficiencyScale;
    double y(num v) => 8 + h - (v - low) / (high - low) * h;
    double x(num i) => _left + _slot * (i + .5);
    final color = t.vehicles[vehicle.slot];
    for (var v = low; v <= high; v++) {
      rule(c, y(v));
      text(c, '$v', _left - 7, y(v) + 4, end: true);
    }
    c.drawLine(
      Offset(x(selected), 8),
      Offset(x(selected), 8 + h),
      Paint()
        ..color = t.muted
        ..strokeWidth = 1,
    );
    final points = [for (final (i, v) in vehicle.efficiency.indexed) Offset(x(i), y(v))];
    c.drawPath(
      Path()..addPolygon(points, false),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
    for (final (i, p) in points.indexed) {
      final r = 4 + 1.5 * emphasis(i);
      c.drawCircle(p, r + 1, Paint()..color = t.surface);
      c.drawCircle(p, r - 1, Paint()..color = color);
      text(c, months[i], p.dx, h + 26, strong: emphasis(i));
    }
  }

  @override
  bool shouldRepaint(_EfficiencyPainter old) => super.shouldRepaint(old) || old.vehicle != vehicle;
}

/// Section heading with a quiet value on the right.
class Heading extends StatelessWidget {
  const Heading(this.title, {super.key, this.trailing});
  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.baseline,
    textBaseline: TextBaseline.alphabetic,
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(title, style: sans(16, weight: FontWeight.w600, height: 1.25)),
        ),
      ),
      if (trailing != null) ...[
        const SizedBox(width: 10),
        Text(
          trailing!,
          style: sans(15, color: Signal.of(context).muted).copyWith(fontFeatures: tabular),
        ),
      ],
    ],
  );
}

class _Headline extends StatelessWidget {
  const _Headline(this.value, this.caption);
  final String value, caption;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 2, bottom: 6),
    child: Semantics(
      liveRegion: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(child: Text(value, style: reading(24, height: 1.1))),
          const SizedBox(width: 10),
          Text(caption, style: sans(15, color: Signal.of(context).muted)),
        ],
      ),
    ),
  );
}

/// Monthly spending. The current month's total is already on the gauge, so this
/// month shows the earlier average instead of repeating it.
class SpendingTrend extends StatelessWidget {
  const SpendingTrend({super.key, required this.vehicles, required this.month, required this.onMonth});
  final List<Vehicle> vehicles;
  final int month;
  final ValueChanged<int> onMonth;

  int _total(int i) => vehicles.fold(0, (a, v) => a + v.spending[i]);

  @override
  Widget build(BuildContext context) {
    final current = month == 5;
    final average = [for (var i = 0; i < 5; i++) _total(i)].reduce((a, b) => a + b) ~/ 5;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Heading(
          'Monthly spending',
          trailing: current
              ? '1–$today Dec'
              : month == 0
              ? 'First month shown'
              : '${change(_total(month), _total(month - 1))} vs ${months[month - 1]}',
        ),
        _Headline(rupiah(current ? average : _total(month)), current ? 'Jul–Nov average' : '${months[month]} 2026'),
        _MonthChart(
          height: 128,
          month: month,
          onMonth: onMonth,
          describe: (i) => '${months[i]}, ${rupiah(_total(i))}${i == 5 ? ' to date' : ''}',
          painter: (s) => _SpendingPainter(Signal.of(context), s, vehicles, vehicles.length > 1 ? 4000000 : vehicles.single.chartTop),
        ),
        if (vehicles.length > 1) ...[
          const SizedBox(height: 8),
          Legend([for (final v in vehicles) (Signal.of(context).vehicles[v.slot], v.name, rupiah(v.spending[month]))]),
        ],
      ],
    );
  }
}

class EfficiencyTrend extends StatelessWidget {
  const EfficiencyTrend({super.key, required this.vehicle, required this.month, required this.onMonth});
  final Vehicle vehicle;
  final int month;
  final ValueChanged<int> onMonth;

  @override
  Widget build(BuildContext context) {
    final e = vehicle.efficiency;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Heading(
          'Fuel efficiency',
          trailing: month == 0 ? 'First month shown' : '${change(e[month], e[month - 1])} vs ${months[month - 1]}',
        ),
        _Headline('${number(e[month], 1)} km/L', '${months[month]} 2026'),
        _MonthChart(
          height: 110,
          month: month,
          onMonth: onMonth,
          describe: (i) => '${months[i]}, ${number(e[i], 1)} km/L',
          painter: (s) => _EfficiencyPainter(Signal.of(context), s, vehicle),
        ),
      ],
    );
  }
}

/// Swatch, name and value for each series. Wraps when large text needs the room.
class Legend extends StatelessWidget {
  const Legend(this.items, {super.key});
  final List<(Color, String, String)> items;

  @override
  Widget build(BuildContext context) {
    final t = Signal.of(context);
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 10,
      runSpacing: 4,
      children: [
        for (final (color, name, value) in items)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    margin: const EdgeInsets.only(right: 5),
                    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
                  ),
                  Text(name, style: sans(13, color: t.muted)),
                ],
              ),
              Text(value, style: reading(17)),
            ],
          ),
      ],
    );
  }
}

/// Share of this month's spending by category.
class CategoryMix extends StatelessWidget {
  const CategoryMix(this.values, {super.key});
  final List<int> values;

  @override
  Widget build(BuildContext context) {
    final t = Signal.of(context);
    final total = values.reduce((a, b) => a + b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Heading('Spending by category', trailing: '1–$today Dec'),
        const SizedBox(height: 9),
        ExcludeSemantics(
          child: SizedBox(
            height: 28,
            child: Row(
              spacing: 2,
              children: [
                for (final (i, v) in values.indexed)
                  Expanded(
                    flex: v,
                    child: Container(
                      alignment: Alignment.centerLeft,
                      padding: EdgeInsets.only(left: v / total < .1 ? 4 : 8),
                      decoration: BoxDecoration(color: t.categories[i], borderRadius: BorderRadius.circular(4)),
                      child: Text(
                        '${(v / total * 100).round()}%',
                        softWrap: false,
                        overflow: TextOverflow.clip,
                        textScaler: TextScaler.noScaling,
                        style: reading(15, color: t.onCategories[i]),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Legend([for (final (i, v) in values.indexed) (t.categories[i], categoryNames[i], rupiah(v))]),
      ],
    );
  }
}
