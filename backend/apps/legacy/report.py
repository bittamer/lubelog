"""Show a preview to people and to scripts. Neither form holds notes, amounts of single records or
anything from an account besides its name.
"""

import unicodedata
from collections.abc import Iterator, Sequence
from datetime import date
from decimal import Decimal
from typing import Any
from uuid import UUID

from apps.garages.models import Garage
from apps.records.models import tenths

from .importing import Import
from .media import FileState
from .preview import Finding, Preview, UnsupportedField, VehiclePlan
from .records import TYPES
from .reminders import State, Work
from .rules import Destination, Outcome

FORMAT = 1
# What import_legacy covers.
_IMPORTED = {
    "vehicles", "gasrecords", "servicerecords", "collisionrecords", "upgraderecords",
    "taxrecords", "odometerrecords", "notes", "reminderrecords", "planrecords",
}  # fmt: skip
_JOINERS = "\u200c\u200d"  # Some scripts and emoji need them.
_SHOWN = 20  # Files listed for people. The JSON has them all.

TABLES = {
    "vehicles": "Vehicles",
    "gasrecords": "Fuel and charging",
    "servicerecords": "Services",
    "collisionrecords": "Repairs",
    "upgraderecords": "Upgrades",
    "taxrecords": "Taxes",
    "odometerrecords": "Odometer",
    "notes": "Notes",
    "reminderrecords": "Reminders",
    "planrecords": "Planner",
    "supplyrecords": "Supplies",
    "equipmentrecords": "Equipment",
    "inspectionrecords": "Inspections",
    "planrecordtemplates": "Planner templates",
    "inspectionrecordtemplates": "Inspection templates",
    "extrafields": "Custom field definitions",
}
_DESTINATIONS = {
    Destination.FUEL: "fill-ups",
    Destination.CHARGING: "charging sessions",
    Destination.MAINTENANCE: "maintenance records",
    Destination.EXPENSE: "expenses",
    Destination.READING: "readings",
    Destination.NOTE: "notes",
    Destination.REMINDER: "reminders",
    Destination.PLANNED_WORK: "planned work",
    Destination.ARCHIVE: "archive only",
}
_KINDS = (*TYPES, Destination.REMINDER, Destination.PLANNED_WORK)
_OUTCOMES = {Outcome.ARCHIVED: "archive", Outcome.LEFT_OUT: "left out"}
_WORKS = {"reminderrecords": "Reminder", "planrecords": "Plan"}
_STATES = {
    FileState.MISSING: "is missing",
    FileState.UNSUPPORTED: "is not a PDF, JPEG, PNG or WebP. It is archived",
    FileState.TOO_LARGE: "is over the upload limit",
    FileState.UNREADABLE: "cannot be read. Check its permissions",
    FileState.OUTSIDE: "points outside the media directory",
    FileState.LINK: "is a web address. Nothing is downloaded",
}
FIELDS = {
    "Make": "Make",
    "Model": "Model",
    "LicensePlate": "License plate",
    "Year": "Year",
    "PurchaseDate": "Purchase date",
    "PurchasePrice": "Purchase price",
    "SoldDate": "Sale date",
    "SoldPrice": "Sale price",
}
_EXCLUDED = {
    "passwords": "Passwords",
    "tokens": "Tokens",
    "api_keys": "API keys",
    "administrator_grants": "Administrator grants",
    "household_grants": "Household grants",
    "preferences": "Accounts' preferences",
}


