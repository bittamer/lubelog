import 'package:flutter/widgets.dart';

import 'signal.dart';

/// Odometer wheels with nothing on them. A missing reading is blank, never a row of zeros.
class BlankDrums extends StatelessWidget {
  const BlankDrums({super.key, this.wheel});

  /// The width of one wheel. Follows the room there is when null.
  final double? wheel;
  static const _wheels = 6, _gap = 2.0;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    Widget drums(double width) => Row(
      mainAxisSize: wheel == null ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: _gap,
      children: [
        for (var i = 0; i < _wheels; i++)
          SizedBox(
            width: width,
            height: width * 56 / 38,
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.all(Radius.circular(4)),
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [signal.drumEdge, signal.drumFace, signal.drumFace, signal.drumEdge],
                  stops: const [0, .45, .58, 1],
                ),
              ),
            ),
          ),
      ],
    );
    if (wheel case final wheel?) return drums(wheel);
    return LayoutBuilder(builder: (context, constraints) => drums((constraints.maxWidth * .094).clamp(24.0, 38.0)));
  }
}
