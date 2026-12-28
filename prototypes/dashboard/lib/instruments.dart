import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'fixtures.dart';
import 'format.dart';
import 'tokens.dart';

Offset _polar(double cx, double cy, double r, double degrees) {
  final a = degrees * math.pi / 180;
  return Offset(cx + r * math.cos(a), cy + r * math.sin(a));
}

double _rad(double degrees) => degrees * math.pi / 180;

/// Shared drawing for the dials. Coordinates are the study's viewBox units.
abstract class _DialPainter extends CustomPainter {
  _DialPainter(this.t, this.box);
  final Signal t;
  final Size box;

  void draw(Canvas canvas);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / box.width);
    draw(canvas);
    canvas.restore();
  }

  void arc(Canvas c, double cx, double cy, double r, double from, double to, Color color, double width) {
    if (to <= from) return;
    c.drawArc(
      Rect.fromCircle(center: Offset(cx, cy), radius: r),
      _rad(from),
      _rad(to - from),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = color
        ..strokeWidth = width,
    );
  }

  void line(Canvas c, Offset a, Offset b, Color color, double width) => c.drawLine(
    a,
    b,
    Paint()
      ..color = color
      ..strokeWidth = width,
  );

  void label(Canvas c, Offset at, String text, {bool strong = false}) {
    final p = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'Barlow Condensed',
          fontSize: 15,
          fontWeight: strong ? FontWeight.w600 : FontWeight.w500,
          color: strong ? t.wellInk : t.muted,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    // SVG text sits on its baseline, 5 units below the anchor.
    final baseline = p.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    p.paint(c, Offset(at.dx - p.width / 2, at.dy + 5 - baseline));
    p.dispose();
  }

  void needle(Canvas c, Offset tip, Offset a, Offset b) => c.drawPath(Path()..addPolygon([tip, a, b], true), Paint()..color = t.accent);
}

/// Calendar dial. Each stem is one day's recorded spending. The needle is today.
class MonthDial extends _DialPainter {
  MonthDial(Signal t, this.days) : super(t, viewBox);
  static const viewBox = Size(340, 226);
  final Map<int, int> days;

  @override
  void draw(Canvas canvas) {
    const cx = 170.0, cy = 172.0;
    double angle(int d) => 160 + (d - 1) / (daysInMonth - 1) * 220;
    final largest = days.values.fold(1, math.max);
    arc(canvas, cx, cy, 134, 160, 380, t.track, 1.5);
    for (var d = 1; d <= daysInMonth; d++) {
      final a = angle(d);
      final major = d == 1 || d % 7 == 0;
      line(canvas, _polar(cx, cy, major ? 122 : 128, a), _polar(cx, cy, 134, a), d > today ? t.track : t.tick, major ? 2.2 : 1.2);
      if (major) label(canvas, _polar(cx, cy, 109, a), '$d', strong: d == today);
      final spent = days[d];
      if (spent != null) {
        line(canvas, _polar(cx, cy, 138, a), _polar(cx, cy, 138 + spent / largest * 27, a), t.tick, 6);
      }
    }
    label(canvas, const Offset(cx, 209), 'Day $today of $daysInMonth');
    final n = angle(today);
    needle(canvas, _polar(cx, cy, 120, n), _polar(cx, cy, 156, n - 2.4), _polar(cx, cy, 156, n + 2.4));
  }

  @override
  bool shouldRepaint(MonthDial old) => old.t != t || old.days != days;
}

/// Bounded interval gauge from zero to the full interval. The first tenth is due soon.
class IntervalDial extends _DialPainter {
  IntervalDial(Signal t, this.work, {this.big = false}) : super(t, big ? bigBox : smallBox);
  static const bigBox = Size(340, 246);
  static const smallBox = Size(120, 88);
  final Work work;
  final bool big;

