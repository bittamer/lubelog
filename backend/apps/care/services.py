"""Reminder operations. None of them creates a record, so history and spending never change here.

A record can complete a reminder, which is in completion.py.
"""

from datetime import date
from decimal import Decimal
from typing import Any
from uuid import UUID

from django.db import IntegrityError, transaction
from django.utils import timezone
from rest_framework import status
from rest_framework.exceptions import APIException, NotFound, ValidationError

from apps.accounts.models import User
from apps.garages.models import Garage
from apps.records.expenses import CurrencyMismatch
from apps.records.models import ReadingUnit
from apps.records.services import SubmissionConflict, VehicleArchived, require_writer

from .models import Reminder, Schedule
from .recurrence import Mark


class StaleReminder(APIException):
    status_code = status.HTTP_409_CONFLICT
    default_code = "stale_reminder"
    default_detail = "The reminder changed. Look at the latest version first."


@transaction.atomic
def create_reminder(
    garage: Garage, *, actor: User, client_id: UUID, vehicle_id: UUID, **details: Any
) -> tuple[Reminder, bool]:
    """Save a reminder. Returns it, and whether this call is the one that added it."""
    require_writer(garage.pk, actor)
    reminder = Reminder(garage=garage, vehicle_id=vehicle_id, client_id=client_id, author=actor)
    _apply(reminder, details)

    def saved_before() -> Reminder | None:
        existing = garage.reminders.filter(client_id=client_id).first()
        if existing and _said(existing) != _said(reminder):
            raise SubmissionConflict
        return existing

    # Archiving takes this lock too, and a repeated request waits here for the first one.
    vehicle = garage.vehicles.select_for_update(of=("self",)).filter(pk=vehicle_id).first()
    if existing := saved_before():
        return existing, False
    if vehicle is None:
        raise NotFound
    if vehicle.is_archived:
        raise VehicleArchived
    _check_currency(garage, reminder)
    try:
        with transaction.atomic():
            if reminder.schedule:
                reminder.schedule.save(force_insert=True)
            reminder.save(force_insert=True)
    except IntegrityError:
        # The same client_id for another vehicle holds another lock, and was faster.
        if existing := saved_before():
            return existing, False
        raise
    return reminder, True


@transaction.atomic
def replace_reminder(
    garage: Garage, reminder_id: UUID, version: int, *, actor: User, **details: Any
) -> Reminder:
    """Change what is to be done or when. A new date or distance ends any snooze."""
    reminder = _open(garage, reminder_id, version, actor)
    before = (reminder.due_date, reminder.due_value, reminder.due_unit)
    schedule, currency = reminder.schedule, reminder.payment_currency
    _apply(reminder, details)
    if reminder.payment_currency != currency:
        _check_currency(garage, reminder)
    if (reminder.due_date, reminder.due_value, reminder.due_unit) != before:
        reminder.snoozed_until = None
    _save(reminder)
    if schedule and reminder.schedule is None:
        schedule.delete()
    return reminder


@transaction.atomic
def pause_reminder(
    garage: Garage, reminder_id: UUID, version: int, *, actor: User, paused: bool
) -> Reminder:
    """Stop or resume a schedule. The next date and distance stay, even if they pass meanwhile."""
    reminder = _open(garage, reminder_id, version, actor)
    if reminder.schedule is None:
        raise ValidationError({"paused": ["Only repeating work can pause. Snooze this instead."]})
    if (reminder.schedule.paused_at is not None) != paused:
        reminder.schedule.paused_at = timezone.now() if paused else None
    return _save(reminder)


@transaction.atomic
def snooze_reminder(
    garage: Garage, reminder_id: UUID, version: int, *, actor: User, until: date | None
) -> Reminder:
    """Pause its alerts. What makes it due stays exactly as it was."""
    reminder = _open(garage, reminder_id, version, actor)
    if until is not None and reminder.due_date is None and reminder.due_value is None:
        raise ValidationError({"until": ["Planned work has no alerts to pause."]})
    reminder.snoozed_until = until
    return _save(reminder)


@transaction.atomic
def complete_reminder(garage: Garage, reminder_id: UUID, version: int, *, actor: User) -> Reminder:
    """Mark a one-off done without a record. Repeating this changes nothing."""
    reminder = _open(garage, reminder_id, version, actor, or_done=True)
    if reminder.completed_at is not None:
        return reminder
    if reminder.schedule is not None:
        # Closing this one alone would end the schedule in silence.
        raise ValidationError({"repeat": ["Repeating work needs a date for the next one."]})
    reminder.completed_at = timezone.now()
    return _save(reminder)


