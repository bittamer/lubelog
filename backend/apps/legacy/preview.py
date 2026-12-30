"""Work out what an import would do, without doing any of it.

The preview reads the source, the media directory and this installation, and writes to none of
them. It names what an operator still has to decide. An import must refuse while anything is left.
"""

from collections import Counter
from collections.abc import Iterator, Mapping
from dataclasses import dataclass, field
from datetime import UTC, date, tzinfo
from decimal import Decimal
from functools import partial
from typing import Any

from django.db import connection, transaction

from apps.accounts.models import User
from apps.garages.models import Garage
from apps.vehicles.models import Powertrain, Vehicle, VehicleClass

from .details import Conversion, Details, convert, day_of
from .figures import COSTED
from .media import FOLDERS, FileState, Media
from .models import ImportedVehicle, fingerprint
from .records import (
    TYPES,
    Entry,
    FileReference,
    adjustment_of,
    arrange,
    convert_record,
    drops,
    files_of,
    restore_meter,
)
from .reminders import TABLES, State, Work, convert_work, restore_targets
from .rules import (
    VEHICLE_LIMITS,
    Destination,
    Unsupported,
    destination,
    unsupported,
)
from .sources import BY_VEHICLE, Document, Person, Source

_NO_PHOTO = "/defaults/"  # Pictures the legacy application ships.
INSTALLATION = "lubelogger"  # Unless the operator names it. Few people have two.
_DATES = {"PurchaseDate": ("bought", "purchased"), "SoldDate": ("sold", "sold")}  # And options.


class ChoiceError(Exception):
    """The operator named somebody or something that is not there. The message says who."""


@dataclass(frozen=True)
class Choices:
    """What the operator decided: accounts by legacy username, and the rest by vehicle."""

    people: Mapping[str, str] = field(default_factory=dict)
    vehicles: Mapping[int, str] = field(default_factory=dict)
    classes: Mapping[int, VehicleClass] = field(default_factory=dict)
    purchased: Mapping[int, date | None] = field(default_factory=dict)  # None means unknown.
    sold: Mapping[int, date | None] = field(default_factory=dict)
    replaced: Mapping[int, date | None] = field(default_factory=dict)  # Meters. None is unknown.
    currency: str | None = None  # Of every price in the source.
    distance_unit: str | None = None  # Of every reading.
    fuel_unit: str | None = None
    zone: tzinfo = UTC  # Of the old server, where the days of the records began.
    installation: str = INSTALLATION


@dataclass(frozen=True)
class Problem:
    """Something to decide before an import."""

    code: str
    message: str
    vehicle: int | None = None


@dataclass
class Finding:
    """Something an import cannot carry over exactly. It stops nothing."""

    code: str
    table: str
    message: str
    records: list[int] = field(default_factory=list)


@dataclass
class UnsupportedField:
    table: str
    name: str
    rule: Unsupported
    records: list[int] = field(default_factory=list)


@dataclass(frozen=True)
class FileProblem:
    table: str
    record: int
    vehicle: int
    name: str
    location: str
    state: FileState


@dataclass
class PersonPlan:
    person: Person
    account: User | None = None


@dataclass
class VehiclePlan:
    id: int
    name: str
    archived: bool
    access: list[str]  # Everybody who can open it now, households included.
    fields: dict[str, Any]  # What an import stores.
    conversions: list[Conversion]
    author: User | None = None  # Whose it was there, if the source and the choices tell.
    imported: ImportedVehicle | None = None  # By an earlier run, which leaves nothing to do.
    account: User | None = None
    garage: Garage | None = None
    chosen: bool = False  # By the operator, rather than by the only access there is.
    losing: list[str] = field(default_factory=list)
    source: Counter[str] = field(default_factory=Counter)
    records: Counter[Destination] = field(default_factory=Counter)
    spending: Decimal = Decimal(0)
    first: date | None = None
    last: date | None = None
    entries: list[Entry] = field(default_factory=list)  # The timeline, oldest first.
    # What an import adds. The rest is here already, or was here and its owner removed it.
    pending: list[Entry] = field(default_factory=list)
    removed: Counter[Destination] = field(default_factory=Counter)
    works: list[Work] = field(default_factory=list)  # Reminders and plans, as the source has them.
    files: list[FileReference] = field(default_factory=list)
    photo: FileReference | None = None

    @property
    def adding(self) -> Counter[Destination]:
        found = Counter(entry.target for entry in self.pending)
        found.update(work.target for work in self.new_works)
        return found

    @property
    def new_works(self) -> list[Work]:
        return [work for work in self.works if work.state is State.NEW]


