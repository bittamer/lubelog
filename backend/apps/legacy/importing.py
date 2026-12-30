"""Bring the vehicles of a legacy installation into their owners' garages with their records, files,
photos, reminders and planned work. All of it or nothing.

Nothing is written while the preview still asks something. See ADR 44, ADR 46 and ADR 48 in
docs/adr/.
"""

import hashlib
from collections.abc import Iterable
from contextlib import suppress
from dataclasses import dataclass, field, replace
from datetime import datetime, time, timedelta, tzinfo
from pathlib import PurePosixPath
from typing import Any
from uuid import UUID, uuid4

from django.core.files.base import ContentFile
from django.core.files.storage import default_storage
from django.core.files.uploadedfile import SimpleUploadedFile
from django.db import Error, connection, transaction
from django.utils import timezone
from rest_framework.exceptions import APIException

from apps.attachments.files import FileTooLarge, prepare
from apps.attachments.models import Attachment, AttachmentKind
from apps.attachments.services import store
from apps.care.models import Reminder, Schedule
from apps.garages.models import Garage
from apps.records.distance import VehicleDistance, vehicle_distance
from apps.records.models import (
    ChargingDetail,
    ExpenseDetail,
    FuelDetail,
    MaintenanceDetail,
    NoteDetail,
    ReadingDetail,
    ReadingUnit,
    Record,
    WorkItem,
)
from apps.vehicles.models import Vehicle
from apps.vehicles.photos import PhotoTooLarge, clean_photo
from apps.vehicles.services import create_vehicle, set_archived

from .media import FileState, Media
from .models import ImportedReminder, ImportedVehicle, fingerprint
from .preview import Choices, Preview, VehiclePlan, build, inspect
from .records import TYPES, Entry, FileReference
from .reminders import Work
from .rules import Destination
from .sources import Source

_LOCK = 0x4F44584C  # One import at a time. The number only has to differ from other locks.
_NOON = time(12)  # The same day almost everywhere. The source names no hour.


class Unresolved(Exception):
    """Something is left to decide. The preview says what."""

    def __init__(self, preview: Preview) -> None:
        super().__init__(f"{len(preview.problems)} decisions are left.")
        self.preview = preview


class ImportFailed(Exception):
    """What was stored is not what was planned, so nothing is kept. The message says where."""


@dataclass
class Import:
    preview: Preview  # From just before the first write.
    added: dict[int, Vehicle] = field(default_factory=dict)  # By legacy number.
    distances: dict[int, VehicleDistance] = field(default_factory=dict)


@dataclass(frozen=True)
class _Stored:
    """A file that is on the disk already, while no row names it yet."""

    path: str
    size: int
    source_sha256: str
    kind: AttachmentKind = AttachmentKind.IMAGE
    name: str = ""


def run(source: Source, media: Media, choices: Choices) -> Import:
    # PostgreSQL refuses every write during this one. It also looks at the files, which can take a
    # while and should hold up nobody.
    first = build(source, media, choices)
    _require_ready(first)
    shelf = _Shelf(media)
    try:
        # Photos take the longest, so they are done before anything is locked.
        shelf.fill(first)
        with transaction.atomic():
            with connection.cursor() as cursor:
                cursor.execute("SELECT pg_advisory_xact_lock(%s)", [_LOCK])
            # Another import or a changed currency may have come first.
            result = Import(inspect(source, media, choices, lock=True))
            _require_ready(result.preview)
            _bring(result, source, shelf, choices)
        return result
    finally:
        shelf.clear()


def _require_ready(preview: Preview) -> None:
    if not preview.ready:
        raise Unresolved(preview)