def as_json(preview: Preview) -> dict[str, Any]:
    return {
        "format": FORMAT,
        "ready": preview.ready,
        "source": {"kind": preview.source.kind, "counts": dict(sorted(_counts(preview)))},
        "people": [
            {
                "id": plan.person.id,
                "username": plan.person.username,
                "account": plan.account.username if plan.account else None,
            }
            for plan in preview.people
        ],
        "garages": [
            {
                "id": str(garage.pk),
                "name": garage.name,
                "currency": garage.currency,
                "vehicles_now": now,
                "vehicles_added": _added(preview, garage),
            }
            for garage, now in preview.garages.items()
        ],
        "vehicles": [
            {
                "id": plan.id,
                "name": plan.name,
                "archived": plan.archived,
                "access": plan.access,
                "owner": plan.account.username if plan.account else None,
                "garage": str(plan.garage.pk) if plan.garage else None,
                "chosen": plan.chosen,
                "without_access_afterwards": plan.losing,
                "author": plan.author.username if plan.author else None,
                "imported_before": str(plan.imported.pk) if plan.imported else None,
                "vehicle_class": plan.fields["vehicle_class"],
                "powertrain": plan.fields["powertrain"],
                "purchased_at": _iso(plan.fields["purchased_at"]),
                "sold_at": _iso(plan.fields["sold_at"]),
                "conversions": [
                    {
                        "field": change.field,
                        "before": change.before,
                        "after": change.after,
                        "reason": change.reason,
                    }
                    for change in plan.conversions
                ],
                "source_records": dict(plan.source),
                "records": dict(plan.records),
                "to_add": {
                    "records": dict(plan.adding),
                    "files": len(plan.files),
                    "photo": plan.photo is not None,
                },
                "reminders": [work_as_json(work, preview.distance_unit) for work in plan.works],
                "spending": f"{plan.spending.normalize():f}",
                "first_date": _iso(plan.first),
                "last_date": _iso(plan.last),
            }
            for plan in preview.vehicles
        ],
        "records_without_vehicle": dict(preview.unassigned),
        "unsupported_fields": [
            {
                "table": found.table,
                "field": found.name,
                "outcome": found.rule.outcome,
                "reason": found.rule.reason,
                "records": found.records,
            }
            for found in preview.unsupported
        ],
        "findings": [
            {
                "code": found.code,
                "table": found.table or None,
                "message": found.message,
                "records": found.records,
            }
            for found in preview.findings
        ],
        "files": {
            "states": dict(preview.files),
            "unreferenced": preview.unreferenced_files,
            "problems": [
                {
                    "table": problem.table,
                    "record": problem.record,
                    "vehicle": problem.vehicle,
                    "name": problem.name,
                    "location": problem.location or None,
                    "state": problem.state,
                }
                for problem in preview.file_problems
            ],
        },
        "excluded": preview.excluded,
        "problems": [
            {"code": problem.code, "vehicle": problem.vehicle, "message": problem.message}
            for problem in preview.problems
        ],
    }


def import_as_json(result: Import) -> dict[str, Any]:
    """The preview it followed, and what became of each legacy vehicle and its records."""
    return as_json(result.preview) | {
        "imported": [
            {
                "id": plan.id,
                "vehicle_id": str(_here(result, plan)),
                "added": plan.id in result.added,
                "records": _reconciled(plan),
                "files_added": len(plan.files),
                "photo_added": plan.photo is not None,
                "distance_km": _km(result, plan),
                "distance_complete": result.distances[plan.id].complete,
            }
            for plan in result.preview.vehicles
        ],
        # Whatever is still only in the source, so that nobody takes it for done.
        "not_imported": dict(_waiting(result.preview)),
    }


def as_text(preview: Preview) -> str:
    return joined(_lines(preview))


def import_as_text(result: Import) -> str:
    return joined(_import_lines(result))


def joined(lines: Iterator[str]) -> str:
    return "\n".join(printable(line) for line in lines) + "\n"


def _here(result: Import, plan: VehiclePlan) -> UUID:
    if plan.imported:
        return plan.imported.pk
    return result.added[plan.id].pk


def work_as_json(work: Work, unit: str | None) -> dict[str, Any]:
    """When it is due and how it repeats, to compare with the source. Its title stays private."""

    def distance(value: Decimal | None) -> dict[str, Any] | None:
        return None if value is None else {"value": f"{value.normalize():f}", "unit": unit}

    rule = work.rule
    return {
        "table": work.table,
        "id": work.id,
        "becomes": work.target,
        "state": work.state,
        "due_date": _iso(work.due_date),
        "due_odometer": distance(work.shown),
        "on_old_odometer": work.old_meter is not None,
        "repeat": rule
        and {
            "every": rule.every,
            "period": rule.period,
            "distance": distance(rule.distance),
            "fixed": rule.fixed,
        },
        "warn_days": work.warn_days,
        "warn_distance": distance(work.warn_distance),
    }


def _reconciled(plan: VehiclePlan) -> dict[str, dict[str, int]]:
    """For each kind, how many the source has and what became of them. The parts add up."""
    return {
        str(kind): {
            "source": plan.records[kind],
            "added": plan.adding[kind],
            "already_here": plan.records[kind] - plan.adding[kind] - plan.removed[kind],
            "removed_here": plan.removed[kind],
        }
        for kind in _KINDS
        if plan.records[kind]
    }


def _km(result: Import, plan: VehiclePlan) -> str | None:
    distance = result.distances[plan.id].distance_km
    return None if distance is None else str(tenths(distance))


def _waiting(preview: Preview) -> Iterator[tuple[str, int]]:
    """What only the archive will keep."""
    records = preview.unassigned.copy()
    for plan in preview.vehicles:
        records.update(plan.records)
    yield str(Destination.ARCHIVE), records[Destination.ARCHIVE]
    yield "files", len(preview.file_problems) + preview.files_left


