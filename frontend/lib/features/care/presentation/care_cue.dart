import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/badge.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../vehicles/presentation/vehicle_art.dart';
import '../domain/cue.dart';
import '../domain/due.dart';
import '../domain/reminders.dart';
import 'due_text.dart';

/// The most urgent work as one button that opens Care, on a panel of its own.
class CareCueCard extends StatelessWidget {
  const CareCueCard(this.cue, {super.key});
  final CareCue cue;

  @override
  Widget build(BuildContext context) => _CueButton(
    color: Signal.of(context).panel,
    shape: RoundedRectangleBorder(
      borderRadius: Radii.panel,
      side: BorderSide(color: Signal.of(context).line),
    ),
    onPressed: () => context.go(Routes.care),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.md, vertical: 11),
      child: _CueRow(cue, named: true),
    ),
  );
}

/// The same as a strip on a vehicle's instrument face. With a [gauge] its dial is part of the button.
class CareCueStrip extends StatelessWidget {
  const CareCueStrip(this.cue, {super.key, this.gauge});
  final CareCue cue;
  final CareGauge? gauge;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return _CueButton(
      shape: RoundedRectangleBorder(
        borderRadius: gauge == null ? BorderRadius.zero : BorderRadius.vertical(top: Radii.well.topLeft),
      ),
      onPressed: () => context.go(Routes.care),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (gauge case final gauge?) CareDial(cue.item, gauge),
          DecoratedBox(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: signal.edge)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.lg, vertical: 11),
              child: _CueRow(cue, gauge: gauge),
            ),
          ),
        ],
      ),
    );
  }
}

/// The same in the vehicle selector, small enough to follow each vehicle.
class CareCueLine extends ConsumerWidget {
  const CareCueLine(this.cue, {super.key, required this.onPressed});
  final CareCue cue;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = Strings.of(context), signal = Signal.of(context), f = ref.watch(formatsProvider);
    final due = cue.item.due;
    return Padding(
      // Under the vehicle's name, or across the narrowest sheets.
      padding: EdgeInsets.only(
        left: MediaQuery.sizeOf(context).width < 340 ? 0 : VehicleThumbnail.widthOf(context) + Space.md,
        bottom: 7,
      ),
      child: _CueButton(
        color: signal.badge,
        shape: const RoundedRectangleBorder(borderRadius: Radii.control),
        onPressed: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            spacing: Space.sm,
            children: [
              SignalIcon(due.status.icon, size: 18, color: due.status.ink(signal)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cue.item.reminder.title,
                      style: sans(14, weight: FontWeight.w600, height: 1.3, color: signal.ink),
                    ),
                    Text(dueText(due, s, f), style: sans(14, height: 1.3, color: signal.ink)),
                    for (final text in [
                      if (due.stale) s.careReadingOld(due.readingDays!),
                      if (cue.more > 0) s.careMoreAttention(cue.more),
                    ])
                      Text(text, style: sans(13, height: 1.3, color: signal.ink)),
                  ],
                ),
              ),
              SignalIcon(SignalIcons.right, size: 18, color: signal.action),
            ],
          ),
        ),
      ),
    );
  }
}

