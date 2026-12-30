"""Finishing reminders by saving a record: what follows, and what a correction or removal undoes.

A record names the occurrences it completes. Each one closes once, and a schedule then gets its next
one in the same transaction. Whoever calls this holds the vehicle's lock, as every other change to a
reminder does. The client computes the same in frontend/lib/features/care/domain/completion.dart.
Both have to agree with fixtures/calculations/completion_next.json. See
docs/adr/0038-completion-by-record.md.
"""

from dataclasses import dataclass
from datetime import date, datetime, timedelta
from typing import Any
from uuid import UUID, uuid4, uuid5

from django.utils import timezone
from rest_framework import serializers

from apps.records.distance import VehicleDistance, vehicle_distance
from apps.records.models import ReadingDetail, ReadingUnit, Record

from .due import left_at
from .models import Completion, Outcome, Reminder, Schedule
from .recurrence import Mark, Rule


class CompletesSerializer(serializers.Serializer[Any]):
    """The reminders this record completes."""

    done_on = serializers.DateField(help_text="The owner's calendar day of the record.")
    reminder_ids = serializers.ListField(
        child=serializers.UUIDField(),
        min_length=1,
        max_length=20,
        help_text="Reminders of the same vehicle. One that is already done or gone does not stop "
        "the record.",
    )

    def validate_reminder_ids(self, ids: list[UUID]) -> list[UUID]:
        return list(dict.fromkeys(ids))


class CompletedReminderSerializer(serializers.Serializer[Any]):
    reminder_id = serializers.UUIDField(source="occurrence_id")
    title = serializers.SerializerMethodField(help_text="Empty when the reminder is gone.")
    outcome = serializers.ChoiceField(
        choices=Outcome.choices,
        help_text="completed closed it, and a schedule moved on. already_done changed nothing, "
        "because something else had completed it. gone means it had been deleted.",
    )

    def get_title(self, completion: Completion) -> str:
        return completion.reminder.title if completion.reminder else ""


class CompletedSerializer(serializers.Serializer[Any]):
    done_on = serializers.DateField()
    reminders = CompletedReminderSerializer(many=True)


COMPLETES_HELP = (
    "In a correction, leaving this out keeps what the record completes, and null takes it back."
)


def completed_by(record: Record) -> dict[str, Any] | None:
    """What a record completes, for the API."""
    found = list(record.completions.all())
    return {"done_on": found[0].done_on, "reminders": found} if found else None


def check_day(attrs: dict[str, Any]) -> None:
    """The day and the moment have to match. A device may be a little ahead, in another zone."""
    completes, at = attrs.get("completes"), attrs["occurred_at"]
    if not completes:
        return
    day = timedelta(days=1)
    if abs(at.date() - completes["done_on"]) > day:
        raise serializers.ValidationError(
            {"completes": ["The day and the moment of the record do not match."]}
        )
    if at > timezone.now() + day:
        raise serializers.ValidationError({"completes": ["This has not happened yet."]})


@dataclass(frozen=True)
class Following:
    """When the next occurrence is due, and where the dates of a fixed schedule count from."""

    due_date: date | None
    mark: Mark | None
    anchor: date | None


def following(
    rule: Rule,
    *,
    target: date | None,
    mark: Mark | None,
    anchor: date | None,
    done_on: date,
    done: Mark | None,
    reading_id: str,
    distance: VehicleDistance,
) -> Following:
    """What comes after an occurrence due at [target] and [mark].

    [done] is the reading noted with the work and [reading_id] its name in [distance]. Without one
    the distance waits, whatever other readings say.
    """
    due_date = rule.next_date(done_on, target=target, anchor=anchor)
    left = None if mark is None or done is None else left_at(mark, distance, reading_id)
    next_mark = (
        rule.next_mark(done, target=mark)
        if left is None  # The reading contradicts the others, so nobody knows what has passed.
        else rule.next_mark(done, target=mark, left_km=left)
    )
    start = (anchor or target or done_on) if rule.fixed else done_on
    return Following(due_date, next_mark, None if due_date is None else start)


