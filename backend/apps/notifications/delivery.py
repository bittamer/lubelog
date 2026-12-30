"""The worker's round: tell each person once about work that became due soon, due or overdue.

Nothing waits in a queue. Every round looks at the reminders as they stand, so whatever was done,
snoozed, paused, moved, archived or turned off meanwhile is simply not sent. What has been told is
noted before a message leaves and taken back only if it certainly did not arrive. A worker that dies
in between therefore never repeats one. See docs/adr/0039-notifications.md.
"""

import logging
import time
from collections.abc import Callable
from dataclasses import dataclass
from datetime import date, datetime, timedelta, tzinfo
from uuid import UUID

from django.db import transaction
from django.db.models import Max, Q
from django.utils import timezone

from apps.analytics.distance import resolve_zone
from apps.care.due import DueStatus, due_of
from apps.care.models import Reminder
from apps.operations import installation
from apps.records.distance import vehicle_distance
from apps.vehicles.models import Vehicle

from . import ntfy
from .messages import Message, about_odometer, about_work
from .models import NotificationPreferences, ReminderAlert
from .prompts import asked_on, wants_reading

logger = logging.getLogger(__name__)

EVERY = timedelta(minutes=5)
# A server that takes long to answer must not make the worker look dead. The rest waits for the
# next round.
BUDGET_SECONDS = 30
FIRST_RETRY, LONGEST_RETRY = timedelta(minutes=5), timedelta(hours=6)

_ALARMING = [DueStatus.DUE_SOON, DueStatus.DUE, DueStatus.OVERDUE]


@dataclass(frozen=True)
class Claim:
    """One message that is noted as told, and how to take that back."""

    topic: str
    message: Message
    take_back: Callable[[], object]


def run() -> None:
    offer = installation.current()
    if not offer.ntfy_enabled or not offer.ntfy_server:
        return
    deadline = time.monotonic() + BUDGET_SECONDS
    listening = (
        NotificationPreferences.objects.filter(ntfy_enabled=True, user__is_active=True)
        .filter(Q(retry_at=None) | Q(retry_at__lte=timezone.now()))
        .order_by("pk")
    )
    for user_id in list(listening.values_list("pk", flat=True)):
        if not _serve(user_id, offer.ntfy_server, deadline):
            return


def _serve(user_id: UUID, server: str, deadline: float) -> bool:
    """Send everything one person has not been told. False when this round has to end."""
    vehicles = Vehicle.objects.filter(garage__memberships__user_id=user_id, archived_at=None)
    looks: list[Callable[[], Claim | None]] = [
        *(lambda pk=pk: _claim_work(user_id, pk) for pk in vehicles.values_list("pk", flat=True)),
        lambda: _claim_prompt(user_id),
    ]
    for look in looks:
        while True:
            if time.monotonic() >= deadline:
                return False
            if (claim := look()) is None:
                break
            try:
                ntfy.publish(server, claim.topic, claim.message)
            except ntfy.NotSent as problem:
                claim.take_back()
                _note_failure(user_id, problem)
                return not isinstance(problem, ntfy.Unreachable)
            except ntfy.Unconfirmed as problem:
                # It may have arrived. Repeating it could tell somebody twice.
                _note_failure(user_id, problem)
                return True
            _note_success(user_id)
    return True


def _claim_work(user_id: UUID, vehicle_id: UUID) -> Claim | None:
    """The next thing to say about one vehicle, noted as said. Everything is read again under the
    locks that completing, snoozing, archiving and changing preferences take."""
    with transaction.atomic():
        if (chosen := _listening(user_id)) is None:
            return None
        vehicle = (
            Vehicle.objects.select_for_update(of=("self",))
            .filter(pk=vehicle_id, archived_at=None, garage__memberships__user_id=user_id)
            .first()
        )
        if vehicle is None or not chosen.covers(vehicle.pk):
            return None
        today, zone = _today(chosen)
        distance = vehicle_distance(vehicle)
        told = {
            alert.reminder_id: alert
            for alert in ReminderAlert.objects.filter(user_id=user_id, vehicle=vehicle)
        }
        for reminder in vehicle.reminders.filter(completed_at=None).select_related("schedule"):
            if _quiet(reminder, today):
                continue
            status = due_of(reminder, today=today, distance=distance, zone=zone).status
            alert = told.get(reminder.pk) or ReminderAlert(
                user_id=user_id, vehicle=vehicle, reminder_id=reminder.pk
            )
            if _is_news(alert, reminder, status):
                message = about_work(reminder, vehicle.name, status, chosen.language)
                return _claim_alert(chosen.ntfy_topic, alert, status, message)
        return None


