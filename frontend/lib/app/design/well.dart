import 'package:flutter/widgets.dart';

import 'signal.dart';

/// A recessed face with a rim and an inner shadow along the top.
class Well extends StatelessWidget {
  const Well({super.key, required this.child, this.radius = Radii.well});
  final Widget child;
  final BorderRadius radius;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return CustomPaint(painter: _WellPainter(signal.well, signal.edge, signal.sink, radius), child: child);
  }
}

class _WellPainter extends CustomPainter {
  const _WellPainter(this.face, this.edge, this.sink, this.radius);
  final Color face, edge, sink;
  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = radius.toRRect(Offset.zero & size);
    canvas
      ..save()
      ..clipRRect(shape)
      ..drawRRect(shape, Paint()..color = face)
      ..drawDRRect(
        shape.inflate(20),
        shape.shift(const Offset(0, 3)),
        Paint()
          ..color = sink
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      )
      ..restore()
      ..drawRRect(
        shape.deflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = edge,
      );
  }

  @override
  bool shouldRepaint(_WellPainter old) =>
      old.face != face || old.edge != edge || old.sink != sink || old.radius != radius;
}
