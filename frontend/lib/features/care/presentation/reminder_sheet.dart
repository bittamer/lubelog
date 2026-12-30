import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/fact_panel.dart';
import '../../../app/design/icons.dart';
import '../../../app/design/page_body.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../app/router.dart';
import '../../../app/sheet.dart';
import '../../../core/clock.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../history/domain/timeline.dart';
import '../../vehicles/domain/vehicles.dart';
import '../domain/due.dart';
import '../domain/reminders.dart';
import 'due_text.dart';

/// One reminder: how it stands and what can be done about it.
class ReminderSheet extends ConsumerWidget {
  const ReminderSheet({super.key, required this.state});
  final GoRouterState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signal = Signal.of(context), f = ref.watch(formatsProvider);
    final id = state.uri.queryParameters['reminder'];
    final items = ref.watch(careProvider);
    final item = items?.where((item) => item.reminder.id == id).firstOrNull;
    return SheetFrame(
      state: state,
      title: (s) => item?.reminder.title ?? s.careReminder,
      builder: (context, s, close) {
        if (item == null) {
          final failed = ref.watch(reminderListProvider).hasError || ref.watch(vehicleListProvider).hasError;
          return [
            if (items != null)
              Notice(s.careGone, tone: NoticeTone.information)
            else if (failed)
              Notice(s.careNotHere, tone: NoticeTone.problem)
            else
              Text(s.careOpening, style: sans(15, color: signal.muted)),
          ];
        }
        final CareItem(:reminder, :vehicle, :due) = item;
        final latest = ref.watch(latestReadingProvider(vehicle.id));
        final odometer = dueOdometer(reminder, f);
        return [
          Row(
            spacing: Space.md,
            children: [
              StatusLamp(due.status, paused: item.paused),
              Expanded(
                child: Text(
                  careStatus(item, s, f),
                  style: sans(15, weight: FontWeight.w600, color: careInk(item, signal)),
                ),
              ),
            ],
          ),
          if (item.snoozed) ...[
            const SizedBox(height: Space.sm),
            Align(
              alignment: Alignment.centerLeft,
              child: StatusTag(s.careSnoozed(f.date(reminder.snoozedUntil!)), icon: SignalIcons.clock),
            ),
          ],
          const SizedBox(height: Space.md),
          FactPanel(
            facts: {
              s.fieldVehicle: vehicle.name,
              if (reminder.repeat case final repeat?) ...{
                s.careRepeats: repeatText(repeat, s, f),
                s.careCounts: repeat.fixed ? s.careBasisDue : s.careBasisDone,
              },
              if (reminder.dueDate case final date?) s.visitDate: f.date(date),
              s.odometer: ?odometer,
              if (ownWarning(reminder, s, f) case final ahead?) s.careWarning: s.careAhead(ahead),
              if (odometer != null && latest != null)
                s.careLastReading:
                    '${f.odometerText(latest.odometer(f)!)} · ${f.date(isoDay(latest.occurredAt.toLocal()))}',
            },
          ),
          if (odometer != null && latest == null) ...[
            const SizedBox(height: Space.sm),
            Text(s.careNeedsReading, style: sans(14, color: signal.muted)),
          ],
          if (item.awaitsReading) ...[
            const SizedBox(height: Space.sm),
            Text(s.careAwaits, style: sans(14, color: signal.muted)),
          ],
          if (due.stale) ...[const SizedBox(height: Space.sm), Caution(s.careReadingOldNote(due.readingDays!))],
          if (due.atMost) ...[const SizedBox(height: Space.sm), Caution(s.distanceUnknown)],
          if (reminder.notes.isNotEmpty) ...[
            const SizedBox(height: Space.md),
            Text(reminder.notes, style: sans(15, color: signal.ink)),
          ],
          const SizedBox(height: Space.md),
          if (ref.watch(managesCareProvider)) _Actions(item, close: close),
        ];
      },
    );
  }
}

enum _Asking { nothing, done, snooze, delete }

class _Actions extends ConsumerStatefulWidget {
  const _Actions(this.item, {required this.close});
  final CareItem item;
  final VoidCallback close;

  @override
  ConsumerState<_Actions> createState() => _ActionsState();
}

class _ActionsState extends ConsumerState<_Actions> {
  var _asking = _Asking.nothing;
  bool _busy = false;
  String? _problem;

  void _ask(_Asking what) => setState(() {
    _asking = what;
    _problem = null;
  });

