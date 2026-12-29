import 'package:flutter/widgets.dart';

import 'signal.dart';

/// The Odometrix wordmark. The first O is a dial and the X is caught mid-roll like a digit.
class Wordmark extends StatelessWidget {
  const Wordmark({super.key, required this.width});
  final double width;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Semantics(
      label: 'Odometrix',
      image: true,
      child: CustomPaint(size: Size(width, width * 28 / 224), painter: _WordmarkPainter(signal.ink, signal.accent)),
    );
  }
}

class _WordmarkPainter extends CustomPainter {
  const _WordmarkPainter(this.ink, this.accent);
  final Color ink, accent;

  static final _letters = Path()
    // O, open at the bottom
    ..moveTo(18.6, 22.2)
    ..arcToPoint(const Offset(7.4, 22.2), radius: const Radius.circular(10.5), largeArc: true, clockwise: false)
    // D
    ..moveTo(32, 24.5)
    ..lineTo(32, 3.5)
    ..lineTo(38.5, 3.5)
    ..arcToPoint(const Offset(38.5, 24.5), radius: const Radius.circular(10.5))
    ..close()
    // O
    ..addOval(Rect.fromCircle(center: const Offset(67, 14), radius: 10.5))
    // M
    ..addPolygon(const [
      Offset(86, 24.5),
      Offset(86, 3.5),
      Offset(95.5, 15.5),
      Offset(105, 3.5),
      Offset(105, 24.5),
    ], false)
    // E
    ..addPolygon(const [Offset(130, 3.5), Offset(115, 3.5)], false)
    ..addPolygon(const [Offset(128, 14), Offset(115, 14)], false)
    ..addPolygon(const [Offset(130, 24.5), Offset(115, 24.5)], false)
    // T
    ..addPolygon(const [Offset(137, 3.5), Offset(155, 3.5)], false)
    ..addPolygon(const [Offset(146, 3.5), Offset(146, 24.5)], false)
    // R
    ..moveTo(163, 24.5)
    ..lineTo(163, 3.5)
    ..lineTo(171.5, 3.5)
    ..arcToPoint(const Offset(171.5, 15.9), radius: const Radius.circular(6.2))
    ..lineTo(163, 15.9)
    ..addPolygon(const [Offset(171, 16), Offset(178, 24.5)], false)
    // I
    ..addPolygon(const [Offset(189, 3.5), Offset(189, 24.5)], false);

  static final _marks = Path()
    ..addPolygon(const [Offset(13, 14), Offset(18, 8.4)], false)
    ..addPolygon(const [Offset(198, 3.5), Offset(206.5, 12.5), Offset(215, 3.5)], false)
    ..addPolygon(const [Offset(203, 24.5), Offset(211.5, 15.5), Offset(220, 24.5)], false);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 224);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.1
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(_letters, pen..color = ink);
    canvas.drawPath(_marks, pen..color = accent);
  }

  @override
  bool shouldRepaint(_WordmarkPainter old) => old.ink != ink || old.accent != accent;
}
