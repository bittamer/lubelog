"""The final report before somebody leaves LubeLogger: what is the same, what differs and why, what
only the archive has, and what still speaks against it. Like the preview, it repeats no notes, no
titles and no amount of a single record unless a total cannot be explained without it.
"""

from collections import Counter
from collections.abc import Iterator
from dataclasses import dataclass, field
from decimal import Decimal
from pathlib import Path
from typing import Any

from .archive import FILES, Contents, Omission
from .details import CHOSEN, NOT_ENTERED, Conversion
from .preview import Finding
from .reconcile import Check, FilePlace, Kind, Reason, Reconciliation, Status, VehicleResult
from .report import FIELDS, TABLES, heading, joined, kind_of, record_numbers, work_as_json

FORMAT = 1

# What the conversions of an import mean, by the code of the preview's finding.
FINDINGS = {
    "adjusted_reading": Kind.RULE,
    "assumed_category": Kind.RULE,
    "assumed_powertrain": Kind.RULE,
    "itemized": Kind.RULE,
    "long_interval": Kind.RULE,
    "long_notes": Kind.RULE,
    "new_meter_target": Kind.RULE,
    "old_meter_target": Kind.RULE,
    "rounded": Kind.RULE,
    "rounded_quantity": Kind.RULE,
    "too_long": Kind.RULE,
    "too_long_tag": Kind.RULE,
    "unused_target": Kind.RULE,
    "default_levels": Kind.MISSING,
    "lost_target": Kind.MISSING,
    "meter_end": Kind.MISSING,
    "meter_gap": Kind.MISSING,
    "no_author": Kind.MISSING,
    "no_cost": Kind.MISSING,
    "no_date": Kind.MISSING,
    "no_location": Kind.MISSING,
    "no_name": Kind.MISSING,
    "no_quantity": Kind.MISSING,
    "no_reading": Kind.MISSING,
    "no_target": Kind.MISSING,
    "reading_falls": Kind.MISSING,
    "unclear_date": Kind.MISSING,
    "bad_reading": Kind.ARCHIVED,
    "below_zero": Kind.ARCHIVED,
    "engine_hours": Kind.ARCHIVED,
    "finished_plan": Kind.ARCHIVED,
    "no_vehicle": Kind.ARCHIVED,
    "too_much": Kind.ARCHIVED,
    "unsupported_rule": Kind.ARCHIVED,
    "unsupported_warning": Kind.ARCHIVED,
}
# About the options rather than the records. They come first, because they can spoil the rest.
DOUBTS = {"no_media", "not_midnight", "unknown_table"}

_SUBJECTS = {
    "spending": "Spending",
    "spending_in_stats": "Of that in Stats",
    "fuel": "Fuel",
    "energy": "Energy charged",
    "cumulative_distance": "Cumulative distance",
    "logged_distance": "Distance while logged",
    "odometer": "Odometer now",
    "fuel_economy": "Fuel economy",
    "charging_efficiency": "Efficiency",
}
_STATUSES = {
    Status.SAME: "same",
    Status.DIFFERS: "differs, see below",
    Status.CHANGED: "changed here since",
    Status.LOST: "LOST",
}
_PLACES = {
    FilePlace.ORIGINAL: "attached as they were",
    FilePlace.CONVERTED: "photos attached without their metadata, with the original in the archive",
    FilePlace.ARCHIVE: "in the archive alone",
    FilePlace.REMOVED: "removed here since",
    FilePlace.LINK: "web addresses, which hold no file",
    FilePlace.GONE: "missing in LubeLogger's own directory",
    FilePlace.LOST: "LOST",
}
_SCHEDULES = {
    "same": "as LubeLogger had them or as explained below",
    "changed": "changed or done here since",
    "removed": "deleted here since",
    "missing": "LOST",
    "different": "LOST",
}
_KINDS = {
    Kind.RULE: "Different on purpose",
    Kind.MISSING: "Missing in LubeLogger already",
    Kind.ARCHIVED: "Only in the archive",
    Kind.OWNER: "Changed here since the import",
}


@dataclass(frozen=True)
class Problem:
    """Something that speaks against switching."""

    code: str
    message: str
    vehicle: int | None = None


