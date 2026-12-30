"""Compare what an import brought here with its source, by the rules of both programs. Read only.

Every record, reminder and file is compared with what the import should have stored. Totals are then
put beside those of LubeLogger. A difference has to follow from records that are named and a rule
that is known. Whatever is left counts as lost. See
docs/adr/0050-reconcile-and-keep-a-legacy-archive.md.
"""

import hashlib
from collections import Counter
from collections.abc import Callable, Iterable, Iterator
from dataclasses import dataclass, field
from decimal import Decimal, localcontext
from enum import StrEnum
from typing import Any
from uuid import UUID

from django.core.files.storage import default_storage
from django.db import connection, transaction
from django.utils import timezone
from PIL import Image

from apps.analytics.charging_usage import charging_usage
from apps.analytics.costs import cost_report, owned
from apps.analytics.distance import VehicleInput, compute_period_distance
from apps.analytics.fuel_view import garage_fuel
from apps.analytics.stats_export import LITRES_PER_GALLON, energy_entry
from apps.attachments.models import Attachment, AttachmentKind
from apps.care.models import Reminder
from apps.records.distance import DistanceProblem, VehicleDistance, vehicle_distance
from apps.records.models import MeterChange, ReadingUnit, Record, WorkItem
from apps.vehicles.models import Powertrain, Vehicle

from .figures import COSTED, READ_FROM, Average, figures
from .importing import (
    DETAIL_KINDS,
    Row,
    Unresolved,
    convert_file,
    record_rows,
    reminder_rows,
)
from .media import FileState, Media
from .models import ImportedVehicle
from .preview import Choices, Preview, VehiclePlan, inspect
from .records import Entry, FileReference, files_of
from .reminders import State, Work
from .sources import BY_VEHICLE, Document, Source

Key = tuple[str, int]  # A table of the source and a number in it.
_NOTHING = Decimal(0)


class Kind(StrEnum):
    """Why something is not the same."""

    RULE = "rule"  # Odometrix counts or stores it another way, on purpose.
    MISSING = "missing"  # LubeLogger does not have it either.
    ARCHIVED = "archived"  # Only the archive keeps it.
    OWNER = "owner"  # Its owner changed or removed it here since.
    LOST = "lost"  # Nothing explains it.


class Status(StrEnum):
    SAME = "same"
    DIFFERS = "differs"  # For reasons that are known.
    CHANGED = "changed"  # By its owner, since.
    LOST = "lost"


@dataclass
class Reason:
    code: str
    kind: Kind
    message: str
    records: list[Key] = field(default_factory=list)
    amount: Decimal | None = None  # What it adds to the figure here, if that can be told.


@dataclass
class Check:
    """One figure as LubeLogger has it and as it is here."""

    subject: str
    before: Decimal | None
    here: Decimal | None
    unit: str
    reasons: list[Reason] = field(default_factory=list)
    # The distance and quantity behind an average.
    basis: tuple[tuple[Decimal, Decimal] | None, tuple[Decimal, Decimal] | None] | None = None
    equal: bool = False

    @property
    def status(self) -> Status:
        kinds = {reason.kind for reason in self.reasons}
        if Kind.LOST in kinds:
            return Status.LOST
        if self.equal:
            return Status.SAME
        return Status.CHANGED if Kind.OWNER in kinds else Status.DIFFERS


@dataclass
class Tally:
    """Where the records of one table are. The parts add up to the source."""

    source: int = 0
    here: int = 0
    archive: int = 0
    removed: int = 0
    lost: int = 0


@dataclass
class Detail:
    """A field of a vehicle that is not what the import stored."""

    name: str
    before: Any
    here: Any


@dataclass
class VehicleResult:
    plan: VehiclePlan
    vehicle: Vehicle | None
    checks: list[Check] = field(default_factory=list)
    tables: dict[str, Tally] = field(default_factory=dict)
    files: Counter[str] = field(default_factory=Counter)  # By FilePlace.
    details: list[Detail] = field(default_factory=list)
    changed: list[Key] = field(default_factory=list)
    # Reminders and plans, compared with their dates, distances and intervals.
    schedules: Counter[str] = field(default_factory=Counter)
    losses: list[Reason] = field(default_factory=list)