def following_id(reminder_id: UUID) -> UUID:
    """The next occurrence's ID. A device knows it too, and can complete that one while offline."""
    return uuid5(reminder_id, "next")


def says_the_same(record: Record, completes: dict[str, Any] | None) -> bool:
    """Whether a repeated request names the same reminders as the first one."""
    saved = completed_by(record)
    if saved is None or completes is None:
        return saved is None and completes is None
    return bool(
        saved["done_on"] == completes["done_on"]
        and {row.occurrence_id for row in saved["reminders"]} == set(completes["reminder_ids"])
    )


def complete(record: Record, completes: dict[str, Any] | None) -> None:
    """Close what a new record completes. One that is done or gone leaves the record valid."""
    if completes:
        for reminder_id in completes["reminder_ids"]:
            _complete(record, completes["done_on"], reminder_id)


@dataclass(frozen=True)
class Standing:
    """What a record had made of its reminders before it changed."""

    at: datetime
    rows: list[tuple[Completion, Following | None]]


def standing(record: Record) -> Standing:
    """Look before changing or removing [record]. Its old reading and day tell what came of them."""
    return Standing(
        record.occurred_at,
        [(row, _following(row)) for row in record.completions.select_related("reminder__schedule")],
    )


def correct(record: Record, before: Standing, data: dict[str, Any]) -> None:
    """Follow a saved correction. The next occurrence moves along unless its owner moved it."""
    if "completes" in data:
        completes = data["completes"]
        wanted = set(completes["reminder_ids"]) if completes else set()
        done_on = completes["done_on"] if completes else None
    else:  # An app from before this keeps the link it does not know about.
        wanted, done_on = {row.occurrence_id for row, _ in before.rows}, None
    for row, was in before.rows:
        if row.occurrence_id not in wanted:
            _release(row, was)
            continue
        wanted.remove(row.occurrence_id)
        row.done_on = done_on or row.done_on + (record.occurred_at.date() - before.at.date())
        row.record = record
        row.save(update_fields=["done_on"])
        if was is not None:
            _retarget(row, was)
    if done_on is not None:
        for reminder_id in data["completes"]["reminder_ids"]:
            if reminder_id in wanted:
                _complete(record, done_on, reminder_id)


def take_back(before: Standing) -> None:
    """A removed record completes nothing. What it closed opens again."""
    for row, was in before.rows:
        _release(row, was)


def _complete(record: Record, done_on: date, reminder_id: UUID) -> None:
    reminder = record.garage.reminders.select_for_update().filter(pk=reminder_id).first()
    if reminder is not None and reminder.vehicle_id != record.vehicle_id:
        raise serializers.ValidationError({"completes": ["Choose reminders of this vehicle."]})
    row = Completion(
        record=record, occurrence_id=reminder_id, reminder=reminder, done_on=done_on, outcome=""
    )
    if reminder is None:
        row.outcome = Outcome.GONE
    elif reminder.completed_at is not None:
        row.outcome = Outcome.ALREADY_DONE
    else:
        row.outcome = Outcome.COMPLETED
        _close(row, reminder)
    row.save(force_insert=True)


def _close(row: Completion, reminder: Reminder) -> None:
    reminder.completed_at = timezone.now()
    reminder.version += 1
    reminder.save()
    if (schedule := reminder.schedule) is None:
        return
    row.repeated, row.anchor_date = True, schedule.anchor_date
    if (then := _following(row)) is None:
        return
    schedule.anchor_date = then.anchor
    schedule.save(update_fields=["anchor_date"])
    upcoming = Reminder(pk=following_id(reminder.pk), client_id=uuid4(), schedule=schedule)
    for name in ("garage_id", "vehicle_id", "author_id", *_KEPT):
        setattr(upcoming, name, getattr(reminder, name))
    upcoming.due_date = then.due_date
    _set_mark(upcoming, then.mark)
    upcoming.save(force_insert=True)


# What an owner wrote. It goes on from one occurrence to the next.
_KEPT = (
    "title",
    "notes",
    "warn_days",
    "warn_value",
    "warn_unit",
    "payment_category",
    "payment_label",
    "payment_amount",
    "payment_currency",
)