class _Shelf:
    """Files written ahead of the rows that name them, as devices do it too."""

    def __init__(self, media: Media) -> None:
        self._media = media
        self._stored: dict[FileReference, _Stored] = {}
        self._paths: list[str] = []

    def fill(self, preview: Preview) -> None:
        for plan in preview.vehicles:
            assert plan.garage  # noqa: S101 - A preview without problems has one.
            for file in [*plan.files, *([plan.photo] if plan.photo else [])]:
                self._add(file, plan.garage)

    def take(self, file: FileReference) -> _Stored:
        if file not in self._stored:
            raise ImportFailed("The garages changed during the import. Run it again.")
        return self._stored[file]

    def clear(self) -> None:
        """Delete what no row names. If nobody can tell, the files stay, and nothing serves them."""
        try:
            named = {
                *Attachment.objects.filter(file__in=self._paths).values_list("file", flat=True),
                *Vehicle.objects.filter(photo__in=self._paths).values_list("photo", flat=True),
            }
        except Error:
            return
        for path in self._paths:
            if path not in named:
                with suppress(OSError):  # The failure that led here matters more.
                    default_storage.delete(path)

    def _add(self, file: FileReference, garage: Garage) -> None:
        converted = convert_file(self._media, file)
        if converted is None:
            return
        kind, content = converted.kind, converted.content
        folder = "vehicles" if file.table == "vehicles" else "attachments"
        path = f"garages/{garage.pk}/{folder}/{uuid4()}.{kind.extension}"
        self._paths.append(path)
        try:
            store(default_storage, path, ContentFile(content))
            with default_storage.open(path) as written:
                intact = written.read() == content
        except OSError as error:
            raise ImportFailed(f"A file could not be stored: {error.strerror}.") from error
        if not intact:
            raise ImportFailed("A file reads back differently from what was stored.")
        self._stored[file] = _Stored(
            path, len(content), converted.source_sha256, kind, converted.name
        )


@dataclass(frozen=True)
class Converted:
    """A file as an import stores it."""

    content: bytes
    source_sha256: str
    kind: AttachmentKind = AttachmentKind.IMAGE
    name: str = ""


def convert_file(media: Media, file: FileReference) -> Converted | None:
    """None if a closer look shows that it cannot be attached. The media remember that."""
    try:
        data = media.read(file.location)
    except OSError:
        media.reject(file.location, FileState.UNREADABLE)
        return None
    upload = SimpleUploadedFile(_file_name(file), data)
    digest = hashlib.sha256(data).hexdigest()
    try:
        if file.table == "vehicles":
            return Converted(clean_photo(upload), digest)
        prepared = prepare(upload)
        prepared.content.seek(0)
        return Converted(prepared.content.read(), digest, prepared.kind, prepared.name)
    except (FileTooLarge, PhotoTooLarge):
        media.reject(file.location, FileState.TOO_LARGE)
    except APIException:  # A photo that breaks off, or a PDF in place of a vehicle's photo.
        media.reject(file.location, FileState.UNSUPPORTED)
    return None


def _file_name(file: FileReference) -> str:
    """Its name for people, with an ending, because whatever follows the last dot is replaced."""
    name = file.name.replace("\\", "/").rsplit("/", 1)[-1].replace("\0", "").strip(". ")
    ending = PurePosixPath(file.location).suffix or ".file"
    return name if name.lower().endswith(ending.lower()) else f"{name or 'file'}{ending}"


