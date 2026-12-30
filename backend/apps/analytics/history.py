"""Which records History shows for a set of filters.

Mirrored in frontend/lib/features/history/domain/history_filter.dart. Both implementations must
agree with fixtures/calculations/export_selection.json.
"""

from collections.abc import Collection
from dataclasses import dataclass
from datetime import date, datetime, tzinfo
from uuid import UUID

from django.db.models import Prefetch, QuerySet

from apps.attachments.models import Attachment
from apps.garages.models import Garage
from apps.records.models import Record

from .export_words import category_of


@dataclass(frozen=True)
class HistorySelection:
    vehicle_id: UUID | None = None
    search: str = ""
    types: Collection[str] = ()
    maintenance_categories: Collection[str] = ()
    expense_categories: Collection[str] = ()
    tags: Collection[str] = ()
    fuel_grade: str = ""
    # Inclusive days on the owner's calendar.
    start: date | None = None
    end: date | None = None


def entries(garage: Garage) -> QuerySet[Record]:
    """Every record in the garage with all that belongs to it, newest first."""
    return (
        garage.records.filter(deleted_at=None)
        .select_related(
            "vehicle", "reading", "maintenance", "fuel", "charging", "expense", "note__related"
        )
        .prefetch_related(
            "maintenance__items",
            Prefetch("attachments", queryset=Attachment.objects.filter(removed_at=None)),
        )
        .order_by("-occurred_at", "-id")
    )


def at_of(record: Record) -> datetime:
    """The moment as devices keep it, in whole milliseconds."""
    at = record.occurred_at
    return at.replace(microsecond=at.microsecond // 1000 * 1000)


def day_of(record: Record, zone: tzinfo) -> date:
    return at_of(record).astimezone(zone).date()


def tags_of(record: Record) -> list[str]:
    tags = [
        *(record.maintenance.tags if hasattr(record, "maintenance") else []),
        *(record.note.tags if hasattr(record, "note") else []),
    ]
    return [tag.strip() for tag in tags if tag.strip()]


def selected_history(
    garage: Garage, selection: HistorySelection, zone: tzinfo, language: str
) -> list[Record]:
    records = entries(garage)
    if selection.vehicle_id is not None:
        records = records.filter(vehicle_id=selection.vehicle_id)
    return [record for record in records if _matches(record, selection, zone, language)]


def _matches(record: Record, wanted: HistorySelection, zone: tzinfo, language: str) -> bool:
    day = day_of(record, zone)
    if (wanted.start and day < wanted.start) or (wanted.end and day > wanted.end):
        return False
    if not _matches_type(record, wanted):
        return False
    grade = wanted.fuel_grade.strip().lower()
    if grade and (not hasattr(record, "fuel") or record.fuel.grade.lower() != grade):
        return False
    if wanted.tags:
        tags = {tag.lower() for tag in tags_of(record)}
        if not any(tag.lower() in tags for tag in wanted.tags):
            return False
    if tokens := wanted.search.lower().split():
        # The app names the vehicle in each row only while it shows all of them.
        text = _searchable(record, language, named=wanted.vehicle_id is None)
        return all(token in text for token in tokens)
    return True


def _matches_type(record: Record, wanted: HistorySelection) -> bool:
    if not (wanted.types or wanted.maintenance_categories or wanted.expense_categories):
        return True
    if wanted.maintenance_categories and hasattr(record, "maintenance"):
        return record.maintenance.category in wanted.maintenance_categories
    if wanted.expense_categories and hasattr(record, "expense"):
        return record.expense.category in wanted.expense_categories
    return record.record_type in wanted.types


def _searchable(record: Record, language: str, *, named: bool) -> str:
    parts = [record.description, record.notes, *tags_of(record)]
    if named:
        parts.append(record.vehicle.name)
    if hasattr(record, "maintenance"):
        visit = record.maintenance
        parts += [visit.category, category_of("maintenance", visit.category, language)]
        parts += [visit.workshop, *(item.description for item in visit.items.all())]
    if hasattr(record, "fuel"):
        parts += [record.fuel.station, record.fuel.grade]
    if hasattr(record, "expense"):
        expense = record.expense
        parts += [expense.category, category_of("expense", expense.category, language)]
        parts.append(expense.label)
    if hasattr(record, "charging"):
        place = record.charging.location
        parts += [place, category_of("charging", place, language)]
    return "\n".join(part for part in parts if part).lower()
