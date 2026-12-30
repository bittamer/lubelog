"""Show a preview to people and to scripts. Neither form holds notes, amounts of single records or
anything from an account besides its name.
"""

import unicodedata
from collections.abc import Iterator, Sequence
from typing import Any

from .media import FileState
from .preview import Preview, VehiclePlan
from .rules import Destination, Outcome

FORMAT = 1
_JOINERS = "\u200c\u200d"  # Some scripts and emoji need them.
_SHOWN = 20  # Files listed for people. The JSON has them all.

_TABLES = {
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
_OUTCOMES = {Outcome.ARCHIVED: "archive", Outcome.LEFT_OUT: "left out"}
_STATES = {
    FileState.MISSING: "is missing",
    FileState.UNSUPPORTED: "is not a PDF, JPEG, PNG or WebP. It is archived",
    FileState.TOO_LARGE: "is over the upload limit",
    FileState.UNREADABLE: "cannot be read. Check its permissions",
    FileState.OUTSIDE: "points outside the media directory",
    FileState.LINK: "is a web address. Nothing is downloaded",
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
                "vehicles_added": sum(plan.garage == garage for plan in preview.vehicles),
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
                "source_records": dict(plan.source),
                "records": dict(plan.records),
                "spending": f"{plan.spending.normalize():f}",
                "first_date": plan.first.isoformat() if plan.first else None,
                "last_date": plan.last.isoformat() if plan.last else None,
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


def as_text(preview: Preview) -> str:
    return "\n".join(_printable(line) for line in _lines(preview)) + "\n"


def _lines(preview: Preview) -> Iterator[str]:
    kind = "LiteDB" if preview.source.kind == "litedb" else "PostgreSQL"
    yield f"Preview of a LubeLogger installation on {kind}. Nothing was imported or changed."

    yield from _heading("People")
    for person in preview.people:
        owner = f"“{person.account.username}”" if person.account else "nobody yet"
        yield f"  “{person.person.username}” is {owner}"
    if not preview.people:
        yield "  The source has no accounts."

    yield from _heading("Garages")
    for garage, now in preview.garages.items():
        added = sum(plan.garage == garage for plan in preview.vehicles)
        owner = next(
            p.account.username for p in preview.vehicles if p.garage == garage and p.account
        )
        yield (
            f"  “{garage.name}” of “{owner}”: {now} vehicles now, {now + added} afterwards. "
            f"Amounts become {garage.currency}."
        )
    if not preview.garages:
        yield "  None chosen yet."

    yield from _heading("Vehicles")
    for plan in preview.vehicles:
        yield from _vehicle(plan)
    if preview.unassigned:
        yield f"  Without a vehicle: {_amounts(preview.unassigned)}"

    yield from _heading("Records in the source")
    for table, count in _counts(preview):
        if count and table in _TABLES:
            yield f"  {_TABLES[table]:<26}{count:>7}"

    yield from _heading("Fields without a counterpart")
    for found in preview.unsupported:
        where = f"{_TABLES[found.table]}, {found.name}"
        yield (
            f"  {where} ({len(found.records)}, {_OUTCOMES[found.rule.outcome]}): "
            f"{found.rule.reason}"
        )
    if not preview.unsupported:
        yield "  None."

    yield from _heading("Files")
    total = sum(preview.files.values())
    yield f"  {preview.files[FileState.READY]} of {total} attachments can be carried over."
    for problem in preview.file_problems[:_SHOWN]:
        place = f" at {problem.location}" if problem.location else ""
        yield (
            f"  {_TABLES[problem.table]} {problem.record}: “{problem.name}”{place} "
            f"{_STATES[problem.state]}."
        )
    if (more := len(preview.file_problems) - _SHOWN) > 0:
        yield f"  And {more} more. Use --json to see them all."
    if preview.unreferenced_files:
        yield f"  Files that belong to no record: {preview.unreferenced_files}."

    yield from _heading("Check before an import")
    yield "  The source names no currency and no unit of distance or fuel."
    yield "  The source does not tell cars from motorcycles."
    for finding in preview.findings:
        where = f"{_TABLES.get(finding.table, finding.table)}: " if finding.table else ""
        yield f"  {where}{finding.message}{_records(finding.records)}"

    yield from _heading("Left behind")
    for name, count in preview.excluded.items():
        yield f"  {_EXCLUDED[name]}: {count}"

    if preview.problems:
        yield from _heading("Decide first")
        for undecided in preview.problems:
            yield f"  {undecided.message}"


def _vehicle(plan: VehiclePlan) -> Iterator[str]:
    archived = ", archived" if plan.archived else ""
    owner = f"“{plan.account.username}”" if plan.account else "not decided"
    yield f"  {plan.id}. {plan.name}{archived}. Owner: {owner}"
    yield f"     {_amounts(plan.records) or 'no records'}"
    if plan.first and plan.last:
        yield f"     {plan.first} to {plan.last}, {plan.spending.normalize():,f} spent"
    if plan.losing:
        names = ", ".join(f"“{name}”" for name in plan.losing)
        yield f"     Can open it now and is not mapped to its owner: {names}"


def _heading(title: str) -> Sequence[str]:
    return "", title


def _amounts(records: "dict[Destination, int]") -> str:
    return ", ".join(f"{_DESTINATIONS[d]} {records[d]}" for d in Destination if records.get(d))


def _records(numbers: list[int]) -> str:
    if not numbers:
        return ""
    first = ", ".join(map(str, numbers[:5]))
    more = f" and {len(numbers) - 5} more" if len(numbers) > 5 else ""
    return f" Record {first}{more}." if len(numbers) == 1 else f" Records {first}{more}."


def _counts(preview: Preview) -> list[tuple[str, int]]:
    order = list(_TABLES)
    return sorted(
        preview.source.counts.items(),
        key=lambda item: order.index(item[0]) if item[0] in order else len(order),
    )


def _printable(line: str) -> str:
    """Names come from the source, and a terminal would act on control characters in them."""
    return "".join(
        "�" if unicodedata.category(c) in ("Cc", "Cf") and c not in _JOINERS else c for c in line
    )
