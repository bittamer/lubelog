import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/design/controls.dart';
import '../../../app/design/signal.dart';
import '../../../app/preferences.dart';
import '../../../core/api/generated/odometrix_api.dart' hide VehicleDistance;
import '../../../core/clock.dart';
import '../../../core/l10n/formats.dart';
import '../../../core/l10n/generated/strings.dart';
import '../../../core/storage/local_store.dart';
import '../../capture/presentation/capture_draft.dart';
import '../../history/domain/corrections.dart';
import '../../history/domain/timeline.dart';
import '../../history/domain/vehicle_distance.dart';
import '../domain/completion.dart';
import '../domain/recurrence.dart';
import 'due_text.dart';

/// What the form says so far about the visit or payment.
class CompletingEntry {
  const CompletingEntry({
    required this.vehicleId,
    required this.at,
    this.tasks = const [],
    this.payment,
    this.mark,
    this.reading,
  });
  final String vehicleId;
  final DateTime at;

  /// The work of a visit, or what a payment is for.
  final List<String> tasks;
  final Expense? payment;

  /// The reading that goes with it, as entered and as one more observation of the vehicle.
  final Mark? mark;
  final Observation? reading;

  String get day => isoDay(at);
}

/// How well a reminder fits the entry.
enum _Fit { none, close, exact }

/// One reminder the entry can complete.
class CompletionChoice {
  const CompletionChoice(
    this.id,
    this.title, {
    required this.chosen,
    this.reminder,
    this.next,
    this.outcome,
    this.upcoming,
  });
  final String id, title;
  final bool chosen;

  /// What is still to do. Null when the record had closed it before this edit.
  final Reminder? reminder;

  /// What follows from completing it. Null for something to do once.
  final Reminder? next;

  /// What the server said came of it, for a record being edited.
  final CompletionOutcome? outcome;

  /// What had followed by then and is still to do.
  final Reminder? upcoming;

  /// Whether the distance would wait, because the entry has no reading.
  bool get waits => chosen && next?.repeat?.distance != null && next?.dueOdometer == null;
}

/// Which reminders the entry in a form completes. Its owner decides. Until then one that clearly fits
/// is chosen, unless the entry is from an earlier day, repeats another one or is being edited, or a
/// fixed schedule is already ahead.
class CompletionDraft {
  CompletionDraft({this.capture, this.edit}) {
    for (final MapEntry(:key, :value) in (capture?.values['completes'] as Map<String, Object?>? ?? {}).entries) {
      _decided[key] = value == true;
    }
    for (final row in edit?.initial.completes?.reminders ?? const <CompletedReminder>[]) {
      _decided[row.reminderId] = true;
    }
  }

  final CaptureDraft? capture;
  final RecordEdit? edit;
  final _decided = <String, bool>{};

  /// The question on the screen. Saving again while it is still the same one confirms it.
  String? asked;

  String? get _except => edit?.original.clientId;

  void _decide(String id, bool chosen) {
    _decided[id] = chosen;
    asked = null;
    capture?.put('completes', {..._decided});
  }

  /// Another vehicle has other reminders.
  bool _ours(CompletingEntry entry) => edit == null || edit!.original.vehicleId == entry.vehicleId;

  static _Fit _fit(Reminder reminder, CompletingEntry entry) {
    String plain(String text) => text.trim().toLowerCase();
    if (reminder.payment case final planned?) {
      final paid = entry.payment;
      if (paid == null || paid.category != planned.category) return _Fit.none;
      final (a, b) = (plain(paid.label), plain(planned.label));
      return a == b
          ? _Fit.exact
          : a.isEmpty || b.isEmpty
          ? _Fit.close
          : _Fit.none;
    }
    return entry.tasks.any((task) => plain(task) == plain(reminder.title)) ? _Fit.exact : _Fit.none;
  }

  List<CompletionChoice> choices(
    CompletingEntry entry, {
    required List<ToDo> open,
    required VehicleDistance distance,
    required DateTime now,
  }) {
    final here = [
      for (final (:reminder, provisional: _) in open)
        if (reminder.vehicleId == entry.vehicleId) reminder,
    ];
    final fits = {for (final reminder in here) reminder.id: edit == null ? _fit(reminder, entry) : _Fit.none};
    String subject(Reminder reminder) => switch (reminder.payment) {
      final payment? => '${payment.category} ${payment.label.trim().toLowerCase()}',
      null => reminder.title.trim().toLowerCase(),
    };
    final exact = [...here.where((reminder) => fits[reminder.id] == _Fit.exact).map(subject)];
    final suggests = edit == null && capture?.values['repeated'] != true && entry.day.compareTo(isoDay(now)) >= 0;
    final travelled = entry.reading == null
        ? distance
        : VehicleDistance.measure([...distance.readings.map((row) => row.reading), entry.reading!]);
    Reminder? next(Reminder reminder) =>
        nextOccurrence(reminder, doneOn: entry.day, reading: entry.reading, mark: entry.mark, distance: travelled);
    return [
      for (final reminder in here)
        if (_decided.containsKey(reminder.id) || fits[reminder.id] != _Fit.none)
          CompletionChoice(
            reminder.id,
            reminder.title,
            // Two that fit alike are for their owner to tell apart.
            chosen:
                _decided[reminder.id] ??
                (suggests &&
                    fits[reminder.id] == _Fit.exact &&
                    !startsLater(reminder, day: entry.day, distance: travelled, readingId: entry.reading?.id) &&
                    exact.where((other) => other == subject(reminder)).length == 1),
            reminder: reminder,
            next: next(reminder),
          ),
      if (_ours(entry))
        for (final row in edit?.initial.completes?.reminders ?? const <CompletedReminder>[])
          if (!here.any((reminder) => reminder.id == row.reminderId))
            CompletionChoice(
              row.reminderId,
              row.title,
              chosen: _decided[row.reminderId] ?? false,
              outcome: row.outcome,
              upcoming: here.where((reminder) => reminder.id == followingId(row.reminderId)).firstOrNull,
            ),
    ];
  }

