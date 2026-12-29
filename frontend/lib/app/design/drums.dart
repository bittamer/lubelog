import 'package:flutter/widgets.dart';

import 'signal.dart';

/// Odometer wheels. A missing reading is blank, never a row of zeros.
class Drums extends StatelessWidget {
  const Drums({super.key, this.wheel, this.value});

  /// The width of one wheel. Follows the room there is when null.
  final double? wheel;

  /// Whole units, as the wheels show them. The text beside them carries the exact value.
  final BigInt? value;
  static const _wheels = 6, _gap = 2.0;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    final digits = value?.toString() ?? '';
    final shown = value == null ? ' ' * _wheels : digits.padLeft(_wheels, '0');
    Widget drums(double width) => Row(
      mainAxisSize: wheel == null ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      spacing: _gap,
      children: [
        for (var i = 0; i < shown.length; i++)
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
              child: Center(
                child: Text(
                  shown[i],
                  textScaler: TextScaler.noScaling,
                  style: reading(
                    width * 24 / 19,
                    color: i < shown.length - digits.length ? signal.drumRest : Signal.drumInk,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    if (wheel case final wheel?) return ExcludeSemantics(child: drums(wheel));
    return LayoutBuilder(builder: (context, constraints) => drums((constraints.maxWidth * .094).clamp(24.0, 38.0)));
  }
}