@dataclass
class Preview:
    source: Source
    people: list[PersonPlan]
    vehicles: list[VehiclePlan]
    garages: dict[Garage, int]  # With the vehicles each one holds already.
    unassigned: Counter[Destination]  # Records of no vehicle, such as shop supplies.
    unsupported: list[UnsupportedField]
    findings: list[Finding]
    files: Counter[FileState]
    file_problems: list[FileProblem]
    unreferenced_files: int
    files_left: int  # Could be attached, but nothing that an import covers names them.
    problems: list[Problem]
    distance_unit: str | None = None  # As chosen.

    @property
    def ready(self) -> bool:
        return not self.problems

    @property
    def excluded(self) -> dict[str, int]:
        """What never leaves the source, as numbers alone."""
        counts = self.source.counts
        return {
            "passwords": counts["userrecords"],
            "tokens": counts["tokenrecords"],
            "api_keys": counts["apikeyrecords"],
            "administrator_grants": sum(p.administrator for p in self.source.people),
            "household_grants": counts["userhouseholdrecords"],
            "preferences": counts["userconfigrecords"],
        }


def build(source: Source, media: Media, choices: Choices) -> Preview:
    with transaction.atomic():
        with connection.cursor() as cursor:
            # PostgreSQL itself refuses any write from here on.
            cursor.execute("SET TRANSACTION READ ONLY")
        return inspect(source, media, choices)


def inspect(
    source: Source,
    media: Media,
    choices: Choices,
    *,
    lock: bool = False,
    everything: bool = False,
) -> Preview:
    """The same inside the caller's transaction. A lock keeps the garages as they are until then.

    To compare everything with an earlier import, all of its choices are needed again, and not only
    those that decide about what is still missing.
    """
    return _Builder(source, media, choices, lock=lock, everything=everything).run()