def _import_lines(result: Import) -> Iterator[str]:
    preview = result.preview
    yield f"Import from a LubeLogger installation on {kind_of(preview)}. The source is unchanged."

    yield from heading("Vehicles")
    for plan in preview.vehicles:
        done = "added to" if plan.id in result.added else "already in, left as it is in"
        archived = ", archived" if plan.archived else ""
        yield f"  {plan.id}. {plan.name}{archived}: {done} the garage of “{plan.account}”"
        if plan.id in result.added:
            yield from _details(plan)
            yield f"     Author: {f'“{plan.author}”' if plan.author else 'unknown'}"
        yield f"     Added: {_adding(plan)}"
        if here := len(plan.entries) + len(plan.works) - plan.adding.total():
            removed = plan.removed.total()
            since = f", {removed} of them removed since" if removed else ""
            yield f"     Imported before: {here}{since}"
        if (km := _km(result, plan)) is not None:
            least = "" if result.distances[plan.id].complete else "at least "
            yield f"     Distance by its readings: {least}{km} km"
        yield from _works(preview, plan)

    yield from heading("Fields without a counterpart")
    yield from _unsupported([found for found in preview.unsupported if found.table in _IMPORTED])

    yield from heading("Files")
    yield from _files(preview)

    yield from heading("Check in the app")
    for finding in preview.findings:
        if finding.table in _IMPORTED or not finding.table:
            yield _finding(finding)

    yield from heading("Not imported")
    waiting = dict(_waiting(preview))
    files = waiting.pop("files")
    kept = {Destination(kind): count for kind, count in waiting.items()}
    yield f"  Records: {_amounts(kept) or 'none'}. Files: {files}."
    yield "  They are still only in the source. Keep it."
    yield "  Before you switch, compare both and put them into an archive with reconcile_legacy."


def _lines(preview: Preview) -> Iterator[str]:
    yield (
        f"Preview of a LubeLogger installation on {kind_of(preview)}. "
        "Nothing was imported or changed."
    )

    yield from heading("People")
    for person in preview.people:
        owner = f"“{person.account.username}”" if person.account else "nobody yet"
        yield f"  “{person.person.username}” is {owner}"
    if not preview.people:
        yield "  The source has no accounts."

    yield from heading("Garages")
    for garage, now in preview.garages.items():
        added = _added(preview, garage)
        owner = next(
            p.account.username for p in preview.vehicles if p.garage == garage and p.account
        )
        yield (
            f"  “{garage.name}” of “{owner}”: {now} vehicles now, {now + added} afterwards. "
            f"Amounts become {garage.currency}."
        )
    if not preview.garages:
        yield "  None chosen yet."

    yield from heading("Vehicles")
    for plan in preview.vehicles:
        yield from _vehicle(preview, plan)
    if preview.unassigned:
        yield f"  Without a vehicle: {_amounts(preview.unassigned)}"

    yield from heading("Records in the source")
    for table, count in _counts(preview):
        if count and table in TABLES:
            yield f"  {TABLES[table]:<26}{count:>7}"

    yield from heading("Fields without a counterpart")
    yield from _unsupported(preview.unsupported)

    yield from heading("Files")
    yield from _files(preview)

    yield from heading("Check before an import")
    yield "  The source names no currency and no unit of distance or fuel."
    yield "  The source does not tell cars from motorcycles."
    for finding in preview.findings:
        yield _finding(finding)

    yield from heading("Left behind")
    for name, count in preview.excluded.items():
        yield f"  {_EXCLUDED[name]}: {count}"

    if preview.problems:
        yield from heading("Decide first")
        for undecided in preview.problems:
            yield f"  {undecided.message}"


def _files(preview: Preview) -> Iterator[str]:
    total = sum(preview.files.values())
    yield f"  {preview.files[FileState.READY]} of {total} attachments can be carried over."
    for problem in preview.file_problems[:_SHOWN]:
        place = f" at {problem.location}" if problem.location else ""
        yield (
            f"  {TABLES[problem.table]} {problem.record}: “{problem.name}”{place} "
            f"{_STATES[problem.state]}."
        )
    if (more := len(preview.file_problems) - _SHOWN) > 0:
        yield f"  And {more} more. Use --json to see them all."
    if preview.unreferenced_files:
        yield f"  Files that belong to no record: {preview.unreferenced_files}."


def _finding(finding: Finding) -> str:
    where = f"{TABLES.get(finding.table, finding.table)}: " if finding.table else ""
    return f"  {where}{finding.message}{record_numbers(finding.records)}"


def _adding(plan: VehiclePlan) -> str:
    parts = [_amounts(plan.adding)] if plan.adding else []
    if plan.files:
        parts.append(f"files {len(plan.files)}")
    if plan.photo:
        parts.append("a photo")
    return ", ".join(parts) or "nothing"