  /// Without an answer nothing here changes, and the same button tries again.
  Future<void> _run(Future<void> Function(Reminders reminders) change, {String? leaving}) async {
    final account = ref.read(accountIdProvider);
    if (_busy || account == null) return;
    final s = Strings.of(context), messenger = ScaffoldMessenger.of(context), close = widget.close;
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? problem;
    try {
      await change(ref.read(remindersProvider(account).notifier));
    } on Object catch (error) {
      problem = careProblem(error, s);
    }
    if (problem == null && leaving != null && messenger.mounted) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(leaving)));
    }
    // A sync can have taken the reminder, and these buttons with it, before the answer came.
    if (problem == null && leaving != null) return close();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
      if (problem == null) _asking = _Asking.nothing;
    });
  }

  Future<void> _pickSnooze(DateTime tomorrow) async {
    final day = await showDatePicker(
      context: context,
      initialDate: tomorrow,
      firstDate: tomorrow,
      lastDate: DateTime(tomorrow.year + 1, tomorrow.month, tomorrow.day),
    );
    if (day != null && mounted) await _snooze(day);
  }

  Future<void> _snooze(DateTime? until) => _run((reminders) => reminders.snooze(widget.item.reminder, until));

  void _edit({bool due = false}) {
    final id = widget.item.reminder.id;
    openForm(context, Routes.editReminder(id, due: due), Routes.reminder(id));
  }

  /// The odometer form over Care. Closing it comes back here.
  void _read() {
    final CareItem(:reminder, :vehicle) = widget.item;
    openForm(context, '${Routes.reading(Routes.care)}?vehicle=${vehicle.id}', Routes.reminder(reminder.id));
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context), f = ref.watch(formatsProvider);
    final CareItem(:reminder, :due, :snoozed, :paused) = widget.item;
    final planned = due.status == DueStatus.planned, repeats = reminder.repeat != null;
    final unread = reminder.dueOdometer != null && due.km == null;
    // Nothing would come back after a snooze without a date or a distance.
    final canSnooze = !paused && (reminder.dueDate != null || reminder.dueOdometer != null);
    final today = ref.watch(clockProvider)();
    DateTime inDays(int days) => DateTime(today.year, today.month, today.day + days);
    ActionButton cancel() =>
        ActionButton(label: s.cancel, style: ActionStyle.outlined, onPressed: _busy ? null : () => _ask(.nothing));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_problem case final problem?) ...[
          Notice(problem, tone: NoticeTone.problem),
          const SizedBox(height: Space.sm),
        ],
        ...switch (_asking) {
          _Asking.nothing => [
            // Closing one occurrence of a schedule would need the next one.
            if (paused)
              ActionButton(
                label: _busy ? s.saving : s.careResume,
                onPressed: _busy ? null : () => _run((r) => r.pause(reminder, paused: false)),
              )
            else if (!repeats)
              ActionButton(label: s.careFinish, onPressed: () => _ask(.done)),
            if (paused || !repeats) const SizedBox(height: 14),
            if (due.stale || unread)
              ActionRow(
                leading: SignalIcons.odometer,
                title: s.careUpdateReading,
                subtitle: s.careUpdateReadingHint,
                onPressed: _read,
              ),
            if (canSnooze)
              ActionRow(
                leading: SignalIcons.clock,
                title: s.careSnooze,
                subtitle: s.careSnoozeHint,
                onPressed: () => _ask(.snooze),
              ),
            ActionRow(
              leading: SignalIcons.date,
              title: planned ? s.careSchedule : s.careReschedule,
              subtitle: s.careRescheduleHint,
              onPressed: () => _edit(due: true),
            ),
            if (repeats && !paused)
              ActionRow(
                leading: SignalIcons.pause,
                title: s.carePause,
                subtitle: s.carePauseHint,
                onPressed: () => _run((r) => r.pause(reminder, paused: true)),
              ),
            ActionRow(leading: SignalIcons.edit, title: s.edit, subtitle: s.careEditHint, onPressed: _edit),
            const SizedBox(height: 6),
            ActionButton(
              label: repeats ? s.careDeleteSchedule : s.careDelete,
              style: ActionStyle.dangerOutlined,
              onPressed: () => _ask(.delete),
            ),
          ],
          _Asking.done => [
            Notice(s.careFinishAsk, tone: NoticeTone.warning),
            const SizedBox(height: 14),
            ActionButton(
              label: _busy ? s.saving : s.careFinish,
              onPressed: _busy ? null : () => _run((r) => r.complete(reminder), leaving: s.careFinished),
            ),
            const SizedBox(height: Space.sm),
            cancel(),
          ],
          _Asking.delete => [
            Notice(repeats ? s.careDeleteScheduleAsk : s.careDeleteAsk, tone: NoticeTone.warning),
            const SizedBox(height: 14),
            ActionButton(
              label: _busy
                  ? s.removing
                  : repeats
                  ? s.careDeleteSchedule
                  : s.careDelete,
              style: ActionStyle.danger,
              onPressed: _busy ? null : () => _run((r) => r.delete(reminder), leaving: s.entryRemoved),
            ),
            const SizedBox(height: Space.sm),
            cancel(),
          ],
          _Asking.snooze => [
            Semantics(
              header: true,
              child: Text(
                _busy ? s.saving : s.careSnoozeUntil,
                style: sans(16, weight: FontWeight.w600, color: Signal.of(context).ink),
              ),
            ),
            const SizedBox(height: Space.sm),
            for (final (title, day) in [(s.careTomorrow, inDays(1)), (s.careNextWeek, inDays(7))])
              ActionRow(
                leading: SignalIcons.clock,
                title: title,
                subtitle: f.date(isoDay(day)),
                onPressed: () => _snooze(day),
              ),
            ActionRow(leading: SignalIcons.date, title: s.careChooseDate, onPressed: () => _pickSnooze(inDays(1))),
            if (snoozed) ActionRow(leading: SignalIcons.close, title: s.careWake, onPressed: () => _snooze(null)),
            const SizedBox(height: 6),
            cancel(),
          ],
        },
      ],
    );
  }
}
