import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../app/design/signal.dart';
import '../../../app/design/well.dart';
import '../../../app/design/wordmark.dart';

/// The wordmark on an instrument face. The needle sweeps while a sign-in is running, like a
/// cluster testing itself at ignition.
class IgnitionDial extends StatelessWidget {
  const IgnitionDial({super.key, required this.running});
  final bool running;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return Well(
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: AspectRatio(
            aspectRatio: 320 / 158,
            child: LayoutBuilder(
              builder: (context, constraints) => Stack(
                children: [
                  Positioned.fill(
                    child: ExcludeSemantics(
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: running ? 1 : 0),
                        duration: Motion.of(context, Motion.sweep),
                        curve: Motion.sweepCurve,
                        builder: (context, position, _) => CustomPaint(
                          painter: DialPainter(position: position, tick: signal.tick, needle: signal.accent),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: constraints.maxHeight * .11,
                    child: Center(child: Wordmark(width: constraints.maxWidth * .525)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class DialPainter extends CustomPainter {
  const DialPainter({required this.position, required this.tick, required this.needle});

  /// 0 at rest on the left, 1 at full deflection on the right.
  final double position;
  final Color tick, needle;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 320);
    const center = Offset(160, 150);
    final pen = Paint()..color = tick;
    for (var i = 0; i <= 40; i++) {
      final long = i % 10 == 0;
      final direction = Offset.fromDirection(math.pi * (1 + i / 40));
      final length = long
          ? 15.0
          : i % 5 == 0
          ? 11.0
          : 6.0;
      pen.strokeWidth = long ? 2.6 : 1.4;
      canvas.drawLine(center + direction * (132 - length), center + direction * 132, pen);
    }
    final direction = Offset.fromDirection(math.pi * (1 + position));
    canvas.drawLine(
      center + direction * 108,
      center + direction * 132,
      Paint()
        ..color = needle
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(DialPainter old) => old.position != position || old.tick != tick || old.needle != needle;
}
