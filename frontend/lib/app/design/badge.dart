import 'package:flutter/widgets.dart';

import 'icons.dart';
import 'signal.dart';

/// A short fact beside a name.
class SignalBadge extends StatelessWidget {
  const SignalBadge(this.text, {super.key, this.icons = const []});
  final String text;
  final List<SignalIcons> icons;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(color: signal.badge, borderRadius: const BorderRadius.all(Radius.circular(20))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(9, Space.xs, 9, Space.xs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 5,
          children: [
            for (final icon in icons) SignalIcon(icon, size: 14, color: signal.action),
            Flexible(
              child: Text(
                text,
                style: sans(13, weight: FontWeight.w500, height: 1.2, color: signal.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
