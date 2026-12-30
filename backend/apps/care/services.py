"""Reminder operations. None of them creates a record, so history and spending never change here."""

from datetime import date
from typing import Any
from uuid import UUID

from django.db import IntegrityError, transaction
from django.utils import timezone
from rest_framework import status
from rest_framework.exceptions import APIException, NotFound, ValidationError

from apps.accounts.models import User
from apps.garages.models import Garage
from apps.records.models import ReadingUnit
from apps.records.services import SubmissionConflict, VehicleArchived, require_writer

from .models import Reminder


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
        names = ("vehicle_id", "title", "notes", "due_date", "due_value", "due_unit")
        if existing and any(getattr(existing, n) != getattr(reminder, n) for n in names):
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
    try:
        with transaction.atomic():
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
    _apply(reminder, details)
    if (reminder.due_date, reminder.due_value, reminder.due_unit) != before:
        reminder.snoozed_until = None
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
    """Mark it done without a record. Repeating this changes nothing."""
    reminder = _open(garage, reminder_id, version, actor, or_done=True)
    if reminder.completed_at is not None:
        return reminder
    reminder.completed_at = timezone.now()
    return _save(reminder)


@transaction.atomic
def delete_reminder(garage: Garage, reminder_id: UUID, version: int, *, actor: User) -> None:
    _open(garage, reminder_id, version, actor).delete()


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


def _apply(reminder: Reminder, details: dict[str, Any]) -> None:
    reminder.title = details["title"]
    reminder.notes = details["notes"]
    reminder.due_date = details["due_date"]
    due = details["due_odometer"]
    value, unit = (due["entered_value"], due["entered_unit"]) if due else (None, "")
    if (value, unit) == (reminder.due_value, reminder.due_unit):
        return  # Another edit must not move it to an odometer fitted since.
    reminder.due_value, reminder.due_unit = value, unit
    reminder.due_km = None if value is None else ReadingUnit(unit).to_km(value)
    reminder.due_set_at = None if value is None else timezone.now()


def _save(reminder: Reminder) -> Reminder:
    reminder.version += 1
    reminder.save()
    return reminder