@dataclass
class Verdict:
    result: Reconciliation
    path: Path
    archive: Contents | None = None  # Once it was read back and matches the source.
    archive_error: str = ""
    existed: bool = False
    omissions: list[Omission] = field(default_factory=list)
    accepted_files: int = 0
    accepted_tables: frozenset[str] = frozenset()

    @property
    def lost_files(self) -> list[Omission]:
        return [omission for omission in self.omissions if omission.code == "file"]

    @property
    def problems(self) -> list[Problem]:
        found = []
        for vehicle, subject, loss in self.result.losses:
            about = f"{_SUBJECTS[subject]}: " if subject else ""
            found.append(
                Problem(
                    loss.code,
                    f"“{vehicle.plan.name}” (vehicle {vehicle.plan.id}): {about}{loss.message}"
                    f"{_keys(loss.records)}",
                    vehicle.plan.id,
                )
            )
        if self.archive_error:
            found.append(Problem("archive", self.archive_error))
        lost = len(self.lost_files)
        if lost > self.accepted_files:
            what = "file is" if lost == 1 else "files are"
            found.append(
                Problem(
                    "lost_files",
                    f"{lost} {what} not in the archive, as listed above. Put back "
                    "what you can find and import again. If nothing else is left to find, accept "
                    f"that with --accept-lost-files {lost}.",
                )
            )
        for omission in self.omissions:
            if omission.code == "unknown_table" and omission.table not in self.accepted_tables:
                found.append(
                    Problem(
                        "unknown_table",
                        f"The table {omission.table} is unknown, so the archive does not have it. "
                        f"Look at it, and accept that with --without-table {omission.table}.",
                    )
                )
        return found

    @property
    def ready(self) -> bool:
        return self.archive is not None and not self.problems


def findings(verdict: Verdict, kind: Kind) -> list[Finding]:
    """What an import had to decide by itself. One that nobody sorted yet is not kept quiet."""
    return [
        found
        for found in verdict.result.preview.findings
        if found.code not in DOUBTS and FINDINGS.get(found.code, Kind.RULE) is kind
    ]


def as_json(verdict: Verdict) -> dict[str, Any]:
    preview = verdict.result.preview
    return {
        "format": FORMAT,
        "ready": verdict.ready,
        "problems": [vars(problem) for problem in verdict.problems],
        "source": {
            "kind": preview.source.kind,
            "counts": dict(sorted(preview.source.counts.items())),
        },
        "vehicles": [_vehicle_as_json(verdict, found) for found in verdict.result.vehicles],
        "records_without_vehicle": dict(verdict.result.unassigned),
        "findings": {
            str(kind): [
                {
                    "code": found.code,
                    "table": found.table or None,
                    "message": found.message,
                    "records": found.records,
                }
                for found in findings(verdict, kind)
            ]
            for kind in (Kind.RULE, Kind.MISSING, Kind.ARCHIVED)
        },
        "doubts": [found.message for found in preview.findings if found.code in DOUBTS],
        "archive": {
            "file": verdict.path.name,
            "verified": verdict.archive is not None,
            "existed": verdict.existed,
            "records": {
                table: len(documents)
                for table, documents in (verdict.archive.records if verdict.archive else {}).items()
            },
            "files": len(_archived_files(verdict)),
            "left_out": [
                {
                    "code": omission.code,
                    "message": omission.message,
                    "table": omission.table or None,
                    "records": list(omission.records),
                    "location": omission.location or None,
                    "lost": omission.lost,
                }
                for omission in verdict.omissions
            ],
        },
    }


def _vehicle_as_json(verdict: Verdict, found: VehicleResult) -> dict[str, Any]:
    plan, unit = found.plan, verdict.result.preview.distance_unit
    return {
        "id": plan.id,
        "name": plan.name,
        "vehicle_id": str(found.vehicle.pk) if found.vehicle else None,
        "archived": plan.archived,
        "purchased_at": _plain(plan.fields["purchased_at"]),
        "sold_at": _plain(plan.fields["sold_at"]),
        "first_date": _plain(plan.first),
        "last_date": _plain(plan.last),
        "figures": [
            {
                "subject": check.subject,
                "lubelogger": _plain(check.before),
                "odometrix": _plain(check.here),
                "unit": check.unit,
                "status": check.status,
                "basis": check.basis
                and {
                    name: side and {"distance": _plain(side[0]), "quantity": _plain(side[1])}
                    for name, side in zip(("lubelogger", "odometrix"), check.basis, strict=True)
                },
                "reasons": [_reason_as_json(reason) for reason in check.reasons],
            }
            for check in found.checks
        ],
        "records": {table: vars(tally) for table, tally in found.tables.items()},
        "schedules": dict(found.schedules),
        "files": {str(place): found.files[place] for place in FilePlace if found.files[place]},
        "reminders": [
            work_as_json(work, unit) | {"stored_odometer": _plain(work.mileage)}
            for work in plan.works
        ],
        "changed_records": [{"table": table, "id": number} for table, number in found.changed],
        "changed_details": [
            {"field": detail.name, "imported": _plain(detail.before), "now": _plain(detail.here)}
            for detail in found.details
        ],
        "conversions": [vars(change) for change in plan.conversions],
        "losses": [_reason_as_json(reason) for reason in found.losses],
    }