@transaction.atomic
def delete_reminder(garage: Garage, reminder_id: UUID, version: int, *, actor: User) -> None:
    """Remove it for good, and with it how it repeats."""
    reminder = _open(garage, reminder_id, version, actor)
    schedule = reminder.schedule
    reminder.delete()
    if schedule:
        schedule.delete()


def _open(
    garage: Garage, reminder_id: UUID, version: int, actor: User, *, or_done: bool = False
) -> Reminder:
    """The locked reminder, if it still is what the owner saw and there is something to do."""
    require_writer(garage.pk, actor)
    vehicle = (
        garage.vehicles.select_for_update(of=("self",)).filter(reminders__id=reminder_id).first()
    )
    reminder = garage.reminders.select_for_update().filter(pk=reminder_id).first()
    if vehicle is None or reminder is None:
        raise NotFound
    if reminder.completed_at is not None:
        if or_done:
            return reminder
        raise NotFound
    if reminder.version != version:
        raise StaleReminder
    if vehicle.is_archived:
        raise VehicleArchived
    return reminder


def _check_currency(garage: Garage, reminder: Reminder) -> None:
    """An amount to suggest. It locks nothing, because nothing has been paid."""
    if reminder.payment_currency and reminder.payment_currency != garage.currency:
        raise CurrencyMismatch


def _said(reminder: Reminder) -> tuple[Any, ...]:
    """Everything its owner chose, to tell a repeated request from another one."""
    schedule = reminder.schedule
    return (
        reminder.vehicle_id,
        reminder.title,
        reminder.notes,
        reminder.due_date,
        reminder.due_value,
        reminder.due_unit,
        reminder.warn_days,
        reminder.warn_value,
        reminder.warn_unit,
        reminder.payment_category,
        reminder.payment_label,
        reminder.payment_amount,
        reminder.payment_currency,
        schedule and schedule.rule,
    )


def _apply(reminder: Reminder, details: dict[str, Any]) -> None:
    """Put in what an owner wrote. Nothing is saved here."""
    reminder.title = details["title"]
    reminder.notes = details["notes"]
    reminder.warn_days = details["warn_days"]
    reminder.warn_value, reminder.warn_unit = _entered(details["warn_distance"])
    payment = details["payment"] or {}
    reminder.payment_category = payment.get("category", "")
    reminder.payment_label = payment.get("label", "")
    reminder.payment_amount = payment.get("total_amount")
    reminder.payment_currency = payment.get("currency", "")
    due_date = details["due_date"]
    value, unit = _entered(details["due_odometer"])
    set_at = timezone.now()
    anchor = due_date
    if (repeat := details["repeat"]) is None:
        reminder.schedule = None
    else:
        schedule = reminder.schedule or Schedule(vehicle_id=reminder.vehicle_id)
        schedule.every, schedule.period = repeat["every"], repeat["period"] or ""
        schedule.distance_value, schedule.distance_unit = _entered(repeat["distance"])
        schedule.fixed = repeat["fixed"]
        if last := details["last_done"]:
            anchor, set_at = last["date"], last["at"]
            due_date = schedule.rule.next_date(last["date"])
            value, unit = _entered(last["odometer"])
            done = None if value is None else Mark(value, ReadingUnit(unit), set_at)
            mark = schedule.rule.next_mark(done)
            value, unit = (mark.value, mark.unit.value) if mark else (None, "")
        elif due_date is not None and due_date == reminder.due_date:
            anchor = schedule.anchor_date  # A new title must not move a 31st to the 28th.
        schedule.anchor_date = None if due_date is None else anchor
        reminder.schedule = schedule
    reminder.due_date = due_date
    if (value, unit) == (reminder.due_value, reminder.due_unit) and not details["last_done"]:
        return  # Another edit must not move it to an odometer fitted since.
    reminder.due_value, reminder.due_unit = value, unit
    reminder.due_km = None if value is None else ReadingUnit(unit).to_km(value)
    reminder.due_set_at = None if value is None else set_at


def _entered(distance: dict[str, Any] | None) -> tuple[Decimal | None, str]:
    if distance is None:
        return None, ""
    return distance["entered_value"], distance["entered_unit"]


def _save(reminder: Reminder) -> Reminder:
    """The reminder's version covers its schedule as well, and so does its place in the feed."""
    reminder.version += 1
    if reminder.schedule:
        reminder.schedule.save()
    reminder.save()
    return reminder