@dataclass
class Reconciliation:
    preview: Preview
    vehicles: list[VehicleResult]
    unassigned: Counter[str]  # Records of no vehicle, by table. Only the archive has them.

    @property
    def losses(self) -> Iterator[tuple[VehicleResult, str, Reason]]:
        """Every record, file and figure that nothing explains, with what it is about."""
        for result in self.vehicles:
            for loss in result.losses:
                yield result, "", loss
            for check in result.checks:
                for reason in check.reasons:
                    if reason.kind is Kind.LOST:
                        yield result, check.subject, reason


class FilePlace(StrEnum):
    ORIGINAL = "original"  # Attached here, byte for byte.
    CONVERTED = "converted"  # A photo without its metadata. The archive has the original.
    ARCHIVE = "archive"
    REMOVED = "removed"
    LINK = "link"
    GONE = "gone"  # LubeLogger names it, but it is not there.
    LOST = "lost"


def run(source: Source, media: Media, choices: Choices) -> Reconciliation:
    outermost = not connection.in_atomic_block
    with transaction.atomic():
        with connection.cursor() as cursor:
            # One moment for all of it, and PostgreSQL itself refuses any write.
            level = "ISOLATION LEVEL REPEATABLE READ, " if outermost else ""
            cursor.execute(f"SET TRANSACTION {level}READ ONLY")
        preview = inspect(source, media, choices, everything=True)
        # What an import left out after a closer look is not missing.
        left_out = False
        for plan in preview.vehicles:
            for file in [*plan.files, *([plan.photo] if plan.photo else [])]:
                left_out |= convert_file(media, file) is None
        if left_out:
            preview = inspect(source, media, choices, everything=True)
        if not preview.ready:
            raise Unresolved(preview)
        documents = {document["Id"]: document for document in source.documents["vehicles"]}
        unassigned = Counter(
            table
            for table in BY_VEHICLE
            for record in source.documents[table]
            if record["VehicleId"] not in documents
        )
        return Reconciliation(
            preview,
            [
                _Comparison(source, media, choices, plan, documents[plan.id]).run()
                for plan in preview.vehicles
            ],
            unassigned,
        )


class _Is(StrEnum):
    """What became of one record since it was imported."""

    SAME = "same"
    CHANGED = "changed"
    REMOVED = "removed"
    MISSING = "missing"
    DIFFERENT = "different"  # Although nobody corrected it.


_TOLD = {
    _Is.CHANGED: ("changed", Kind.OWNER, "They were corrected here since the import."),
    _Is.REMOVED: ("removed", Kind.OWNER, "They were deleted here since the import."),
    _Is.MISSING: ("missing", Kind.LOST, "They are not here. Run import_legacy again."),
    _Is.DIFFERENT: (
        "different",
        Kind.LOST,
        "They are not what the import stored, although nobody corrected them. Check that every "
        "option is the one the import had.",
    ),
}
_UNEXPLAINED = "Nothing explains this difference."
_UNCOUNTED = {
    "before_full": (
        Kind.RULE,
        "Before the first full tank with a reading. Nobody knows what was in the tank by then.",
    ),
    "missed": (
        Kind.RULE,
        "Between a full tank and a missed fill-up. LubeLogger counts the partial ones among them.",
    ),
    "open": (Kind.RULE, "Since the last full tank. They count once the tank is full again."),
    "meter": (Kind.RULE, "Across a change of the odometer that leaves the distance unknown."),
    "outside_ownership": (Kind.RULE, "Before the purchase or after the sale of the vehicle."),
    "no_reading": (
        Kind.MISSING,
        "Next to a full tank without a reading. Odometrix measures only between full tanks with "
        "one, and LubeLogger goes on across it.",
    ),
    "no_quantity": (Kind.MISSING, "Next to a fill-up of unknown volume."),
}