def _reason_as_json(reason: Reason) -> dict[str, Any]:
    return {
        "code": reason.code,
        "kind": reason.kind,
        "message": reason.message,
        "records": [{"table": table, "id": number} for table, number in reason.records],
        "amount": _plain(reason.amount),
    }


def _plain(value: Any) -> str | bool | int | None:
    if value is None or isinstance(value, (bool, int)):
        return value
    return f"{value.normalize():f}" if isinstance(value, Decimal) else str(value)


def as_text(verdict: Verdict) -> str:
    return joined(_lines(verdict))


def _lines(verdict: Verdict) -> Iterator[str]:
    result = verdict.result
    preview = result.preview
    yield (
        f"Comparison with a LubeLogger installation on {kind_of(preview)}. "
        "Neither installation was changed."
    )
    doubts = [found for found in preview.findings if found.code in DOUBTS]
    if doubts:
        yield from heading("Check your options first")
        for found in doubts:
            yield _finding(found)

    yield from heading("Vehicles")
    here = sum(found.vehicle is not None for found in result.vehicles)
    yield f"  {len(result.vehicles)} in LubeLogger, {here} of them here."
    for vehicle in result.vehicles:
        yield from _vehicle(vehicle)

    for kind, title in _KINDS.items():
        yield from heading(title)
        yield from _explained(verdict, kind) or ["  Nothing."]

    yield from heading("Archive")
    yield from _archive(verdict)

    if verdict.problems:
        yield from heading("Settle first")
        for problem in verdict.problems:
            yield f"  {problem.message}"


def _vehicle(found: VehicleResult) -> Iterator[str]:
    plan = found.plan
    yield ""
    yield f"  {plan.id}. {plan.name}{', archived' if plan.archived else ''}"
    if found.vehicle is None:
        yield "     Not here."
        return
    bought, sold = plan.fields["purchased_at"], plan.fields["sold_at"]
    parts = [f"bought {bought}" if bought else "", f"sold {sold}" if sold else ""]
    if plan.first and plan.last:
        parts.append(f"records from {plan.first} to {plan.last}")
    if period := ", ".join(part for part in parts if part):
        yield f"     {period[0].upper()}{period[1:]}"
    if found.checks:
        yield f"     {'':<23}{'LubeLogger':>16}{'Odometrix':>16}"
    for check in found.checks:
        before, here = _pair(check)
        yield (
            f"     {_SUBJECTS[check.subject]:<23}{before:>16}{here:>16}  "
            f"{check.unit}: {_STATUSES[check.status]}"
        )
    counts = {
        name: ", ".join(
            f"{TABLES[table]} {getattr(tally, name)}"
            for table, tally in found.tables.items()
            if getattr(tally, name)
        )
        for name in ("here", "archive", "removed", "lost")
    }
    for name, title in (
        ("here", "Here"),
        ("archive", "In the archive alone"),
        ("removed", "Deleted here since"),
        ("lost", "LOST"),
    ):
        if counts[name]:
            yield f"     {title}: {counts[name]}"
    if found.schedules:
        parts = [f"{found.schedules[k]} {v}" for k, v in _SCHEDULES.items() if found.schedules[k]]
        yield f"     Due dates, distances and intervals: {', '.join(parts)}"
    if found.files:
        places = [f"{found.files[p]} {_PLACES[p]}" for p in FilePlace if found.files[p]]
        yield f"     Files: {', '.join(places)}"


def _pair(check: Check) -> tuple[str, str]:
    """Both numbers, with as many decimals as it takes to see that they are not the same."""
    average = check.basis is not None

    def shown(value: Decimal | None, places: int) -> str:
        if value is None:
            return "none"
        if not average:
            return f"{value.normalize():,f}"
        return f"{value:,.{places}f}"

    for places in range(2, 9):
        pair = shown(check.before, places), shown(check.here, places)
        if check.equal or pair[0] != pair[1]:
            break
    return pair


