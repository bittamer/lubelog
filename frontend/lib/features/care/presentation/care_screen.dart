import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/badge.dart';
import '../../../app/design/controls.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../notifications/domain/odometer_prompt.dart';
import '../../vehicles/domain/vehicle_choice.dart';
import '../../vehicles/domain/vehicles.dart';
import '../../vehicles/presentation/vehicles_state.dart';
import '../domain/due.dart';
import '../domain/reminders.dart';
import 'due_text.dart';

/// Reminders and planned work, for the chosen vehicle or all of them.
class CareScreen extends ConsumerWidget {
  const CareScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = Strings.of(context);
    final items = ref.watch(shownCareProvider);
    final canAdd = ref.watch(managesCareProvider) && ref.watch(vehiclesProvider).isNotEmpty;
    final named = ref.watch(chosenVehicleProvider) == null;
    return PageBody(
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.end,
          children: [
            PageTitle(s.care),
            // On one line with the title, although a button is taller.
            if (canAdd) Transform.translate(offset: const Offset(0, 9), child: const _Add()),
          ],
        ),
        if (items == null)
          const _NotReady()
        else if (items.isEmpty) ...[
          const SizedBox(height: 20),
          EmptyNote(icon: SignalIcons.care, heading: s.careEmptyTitle, text: s.careEmpty),
          const _OdometerPrompt(),
        ] else ...[
          if (!items.any((item) => item.group == CareGroup.attention)) const _OdometerPrompt(),
          for (final (group, title) in [
            (CareGroup.attention, s.needsAttention),
            (CareGroup.upcoming, s.careUpcoming),
            (CareGroup.planned, s.carePlanned),
            (CareGroup.paused, s.carePaused),
          ])
            if (items.where((item) => item.group == group).toList() case final rows when rows.isNotEmpty) ...[
              SectionTitle(s.careGroup(title, rows.length)),
              const SizedBox(height: Space.sm),
              for (final item in rows) _Row(item, named: named, key: ValueKey(item.reminder.id)),
              if (group == CareGroup.attention) const _OdometerPrompt(),
            ],
        ],
      ],
    );
  }
}

/// Asks for a reading where its owner chose to be asked. It never counts as work.
class _OdometerPrompt extends ConsumerWidget {
  const _OdometerPrompt();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(odometerPromptProvider);
    if (unread.isEmpty) return const SizedBox.shrink();
    final s = Strings.of(context), f = ref.watch(formatsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(s.notifyOdometer),
        const SizedBox(height: Space.sm),
        for (final (:vehicle, :last) in unread)
          ActionRow(
            picture: const StatusLamp(DueStatus.onTrack, icon: SignalIcons.odometer),
            title: s.odometerNote,
            subtitle: [last == null ? s.noOdometer : s.odometerLast(f.date(isoDay(last))), vehicle.name].join(' · '),
            trailing: SignalIcons.right,
            onPressed: () => openForm(context, '${Routes.reading(Routes.care)}?vehicle=${vehicle.id}', Routes.care),
          ),
      ],
    );
  }
}

class _Add extends StatelessWidget {
  const _Add();

  @override
  Widget build(BuildContext context) {
    final signal = Signal.of(context);
    return TextButton(
      onPressed: () => openForm(context, Routes.newReminder(Routes.care), Routes.care),
      style: ButtonStyle(
        minimumSize: const WidgetStatePropertyAll(Size(touchTarget, touchTarget)),
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        foregroundColor: WidgetStatePropertyAll(signal.action),
        overlayColor: WidgetStatePropertyAll(signal.action.withValues(alpha: .1)),
        shape: WidgetStateProperty.resolveWith(
          (states) => RoundedRectangleBorder(
            borderRadius: Radii.control,
            side: states.contains(WidgetState.focused) ? BorderSide(color: signal.ink, width: 2) : BorderSide.none,
          ),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: Space.xs,
        children: [
          SignalIcon(SignalIcons.add, size: 18, color: signal.action),
          Flexible(
            child: Text(Strings.of(context).careAdd, style: sans(15, weight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}

/// Never says that nothing is due before the reminders are here.
class _NotReady extends ConsumerWidget {
  const _NotReady();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(vehicleListProvider).hasValue) return const VehiclesNotReady();
    final s = Strings.of(context);
    if (ref.watch(reminderListProvider).isLoading) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: Space.xl),
        child: Text(
          s.careOpening,
          textAlign: TextAlign.center,
          style: sans(15, color: Signal.of(context).muted),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.md,
      children: [
        const SizedBox.shrink(),
        Notice(s.careNotHere, tone: NoticeTone.problem),
        ActionButton(
          label: s.tryAgain,
          style: ActionStyle.outlined,
          onPressed: () {
            if (ref.read(accountIdProvider) case final account?) ref.invalidate(remindersProvider(account));
          },
        ),
      ],
    );
  }
}

class _Row extends ConsumerWidget {
  const _Row(this.item, {super.key, required this.named});
  final CareItem item;

  /// Whether to say which vehicle it is for.
  final bool named;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = Strings.of(context), signal = Signal.of(context), f = ref.watch(formatsProvider);
    final CareItem(:reminder, :due) = item;
    final odometer = dueOdometer(reminder, f), date = reminder.dueDate == null ? null : f.date(reminder.dueDate!);
    final facts = [?eitherText(odometer, date, s), if (named) item.vehicle.name].join(' · ');
    final calm = item.paused || due.status == DueStatus.planned || due.status == DueStatus.onTrack;
    return ActionRow(
      picture: StatusLamp(due.status, paused: item.paused),
      title: reminder.title,
      details: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            careStatus(item, s, f),
            style: sans(14, weight: calm ? FontWeight.w500 : FontWeight.w600, color: careInk(item, signal)),
          ),
          if (facts.isNotEmpty) Text(facts, style: sans(13, color: signal.muted)),
          if (!item.paused)
            for (final (icon, text) in [
              if (item.snoozed) (SignalIcons.clock, s.careSnoozed(f.date(reminder.snoozedUntil!))),
              if (item.provisional) (SignalIcons.sync, s.syncWaiting),
              if (item.awaitsReading) (SignalIcons.odometer, s.careAwaitsTag),
              if (due.stale) (SignalIcons.odometer, s.careReadingOld(due.readingDays!)),
            ])
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: SignalBadge(text, icons: [icon]),
              ),
        ],
      ),
      onPressed: () => openReminder(context, reminder.id),
    );
  }
}