def _following(row: Completion) -> Following | None:
    """What this completion makes of its schedule, as the record stands in the database."""
    reminder, record = row.reminder, row.record
    if not row.repeated or reminder is None or reminder.schedule is None:
        return None
    detail = ReadingDetail.objects.filter(record=record).first()
    done = None
    if detail is not None:
        done = Mark(detail.entered_value, ReadingUnit(detail.entered_unit), record.occurred_at)
    return following(
        reminder.schedule.rule,
        target=reminder.due_date,
        mark=reminder.mark,
        anchor=row.anchor_date,
        done_on=row.done_on,
        done=done,
        reading_id=str(record.client_id),
        distance=vehicle_distance(record.vehicle),
    )


def _set_mark(reminder: Reminder, mark: Mark | None) -> None:
    reminder.due_value = mark.value if mark else None
    reminder.due_unit = mark.unit.value if mark else ""
    reminder.due_km = mark.unit.to_km(mark.value) if mark else None
    reminder.due_set_at = mark.at if mark else None


def _next_open(row: Completion) -> tuple[Reminder, Schedule] | None:
    """The occurrence this completion made, while there is still something to do."""
    if row.reminder is None:
        return None
    found = (
        Reminder.objects.select_related("schedule")
        .filter(pk=following_id(row.reminder.pk), completed_at=None)
        .first()
    )
    return (found, found.schedule) if found and found.schedule else None


def _same_mark(reminder: Reminder, mark: Mark | None) -> bool:
    if mark is None:
        return reminder.due_value is None
    return (reminder.due_value, reminder.due_unit) == (mark.value, mark.unit.value)


def _retarget(row: Completion, was: Following) -> None:
    """Move the next occurrence along with a changed record. A date or a number its owner has
    chosen since stays. Nothing here completes anything, so no correction advances twice."""
    found, now = _next_open(row), _following(row)
    if found is None or now is None:
        return
    reminder, schedule = found
    before = (reminder.due_date, reminder.due_value, reminder.due_unit, reminder.due_set_at)
    if reminder.due_date == was.due_date:
        reminder.due_date = now.due_date
        if schedule.anchor_date == was.anchor:
            schedule.anchor_date = now.anchor
            schedule.save(update_fields=["anchor_date"])
    if _same_mark(reminder, was.mark):
        _set_mark(reminder, now.mark)
    after = (reminder.due_date, reminder.due_value, reminder.due_unit, reminder.due_set_at)
    if after == before:
        return
    if after[:3] != before[:3]:
        reminder.snoozed_until = None  # As with any other new target.
    reminder.version += 1
    reminder.save()


def _release(row: Completion, was: Following | None) -> None:
    """Take one completion back. Another record of the same work takes its place."""
    reminder = row.reminder
    row.delete()
    if reminder is None or row.outcome != Outcome.COMPLETED:
        return
    heir = (
        Completion.objects.select_related("record__vehicle", "reminder__schedule")
        .filter(reminder=reminder, outcome=Outcome.ALREADY_DONE, record__deleted_at=None)
        .exclude(record_id=row.record_id)
        .order_by("record__created_at", "pk")
        .first()
    )
    if heir is not None:
        heir.outcome, heir.repeated = Outcome.COMPLETED, row.repeated
        heir.anchor_date = row.anchor_date
        heir.save()
        if was is not None:
            _retarget(heir, was)
        heir.record.save(update_fields=["updated_at"])  # Its place in the change feed.
        return
    if row.repeated:
        found = _next_open(row)
        if found is None or was is None or not _untouched(found[0], reminder, was):
            return  # The schedule ended or went on, and its owner has decided since.
        upcoming, schedule = found
        upcoming.delete()
        schedule.anchor_date = row.anchor_date
        schedule.save(update_fields=["anchor_date"])
    reminder.completed_at = None
    reminder.version += 1
    reminder.save()


def _untouched(upcoming: Reminder, done: Reminder, was: Following) -> bool:
    return (
        upcoming.snoozed_until is None
        and upcoming.due_date == was.due_date
        and _same_mark(upcoming, was.mark)
        and all(getattr(upcoming, name) == getattr(done, name) for name in _KEPT)
    )