def _vehicle(preview: Preview, plan: VehiclePlan) -> Iterator[str]:
    archived = ", archived" if plan.archived else ""
    owner = f"“{plan.account.username}”" if plan.account else "not decided"
    yield f"  {plan.id}. {plan.name}{archived}. Owner: {owner}"
    if plan.imported:
        yield f"     Imported before and left as it is. An import would add: {_adding(plan)}"
    else:
        yield from _details(plan)
    yield f"     {_amounts(plan.records) or 'no records'}"
    if plan.first and plan.last:
        yield f"     {plan.first} to {plan.last}, {plan.spending.normalize():,f} spent"
    if plan.losing:
        names = ", ".join(f"“{name}”" for name in plan.losing)
        yield f"     Can open it now and is not mapped to its owner: {names}"
    yield from _works(preview, plan)


def _works(preview: Preview, plan: VehiclePlan) -> Iterator[str]:
    """Every date, distance and interval, so that somebody can compare them with LubeLogger."""

    def far(distance: Decimal) -> str:
        return f"{distance.normalize():,f} {preview.distance_unit or 'by odometer'}"

    for work in plan.works:
        due = [str(work.due_date)] if work.due_date else []
        if work.shown is not None:
            due.append(f"at {far(work.shown)}{' on the old meter' if work.old_meter else ''}")
        parts = [f"due {' or '.join(due)}" if due else "no date or distance"]
        if rule := work.rule:
            often = [f"{rule.every} {rule.period}{'s' if rule.every != 1 else ''}"] * bool(
                rule.every
            )
            if rule.distance is not None:
                often.append(far(rule.distance))
            start = "the last target" if rule.fixed else "when it was done"
            parts.append(f"then every {' or '.join(often)} from {start}")
        if work.state is not State.NEW:
            here = work.state is State.HERE
            parts.append("imported before" if here else "imported before and deleted here")
        archived = " Inactive while the vehicle is archived." if plan.archived else ""
        yield f"     {_WORKS[work.table]} {work.id}: {', '.join(parts)}.{archived}"


def _details(plan: VehiclePlan) -> Iterator[str]:
    """What is stored and what was converted. Prices are not repeated."""
    fields = plan.fields
    parts = [
        str(getattr(fields["vehicle_class"], "label", "Class not decided")),
        str(fields["powertrain"].label).lower(),
    ]
    for verb, day, price in (
        ("bought", "purchased_at", "purchase_price"),
        ("sold", "sold_at", "sale_price"),
    ):
        if fields[day] or fields[price] is not None:
            when = f" {fields[day]}" if fields[day] else ", day unknown"
            parts.append(f"{verb}{when}{'' if fields[price] is None else ' with a price'}")
    yield f"     {', '.join(parts)}"
    for change in plan.conversions:
        before = f" “{change.before}”" if change.before else ""
        after = f"becomes {change.after}" if change.after else "stays empty"
        yield f"     {FIELDS[change.field]}{before} {after}. {change.reason}"


def _unsupported(fields: list[UnsupportedField]) -> Iterator[str]:
    for found in fields:
        where = f"{TABLES[found.table]}, {found.name}"
        yield (
            f"  {where} ({len(found.records)}, {_OUTCOMES[found.rule.outcome]}): "
            f"{found.rule.reason}"
        )
    if not fields:
        yield "  None."


def kind_of(preview: Preview) -> str:
    return "LiteDB" if preview.source.kind == "litedb" else "PostgreSQL"


def _added(preview: Preview, garage: Garage) -> int:
    return sum(plan.garage == garage and not plan.imported for plan in preview.vehicles)


def _iso(day: date | None) -> str | None:
    return day.isoformat() if day else None


def heading(title: str) -> Sequence[str]:
    return "", title


def _amounts(records: "dict[Destination, int]") -> str:
    return ", ".join(f"{_DESTINATIONS[d]} {records[d]}" for d in Destination if records.get(d))


def record_numbers(numbers: list[int]) -> str:
    if not numbers:
        return ""
    first = ", ".join(map(str, numbers[:5]))
    more = f" and {len(numbers) - 5} more" if len(numbers) > 5 else ""
    return f" Record {first}{more}." if len(numbers) == 1 else f" Records {first}{more}."


def _counts(preview: Preview) -> list[tuple[str, int]]:
    order = list(TABLES)
    return sorted(
        preview.source.counts.items(),
        key=lambda item: order.index(item[0]) if item[0] in order else len(order),
    )


def printable(line: str) -> str:
    """Names come from the source, and a terminal would act on control characters in them."""
    return "".join(
        "�" if unicodedata.category(c) in ("Cc", "Cf") and c not in _JOINERS else c for c in line
    )