def _quiet(reminder: Reminder, today: date) -> bool:
    if reminder.schedule and reminder.schedule.paused_at is not None:
        return True
    return reminder.snoozed_until is not None and today < reminder.snoozed_until


def _is_news(alert: ReminderAlert, reminder: Reminder, status: DueStatus) -> bool:
    """Whether [status] is more than its owner knows. An [alert] that says too much is corrected
    here, so that work which moved away, by a new date or a corrected reading, can come back."""
    target = f"{reminder.due_date}|{reminder.due_value}|{reminder.due_unit}"
    before = (alert.target, alert.told)
    if alert.target != target:
        alert.target, alert.told = target, ""
    if _urgency(status) > _urgency(alert.told):
        return True
    if _urgency(status) < _urgency(alert.told):
        alert.told = status if status in _ALARMING else ""
    if alert.pk is not None and before != (alert.target, alert.told):
        alert.save()
    return False


def _urgency(status: str) -> int:
    return _ALARMING.index(DueStatus(status)) if status in _ALARMING else -1


def _claim_alert(topic: str, alert: ReminderAlert, status: DueStatus, message: Message) -> Claim:
    before, alert.told = alert.told, status
    alert.save()
    still = ReminderAlert.objects.filter(pk=alert.pk, target=alert.target, told=status)
    return Claim(topic, message, lambda: still.update(told=before))


def _claim_prompt(user_id: UUID) -> Claim | None:
    """The question for odometer readings, once on each day it falls due. Days that passed while
    no worker ran are not made up for."""
    with transaction.atomic():
        chosen = _listening(user_id)
        if chosen is None or chosen.odometer_days is None or chosen.odometer_from is None:
            return None
        days, (today, zone) = chosen.odometer_days, _today(chosen)
        asked, before = asked_on(chosen.odometer_from, days, today), chosen.odometer_asked
        if asked is None or (before is not None and asked <= before):
            return None
        chosen.odometer_asked = asked
        chosen.save(update_fields=["odometer_asked"])
        names = [
            vehicle.name
            for vehicle in _with_last_reading(user_id)
            if chosen.covers(vehicle.pk) and wants_reading(_last_day(vehicle, zone), asked, days)
        ]
        if not names:
            return None
        still = NotificationPreferences.objects.filter(pk=user_id, odometer_asked=asked)
        return Claim(
            chosen.ntfy_topic,
            about_odometer(names, chosen.language),
            lambda: still.update(odometer_asked=before),
        )


def _with_last_reading(user_id: UUID) -> list[Vehicle]:
    """Active vehicles in the order of the selector."""
    read = Q(records__deleted_at=None, records__reading__isnull=False)
    active = Vehicle.objects.filter(garage__memberships__user_id=user_id, archived_at=None)
    return list(
        active.annotate(last_read=Max("records__occurred_at", filter=read)).order_by(
            "created_at",
            "pk",  # Grouping drops the model's own order.
        )
    )


def _last_day(vehicle: Vehicle, zone: tzinfo) -> date:
    """When its odometer was last noted. Without a reading, when the vehicle was added."""
    at: datetime = getattr(vehicle, "last_read", None) or vehicle.created_at
    return at.astimezone(zone).date()


def _listening(user_id: UUID) -> NotificationPreferences | None:
    return (
        NotificationPreferences.objects.select_for_update(of=("self",))
        .filter(pk=user_id, ntfy_enabled=True, user__is_active=True)
        .first()
    )


def _today(chosen: NotificationPreferences) -> tuple[date, tzinfo]:
    _, zone = resolve_zone(chosen.time_zone)
    return timezone.now().astimezone(zone).date(), zone


def _note_success(user_id: UUID) -> None:
    NotificationPreferences.objects.filter(pk=user_id).exclude(failures=0).update(
        failures=0, retry_at=None
    )


def _note_failure(user_id: UUID, problem: Exception) -> None:
    """Try again later, and ever later while nothing goes through."""
    with transaction.atomic():
        chosen = NotificationPreferences.objects.select_for_update().get(pk=user_id)
        wait = min(FIRST_RETRY * 2 ** min(chosen.failures, 10), LONGEST_RETRY)
        chosen.failures = min(chosen.failures + 1, 1000)
        chosen.retry_at = timezone.now() + wait
        chosen.save(update_fields=["failures", "retry_at"])
    logger.warning(
        "notification.problem user=%s error=%s detail=%s", user_id, type(problem).__name__, problem
    )
