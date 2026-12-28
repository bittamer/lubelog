import 'package:flutter/widgets.dart';

import 'tokens.dart';

/// Theme-dependent paints used by the vehicle silhouettes and icons.
enum Ink { current, accent, b1, b2, gl, ln, ty, rim, lt, mt, ch }

class Shape {
  Shape(
    Path source, {
    this.fill,
    this.stroke,
    this.width = 1,
    this.round = false,
    this.roundJoin = false,
    (double, double)? dash,
    this.opacity = 1,
  }) : path = dash == null ? source : _dashed(source, dash.$1, dash.$2);

  final Path path;

  /// An [Ink] or a fixed [Color].
  final Object? fill, stroke;
  final double width, opacity;
  final bool round, roundJoin;

  static Path _dashed(Path source, double on, double off) {
    final out = Path();
    for (final m in source.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += on + off) {
        out.addPath(m.extractPath(d, d + on), Offset.zero);
      }
    }
    return out;
  }
}

class Art {
  const Art(this.size, this.shapes);
  final Size size;
  final List<Shape> shapes;

  void paint(Canvas canvas, Size box, Signal t, Color current, [double? strokeWidth]) {
    canvas.save();
    canvas.scale(box.width / size.width, box.height / size.height);
    Color resolve(Object? c, double o) {
      final color = c is Ink ? t.ink(c, current) : c! as Color;
      return o == 1 ? color : color.withValues(alpha: color.a * o);
    }

    for (final s in shapes) {
      if (s.fill != null) {
        canvas.drawPath(s.path, Paint()..color = resolve(s.fill, s.opacity));
      }
      if (s.stroke != null) {
        canvas.drawPath(
          s.path,
          Paint()
            ..style = PaintingStyle.stroke
            ..color = resolve(s.stroke, s.opacity)
            ..strokeWidth = strokeWidth ?? s.width
            ..strokeCap = s.round ? StrokeCap.round : StrokeCap.butt
            ..strokeJoin = s.roundJoin ? StrokeJoin.round : StrokeJoin.miter,
        );
      }
    }
    canvas.restore();
  }
}

/// Paints [art] at [width], keeping its aspect ratio.
class ArtView extends StatelessWidget {
  const ArtView(this.art, {super.key, required this.width, this.color, this.strokeWidth, this.label});
  final Art art;
  final double width;
  final Color? color;
  final double? strokeWidth;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final t = Signal.of(context);
    final view = CustomPaint(
      size: Size(width, width * art.size.height / art.size.width),
      painter: _ArtPainter(art, t, color ?? DefaultTextStyle.of(context).style.color!, strokeWidth),
    );
    return label == null ? view : Semantics(image: true, label: label, child: view);
  }
}

class _ArtPainter extends CustomPainter {
  _ArtPainter(this.art, this.t, this.color, this.strokeWidth);
  final Art art;
  final Signal t;
  final Color color;
  final double? strokeWidth;

  @override
  void paint(Canvas canvas, Size size) => art.paint(canvas, size, t, color, strokeWidth);

  @override
  bool shouldRepaint(_ArtPainter old) => old.art != art || old.t != t || old.color != color || old.strokeWidth != strokeWidth;
}