def _explained(verdict: Verdict, kind: Kind) -> list[str]:
    lines = []
    for found in verdict.result.vehicles:
        plan = found.plan
        # One reason can explain several figures.
        grouped: dict[tuple[str, tuple[Any, ...]], tuple[Reason, list[str]]] = {}
        for check in found.checks:
            for reason in check.reasons:
                if reason.kind is kind:
                    key = reason.code, tuple(reason.records)
                    amount = ""
                    if reason.amount:
                        amount = f" ({reason.amount.normalize():+,f} {check.unit})"
                    subjects = grouped.setdefault(key, (reason, []))[1]
                    subjects.append(f"{_SUBJECTS[check.subject]}{amount}")
        for reason, subjects in grouped.values():
            lines.append(
                f"  {plan.id}. {plan.name}, {', '.join(subjects)}: {reason.message}"
                f"{_keys(reason.records)}"
            )
        if kind is Kind.OWNER:
            if found.changed:
                keys = _keys(found.changed)
                lines.append(f"  {plan.id}. {plan.name}: Corrected or done here.{keys}")
            for detail in found.details:
                name = detail.name.replace("_", " ")
                private = detail.name.endswith("_price")
                values = "" if private else f" was {detail.before} and is {detail.here}"
                lines.append(
                    f"  {plan.id}. {plan.name}: Its {name}{values or ' is another one'}. Check "
                    "that somebody meant that."
                )
        for change in plan.conversions:
            if kind is _kind_of_change(change):
                before = f" “{change.before}”" if change.before else ""
                after = f"became {change.after}" if change.after else "stays empty"
                lines.append(
                    f"  {plan.id}. {plan.name}: {FIELDS[change.field]}{before} {after}. "
                    f"{change.reason}"
                )
    lines += [_finding(found) for found in findings(verdict, kind)]
    if kind is Kind.ARCHIVED:
        tables: Counter[str] = Counter(verdict.result.unassigned)
        for found in verdict.result.vehicles:
            tables.update({table: tally.archive for table, tally in found.tables.items()})
        whole = [f"{TABLES[table]} {count}" for table, count in tables.items() if count]
        if definitions := verdict.result.preview.source.counts.get("extrafields"):
            whole.append(f"{TABLES['extrafields']} {definitions}")
        if whole:
            lines.insert(0, f"  Records: {', '.join(whole)}.")
        for unsupported in verdict.result.preview.unsupported:
            lines.append(
                f"  {TABLES[unsupported.table]}, {unsupported.name}: {unsupported.rule.reason}"
                f"{record_numbers(unsupported.records)}"
            )
    return lines


def _kind_of_change(change: Conversion) -> Kind:
    if change.after is not None or change.reason == CHOSEN:
        return Kind.RULE
    # Otherwise it is a value that the app cannot store.
    return Kind.MISSING if change.reason == NOT_ENTERED else Kind.ARCHIVED


def _archive(verdict: Verdict) -> Iterator[str]:
    if verdict.archive is None:
        yield f"  {verdict.path} is not usable. {verdict.archive_error}"
    else:
        records = sum(map(len, verdict.archive.records.values()))
        done = (
            "was there already and still matches"
            if verdict.existed
            else "was read back and matches"
        )
        yield f"  {verdict.path} {done} the source."
        yield f"  It holds {records} records and {len(_archived_files(verdict))} files."
    lost = [omission for omission in verdict.omissions if omission.lost]
    meant = [omission for omission in verdict.omissions if not omission.lost]
    for title, omissions in (("Left out on purpose", meant), ("Not in the archive", lost)):
        if omissions:
            yield f"  {title}:"
        for omission in omissions:
            table = f"{TABLES.get(omission.table, omission.table)}: " if omission.table else ""
            place = f" {omission.location}" if omission.location else ""
            numbers = record_numbers(list(omission.records))
            message = omission.message.removesuffix(".")
            yield f"    {table}{message}{f', {place.strip()}' if place else ''}.{numbers}"


def _archived_files(verdict: Verdict) -> list[str]:
    contents = verdict.archive.manifest["contents"] if verdict.archive else {}
    return [name for name in contents if name.startswith(FILES)]


def _finding(found: Finding) -> str:
    where = f"{TABLES.get(found.table, found.table)}: " if found.table else ""
    return f"  {where}{found.message}{record_numbers(found.records)}"


def _keys(keys: list[tuple[str, int]]) -> str:
    """The records of a reason, by table."""
    grouped: dict[str, list[int]] = {}
    for table, number in keys:
        grouped.setdefault(table, []).append(number)
    return "".join(
        f" {TABLES[table]}:{record_numbers(sorted(numbers))}" for table, numbers in grouped.items()
    )
