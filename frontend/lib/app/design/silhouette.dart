import 'package:flutter/widgets.dart';

import 'icons.dart';
import 'signal.dart';

/// Side views on a 240 by 110 grid, copied from docs/design/vehicles.html. Each has a body, darker
/// glass and one lit line in the accent color.
enum Silhouette {
  car(
    fills: [
      (
        'M9 80C8 68 10 57 19 53L47 47C62 30 76 21 96 20H134C154 20 168 31 184 46C206 48 223 53 229 63C232 69 233 77 231 83C230 86 227 88 223 88H211A24 24 0 0 0 163 88H81A24 24 0 0 0 33 88H17C12 88 10 85 9 80Z',
        false,
      ),
      ('M61 46C73 34 84 28 98 27.5H111V46ZM118 27.5H133C147 28 158 36 169 46H118Z', true),
      ('M40 88a17 17 0 1 0 34 0a17 17 0 1 0-34 0M170 88a17 17 0 1 0 34 0a17 17 0 1 0-34 0', false),
      ('M50 88a7 7 0 1 0 14 0a7 7 0 1 0-14 0M180 88a7 7 0 1 0 14 0a7 7 0 1 0-14 0', true),
    ],
    accent: 'M15 61L54 56H196L221 62',
  ),
  motorcycle(
    wheels: 'M28 80a23 23 0 1 0 46 0a23 23 0 1 0-46 0M168 80a23 23 0 1 0 46 0a23 23 0 1 0-46 0',
    frame: 'M51 80L112 76M191 80L162 27M162 27L143 21',
    fills: [
      ('M97 58H149L143 82C142 86 139 88 135 88H109C105 88 102 86 101 82Z', false),
      (
        'M28 41C44 38 62 40 78 45L96 46C102 34 116 28 134 29C148 30 157 37 160 46L150 59H97L72 53L32 48C27 47 25 42 28 41Z',
        false,
      ),
      ('M52 88L104 84L106 92L54 96C49 96 48 89 52 88Z', false),
    ],
    accent: 'M106 45C114 38 126 36 146 41M173 34a6 6 0 1 0 12 0a6 6 0 1 0-12 0',
  );

  const Silhouette({this.wheels = '', this.frame = '', required this.fills, required this.accent});
  final String wheels, frame, accent;

  /// Filled shapes in painting order, and whether each one is glass.
  final List<(String, bool)> fills;
}

/// Stands in for a vehicle without a photo. What it shows belongs in the text beside it.
class SilhouetteArt extends StatelessWidget {
  const SilhouetteArt(this.silhouette, {super.key});
  final Silhouette silhouette;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return AspectRatio(
      aspectRatio: 240 / 110,
      child: CustomPaint(painter: _SilhouettePainter(silhouette, signal.body, signal.glass, signal.accent)),
    );
  }
}

class _SilhouettePainter extends CustomPainter {
  const _SilhouettePainter(this.silhouette, this.body, this.glass, this.accent);
  final Silhouette silhouette;
  final Color body, glass, accent;

  static final _paths = <String, Path>{};
  static Path _path(String data) => _paths[data] ??= parsePath(data);

  @override
  void paint(Canvas canvas, Size size) {
    Paint line(Color color, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;
    canvas
      ..scale(size.width / 240)
      ..drawPath(_path(silhouette.wheels), line(body, 9))
      ..drawPath(_path(silhouette.frame), line(body, 7));
    for (final (data, isGlass) in silhouette.fills) {
      canvas.drawPath(_path(data), Paint()..color = isGlass ? glass : body);
    }
    canvas.drawPath(_path(silhouette.accent), line(accent, 4));
  }

  @override
  bool shouldRepaint(_SilhouettePainter old) =>
      old.silhouette != silhouette || old.body != body || old.glass != glass || old.accent != accent;
}
