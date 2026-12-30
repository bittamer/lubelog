from typing import Any, cast
from uuid import UUID

from django.db import transaction
from drf_spectacular.utils import extend_schema
from rest_framework import status
from rest_framework.exceptions import NotFound
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.models import User
from apps.garages.models import Garage
from config.errors import ApiErrorSerializer

from . import services
from .charging import NewChargingSerializer, create_charging
from .corrections import CorrectionSerializer, ExpectedVersionSerializer, change_record
from .distance import vehicle_distance
from .expenses import NewExpenseSerializer, create_expense
from .maintenance import NewMaintenanceSerializer, create_maintenance
from .serializers import (
    HistorySummarySerializer,
    NewFuelSerializer,
    NewNoteSerializer,
    NewReadingSerializer,
    RecordFilterSerializer,
    RecordListSerializer,
    RecordSerializer,
    SummaryFilterSerializer,
    VehicleDistanceSerializer,
)


def _errors(*codes: int) -> dict[int, Any]:
    return dict.fromkeys(codes, ApiErrorSerializer)


def _garage(request: Request, garage_id: UUID) -> Garage:
    # Someone else's garage gets the same answer as one that does not exist.
    user = cast(User, request.user)
    garage = Garage.objects.visible_to(user).filter(pk=garage_id).first()
    if garage is None:
        raise NotFound
    return garage


class RecordListView(APIView):
    """The timeline of one garage."""

    @extend_schema(
        operation_id="list_records",
        tags=["records"],
        description="Every record in the garage, archived vehicles included unless active_only is "
        "true.",
        parameters=[RecordFilterSerializer],
        responses={200: RecordListSerializer, **_errors(400, 401, 404)},
    )
    def get(self, request: Request, garage_id: UUID) -> Response:
        records = _garage(request, garage_id).records.filter(deleted_at=None)
        wanted = RecordFilterSerializer(data=request.query_params)
        wanted.is_valid(raise_exception=True)
        filters = wanted.validated_data
        if filters.pop("active_only"):
            records = records.filter(vehicle__archived_at=None)
        records = (
            records.filter(**filters)
            .select_related("reading", "maintenance", "fuel", "charging", "expense", "note")
            .prefetch_related("maintenance__items", "completions__reminder")
        )
        newest_first = records.order_by("-occurred_at", "-id")
        return Response(RecordListSerializer({"records": newest_first}).data)


class HistorySummaryView(APIView):
    """What the timeline holds, without the records."""

    @extend_schema(
        operation_id="summarize_history",
        tags=["records"],
        description="How many records each vehicle has in each month, archived vehicles included. "
        "A device compares this with what it holds and marks the months it has only partly.",
        parameters=[SummaryFilterSerializer],
        responses={200: HistorySummarySerializer, **_errors(400, 401, 404)},
    )
    def get(self, request: Request, garage_id: UUID) -> Response:
        garage = _garage(request, garage_id)
        wanted = SummaryFilterSerializer(data=request.query_params)
        wanted.is_valid(raise_exception=True)
        summary = services.summarize(garage, **wanted.validated_data)
        return Response(HistorySummarySerializer(summary).data)


class ReadingListView(APIView):
    """Odometer readings recorded on their own."""

    @extend_schema(
        operation_id="create_reading",
        tags=["records"],
        description="Add an odometer reading. Repeating a request returns the same record with "
        "200 instead of 201. A reading that contradicts others is saved and flagged in the "
        "vehicle's distance. A client_id that already belongs to different content gets 409 with "
        "the code conflict, and an archived vehicle 409 with vehicle_archived. Viewers cannot "
        "add records.",
        request=NewReadingSerializer,
        responses={
            200: RecordSerializer,
            201: RecordSerializer,
            **_errors(400, 401, 403, 404, 409),
        },
    )
    def post(self, request: Request, garage_id: UUID) -> Response:
        garage = _garage(request, garage_id)
        actor = cast(User, request.user)
        services.require_writer(garage.pk, actor)
        data = NewReadingSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        record, created = services.create_reading(garage, actor=actor, **data.validated_data)
        return Response(
            RecordSerializer(record).data,
            status=status.HTTP_201_CREATED if created else status.HTTP_200_OK,
        )


class DistanceView(APIView):
    """What one vehicle covered, whichever odometer it had."""

    @extend_schema(
        operation_id="get_vehicle_distance",
        tags=["records"],
        description="Vehicle distance rebuilt from every reading, with the readings that keep it "
        "from being complete. Devices compute the same by themselves, offline too.",
        responses={200: VehicleDistanceSerializer, **_errors(401, 404)},
    )
    def get(self, request: Request, garage_id: UUID, vehicle_id: UUID) -> Response:
        vehicle = _garage(request, garage_id).vehicles.filter(pk=vehicle_id).first()
        if vehicle is None:
            raise NotFound
        return Response(VehicleDistanceSerializer(vehicle_distance(vehicle)).data)


class MaintenanceListView(APIView):
    @extend_schema(
        operation_id="create_maintenance",
        tags=["records"],
        description="One visit. Only total_amount contributes to spending. "
        "Retrying the same client_id returns 200. "
        "Different content or an archived vehicle gets 409. With completes it also closes "
        "reminders and moves their schedules on, in one transaction. A reminder that is already "
        "done leaves the visit valid, and the answer says so.",
        request=NewMaintenanceSerializer,
        responses={
            200: RecordSerializer,
            201: RecordSerializer,
            **_errors(400, 401, 403, 404, 409),
        },
    )
    def post(self, request: Request, garage_id: UUID) -> Response:
        garage = _garage(request, garage_id)
        actor = cast(User, request.user)
        services.require_writer(garage.pk, actor)
        data = NewMaintenanceSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        record, created = create_maintenance(garage, actor=actor, **data.validated_data)
        return Response(RecordSerializer(record).data, status=201 if created else 200)