class _Comparison:
    """One vehicle in the source and here."""

    def __init__(
        self,
        source: Source,
        media: Media,
        choices: Choices,
        plan: VehiclePlan,
        document: Document,
    ) -> None:
        self.media = media
        self.choices = choices
        self.plan = plan
        self.unit = ReadingUnit(choices.distance_unit or "km")
        self.figures = figures(source, document)
        self.document = document
        self.own = {
            table: [r for r in source.documents[table] if r["VehicleId"] == plan.id]
            for table in BY_VEHICLE
        }
        self.entries = {(entry.table, entry.id): entry for entry in plan.entries}
        self.works = {(work.table, work.id): work for work in plan.works}
        self.states: dict[Key, _Is] = {}
        self.stored: dict[Key, Record] = {}
        self.result = VehicleResult(plan, plan.imported.vehicle if plan.imported else None)

    def run(self) -> VehicleResult:
        origin, vehicle = self.plan.imported, self.result.vehicle
        if origin and vehicle:
            self._records(vehicle, origin)
            self._reminders(vehicle, origin)
            self._details(vehicle)
        else:
            self.states = dict.fromkeys([*self.entries, *self.works], _Is.MISSING)
            message = (
                "The vehicle is not here. It was never imported, or its owner deleted it. "
                "Another import adds it."
            )
            self.result.losses.append(Reason("no_vehicle", Kind.LOST, message))
        self._tables()
        self._files(vehicle)
        if vehicle:
            self._lost_records()
            self._spending(vehicle)
            self._quantity(vehicle)
            distance = vehicle_distance(vehicle, self._present())
            self._distance(distance)
            if self.document.get("IsElectric"):
                self._charging(vehicle, distance)
            else:
                self._economy(vehicle, distance)
        return self.result

    def _present(self) -> list[UUID]:
        """The client IDs of what came from the source and is still here."""
        return [record.client_id for record in self.stored.values()]

    # Each record

    def _records(self, vehicle: Vehicle, origin: ImportedVehicle) -> None:
        rows = record_rows(self.plan.entries, vehicle, origin, self.choices, timezone.now())
        related = ("reading", "fuel", "charging", "maintenance", "expense", "note", "vehicle")
        # By garage, because the import finds what is here in the same way.
        found = {
            record.client_id: record
            for record in Record.objects.filter(
                garage=vehicle.garage_id, client_id__in=[row.record.client_id for row in rows]
            ).select_related(*related)
        }
        items: dict[UUID, list[tuple[Any, ...]]] = {}
        for item in WorkItem.objects.filter(visit__record__in=found.values()).order_by("position"):
            line = (item.position, item.description, item.amount)
            items.setdefault(item.visit_id, []).append(line)
        for row in rows:
            key = row.entry.table, row.entry.id
            record = found.get(row.record.client_id)
            if record is None:
                self.states[key] = _Is.MISSING
            elif record.deleted_at is not None:
                self.states[key] = _Is.REMOVED
            else:
                self.stored[key] = record
                same = _is_stored(row, record, items.get(record.pk, []))
                corrected = _Is.CHANGED if record.version > 1 else _Is.DIFFERENT
                self.states[key] = _Is.SAME if same else corrected

    def _reminders(self, vehicle: Vehicle, origin: ImportedVehicle) -> None:
        planned = reminder_rows(self.plan.works, vehicle, origin, self.choices, timezone.now())
        ids = [reminder.client_id for _, reminder in planned]
        found = {
            reminder.client_id: reminder
            for reminder in Reminder.objects.filter(
                garage=vehicle.garage_id, client_id__in=ids
            ).select_related("schedule")
        }
        for work, expected in planned:
            key = work.table, work.id
            stored = found.get(expected.client_id)
            if work.state is State.REMOVED:
                self.states[key] = _Is.REMOVED
            elif stored is None:
                self.states[key] = _Is.MISSING
            elif _is_planned(work, expected, stored):
                self.states[key] = _Is.SAME
            else:
                self.states[key] = _Is.CHANGED if stored.version > 1 else _Is.DIFFERENT

    def _details(self, vehicle: Vehicle) -> None:
        """A vehicle notes no corrections, so a difference is shown for somebody to recognize."""
        for name, before in [*self.plan.fields.items(), ("is_archived", self.plan.archived)]:
            here = getattr(vehicle, name)
            if here != before:
                self.result.details.append(Detail(name, before, here))

    def _tables(self) -> None:
        for table, records in self.own.items():
            if not records:
                continue
            tally = self.result.tables[table] = Tally(source=len(records))
            for record in records:
                key = table, record["Id"]
                state = self.states.get(key)
                if state is None:
                    tally.archive += 1
                elif state is _Is.REMOVED:
                    tally.removed += 1
                elif state is _Is.MISSING:
                    tally.lost += 1
                else:
                    tally.here += 1
        self.result.changed = [k for k, state in self.states.items() if state is _Is.CHANGED]
        self.result.schedules.update(str(self.states[key]) for key in self.works)

    def _lost_records(self) -> None:
        for state in (_Is.MISSING, _Is.DIFFERENT):
            if keys := [key for key, found in self.states.items() if found is state]:
                code, kind, message = _TOLD[state]
                self.result.losses.append(Reason(code, kind, message, keys))

    # Files

    def _files(self, vehicle: Vehicle | None) -> None:
        attached: dict[UUID, Attachment] = {}
        if vehicle:
            ids = [f.client_id(vehicle.pk) for e in self.plan.entries for f in e.files]
            rows = Attachment.objects.filter(garage=vehicle.garage_id, client_id__in=ids)
            attached = {row.client_id: row for row in rows}
        lost: dict[str, list[Key]] = {}
        for table, record in [("vehicles", self.document), *self._own_records()]:
            for file, title in _files_named(table, record):
                state = self.media.state(file.location)
                key = table, record["Id"]
                problem = None
                if state is FileState.LINK:
                    place = FilePlace.LINK
                elif state in (FileState.MISSING, FileState.UNREADABLE, FileState.OUTSIDE):
                    place = FilePlace.GONE
                elif state is not FileState.READY or title == "Map":
                    place = FilePlace.ARCHIVE
                elif title == "Photo":
                    place, problem = self._photo(vehicle, file)
                elif key not in self.entries:
                    place = FilePlace.ARCHIVE
                else:
                    row = attached.get(file.client_id(vehicle.pk)) if vehicle else None
                    place, problem = self._attachment(self.states.get(key), row, file)
                self.result.files[place] += 1
                if problem:
                    lost.setdefault(problem, []).append(key)
        if vehicle:
            for message, keys in lost.items():
                self.result.losses.append(Reason("file", Kind.LOST, message, keys))

    def _own_records(self) -> Iterator[tuple[str, Document]]:
        for table, records in self.own.items():
            for record in records:
                yield table, record

    def _photo(self, vehicle: Vehicle | None, file: FileReference) -> tuple[FilePlace, str | None]:
        origin = self.plan.imported
        if not vehicle or not origin:
            return FilePlace.LOST, None
        if not origin.photo_sha256:
            if vehicle.photo:  # Chosen here before the photo of the source turned up.
                return FilePlace.ARCHIVE, None
            return FilePlace.LOST, "Its photo is not here. Run import_legacy again."
        if not vehicle.photo:
            return FilePlace.REMOVED, None
        if not _opens(vehicle.photo.name):
            return FilePlace.LOST, "Its photo is gone from the storage here, or damaged."
        return FilePlace.CONVERTED, None

    def _attachment(
        self, state: _Is | None, row: Attachment | None, file: FileReference
    ) -> tuple[FilePlace, str | None]:
        if row is None:
            if state is _Is.REMOVED:  # Before the file turned up in the source.
                return FilePlace.REMOVED, None
            return FilePlace.LOST, "A file is not attached. Run import_legacy again."
        if row.removed_at is not None:
            return FilePlace.REMOVED, None
        try:
            original = hashlib.sha256(self.media.read(file.location)).hexdigest()
        except OSError:
            return FilePlace.LOST, "A file of the source can no longer be read."
        if row.upload_sha256 != original:
            return FilePlace.LOST, "A file of the source is another one than the import attached."
        if row.kind == AttachmentKind.PDF:
            if _digest(row.file.name) != original:
                return FilePlace.LOST, "A file is gone from the storage here, or damaged."
            return FilePlace.ORIGINAL, None
        if not _opens(row.file.name):
            return FilePlace.LOST, "A photo is gone from the storage here, or damaged."
        return FilePlace.CONVERTED, None

    # Totals

    def _add(
        self,
        subject: str,
        before: Decimal | None,
        here: Decimal | None,
        unit: str,
        reasons: Iterable[Reason] = (),
        *,
        equal: bool | None = None,
        **more: Any,
    ) -> None:
        """Note a figure. Without a reason, a difference is a loss."""
        same = before == here if equal is None else equal
        found = [] if same else list(reasons)  # A record that is lost is told of on its own.
        if not same and not found:
            found = [Reason("unexplained", Kind.LOST, _UNEXPLAINED)]
        self.result.checks.append(Check(subject, before, here, unit, found, equal=same, **more))

    def _since(self, tables: Iterable[str]) -> list[Reason]:
        """What happened here to the records behind a figure."""
        wanted = set(tables)
        reasons = []
        for state, (code, kind, message) in _TOLD.items():
            keys = [k for k, found in self.states.items() if found is state and k[0] in wanted]
            if keys:
                reasons.append(Reason(code, kind, message, keys))
        return reasons

    def _bridge(
        self,
        tables: Iterable[str],
        source: Callable[[Document], Decimal],
        planned: Callable[[Entry], Decimal | None],
        here: Callable[[Record], Decimal | None],
    ) -> tuple[Decimal, Decimal, list[Reason]]:
        """Get from a sum there to the sum here, record by record. Nothing is left over."""
        reasons: dict[str, Reason] = {}
        before = after = _NOTHING

        def count(code: str, kind: Kind, message: str, key: Key, amount: Decimal) -> None:
            if amount:
                reason = reasons.setdefault(code, Reason(code, kind, message, [], _NOTHING))
                reason.records.append(key)
                reason.amount = (reason.amount or _NOTHING) + amount

        for table in tables:
            for record in self.own[table]:
                key = table, record["Id"]
                value = source(record)
                before += value
                entry = self.entries.get(key)
                if entry is None:
                    message = "Only the archive has them, because History has no place for them."
                    count("archived", Kind.ARCHIVED, message, key, -value)
                    continue
                kept = planned(entry)
                if kept is None:
                    message = "Odometrix cannot store the value. The archive keeps it."
                    count("not_storable", Kind.ARCHIVED, message, key, -value)
                else:
                    message = "Odometrix stores fewer decimals. The archive keeps all of them."
                    count("rounded", Kind.RULE, message, key, kept - value)
                stored = self.stored.get(key)
                found = (here(stored) if stored else None) or _NOTHING
                after += found
                if found != (kept or _NOTHING):
                    state = self.states[key]
                    told = _TOLD[_Is.DIFFERENT if state is _Is.SAME else state]
                    count(*told, key, found - (kept or _NOTHING))
        return before, after, list(reasons.values())

    def _spending(self, vehicle: Vehicle) -> None:
        currency = self.choices.currency or ""
        before, here, reasons = self._bridge(
            COSTED,
            lambda record: Decimal(record.get("Cost") or 0),
            lambda entry: entry.total,
            lambda record: record.total_amount,
        )
        if before == here == 0:
            return
        self._add("spending", before, here, currency, reasons)
        payments = [self.stored[key] for key in self.stored if key[0] in COSTED]
        payments.sort(key=lambda record: record.occurred_at, reverse=True)
        zone = self.choices.zone
        report = cost_report(payments, {vehicle.pk: vehicle}, currency, None, zone)
        in_stats = report.costs.total or _NOTHING
        if in_stats != here:
            outside = [
                key
                for key, record in self.stored.items()
                if record.total_amount and not owned(record, vehicle, zone)
            ]
            message = (
                "They are dated before the purchase or after the sale. History shows them, and "
                "Stats counts only what was paid in between."
            )
            told = [Reason("outside_ownership", Kind.RULE, message, outside, in_stats - here)]
            self._add("spending_in_stats", before, in_stats, currency, told if outside else ())

    def _quantity(self, vehicle: Vehicle) -> None:
        electric = bool(self.document.get("IsElectric"))

        def here(record: Record) -> Decimal | None:
            if hasattr(record, "charging"):
                return record.charging.energy_kwh
            return record.fuel.volume if hasattr(record, "fuel") else None

        before, after, reasons = self._bridge(
            ["gasrecords"],
            lambda record: Decimal(record.get("Gallons") or 0),
            lambda entry: entry.detail["energy_kwh" if electric else "volume"],
            here,
        )
        if before or after:
            unit = "kWh" if electric else self.choices.fuel_unit or ""
            self._add("energy" if electric else "fuel", before, after, unit, reasons)

    # Distance

    def _distance(self, distance: VehicleDistance) -> None:
        """LubeLogger compares its highest and lowest reading. The app adds up trips."""
        highest = (
            self.unit.exact_km(Decimal(self.figures.highest)) if self.figures.highest else None
        )
        lowest = self.unit.exact_km(Decimal(self.figures.lowest))
        reasons = self._distance_reasons(distance)
        if highest is None and distance.distance_km is None:
            return
        self._add("cumulative_distance", highest, distance.distance_km, "km", reasons)
        counted = [r.distance_km for r in distance.readings if r.distance_km is not None]
        driven = counted[-1] - counted[0] if counted else None
        before = None if highest is None else highest - lowest
        self._add("logged_distance", before, driven, "km", reasons)
        now = distance.readings[-1].reading.km if distance.readings else None
        self._add("odometer", highest, now, "km", reasons)

    def _distance_reasons(self, distance: VehicleDistance) -> list[Reason]:
        by_id = self._by_client_id()
        replaced, unknown, aside = [], [], []
        for measured in distance.readings:
            key = by_id[measured.reading.id]
            if measured.problem is DistanceProblem.OUT_OF_LINE:
                aside.append(key)
            elif measured.problem is not DistanceProblem.NONE:
                unknown.append(key)
            elif measured.reading.change is not MeterChange.NONE:
                replaced.append(key)
        left_out = [
            (table, record["Id"])
            for table in READ_FROM
            for record in self.own[table]
            if record.get("Mileage")
            and ((table, record["Id"]) not in self.entries
                 or self.entries[table, record["Id"]].mileage is None)
        ]  # fmt: skip
        zero = [(entry.table, entry.id) for entry in self.plan.entries if entry.mileage == _NOTHING]
        told = [
            Reason(
                "meter_replaced", Kind.RULE,
                "The odometer was replaced. LubeLogger goes on from the old one. Here the odometer "
                "shows what the new one does, and the distance covers both.",
                replaced,
            ),
            Reason(
                "meter_unknown", Kind.RULE,
                "The readings fall and nothing says where the old odometer stopped. LubeLogger "
                "takes the highest reading less the lowest. Odometrix adds up the trips before and "
                "after, and shows the distance as a minimum.",
                unknown,
            ),
            Reason(
                "out_of_line", Kind.RULE,
                "A reading contradicts those around it. LubeLogger counts it, and Odometrix does "
                "not.",
                aside,
            ),
            Reason(
                "reading_archived", Kind.ARCHIVED,
                "Their readings are engine hours or cannot be stored. Only the archive has them.",
                left_out,
            ),
            Reason(
                "zero_reading", Kind.RULE,
                "A reading of 0 counts here. LubeLogger takes it for none.",
                zero,
            ),
        ]  # fmt: skip
        return [*(reason for reason in told if reason.records), *self._since(READ_FROM)]

    def _by_client_id(self) -> dict[str, Key]:
        return {str(record.client_id): key for key, record in self.stored.items()}

    # Economy

    def _economy(self, vehicle: Vehicle, distance: VehicleDistance) -> None:
        average = self.figures.average
        zone = self.choices.zone
        reports = garage_fuel(vehicle.garage, [vehicle], None, zone, only=self._present())
        report = reports[0][1] if reports else None
        km = report.distance_km if report else None
        litres = report.litres if report else None
        if average.per_unit is None and km is None:
            return
        reasons = self._since(READ_FROM)
        if vehicle.powertrain in (Powertrain.PLUG_IN_HYBRID, Powertrain.BATTERY_ELECTRIC):
            message = "The vehicle also charges here, so fuel alone does not explain its distance."
            reasons.append(Reason("powertrain", Kind.OWNER, message))
        elif report:
            by_id = self._by_client_id()
            counted = {by_id[i][1] for found in report.intervals for i in found.client_ids[1:]}
            reasons += self._fuel_reasons(vehicle, distance, counted, complete=not reasons)
        self._average("fuel_economy", average, km, litres, reasons)

    def _fuel_reasons(
        self, vehicle: Vehicle, distance: VehicleDistance, counted: set[int], *, complete: bool
    ) -> list[Reason]:
        """Why a fill-up counts in one average and not in the other.

        If this cannot tell, there is no reason, and the difference counts as lost.
        """
        why = self._uncounted(vehicle, distance)
        fills = {entry.id for entry in self.plan.entries if entry.table == "gasrecords"}
        if complete and fills - why.keys() != counted:
            return []
        reasons: dict[str, Reason] = {}
        moved = any(
            measured.reading.change is not MeterChange.NONE for measured in distance.readings
        )
        for number in sorted(self.figures.average.shares.keys() ^ counted):
            if ("gasrecords", number) not in self.stored:
                continue  # Its owner removed it, which is a reason of its own.
            code = why.get(number) or ("meter" if moved else None)
            if code is None:
                return []
            kind, message = _UNCOUNTED[code]
            reasons.setdefault(code, Reason(code, kind, message))
            reasons[code].records.append(("gasrecords", number))
        rounded = [
            ("gasrecords", record["Id"])
            for record in self.own["gasrecords"]
            if (entry := self.entries.get(("gasrecords", record["Id"])))
            and entry.detail["volume"] not in (None, Decimal(record.get("Gallons") or 0))
        ]
        if rounded:
            message = "Odometrix stores fewer decimals of the volume."
            reasons["rounded"] = Reason("rounded", Kind.RULE, message, rounded)
        return list(reasons.values())

    def _uncounted(self, vehicle: Vehicle, distance: VehicleDistance) -> dict[int, str]:
        """For each fill-up outside of a full-tank interval, the rule that keeps it out.

        Follows apps/analytics/fuel.py, which says what counts but not why the rest does not.
        """
        points: dict[str, tuple[int, Decimal]] = {}
        segment = 0
        for measured in distance.readings:
            if measured.distance_km is not None:
                segment += measured.trip_km is None
                points[measured.reading.id] = segment, measured.distance_km
        why: dict[int, str] = {}
        chain: list[tuple[int, tuple[int, Decimal] | None]] = []  # From one full tank on.
        broken = "before_full"

        def drop(code: str) -> None:
            why.update({number: code for number, _ in chain[1:]})

        for entry in self.plan.entries:
            record = self.stored.get((entry.table, entry.id))
            if entry.table != "gasrecords" or record is None:
                continue
            if not owned(record, vehicle, self.choices.zone):
                why[entry.id] = "outside_ownership"
                continue
            point = points.get(str(record.client_id))
            if entry.detail["missed"] or entry.detail["volume"] is None:
                broken = "missed" if entry.detail["missed"] else "no_quantity"
                drop(broken)
                chain = []
            if chain:
                chain.append((entry.id, point))
            else:
                why[entry.id] = broken
            if entry.detail["fill"] != "full":
                continue
            opening = chain[0][1] if chain else None
            if opening and point is None:
                drop("no_reading")
            elif opening and point and (opening[0] != point[0] or point[1] <= opening[1]):
                drop("meter")
            broken = "no_reading"  # Only looked at if nothing opens here.
            chain = [(entry.id, point)] if point else []
        drop("open")
        return why

    def _charging(self, vehicle: Vehicle, distance: VehicleDistance) -> None:
        average = self.figures.average
        zone = self.choices.zone
        sessions = [
            record
            for (table, _), record in self.stored.items()
            if table == "gasrecords" and owned(record, vehicle, zone)
        ]
        period = compute_period_distance(
            [
                VehicleInput(
                    str(vehicle.pk),
                    tuple(measured.reading for measured in distance.readings),
                    purchased_at=vehicle.purchased_at,
                    sold_at=vehicle.sold_at,
                    archived_at=vehicle.archived_at,
                )
            ],
            start=None,
            end=None,
            zone=zone,
        )
        usage = charging_usage(
            [energy_entry(record) for record in sessions], vehicle.powertrain, period.vehicles[0]
        )
        known = usage.km_per_kwh is not None
        if average.per_unit is None and not known:
            return
        reasons = [
            Reason(
                "battery_levels",
                Kind.RULE,
                "LubeLogger estimates the energy used from the battery levels before and after "
                "each session. Odometrix divides the distance by the energy that was charged.",
            ),
            *self._since(READ_FROM),
        ]
        if vehicle.powertrain != Powertrain.BATTERY_ELECTRIC:
            message = "Its owner changed the powertrain here since the import."
            reasons.append(Reason("powertrain", Kind.OWNER, message))
        elif not known:
            message = (
                "Odometrix shows none, because a session has no energy or lies outside the "
                "readings, or the readings leave a gap."
            )
            reasons.append(Reason("no_coverage", Kind.MISSING, message))
        km = period.vehicles[0].distance_km if known else None
        self._average("charging_efficiency", average, km, usage.kwh if known else None, reasons)

    def _average(
        self,
        subject: str,
        average: Average,
        km: Decimal | None,
        quantity: Decimal | None,
        reasons: list[Reason],
    ) -> None:
        """Compare the sums exactly, because an average hides how it came about."""
        electric = subject == "charging_efficiency"
        litres_each = (
            LITRES_PER_GALLON if self.choices.fuel_unit == "gallon" and not electric else 1
        )
        before = Decimal(average.distance), average.quantity
        equal = (km or 0, quantity or 0) == (
            self.unit.exact_km(before[0]),
            before[1] * litres_each,
        )
        here = None
        if km is not None and quantity:
            with localcontext(prec=28):
                here = km / self.unit.exact_km(Decimal(1)), quantity / litres_each
        unit = f"{self.unit.value}/{'kWh' if electric else self.choices.fuel_unit or 'unit'}"
        self._add(
            subject,
            average.per_unit,
            here[0] / here[1] if here else None,
            unit,
            reasons,
            equal=equal,
            basis=(before if average.per_unit is not None else None, here),
        )