def _bring(result: Import, source: Source, shelf: _Shelf, choices: Choices) -> None:
    documents = {document["Id"]: document for document in source.documents["vehicles"]}
    now = timezone.now()
    now = now.replace(microsecond=now.microsecond // 1000 * 1000)  # All that devices keep.
    for plan in result.preview.vehicles:
        if plan.imported is None:
            result.added[plan.id] = _add(plan, documents[plan.id], choices.installation)
    for plan in result.preview.vehicles:
        vehicle = plan.imported.vehicle if plan.imported else result.added[plan.id]
        origin = ImportedVehicle.objects.get(pk=vehicle.pk)
        rows = record_rows(plan.pending, vehicle, origin, choices, now)
        _save_records(vehicle, rows)
        _save_files(plan, vehicle, origin, shelf)
        reminders = reminder_rows(plan.new_works, vehicle, origin, choices, now)
        _save_reminders(origin, reminders)
        if plan.id in result.added:
            _verify(plan, vehicle, choices.installation)
        _verify_records(plan, vehicle, rows)
        _verify_files(plan, vehicle, origin, shelf)
        _verify_reminders(plan, origin, reminders)
        result.distances[plan.id] = vehicle_distance(vehicle)


def _add(plan: VehiclePlan, document: dict[str, Any], installation: str) -> Vehicle:
    assert plan.garage and plan.account  # noqa: S101 - A preview without problems has both.
    vehicle = create_vehicle(plan.garage, actor=plan.account, **plan.fields)
    if plan.archived:
        vehicle = set_archived(vehicle, actor=plan.account, archived=True)
    ImportedVehicle.objects.create(
        vehicle=vehicle,
        installation=installation,
        legacy_id=plan.id,
        fingerprint=fingerprint(document),
        author=plan.author,
    )
    return vehicle


@dataclass(frozen=True)
class Row:
    """The rows of one record. They are compared with the database once they are there."""

    entry: Entry
    record: Record
    details: tuple[Any, ...]  # The reading, and what its type adds.
    items: tuple[WorkItem, ...]


def record_rows(
    entries: Iterable[Entry],
    vehicle: Vehicle,
    origin: ImportedVehicle,
    choices: Choices,
    now: datetime,
) -> list[Row]:
    """What an import stores for each entry. Nothing is written here."""
    rows = []
    for entry in entries:
        amounts = [entry.total, *(amount for _, amount in entry.items)]
        priced = any(amount is not None for amount in amounts)
        at = _moment(entry, choices.zone) or now + timedelta(milliseconds=entry.second)
        record = Record(
            garage_id=vehicle.garage_id,
            vehicle=vehicle,
            author_id=origin.author_id,
            client_id=entry.client_id(vehicle.pk),
            record_type=TYPES[entry.target].value,
            occurred_at=at,
            description=entry.description,
            notes=entry.notes,
            total_amount=entry.total,
            currency=(choices.currency or "") if priced else "",
        )
        details: list[Any] = []
        if entry.shown is not None and choices.distance_unit:  # Always decided by now.
            unit = ReadingUnit(choices.distance_unit)
            details.append(
                ReadingDetail(
                    record=record,
                    entered_value=entry.shown,
                    entered_unit=unit.value,
                    odometer_km=unit.to_km(entry.shown),
                    meter_change=entry.change.value,
                    meter_end_value=entry.end,
                )
            )
        items: tuple[WorkItem, ...] = ()
        if entry.target is Destination.FUEL:
            # Without a volume the unit says nothing, so nobody was asked for it.
            unit_name = choices.fuel_unit or "litre"
            details.append(FuelDetail(record=record, unit=unit_name, **entry.detail))
        elif entry.target is Destination.MAINTENANCE:
            visit = MaintenanceDetail(record=record, **entry.detail)
            details.append(visit)
            items = tuple(
                WorkItem(visit=visit, position=position, description=what, amount=amount)
                for position, (what, amount) in enumerate(entry.items)
            )
        elif entry.target in _DETAILS:
            details.append(_DETAILS[entry.target](record=record, **entry.detail))
        rows.append(Row(entry, record, tuple(details), items))
    return rows


def _moment(entry: Entry, zone: tzinfo) -> datetime | None:
    if entry.day is None:
        return None
    return datetime.combine(entry.day, _NOON, zone) + timedelta(seconds=entry.second)


_DETAILS: dict[Destination, type[ChargingDetail | ExpenseDetail | NoteDetail]] = {
    Destination.CHARGING: ChargingDetail,
    Destination.EXPENSE: ExpenseDetail,
    Destination.NOTE: NoteDetail,
}
DETAIL_KINDS = (
    ReadingDetail, FuelDetail, ChargingDetail, MaintenanceDetail, ExpenseDetail, NoteDetail,
)  # fmt: skip


def _save_records(vehicle: Vehicle, rows: list[Row]) -> None:
    """Straight into the tables. The services refuse an archived vehicle and an unknown author."""
    if any(row.record.currency for row in rows):
        # Locked, and its currency was compared.
        Garage.objects.filter(pk=vehicle.garage_id).update(currency_locked=True)
    Record.objects.bulk_create([row.record for row in rows])
    for kind in DETAIL_KINDS:
        details: list[Any] = [d for row in rows for d in row.details if type(d) is kind]
        kind._default_manager.bulk_create(details)
    WorkItem.objects.bulk_create([item for row in rows for item in row.items])


def reminder_rows(
    works: Iterable[Work],
    vehicle: Vehicle,
    origin: ImportedVehicle,
    choices: Choices,
    now: datetime,
) -> list[tuple[Work, Reminder]]:
    """Open work, each with its own schedule if it repeats. None of it is done or paid."""
    unit = ReadingUnit(choices.distance_unit) if choices.distance_unit else None
    rows = []
    for work in works:
        reminder = Reminder(
            garage_id=vehicle.garage_id,
            vehicle=vehicle,
            author_id=origin.author_id,
            client_id=work.client_id(vehicle.pk),
            title=work.title,
            notes=work.notes,
            due_date=work.due_date,
            warn_days=work.warn_days,
        )
        if work.measured:
            assert unit  # noqa: S101 - A preview without problems has one.
        if work.shown is not None and unit:
            reminder.due_value, reminder.due_unit = work.shown, unit.value
            reminder.due_km = unit.to_km(work.shown)
            # The number means the odometer that the vehicle had at that moment.
            old = work.old_meter and _moment(work.old_meter, choices.zone)
            reminder.due_set_at = old or now
        if work.warn_distance is not None and unit:
            reminder.warn_value, reminder.warn_unit = work.warn_distance, unit.value
        if rule := work.rule:
            rule = replace(rule, unit=unit if rule.distance is not None else None)
            reminder.schedule = Schedule(
                vehicle=vehicle,
                every=rule.every,
                period=rule.period or "",
                distance_value=rule.distance,
                distance_unit=rule.unit or "",
                fixed=rule.fixed,
                anchor_date=work.due_date,
            )
        rows.append((work, reminder))
    return rows


def _save_reminders(origin: ImportedVehicle, rows: list[tuple[Work, Reminder]]) -> None:
    Schedule.objects.bulk_create([r.schedule for _, r in rows if r.schedule])
    Reminder.objects.bulk_create([reminder for _, reminder in rows])
    ImportedReminder.objects.bulk_create(
        [ImportedReminder(client_id=r.client_id, vehicle=origin) for _, r in rows]
    )


def _save_files(
    plan: VehiclePlan, vehicle: Vehicle, origin: ImportedVehicle, shelf: _Shelf
) -> None:
    ids = {(entry.table, entry.id): entry.client_id(vehicle.pk) for entry in plan.entries}
    records = dict(
        Record.objects.filter(
            garage_id=vehicle.garage_id, client_id__in={ids[f.table, f.record] for f in plan.files}
        ).values_list("client_id", "pk")
    )
    for file in plan.files:
        stored = shelf.take(file)
        Attachment.objects.create(
            garage_id=vehicle.garage_id,
            client_id=file.client_id(vehicle.pk),
            vehicle=vehicle,
            record_id=records[ids[file.table, file.record]],
            kind=stored.kind,
            name=stored.name,
            file=stored.path,
            size=stored.size,
            upload_sha256=stored.source_sha256,
            author_id=origin.author_id,
        )
    if plan.photo:
        stored = shelf.take(plan.photo)
        vehicle.photo.name = stored.path
        vehicle.save(update_fields=["photo", "updated_at"])
        origin.photo_sha256 = stored.source_sha256
        origin.save(update_fields=["photo_sha256"])


# What PostgreSQL holds now is compared with the plan before anybody else can see it.


def _verify(plan: VehiclePlan, vehicle: Vehicle, installation: str) -> None:
    assert plan.garage and plan.account  # noqa: S101
    stored = Vehicle.objects.select_related("garage", "legacy_origin").get(pk=vehicle.pk)
    currency = plan.garage.currency
    expected = {
        **plan.fields,
        "purchase_currency": "" if plan.fields["purchase_price"] is None else currency,
        "sale_currency": "" if plan.fields["sale_price"] is None else currency,
        "is_archived": plan.archived,
    }
    wrong = [name for name, value in expected.items() if getattr(stored, name) != value]
    if stored.garage.personal_owner_id != plan.account.pk:
        wrong.append("garage")
    origin = stored.legacy_origin
    if (origin.installation, origin.legacy_id, origin.author_id) != (
        installation, plan.id, plan.author.pk if plan.author else None,
    ):  # fmt: skip
        wrong.append("origin")
    if wrong:
        raise ImportFailed(
            f"“{plan.name}” (vehicle {plan.id}) was not stored as planned: {', '.join(wrong)}."
        )


def _verify_records(plan: VehiclePlan, vehicle: Vehicle, rows: list[Row]) -> None:
    ids = [row.record.pk for row in rows]
    records = {r.pk: _values(r) for r in Record.objects.filter(pk__in=ids, vehicle=vehicle)}
    details = {
        (kind, detail.pk): _values(detail)
        for kind in DETAIL_KINDS
        for detail in kind._default_manager.filter(record__in=ids)
    }
    items: dict[UUID, list[tuple[Any, ...]]] = {}
    for item in WorkItem.objects.filter(visit__in=ids).order_by("visit", "position"):
        items.setdefault(item.visit_id, []).append(_item(item))
    planned = sum(len(row.details) for row in rows)
    if len(records) != len(rows) or len(details) != planned:
        raise ImportFailed(f"“{plan.name}” (vehicle {plan.id}) has another number of records.")
    for row in rows:
        same = (
            records[row.record.pk] == _values(row.record)
            and all(details.get((type(d), d.pk)) == _values(d) for d in row.details)
            and items.get(row.record.pk, []) == [_item(item) for item in row.items]
        )
        if not same:
            raise ImportFailed(
                f"Record {row.entry.id} of {row.entry.table} was not stored as planned."
            )


def _values(row: Any) -> dict[str, Any]:
    return {f.attname: getattr(row, f.attname) for f in row._meta.concrete_fields}


def _item(item: WorkItem) -> tuple[Any, ...]:
    return item.position, item.description, item.amount


def _verify_files(
    plan: VehiclePlan, vehicle: Vehicle, origin: ImportedVehicle, shelf: _Shelf
) -> None:
    """The contents were read back when they were written. This is about the rows."""
    ids = [file.client_id(vehicle.pk) for file in plan.files]
    rows = Attachment.objects.present().filter(garage_id=vehicle.garage_id, client_id__in=ids)
    found = {row.client_id: row for row in rows.select_related("record")}
    for file in plan.files:
        row, stored = found.get(file.client_id(vehicle.pk)), shelf.take(file)
        if row is None or (row.file.name, row.upload_sha256) != (stored.path, stored.source_sha256):
            raise ImportFailed(f"A file of record {file.record} of {file.table} is not attached.")
    if plan.photo and Vehicle.objects.get(pk=vehicle.pk).photo.name != shelf.take(plan.photo).path:
        raise ImportFailed(f"“{plan.name}” (vehicle {plan.id}) has another photo.")


def _verify_reminders(
    plan: VehiclePlan, origin: ImportedVehicle, rows: list[tuple[Work, Reminder]]
) -> None:
    ids = [reminder.pk for _, reminder in rows]
    found = Reminder.objects.filter(pk__in=ids).select_related("schedule")
    stored = {reminder.pk: reminder for reminder in found}
    remembered = set(origin.reminders.values_list("client_id", flat=True))
    for work, planned in rows:
        row = stored.get(planned.pk)
        if (
            row is None
            or _values(row) != _values(planned)
            or (planned.schedule and _values(row.schedule) != _values(planned.schedule))
            or row.client_id not in remembered
        ):
            raise ImportFailed(
                f"Record {work.id} of {work.table} was not stored as planned for “{plan.name}”."
            )
