import 'package:flutter/widgets.dart';

import 'signal.dart';

/// A panel that names one thing and lists a few facts about it.
class FactPanel extends StatelessWidget {
  const FactPanel({super.key, required this.label, required this.title, required this.facts});
  final String label, title;
  final Map<String, String> facts;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: signal.panel,
        borderRadius: Radii.panel,
        border: Border.all(color: signal.line),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.lg, Space.lg, Space.lg, 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(label, style: sans(13, color: signal.muted)),
            const SizedBox(height: 3),
            Text(title, style: reading(30, color: signal.ink)),
            const SizedBox(height: 13),
            for (final MapEntry(:key, :value) in facts.entries) _row(signal, key, value),
          ],
        ),
      ),
    );
  }

  Widget _row(Signal signal, String name, String value) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(top: BorderSide(color: signal.line)),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: MergeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(name, style: sans(15, color: signal.muted)),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: sans(15, weight: FontWeight.w600, color: signal.ink),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