# One row


_VOLATILE = {"id", "record_id", "created_at", "updated_at", "version", "schedule_id", "due_set_at"}


def _values(row: Any, *without: str) -> dict[str, Any]:
    return {
        f.attname: getattr(row, f.attname)
        for f in row._meta.concrete_fields
        if f.attname not in _VOLATILE and f.attname not in without
    }


def _is_stored(row: Row, record: Record, items: list[tuple[Any, ...]]) -> bool:
    # A note has no date in the source, so it carries the moment of the import.
    undated = () if row.entry.day else ("occurred_at",)
    if _values(record, *undated) != _values(row.record, *undated):
        return False
    planned = {type(detail): _values(detail) for detail in row.details}
    for kind in DETAIL_KINDS:
        name = str(kind._meta.get_field("record").remote_field.related_name)
        stored = _values(getattr(record, name)) if hasattr(record, name) else None
        if stored != planned.get(kind):
            return False
    return items == [(item.position, item.description, item.amount) for item in row.items]


def _is_planned(work: Work, expected: Reminder, stored: Reminder) -> bool:
    if _values(stored) != _values(expected):
        return False
    if work.old_meter and stored.due_set_at != expected.due_set_at:
        return False  # The number would mean another odometer.
    if stored.schedule is None or expected.schedule is None:
        return stored.schedule is expected.schedule
    return _values(stored.schedule) == _values(expected.schedule)


# Files


def _files_named(table: str, record: Document) -> Iterator[tuple[FileReference, str]]:
    if table == "vehicles":
        for name, title in (("ImageLocation", "Photo"), ("MapLocation", "Map")):
            location = record.get(name) or ""
            if location and not location.startswith("/defaults/"):
                yield FileReference(table, record["Id"], title, location), title
    else:
        for file in files_of(table, record):
            yield file, ""


def _digest(name: str) -> str | None:
    try:
        with default_storage.open(name) as stream:
            return hashlib.file_digest(stream, "sha256").hexdigest()
    except OSError:
        return None


def _opens(name: str) -> bool:
    """Whether a photo that Odometrix made can be shown to its end."""
    try:
        with default_storage.open(name) as stream, Image.open(stream, formats=("JPEG",)) as image:
            image.load()
    except Exception:  # Pillow raises many kinds for damaged files.
        return False
    return True