class ExpenseListView(APIView):
    @extend_schema(
        operation_id="create_expense",
        tags=["records"],
        description="Record a payment in garage currency. Exact retries return 200. "
        "Changed content, an archived vehicle or a currency mismatch return 409. With completes "
        "it also closes reminders and moves their schedules on, in one transaction.",
        request=NewExpenseSerializer,
        responses={
            200: RecordSerializer,
            201: RecordSerializer,
            **_errors(400, 401, 403, 404, 409),
        },
    )
    def post(self, request: Request, garage_id: UUID) -> Response:
        garage = _garage(request, garage_id)
        actor = cast(User, request.user)
        services.require_writer(garage.pk, actor)
        data = NewExpenseSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        record, created = create_expense(garage, actor=actor, **data.validated_data)
        return Response(RecordSerializer(record).data, status=201 if created else 200)


class NoteListView(APIView):
    @extend_schema(
        operation_id="create_note",
        tags=["records"],
        description="Save an observation with optional mileage, tags and a related "
        "record on the same vehicle. Exact retries return 200.",
        request=NewNoteSerializer,
        responses={
            200: RecordSerializer,
            201: RecordSerializer,
            **_errors(400, 401, 403, 404, 409),
        },
    )
    def post(self, request: Request, garage_id: UUID) -> Response:
        garage = _garage(request, garage_id)
        actor = cast(User, request.user)
        services.require_writer(garage.pk, actor)
        data = NewNoteSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        record, created = services.create_note(garage, actor=actor, **data.validated_data)
        return Response(RecordSerializer(record).data, status=201 if created else 200)


class FuelListView(APIView):
    """A fill-up with an optional reading."""

    @extend_schema(
        operation_id="create_fuel",
        tags=["records"],
        description="Add a fill-up. Repeating a request returns the same record with "
        "200 instead of 201. A reading that contradicts others is saved and flagged in the "
        "vehicle's distance. A client_id that already belongs to different content gets 409 with "
        "the code conflict, and an archived vehicle 409 with vehicle_archived. Viewers cannot "
        "add records.",
        request=NewFuelSerializer,
        responses={
            200: RecordSerializer,
            201: RecordSerializer,
            **_errors(400, 401, 403, 404, 409),
        },
    )
    def post(self, request: Request, garage_id: UUID) -> Response:
        garage = _garage(request, garage_id)
        actor = cast(User, request.user)
        services.require_writer(garage.pk, actor)
        data = NewFuelSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        record, created = services.create_fuel(garage, actor=actor, **data.validated_data)
        return Response(
            RecordSerializer(record).data,
            status=status.HTTP_201_CREATED if created else status.HTTP_200_OK,
        )


class ChargingListView(APIView):
    @extend_schema(
        operation_id="create_charging",
        tags=["records"],
        description="Save one plug-in session with kWh or total cost (zero means free). "
        "A tariff and energy calculate an omitted total to three decimal places. "
        "Include garage currency for any known or calculated cost. "
        "Retrying the same client_id returns the saved record.",
        request=NewChargingSerializer,
        responses={
            200: RecordSerializer,
            201: RecordSerializer,
            **_errors(400, 401, 403, 404, 409),
        },
    )
    def post(self, request: Request, garage_id: UUID) -> Response:
        garage = _garage(request, garage_id)
        actor = cast(User, request.user)
        services.require_writer(garage.pk, actor)
        data = NewChargingSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        record, created = create_charging(garage, actor=actor, **data.validated_data)
        return Response(RecordSerializer(record).data, status=201 if created else 200)


class RecordView(APIView):
    @extend_schema(
        operation_id="replace_record",
        tags=["records"],
        description="Supply one complete creation payload under its original type. "
        "A stale version returns 409. The next occurrence of a schedule that this record "
        "completed follows a changed date or reading, unless its owner has moved it since.",
        parameters=[ExpectedVersionSerializer],
        request=CorrectionSerializer,
        responses={200: RecordSerializer, **_errors(400, 401, 403, 404, 409)},
    )
    @transaction.atomic
    def put(self, request: Request, garage_id: UUID, record_id: UUID) -> Response:
        garage = _garage(request, garage_id)
        services.require_writer(garage.pk, cast(User, request.user))
        version = ExpectedVersionSerializer(data=request.query_params)
        version.is_valid(raise_exception=True)
        data = CorrectionSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        record = change_record(
            garage,
            cast(User, request.user),
            record_id,
            version.validated_data["version"],
            data.validated_data,
        )
        return Response(RecordSerializer(record).data)

    @extend_schema(
        operation_id="delete_record",
        tags=["records"],
        parameters=[ExpectedVersionSerializer],
        description=(
            "Remove this version and its files. A stale version returns 409. "
            "A reminder it completed opens again unless its schedule has changed since. "
            "Repeating the same removal as a writer returns 204."
        ),
        responses={204: None, **_errors(400, 401, 403, 404, 409)},
    )
    def delete(self, request: Request, garage_id: UUID, record_id: UUID) -> Response:
        garage = _garage(request, garage_id)
        services.require_writer(garage.pk, cast(User, request.user))
        version = ExpectedVersionSerializer(data=request.query_params)
        version.is_valid(raise_exception=True)
        change_record(
            garage, cast(User, request.user), record_id, version.validated_data["version"], None
        )
        return Response(status=204)