  @override
  void draw(Canvas canvas) {
    final c = big ? 170.0 : 60.0, cy = big ? 166.0 : 56.0, r = big ? 138.0 : 44.0;
    const start = 150.0, sweep = 240.0;
    final n = start + sweep * work.fraction;
    final width = big ? 6.0 : 4.0, outer = r + (big ? 8 : 6), ticks = big ? 30 : 10;
    for (var i = 0; i <= ticks; i++) {
      final a = start + sweep * i / ticks;
      final major = i % 5 == 0;
      final length = major ? (big ? 15.0 : 8.0) : (big ? 8.0 : 5.0);
      line(canvas, _polar(c, cy, r - length, a), _polar(c, cy, r, a), t.tick, major ? 2 : 1.1);
    }
    arc(canvas, c, cy, outer, start, start + sweep, t.track, width);
    if (big) {
      arc(canvas, c, cy, outer, start, start + sweep * .1, Signal.soon, width + 3);
      for (var i = 0; i <= 3; i++) {
        label(canvas, _polar(c, cy, r - 30, start + sweep * i / 3), number(work.interval * i ~/ 3));
      }
    } else {
      arc(canvas, c, cy, outer, start, n, work.status == Due.soon ? Signal.soon : t.tick, width + 1);
    }
    final length = big ? 58.0 : 24.0, half = big ? 2.4 : 6.0;
    needle(canvas, _polar(c, cy, r + (big ? 3 : 1), n), _polar(c, cy, r - length, n - half), _polar(c, cy, r - length, n + half));
  }

  @override
  bool shouldRepaint(IntervalDial old) => old.t != t || old.work != work || old.big != big;
}

/// Recessed panel behind the instruments.
class Well extends StatelessWidget {
  const Well({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Signal.of(context);
    return CustomPaint(
      painter: _WellPainter(t),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: t.wellInk),
        child: child,
      ),
    );
  }
}

class _WellPainter extends CustomPainter {
  _WellPainter(this.t);
  final Signal t;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(16));
    canvas.drawRRect(shape, Paint()..color = t.well);
    canvas.save();
    canvas.clipRRect(shape);
    canvas.drawDRRect(
      RRect.fromRectAndRadius((Offset.zero & size).inflate(24), const Radius.circular(16)),
      shape.shift(const Offset(0, 3)),
      Paint()
        ..color = t.sink
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, t.sinkBlur / 2),
    );
    canvas.restore();
    canvas.drawRRect(
      shape.deflate(.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = t.edge,
    );
  }

  @override
  bool shouldRepaint(_WellPainter old) => old.t != t;
}

/// Drum odometer. Leading zeros are dimmed.
class Drum extends StatelessWidget {
  const Drum(this.value, {super.key, this.digits = 6, this.size = 18});
  final int value, digits;
  final double size;

  static double widthFor(int digits, double size) => digits * size * .7 + digits - 1;

  @override
  Widget build(BuildContext context) => Semantics(
    label: number(value),
    child: CustomPaint(size: Size(widthFor(digits, size), size * 1.4), painter: _DrumPainter(Signal.of(context), value, digits, size)),
  );
}

class _DrumPainter extends CustomPainter {
  _DrumPainter(this.t, this.value, this.digits, this.fontSize);
  final Signal t;
  final int value, digits;
  final double fontSize;

  @override
  void paint(Canvas canvas, Size size) {
    final text = '$value'.padLeft(digits, '0');
    final zeros = digits - '$value'.length;
    final w = fontSize * .7;
    for (var i = 0; i < digits; i++) {
      final cell = Rect.fromLTWH(i * (w + 1), 0, w, size.height);
      canvas.drawRRect(
        RRect.fromRectAndRadius(cell, const Radius.circular(2)),
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [t.drumEdge, t.drumMid, t.drumMid, t.drumEdge],
            stops: const [0, .45, .58, 1],
          ).createShader(cell),
      );
      final p = TextPainter(
        text: TextSpan(
          text: text[i],
          style: reading(fontSize, height: 1, color: i < zeros ? t.drumZero : const Color(0xffffffff)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      p.paint(canvas, Offset(cell.center.dx - p.width / 2, cell.center.dy - p.height / 2));
      p.dispose();
    }
  }

  @override
  bool shouldRepaint(_DrumPainter old) => old.t != t || old.value != value || old.fontSize != fontSize || old.digits != digits;
}

/// Six-month sparkline on its own scale.
class Sparkline extends StatelessWidget {
  const Sparkline(this.values, {super.key, required this.color});
  final List<num> values;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(size: const Size(double.infinity, 30), painter: _SparkPainter(values, color));
}

class _SparkPainter extends CustomPainter {
  _SparkPainter(this.values, this.color);
  final List<num> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final low = values.fold(double.infinity, math.min), high = values.fold(double.negativeInfinity, math.max);
    final span = math.max(high - low, 1e-9);
    final points = [for (var i = 0; i < values.length; i++) Offset((4 + i * 28.4) / 150 * size.width, 26 - (values[i] - low) / span * 22)];
    canvas.drawPath(
      Path()..addPolygon(points, false),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
    canvas.drawCircle(points.last, 4, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_SparkPainter old) => old.color != color || old.values != values;
}
