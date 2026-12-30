"""Create the vehicles of a legacy installation in their owners' garages, all of them or none.

Nothing is written while the preview still asks something. Records, files and reminders are not
part of this. See docs/adr/0044-import-vehicles-once.md.
"""

from dataclasses import dataclass, field
from typing import Any

from django.db import connection, transaction

from apps.vehicles.models import Vehicle
from apps.vehicles.services import create_vehicle, set_archived

from .media import Media
from .models import ImportedVehicle, fingerprint
from .preview import Choices, Preview, VehiclePlan, build, inspect
from .sources import Source

_LOCK = 0x4F44584C  # One import at a time. The number only has to differ from other locks.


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


def run(source: Source, media: Media, choices: Choices) -> Import:
    # PostgreSQL refuses every write during this one. It also looks at the files, which can take a
    # while and should hold up nobody.
    _require_ready(build(source, media, choices))
    with transaction.atomic():
        with connection.cursor() as cursor:
            cursor.execute("SELECT pg_advisory_xact_lock(%s)", [_LOCK])
        # Another import or a changed currency may have come first.
        result = Import(inspect(source, media, choices, lock=True))
        _require_ready(result.preview)
        documents = {document["Id"]: document for document in source.documents["vehicles"]}
        for plan in result.preview.vehicles:
            if plan.imported is None:
                result.added[plan.id] = _add(plan, documents[plan.id], choices.installation)
        for plan in result.preview.vehicles:
            if plan.id in result.added:
                _verify(plan, result.added[plan.id], choices.installation)
    return result


def _require_ready(preview: Preview) -> None:
    if not preview.ready:
        raise Unresolved(preview)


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


def _verify(plan: VehiclePlan, vehicle: Vehicle, installation: str) -> None:
    """Compare what PostgreSQL holds now with the plan, before anybody else can see it."""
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
