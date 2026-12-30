"""What a message says, in the owner's language. The app's own texts are in its arb files."""

from dataclasses import dataclass
from datetime import date
from decimal import Decimal
from typing import TYPE_CHECKING
from uuid import UUID

from django.conf import settings

from apps.care.due import DueStatus

from .models import MessageLanguage

if TYPE_CHECKING:
    from apps.care.models import Reminder

_ENGLISH = MessageLanguage.ENGLISH
_MONTHS = {
    _ENGLISH: "JanFebMarAprMayJunJulAugSepOctNovDec",
    MessageLanguage.INDONESIAN: "JanFebMarAprMeiJunJulAguSepOktNovDes",
}
_STATUS = {
    _ENGLISH: {
        DueStatus.DUE_SOON: "Due soon",
        DueStatus.DUE: "Due",
        DueStatus.OVERDUE: "Overdue",
    },
    MessageLanguage.INDONESIAN: {
        DueStatus.DUE_SOON: "Segera",
        DueStatus.DUE: "Jatuh tempo",
        DueStatus.OVERDUE: "Terlambat",
    },
}
_OR = {_ENGLISH: "or", MessageLanguage.INDONESIAN: "atau"}
_ODOMETER = {_ENGLISH: "Note the odometer", MessageLanguage.INDONESIAN: "Catat odometer"}


@dataclass(frozen=True)
class Message:
    title: str
    text: str
    # The page of the app that a tap opens.
    link: str


def about_work(reminder: "Reminder", vehicle: str, status: DueStatus, language: str) -> Message:
    """Such as "Oil change · Avanza" and "Due soon · 18,800 km or Jan 15, 2027"."""
    spoken = MessageLanguage(language)
    targets = []
    if reminder.due_value is not None:
        targets.append(f"{_number(reminder.due_value, spoken)} {reminder.due_unit}")
    if reminder.due_date is not None:
        targets.append(calendar_day(reminder.due_date, spoken))
    return Message(
        f"{reminder.title} · {vehicle}",
        f"{_STATUS[spoken][status]} · {f' {_OR[spoken]} '.join(targets)}",
        _reminder_page(reminder.pk),
    )


def about_odometer(vehicles: list[str], language: str) -> Message:
    return Message(
        _ODOMETER[MessageLanguage(language)], ", ".join(vehicles), f"{settings.PUBLIC_ORIGIN}/care"
    )


def _reminder_page(reminder_id: UUID) -> str:
    return f"{settings.PUBLIC_ORIGIN}/care/reminder?reminder={reminder_id}"


def calendar_day(day: date, language: MessageLanguage) -> str:
    month = _MONTHS[language][day.month * 3 - 3 : day.month * 3]
    if language is _ENGLISH:
        return f"{month} {day.day}, {day.year}"
    return f"{day.day} {month} {day.year}"


def _number(value: Decimal, language: MessageLanguage) -> str:
    text = f"{value:,.1f}".removesuffix(".0")
    return text if language is _ENGLISH else text.translate(str.maketrans(",.", ".,"))