class _Builder:
    def __init__(
        self,
        source: Source,
        media: Media,
        choices: Choices,
        *,
        lock: bool = False,
        everything: bool = False,
    ) -> None:
        self.source = source
        self.media = media
        self.choices = choices
        self.lock = lock
        self.everything = everything
        self.vehicles = {int(v["Id"]): v for v in source.documents["vehicles"]}
        self.fields: dict[tuple[str, str], UnsupportedField] = {}
        self.findings: dict[tuple[str, str, str], Finding] = {}
        self.problems: list[Problem] = []
        self.accounts: dict[str, tuple[User, Garage]] = {}
        self.imported: dict[int, ImportedVehicle] = {}

    def run(self) -> Preview:
        people = self._people()
        for username in self.choices.vehicles.values():
            self._account(username)
        self.imported = self._imported_before()
        vehicles = {number: self._vehicle(number, people) for number in self.vehicles}
        unassigned: Counter[Destination] = Counter()
        for table, record in self._records():
            plan = vehicles.get(record["VehicleId"])
            vehicle = self.vehicles.get(record["VehicleId"])
            target = destination(table, record, vehicle)
            entry = None
            note = partial(self._note_on, table, record["Id"])
            hours = bool(vehicle and vehicle.get("UseHours"))
            if vehicle and target in TYPES:
                entry = convert_record(table, record, target, hours=hours, note=note)
                if entry is None:
                    target = Destination.ARCHIVE
            self._fields(table, record, target)
            if plan is None:
                unassigned[target] += 1
                if record["VehicleId"]:
                    message = "Their vehicle no longer exists. They are archived."
                    self._note("no_vehicle", table, record, message)
                continue
            if entry:
                plan.entries.append(entry)
            plan.source[table] += 1
            if table in TABLES and target is not Destination.ARCHIVE:
                # What it becomes also depends on the meter, so it is counted afterwards.
                plan.works.append(convert_work(table, record, hours=hours, note=note))
            else:
                plan.records[target] += 1
            if table == "planrecords" and target is Destination.ARCHIVE:
                message = (
                    "They are finished. LubeLogger made a visit of each then, which is imported "
                    "unless somebody deleted it there. The plans themselves are archived."
                )
                self._note("finished_plan", table, record, message)
            if table in COSTED:
                plan.spending += record.get("Cost") or 0
            if table != "reminderrecords" and (day := record.get("Date")):  # Those lie ahead.
                plan.first = min(plan.first or day, day)
                plan.last = max(plan.last or day, day)
        files, file_problems = self._files()
        for plan in vehicles.values():
            self._timeline(plan)
            plan.records.update(work.target for work in plan.works)
        # Files of planned work and of whatever else goes to the archive, and maps.
        covered = {(e.table, e.id) for plan in vehicles.values() for e in plan.entries}
        files_left = sum(
            title == "Map" if table == "vehicles" else (table, record["Id"]) not in covered
            for table, record, title, location in self._references()
            if self.media.state(location) is FileState.READY
        )
        self._check_currency(list(vehicles.values()))
        self._check_units(list(vehicles.values()))
        self._check_source()
        order = ("vehicles", *BY_VEHICLE)
        chosen = {plan.garage for plan in vehicles.values() if plan.garage}
        return Preview(
            source=self.source,
            people=[PersonPlan(p, people.get(p.id)) for p in self.source.people],
            vehicles=list(vehicles.values()),
            garages={g: g.vehicles.count() for g in sorted(chosen, key=lambda g: str(g.pk))},
            unassigned=unassigned,
            # PostgreSQL keeps the fields of a document in an order of its own.
            unsupported=sorted(self.fields.values(), key=lambda f: (order.index(f.table), f.name)),
            findings=list(self.findings.values()),
            files=files,
            file_problems=file_problems,
            unreferenced_files=self.media.unreferenced(),
            files_left=files_left,
            problems=self.problems,
            distance_unit=self.choices.distance_unit,
        )

    # Owners

    def _people(self) -> dict[int, User]:
        by_name = {}
        for person in self.source.people:
            name = person.username
            if name in by_name and name in self.choices.people:
                raise ChoiceError(
                    f"Several source users are named “{name}”. Omit that --user mapping and "
                    "choose each owner with --vehicle."
                )
            by_name[name] = person
        for name in self.choices.people:
            if name not in by_name:
                raise ChoiceError(f"The source has no user “{name}”.")
        chosen = self.choices
        for number in [
            *chosen.vehicles, *chosen.classes, *chosen.purchased, *chosen.sold, *chosen.replaced,
        ]:  # fmt: skip
            if number not in self.vehicles:
                raise ChoiceError(f"The source has no vehicle {number}.")
        return {
            by_name[name].id: self._account(username)[0]
            for name, username in self.choices.people.items()
        }

    def _account(self, username: str) -> tuple[User, Garage]:
        """An account that can own vehicles, and its personal garage."""
        key = username.casefold()
        if key not in self.accounts:
            user = User.objects.filter(username__iexact=username).first()
            if user is None:
                raise ChoiceError(f"No Odometrix account is named “{username}”.")
            if user.expires_at or not user.can_sign_in:
                raise ChoiceError(f"“{user.username}” is temporary or turned off.")
            garages = (
                Garage.objects.select_for_update(no_key=True) if self.lock else Garage.objects.all()
            )
            garage = garages.filter(personal_owner=user).first()
            if garage is None:
                raise ChoiceError(
                    f"“{user.username}” has no garage yet. It appears at the first sign-in."
                )
            self.accounts[key] = user, garage
        return self.accounts[key]

    def _imported_before(self) -> dict[int, ImportedVehicle]:
        origins = ImportedVehicle.objects.filter(
            installation=self.choices.installation, legacy_id__in=self.vehicles
        ).select_related("vehicle__garage")
        if self.lock:
            # In the order in which saving a record takes them, the garage first.
            rows = Vehicle.objects.select_for_update(of=("self",)).order_by("pk")
            list(rows.filter(pk__in=origins.values("pk")))
        return {origin.legacy_id: origin for origin in origins}

    def _vehicle(self, number: int, people: dict[int, User]) -> VehiclePlan:
        vehicle = self.vehicles[number]
        named = {person.id: person for person in self.source.people}
        grants = [u for u, v in self.source.access if v == number]
        direct = [named[u] for u in grants if u in named]
        missing_user = len(direct) != len(grants)
        ids = {person.id for person in direct}
        shared = [
            named[child]
            for parent, child in self.source.households
            if parent in ids and child in named and child not in ids
        ]
        everybody = list(dict.fromkeys([*direct, *shared]))
        details = convert(vehicle, self._days(number))
        plan = VehiclePlan(
            id=number,
            name=details.name,
            archived=details.archived,
            access=[person.username for person in everybody],
            fields=details.fields | {"vehicle_class": self.choices.classes.get(number)},
            conversions=details.conversions,
            imported=self.imported.get(number),
        )
        label = f"“{plan.name}” (vehicle {number})"
        option = f"--vehicle {number}=ACCOUNT"
        owners = {people[person.id] for person in direct if person.id in people}
        if not missing_user and len(owners) == 1 and all(person.id in people for person in direct):
            plan.author = next(iter(owners))
        if number in self.choices.vehicles:
            plan.account = self._account(self.choices.vehicles[number])[0]
            plan.chosen = True
        elif missing_user:
            self._ask(
                "ambiguous_owner",
                f"A user with access to {label} is missing from the source. Choose with {option}.",
                number,
            )
        elif not direct:
            self._ask("no_owner", f"Nobody owns {label}. Choose with {option}.", number)
        elif len(direct) == 1 and not owners:
            person = direct[0].username
            self._ask(
                "unmapped_person",
                f"{label} belongs to “{person}”. Say who that is with --user {person}=ACCOUNT.",
                number,
            )
        elif plan.author:
            plan.account = plan.author
        else:
            who = " and ".join(f"“{person.username}”" for person in direct)
            self._ask(
                "ambiguous_owner", f"{who} share {label}. Choose its owner with {option}.", number
            )
        if plan.account:
            plan.garage = self._account(plan.account.username)[1]
            plan.losing = [p.username for p in everybody if people.get(p.id) != plan.account]
        if plan.imported:
            self._check_imported(plan, plan.imported, label)
        if self.everything or not plan.imported:
            self._check_details(plan, details, label)
        self._check_vehicle(vehicle, plan)
        return plan

    def _ask(self, code: str, message: str, vehicle: int | None = None) -> None:
        self.problems.append(Problem(code, message, vehicle))

    # Details

    def _days(self, number: int) -> dict[str, date | None]:
        days = {}
        chosen = {"PurchaseDate": self.choices.purchased, "SoldDate": self.choices.sold}
        for name, by_vehicle in chosen.items():
            if number in by_vehicle:
                verb, option = _DATES[name]
                if not str(self.vehicles[number].get(name) or "").strip():
                    raise ChoiceError(
                        f"The source does not say that vehicle {number} was {verb}, so --{option} "
                        "has no date to replace. Add it in the app after the import."
                    )
                days[name] = by_vehicle[number]
        return days

    def _check_details(self, plan: VehiclePlan, details: Details, label: str) -> None:
        if plan.fields["vehicle_class"] is None:
            options = " or ".join(f"--class {plan.id}={kind}" for kind in VehicleClass.values)
            self._ask("no_class", f"What kind of vehicle is {label}? Say {options}.", plan.id)
        for name in details.unclear:
            verb, option = _DATES[name]
            self._ask(
                "unclear_date",
                f"{label} was {verb} on “{self.vehicles[plan.id][name]}”. Say which day that is "
                f"with --{option} {plan.id}=YYYY-MM-DD, or {plan.id}=unknown.",
                plan.id,
            )
        if details.sold_too_early:
            self._ask(
                "sold_before_purchase",
                f"{label} was sold before it was bought. Correct a date with --purchased or "
                f"--sold {plan.id}=YYYY-MM-DD, or {plan.id}=unknown.",
                plan.id,
            )

    def _check_imported(self, plan: VehiclePlan, origin: ImportedVehicle, label: str) -> None:
        now = f"“{origin.vehicle.name}”"
        if origin.fingerprint != fingerprint(self.vehicles[plan.id]):
            self._ask(
                "other_vehicle",
                f"Vehicle {plan.id} was imported before and is {now} here, but the source now "
                f"calls it “{plan.name}” or gives it another year or plate. If this is another "
                "installation, name it with --installation. Otherwise undo that change in the "
                "copy, or delete the vehicle here to import it again.",
                plan.id,
            )
        elif plan.garage and plan.garage.pk != origin.vehicle.garage_id:
            self._ask(
                "imported_elsewhere",
                f"{label} was imported before, into another garage than that of "
                f"“{plan.account}”. An import moves no vehicles.",
                plan.id,
            )

    def _check_currency(self, plans: list[VehiclePlan]) -> None:
        """An import converts no amounts, so prices and garages have to share a currency."""
        priced = [
            plan
            for plan in plans
            if any(entry.total is not None for entry in self._decided(plan))
            or (
                (self.everything or not plan.imported)
                and any(plan.fields[name] is not None for name in ("purchase_price", "sale_price"))
            )
        ]
        currency = self.choices.currency
        if priced and currency is None:
            message = "The source names no currency. Say which one its prices are in with "
            self._ask("no_currency", f"{message}--currency CODE.")
            return
        for garage in {plan.garage: None for plan in priced if plan.garage}:
            if garage.currency != currency:
                self._ask(
                    "other_currency",
                    f"The prices are in {currency}, but the garage “{garage.name}” of "
                    f"“{garage.personal_owner}” uses {garage.currency}. Its owner has to change "
                    "the currency first. Amounts are never converted.",
                )

    # The timeline

    def _timeline(self, plan: VehiclePlan) -> None:
        plan.entries = arrange(plan.entries)
        here: dict[Any, Any] = {}
        attached: set[Any] = set()
        if plan.imported:
            garage, pk = plan.imported.vehicle.garage, plan.imported.pk
            ids = [entry.client_id(pk) for entry in plan.entries]
            found = garage.records.filter(client_id__in=ids)
            here = dict(found.values_list("client_id", "deleted_at"))
            names = [file.client_id(pk) for entry in plan.entries for file in entry.files]
            # A file that its owner removed left its ID behind, so it does not come back.
            attached = set(
                garage.attachments.filter(client_id__in=names).values_list("client_id", flat=True)
            )
        for entry in plan.entries:
            key = entry.client_id(plan.imported.pk) if plan.imported else None
            if key not in here:
                plan.pending.append(entry)
            elif here[key] is not None:
                plan.removed[entry.target] += 1
                continue
            plan.files += [
                file
                for file in entry.files
                if self.media.state(file.location) is FileState.READY
                and not (plan.imported and file.client_id(plan.imported.pk) in attached)
            ]
        location = self.vehicles[plan.id].get("ImageLocation") or ""
        photo = FileReference("vehicles", plan.id, "Photo", location)
        origin = plan.imported
        if (
            _is_photo(location)
            and self.media.state(location) is FileState.READY
            and not (origin and (origin.photo_sha256 or origin.vehicle.photo))
        ):
            plan.photo = photo
        if origin:
            self._find_works(plan, origin)
        self._check_powertrain(plan)
        self._check_meter(plan)
        if origin:
            self._check_same_meter(plan, origin)
        plan.removed.update(w.target for w in plan.works if w.state is State.REMOVED)

    def _find_works(self, plan: VehiclePlan, origin: ImportedVehicle) -> None:
        """What an earlier import added. A reminder that its owner deleted left only its ID."""
        added = set(origin.reminders.values_list("client_id", flat=True))
        rows = origin.vehicle.reminders.filter(client_id__in=added)
        here = set(rows.values_list("client_id", flat=True))
        for work in plan.works:
            key = work.client_id(origin.pk)
            if key in added:
                work.state = State.HERE if key in here else State.REMOVED

    def _check_same_meter(self, plan: VehiclePlan, origin: ImportedVehicle) -> None:
        """A new target has to mean the same meter and unit as the readings that are here already.

        Choices are not stored, but untouched readings tell which ones an earlier import had.
        """
        unit = self.choices.distance_unit
        needed = self.everything or any(work.measured for work in plan.new_works)
        if unit is None or not needed:
            return
        adjustment = adjustment_of(self.vehicles[plan.id])
        added = 0 if adjustment is None or adjustment.multiplied else adjustment.difference
        planned = {e.client_id(origin.pk): e for e in plan.entries if e.mileage is not None}
        rows = origin.vehicle.records.filter(
            client_id__in=planned, version=1, deleted_at=None, reading__isnull=False
        )
        for key, value, entered_unit in rows.values_list(
            "client_id", "reading__entered_value", "reading__entered_unit"
        ):
            entry = planned[key]
            before = entry.mileage or Decimal(0)
            other_meter = value != entry.shown and value in (before, before - added)
            if entered_unit != unit or other_meter:
                self._ask(
                    "other_choices",
                    f"An earlier import stored the readings of “{plan.name}” (vehicle {plan.id}) "
                    "with another --distance-unit or --meter-replaced. Repeat what you chose then, "
                    + (
                        "because nothing can be compared otherwise."
                        if self.everything
                        else "or its reminders would be due at the wrong distance."
                    ),
                    plan.id,
                )
                return

    def _check_powertrain(self, plan: VehiclePlan) -> None:
        """Its owner may have corrected what an earlier import assumed."""
        if plan.imported is None:
            return
        now = plan.imported.vehicle.powertrain
        plugs_in = now in (Powertrain.PLUG_IN_HYBRID, Powertrain.BATTERY_ELECTRIC)
        for target, fits in (
            (Destination.FUEL, now != Powertrain.BATTERY_ELECTRIC),
            (Destination.CHARGING, plugs_in),
        ):
            if not fits and any(entry.target is target for entry in plan.pending):
                what = "fill-ups" if target is Destination.FUEL else "charging sessions"
                self._ask(
                    "other_powertrain",
                    f"The source has {what} for “{plan.name}” (vehicle {plan.id}), but its owner "
                    "changed its powertrain here to one without them. Change it back first.",
                    plan.id,
                )

    def _check_meter(self, plan: VehiclePlan) -> None:
        label = f"“{plan.name}” (vehicle {plan.id})"
        adjustment = adjustment_of(self.vehicles[plan.id])
        replaced = self.choices.replaced.get(plan.id)
        read: list[Entry | Work] = [e for e in self._decided(plan) if e.mileage is not None]
        read += [w for w in self._decided_works(plan) if w.mileage is not None]
        if adjustment and adjustment.multiplied:
            if replaced:
                raise ChoiceError(
                    f"LubeLogger multiplied the readings of vehicle {plan.id}, so what its meter "
                    f"showed is lost. Use --meter-replaced {plan.id}=unknown."
                )
            for entry in read:
                message = "LubeLogger multiplied readings like these. They stay as it stored them."
                self._note_entry(entry, "adjusted_reading", message)
        elif replaced:
            # All of them, because an earlier import may have stored the first one since.
            wrong = restore_meter(plan.entries, adjustment, replaced, self._note_entry)
            restore_targets(plan.works, plan.entries, adjustment, self._note_entry)
            if wrong and adjustment:
                numbers = ", ".join(f"{entry.day}" for entry in wrong[:3])
                self._ask(
                    "meter_date",
                    f"The meter of {label} cannot have been replaced on {replaced}. Readings from "
                    f"{numbers} are below the {adjustment.difference} that LubeLogger added to "
                    "each one since. Choose a later day, or unknown.",
                    plan.id,
                )
        elif adjustment and read:
            if plan.id not in self.choices.replaced:
                self._ask(
                    "meter_date",
                    f"LubeLogger adds {adjustment.difference} to the readings of {label}, which "
                    "usually means that its meter was replaced. Say when with --meter-replaced "
                    f"{plan.id}=YYYY-MM-DD, or {plan.id}=unknown to keep the readings as stored.",
                    plan.id,
                )
            for entry in read:
                message = "Readings may include what LubeLogger added. They stay as it stored them."
                self._note_entry(entry, "adjusted_reading", message)
        for entry in drops(plan.entries):
            self._note_entry(
                entry,
                "reading_falls",
                "A reading is below the one before. The app marks it. If the meter was replaced, "
                "name the day with --meter-replaced.",
            )

    def _decided(self, plan: VehiclePlan) -> list[Entry]:
        """The records that the choices are about."""
        return plan.entries if self.everything else plan.pending

    def _decided_works(self, plan: VehiclePlan) -> list[Work]:
        return plan.works if self.everything else plan.new_works

    def _check_units(self, plans: list[VehiclePlan]) -> None:
        pending = [entry for plan in plans for entry in self._decided(plan)]
        if self.choices.distance_unit is None and (
            any(e.shown is not None for e in pending)
            or any(work.measured for plan in plans for work in self._decided_works(plan))
        ):
            message = "The source names no unit of distance. Say --distance-unit km or mi."
            self._ask("no_distance_unit", message)
        if self.choices.fuel_unit is None and any(
            entry.target is Destination.FUEL and entry.detail["volume"] is not None
            for entry in pending
        ):
            message = "The source names no unit of fuel. Say --fuel-unit litre or gallon, for US "
            self._ask("no_fuel_unit", f"{message}gallons.")

    # Contents

    def _records(self) -> Iterator[tuple[str, Document]]:
        for table in BY_VEHICLE:
            for record in self.source.documents[table]:
                yield table, record

    def _check_vehicle(self, vehicle: Document, plan: VehiclePlan) -> None:
        self._fields("vehicles", vehicle, None)
        if not vehicle.get("IsElectric"):
            message = "They count as combustion. The source does not tell hybrids apart."
            self._note("assumed_powertrain", "vehicles", vehicle, message)
        if plan.account and not plan.author:
            message = "The source does not say whose they were, so no author is noted."
            self._note("no_author", "vehicles", vehicle, message)
        for name in _DATES:
            if str(vehicle.get(name) or "").strip() and not day_of(vehicle[name]):
                self._note(
                    "unclear_date", "vehicles", vehicle,
                    "A purchase or sale date is written in the format of the old server, which "
                    "the source does not name.",
                )  # fmt: skip
        if any(len(vehicle.get(name) or "") > most for name, most in VEHICLE_LIMITS.items()):
            message = "A text is longer than the app stores."
            self._note("too_long", "vehicles", vehicle, message)

    def _check_source(self) -> None:
        nothing: Document = {}
        if self.source.shifted:
            self._note(
                "not_midnight", "", nothing,
                f"{self.source.shifted} dates are not at midnight, so days can be off by one. "
                "For LiteDB, pass the time zone of the old server with --time-zone.",
            )  # fmt: skip
        for table in self.source.unknown:
            self._note("unknown_table", table, nothing, "An unknown table. It is not read.")

    def _fields(self, table: str, record: Document, target: Destination | None) -> None:
        for name, rule in unsupported(record, target):
            found = self.fields.setdefault((table, name), UnsupportedField(table, name, rule))
            found.records.append(record["Id"])

    def _note(self, code: str, table: str, record: Document, message: str) -> None:
        found = self.findings.setdefault((code, table, message), Finding(code, table, message))
        if "Id" in record and found.records[-1:] != [record["Id"]]:  # Once for each record.
            found.records.append(record["Id"])

    def _note_on(self, table: str, number: int, code: str, message: str) -> None:
        self._note(code, table, {"Id": number}, message)

    def _note_entry(self, entry: Entry | Work, code: str, message: str) -> None:
        self._note_on(entry.table, entry.id, code, message)

    # Files

    def _files(self) -> tuple[Counter[FileState], list[FileProblem]]:
        states: Counter[FileState] = Counter()
        problems = []
        for table, record, name, location in self._references():
            state = self.media.state(location)
            states[state] += 1
            if state is not FileState.READY:
                vehicle = record["Id"] if table == "vehicles" else record["VehicleId"]
                # An address can hold a password or a signature.
                shown = "" if state is FileState.LINK else location
                problems.append(
                    FileProblem(table, record["Id"], vehicle, name or "Unnamed", shown, state)
                )
        if states and not any((self.media.root / folder).is_dir() for folder in FOLDERS):
            self._note(
                "no_media", "", {},
                "The media directory holds neither images/ nor documents/. Is it the right one?",
            )  # fmt: skip
        return states, problems

    def _references(self) -> Iterator[tuple[str, Document, str, str]]:
        for vehicle in self.vehicles.values():
            for name, title in (("ImageLocation", "Photo"), ("MapLocation", "Map")):
                location = vehicle.get(name) or ""
                if _is_photo(location):
                    yield "vehicles", vehicle, title, location
        for table, record in self._records():
            for file in files_of(table, record):
                yield table, record, file.name, file.location


def _is_photo(location: str) -> bool:
    return bool(location) and not location.startswith(_NO_PHOTO)