  /// What to save with the record.
  static Completed? result(CompletingEntry entry, List<CompletionChoice> choices) {
    final chosen = [...choices.where((choice) => choice.chosen)];
    return chosen.isEmpty
        ? null
        : Completed(
            doneOn: entry.day,
            reminders: [
              for (final choice in chosen)
                CompletedReminder(
                  reminderId: choice.id,
                  title: choice.title,
                  outcome: choice.outcome ?? CompletionOutcome.completed,
                ),
            ],
          );
  }

  /// What its owner has to confirm before an entry from the past, or a change to one, moves a
  /// schedule. Null when there is nothing to ask.
  String? question(CompletingEntry entry, List<CompletionChoice> choices, DateTime now, Strings s, Formats f) {
    String? named(Iterable<CompletionChoice> of) => of.isEmpty ? null : of.map((choice) => choice.title).join(', ');
    final before = edit?.initial;
    if (before != null &&
        before.completesJson != null &&
        _ours(entry) &&
        isoDay(before.occurredAt.toLocal()) == entry.day &&
        before.readingMark?.value == entry.mark?.value &&
        choices.every((choice) => choice.chosen)) {
      return null; // Nothing that a schedule depends on.
    }
    final closed = choices.where((choice) => choice.outcome == CompletionOutcome.completed);
    if (named(closed.where((choice) => !choice.chosen)) case final titles?) return s.careReopensNamed(titles);
    if (named(closed.where((choice) => choice.upcoming != null)) case final titles?) return s.careCorrects(titles);
    final chosen = [...choices.where((choice) => choice.chosen && choice.reminder != null)];
    if (chosen.isEmpty || entry.day.compareTo(isoDay(now)) >= 0) return null;
    final day = f.date(entry.day);
    if (chosen case [CompletionChoice(:final title, :final next?)]) {
      if (nextText(next, s, f) case final then?) return s.careEarlierMoves(day, title, then);
    }
    return s.careEarlier(day, named(chosen)!);
  }

  /// Everything a save needs, read once.
  List<CompletionChoice> read(WidgetRef ref, CompletingEntry entry) => choices(
    entry,
    open: ref.read(toDoProvider(_except)) ?? const [],
    distance: distanceForEdit(ref, entry.vehicleId, edit),
    now: ref.read(clockProvider)(),
  );
}

/// When a reminder is due, as a date, an odometer reading or either.
String? nextText(Reminder reminder, Strings s, Formats f) =>
    eitherText(dueOdometer(reminder, f), reminder.dueDate == null ? null : f.date(reminder.dueDate!), s);

/// The reminders an entry can complete, each with what comes next. Takes no room without any.
class CompletionFields extends ConsumerWidget {
  const CompletionFields(
    this.draft, {
    super.key,
    required this.entry,
    required this.typing,
    required this.enabled,
    required this.onChanged,
    this.otherwise,
  });
  final CompletionDraft draft;
  final CompletingEntry Function() entry;

  /// The fields that [entry] reads.
  final List<Listenable> typing;
  final bool enabled;
  final VoidCallback onChanged;

  /// What to show unless a schedule goes on by itself.
  final Widget? otherwise;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = Strings.of(context), signal = Signal.of(context), f = ref.watch(formatsProvider);
    final now = ref.watch(clockProvider)();
    final open = ref.watch(toDoProvider(draft._except)) ?? const <ToDo>[];
    // Read below for whichever vehicle the form is about.
    ref.watch(timelineProvider);
    return ListenableBuilder(
      listenable: Listenable.merge(typing),
      builder: (context, _) {
        final entry = this.entry();
        final choices = [
          ...draft
              .choices(entry, open: open, distance: distanceForEdit(ref, entry.vehicleId, draft.edit), now: now)
              .where((choice) => choice.outcome != CompletionOutcome.gone),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (choices.isNotEmpty) ...[
              Semantics(
                header: true,
                child: Text(
                  s.careCompletes,
                  style: sans(15, weight: FontWeight.w500, color: signal.ink),
                ),
              ),
              for (final choice in choices)
                TickRow(
                  label: choice.title,
                  hint: _hint(choice, s, f),
                  value: choice.chosen,
                  onChanged: enabled
                      ? (chosen) {
                          draft._decide(choice.id, chosen);
                          onChanged();
                        }
                      : null,
                ),
              if (choices.any((choice) => choice.waits)) ...[
                const SizedBox(height: Space.xs),
                Text(s.careAwaitsHere, style: sans(14, color: signal.muted)),
              ],
              const SizedBox(height: Space.lg),
            ],
            if (!choices.any((choice) => choice.chosen && choice.next != null)) ?otherwise,
          ],
        );
      },
    );
  }

  static String? _hint(CompletionChoice choice, Strings s, Formats f) {
    if (choice.outcome == CompletionOutcome.alreadyDone) return s.careTakenHint;
    final reminder = choice.reminder;
    if (reminder == null) {
      final then = choice.upcoming == null ? null : nextText(choice.upcoming!, s, f);
      return then == null ? null : s.careThen(then);
    }
    if (!choice.chosen) return nextText(reminder, s, f) ?? s.careNoDue;
    final next = choice.next;
    if (next == null) return s.careCloses;
    final then = nextText(next, s, f);
    return then == null ? s.careAwaitsTag : s.careThen(then);
  }
}