class _CueButton extends StatelessWidget {
  const _CueButton({required this.shape, required this.onPressed, required this.child, this.color});
  final OutlinedBorder shape;
  final Color? color;
  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return MergeSemantics(
      child: Semantics(
        hint: Strings.of(context).careOpens,
        child: TextButton(
          onPressed: onPressed,
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size(double.infinity, touchTarget)),
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            backgroundColor: WidgetStatePropertyAll(color),
            overlayColor: WidgetStatePropertyAll(signal.ink.withValues(alpha: .06)),
            shape: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.focused)
                  ? shape.copyWith(side: BorderSide(color: signal.ink, width: 2))
                  : shape,
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _CueRow extends ConsumerWidget {
  const _CueRow(this.cue, {this.gauge, this.named = false});
  final CareCue cue;
  final CareGauge? gauge;

  /// Whether to say which vehicle it is for.
  final bool named;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = Strings.of(context), signal = Signal.of(context), f = ref.watch(formatsProvider);
    final CareItem(:reminder, :due, :vehicle) = cue.item;
    final date = reminder.dueDate == null ? null : f.date(reminder.dueDate!);
    final status = dueText(due, s, f);
    return Row(
      spacing: Space.md,
      children: [
        StatusLamp(due.status),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                reminder.title,
                style: sans(15, weight: FontWeight.w600, height: 1.25, color: signal.ink),
              ),
              Text(
                // The dial above shows the rest.
                gauge == null ? status : due.status.label(s),
                semanticsLabel: gauge == null
                    ? null
                    : '$status · ${repeatText(reminder.repeat!, s, f, byDate: gauge!.byDate)}',
                style: sans(14, weight: cue.urgent ? FontWeight.w600 : FontWeight.w500, color: due.status.ink(signal)),
              ),
              Text(
                [?eitherText(dueOdometer(reminder, f), date, s), if (named) vehicle.name].join(' · '),
                style: sans(13, color: signal.muted),
              ),
              if (due.stale || cue.more > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 5),
                  child: Wrap(
                    spacing: 5,
                    runSpacing: 5,
                    children: [
                      if (due.stale)
                        SignalBadge(s.careReadingOld(due.readingDays!), icons: const [SignalIcons.odometer]),
                      if (cue.more > 0) SignalBadge(s.careMoreAttention(cue.more)),
                    ],
                  ),
                ),
            ],
          ),
        ),
        SignalIcon(SignalIcons.right, color: signal.action),
      ],
    );
  }
}

/// How much of the interval is left, from where the work is due to one whole interval ahead.
/// The words beside it say the same, so screen readers skip it.
class CareDial extends ConsumerWidget {
  const CareDial(this.item, this.gauge, {super.key});
  final CareItem item;
  final CareGauge gauge;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = Strings.of(context), signal = Signal.of(context), f = ref.watch(formatsProvider);
    final due = item.due;
    return ExcludeSemantics(
      child: Center(
        child: FractionallySizedBox(
          widthFactor: .9,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: AspectRatio(
              aspectRatio: 340 / 246,
              child: CustomPaint(
                painter: _GaugePainter(signal, gauge, late: due.status == DueStatus.overdue),
                child: Align(
                  alignment: const Alignment(0, -.1),
                  child: FractionallySizedBox(
                    widthFactor: .54,
                    heightFactor: .6,
                    child: Column(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: Radii.control,
                            child: VehiclePicture(item.vehicle, large: true, silhouetteWidth: 150),
                          ),
                        ),
                        for (final (text, style) in [
                          (
                            gauge.byDate ? daysText(due.days!, s) : kmText(due.km!, s, f),
                            reading(36, color: signal.ink),
                          ),
                          (
                            repeatText(item.reminder.repeat!, s, f, byDate: gauge.byDate),
                            sans(14, color: signal.muted),
                          ),
                        ])
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(text, style: style, textScaler: TextScaler.noScaling),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The service gauge of docs/design/odometrix-signal.html. Past the target the needle rests on zero.
class _GaugePainter extends CustomPainter {
  const _GaugePainter(this.signal, this.gauge, {required this.late});
  final Signal signal;
  final CareGauge gauge;
  final bool late;

  static const _start = math.pi * 5 / 6, _sweep = math.pi * 4 / 3;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / 340)
      ..translate(170, 166);
    final rim = Rect.fromCircle(center: Offset.zero, radius: 146);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..color = signal.edge;
    canvas.drawArc(rim, _start, _sweep, false, paint);
    if (gauge.soon > 0) {
      paint
        ..strokeWidth = 9
        ..color = late ? Signal.over : Signal.soon;
      canvas.drawArc(rim, _start, _sweep * gauge.soon, false, paint);
    }
    paint.color = signal.tick;
    for (var i = 0; i <= 30; i++) {
      final major = i % 5 == 0, way = Offset.fromDirection(_start + _sweep * i / 30);
      paint.strokeWidth = major ? 2 : 1.1;
      canvas.drawLine(way * (major ? 123 : 130), way * 138, paint);
    }
    final at = _start + _sweep * gauge.left, tip = Offset.fromDirection(at, 141);
    final low = Offset.fromDirection(at - .042, 100), high = Offset.fromDirection(at + .042, 100);
    canvas.drawPath(Path()..addPolygon([tip, low, high], true), Paint()..color = signal.accent);
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.signal != signal || old.gauge.left != gauge.left || old.gauge.soon != gauge.soon || old.late != late;
}
