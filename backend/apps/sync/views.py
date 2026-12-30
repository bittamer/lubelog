from typing import Any, cast
from uuid import UUID

from drf_spectacular.utils import extend_schema
from rest_framework import serializers
from rest_framework.exceptions import APIException, NotFound
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.models import User
from apps.attachments.serializers import AttachmentListSerializer
from apps.garages.models import Garage
from apps.records.serializers import RecordSerializer
from config.errors import ApiErrorSerializer

from .models import Change

START = UUID(int=0)


class CursorExpired(APIException):
    status_code = 410
    default_code = "cursor_expired"
    default_detail = "Start again without a cursor."


class ChangeFilterSerializer(serializers.Serializer[Any]):
    cursor = serializers.UUIDField(required=False, help_text="Last page committed on this device.")
    limit = serializers.IntegerField(min_value=1, max_value=200, default=100)


class ChangePageSerializer(serializers.Serializer[Any]):
    garage_id = serializers.UUIDField()
    cursor = serializers.UUIDField()
    more = serializers.BooleanField()
    vehicles_changed = serializers.BooleanField()
    reminders_changed = serializers.BooleanField(
        help_text="Fetch the reminders again. Also true after a vehicle change, because archiving "
        "one hides its reminders."
    )
    records = RecordSerializer(many=True)
    removed_records = serializers.ListField(child=serializers.UUIDField())
    files = AttachmentListSerializer()


class ChangesView(APIView):
    @extend_schema(
        operation_id="list_changes",
        tags=["records"],
        description="Read the next ordered page of garage changes. Keys resolve to current "
        "active records, attachment metadata or deleted client IDs. Refresh profiles when "
        "vehicles_changed and reminders when reminders_changed. Commit the whole page before "
        "sending its cursor. On 410 replay from the beginning, preserving pending work.",
        parameters=[ChangeFilterSerializer],
        responses={
            200: ChangePageSerializer,
            **dict.fromkeys((400, 401, 404, 410), ApiErrorSerializer),
        },
    )
    def get(self, request: Request, garage_id: UUID) -> Response:
        garage = Garage.objects.visible_to(cast(User, request.user)).filter(pk=garage_id).first()
        if garage is None:
            raise NotFound
        query = ChangeFilterSerializer(data=request.query_params)
        query.is_valid(raise_exception=True)
        return Response(ChangePageSerializer(page(garage, **query.validated_data)).data)


def page(garage: Garage, limit: int, cursor: UUID = START) -> dict[str, Any]:
    changes = Change.objects.filter(garage=garage)
    if cursor != START:
        previous = changes.filter(cursor=cursor).first()
        if previous is None:
            raise CursorExpired
        changes = changes.filter(id__gt=previous.id)
    rows = list(changes.order_by("id")[: limit + 1])
    batch = rows[:limit]
    # Resolve repeated edits once per page. A more recent commit can already be visible,
    # but it has its own position and will be delivered again.
    keys = dict.fromkeys(row.target for row in batch if row.kind == "record")
    files = dict.fromkeys(row.target for row in batch if row.kind == "attachment")
    records = {
        record.client_id: record
        for record in garage.records.filter(client_id__in=keys, deleted_at=None)
        .select_related("reading", "vehicle", "maintenance", "fuel", "charging", "expense", "note")
        .prefetch_related("maintenance__items", "completions__reminder")
    }
    attachments = {
        file.client_id: file
        for file in garage.attachments.present()
        .filter(client_id__in=files)
        .select_related("record")
    }
    return {
        "garage_id": garage.pk,
        "cursor": batch[-1].cursor if batch else cursor,
        "more": len(rows) > limit,
        "vehicles_changed": any(row.kind == "vehicle" for row in batch),
        "reminders_changed": any(row.kind in ("reminder", "vehicle") for row in batch),
        "records": [
            records[k] for k in keys if k in records and not records[k].vehicle.is_archived
        ],
        "removed_records": [k for k in keys if k not in records],
        "files": {
            "attachments": [attachments[k] for k in files if k in attachments],
            "removed": [k for k in files if k not in attachments],
        },
    }
