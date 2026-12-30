import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/api/generated/odometrix_api.dart' hide VehicleDistance;
import '../../../core/storage/local_database.dart';
import '../../../core/storage/local_store.dart';
import '../../history/domain/timeline.dart';
import '../../history/domain/vehicle_distance.dart';
import '../../statistics/domain/stats_period.dart' show CalendarDate;
import 'due.dart';
import 'recurrence.dart';
import 'reminders.dart';

/// When the next occurrence is due, and where the dates of a fixed schedule count from.
typedef Following = ({CalendarDate? date, Mark? mark, CalendarDate? anchor});

/// What comes after an occurrence due at [target] and [mark].
///
/// [done] is the reading noted with the work and [readingId] its name in [distance]. Without one the
/// distance waits, whatever other readings say. The server computes the same in
/// backend/apps/care/completion.py. Both have to agree with
/// fixtures/calculations/completion_next.json. See docs/adr/0038-completion-by-record.md.
Following following(
  Rule rule, {
  CalendarDate? target,
  Mark? mark,
  CalendarDate? anchor,
  required CalendarDate doneOn,
  Mark? done,
  required String readingId,
  required VehicleDistance distance,
}) {
  final date = rule.nextDate(doneOn, target: target, anchor: anchor);
  final left = mark == null || done == null ? null : Due.leftAt(mark, distance, readingId);
  return (
    date: date,
    mark: rule.nextMark(done, target: mark, leftKm: left),
    anchor: date == null
        ? null
        : rule.fixed
        ? anchor ?? target ?? doneOn
        : doneOn,
  );
}

/// The next occurrence's ID. The server gives it the same one, so that this device can complete that
/// one too before it has heard of it.
String followingId(String reminderId) => const Uuid().v5(reminderId, 'next');

/// What [done] leaves behind once a record completes it. Null when it happens only once.
Reminder? nextOccurrence(
  Reminder done, {
  required String doneOn,
  required Observation? reading,
  required Mark? mark,
  required VehicleDistance distance,
}) {
  final repeat = done.repeat, rule = Rule.saved(repeat);
  if (repeat == null || rule == null) return null;
  final then = following(
    rule,
    target: CalendarDate.tryParse(done.dueDate),
    mark: Mark.saved(done.dueOdometer),
    anchor: CalendarDate.tryParse(repeat.anchorDate),
    doneOn: CalendarDate.parse(doneOn),
    done: mark,
    readingId: reading?.id ?? '',
    distance: distance,
  );
  final id = followingId(done.id);
  return Reminder(
    id: id,
    garageId: done.garageId,
    vehicleId: done.vehicleId,
    clientId: id,
    title: done.title,
    notes: done.notes,
    dueDate: then.date?.iso,
    dueOdometer: switch (then.mark) {
      final mark? => SavedDueOdometer(
        enteredValue: '${mark.value}',
        enteredUnit: ReadingUnit.fromJson(mark.unit.name),
        odometerKm: '${mark.unit.toKm(mark.value).round(scale: 1)}',
        setAt: mark.at,
      ),
      null => null,
    },
    repeat: SavedRepeat(
      every: repeat.every,
      period: repeat.period,
      distance: repeat.distance,
      fixed: repeat.fixed,
      anchorDate: then.anchor?.iso,
      pausedAt: repeat.pausedAt,
    ),
    warnDays: done.warnDays,
    warnDistance: done.warnDistance,
    payment: done.payment,
    snoozedUntil: null,
    completedAt: null,
    version: 0,
    createdAt: done.createdAt,
    updatedAt: done.updatedAt,
  );
}

/// Whether the period of a fixed schedule that [reminder] stands for has yet to begin on [day].
///
/// Its last one is covered then. Completing it as well would skip a period, which only its owner can
/// want. Work that counts from when it is done just starts over, so it never runs ahead.
bool startsLater(Reminder reminder, {required String day, required VehicleDistance distance, String? readingId}) {
  final rule = Rule.saved(reminder.repeat), mark = Mark.saved(reminder.dueOdometer);
  if (rule == null || !rule.fixed) return false;
  final target = CalendarDate.tryParse(reminder.dueDate), since = target == null ? null : rule.dateBefore(target);
  if (since != null) return CalendarDate.parse(day) < since;
  final at = readingId ?? distance.latest?.reading.id, interval = rule.distanceKm;
  final left = mark == null || at == null ? null : Due.leftAt(mark, distance, at);
  return left != null && interval != null && left > interval;
}

/// Something to do, and whether only this device knows so far that it is next.
typedef ToDo = ({Reminder reminder, bool provisional});

/// What is left of [reminders] once every record on this device counts.
///
/// The server's list is older than the records that still wait, and for a moment than those it just
/// accepted. Deriving the rest from the records keeps both right: a corrected or removed one changes
/// or takes back what followed from it, and sending it twice moves nothing twice.
List<ToDo> afterRecords(
  List<Reminder> reminders,
  Iterable<LocalRecord> records,
  VehicleDistance Function(String vehicleId) distanceOf, {
  String? except,
}) {
  final open = <String, ToDo>{for (final reminder in reminders) reminder.id: (reminder: reminder, provisional: false)};
  // In the order in which they go out. The first one completes, as on the server. One it refused may
  // never have happened.
  final completing = [
    for (final record in records)
      if (record.completesJson != null && record.syncStatus != SyncStatus.failed && record.clientId != except) record,
  ]..sort((a, b) => a.createdLocalAt.compareTo(b.createdLocalAt));
  for (final record in completing) {
    final completes = record.completes!;
    for (final named in completes.reminders) {
      if (record.syncStatus == SyncStatus.synced && named.outcome != CompletionOutcome.completed) continue;
      final done = open[named.reminderId]?.reminder;
      if (done == null || done.vehicleId != record.vehicleId) continue;
      open.remove(named.reminderId);
      final next = nextOccurrence(
        done,
        doneOn: completes.doneOn,
        reading: record.observation,
        mark: record.readingMark,
        distance: distanceOf(record.vehicleId),
      );
      if (next != null) open[next.id] = (reminder: next, provisional: true);
    }
  }
  return [...open.values];
}

extension ReadingMark on LocalRecord {
  Mark? get readingMark =>
      enteredValue == null || enteredUnit == null ? null : Mark(Decimal.parse(enteredValue!), enteredUnit!, occurredAt);
}

/// Everything still to do as this device knows it, leaving out what the record named by the argument
/// completes. Null until the reminders are here.
final toDoProvider = Provider.autoDispose.family<List<ToDo>?, String?>((ref, except) {
  final reminders = ref.watch(reminderListProvider).value;
  if (reminders == null) return null;
  return afterRecords(
    reminders,
    ref.watch(timelineProvider).value ?? const [],
    (vehicleId) => ref.watch(vehicleDistanceProvider(vehicleId)),
    except: except,
  );
});

/// The record that completed the occurrence before [reminderId], on this device.
LocalRecord? completedBefore(String reminderId, Iterable<LocalRecord> records) => records
    .where(
      (record) =>
          record.syncStatus != SyncStatus.failed &&
          (record.completes?.reminders.any(
                (row) => row.outcome == CompletionOutcome.completed && followingId(row.reminderId) == reminderId,
              ) ??
              false),
    )
    .firstOrNull;
