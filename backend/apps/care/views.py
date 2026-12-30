from typing import Any, cast
from uuid import UUID

from drf_spectacular.utils import extend_schema
from rest_framework import status
from rest_framework.exceptions import NotFound
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.models import User
from apps.garages.models import Garage
from apps.records.corrections import ExpectedVersionSerializer
from apps.records.services import require_writer
from config.errors import ApiErrorSerializer

from . import services
from .serializers import (
    NewReminderSerializer,
    PauseSerializer,
    ReminderDetailsSerializer,
    ReminderListSerializer,
    ReminderSerializer,
    SnoozeSerializer,
)

CHANGE = (
    " Send the version you saw. A newer one gets 409 with stale_reminder, an archived vehicle 409 "
    "with vehicle_archived. Viewers cannot change reminders."
)


def _errors(*codes: int) -> dict[int, Any]:
    return dict.fromkeys(codes, ApiErrorSerializer)


def _actor(request: Request) -> User:
    return cast(User, request.user)


def _garage(request: Request, garage_id: UUID, *, write: bool = False) -> Garage:
    # Someone else's garage gets the same answer as one that does not exist.
    garage = Garage.objects.visible_to(_actor(request)).filter(pk=garage_id).first()
    if garage is None:
        raise NotFound
    if write:
        require_writer(garage.pk, _actor(request))
    return garage


def _version(request: Request) -> int:
    expected = ExpectedVersionSerializer(data=request.query_params)
    expected.is_valid(raise_exception=True)
    version: int = expected.validated_data["version"]
    return version


class ReminderListView(APIView):
    """What one garage has to do."""

    @extend_schema(
        operation_id="list_reminders",
        tags=["care"],
        description="Every reminder and planned work that is not done yet. Those of archived "
        "vehicles are left out and return when the vehicle is restored.",
        responses={200: ReminderListSerializer, **_errors(401, 404)},
    )
    def get(self, request: Request, garage_id: UUID) -> Response:
        reminders = (
            _garage(request, garage_id)
            .reminders.filter(completed_at=None, vehicle__archived_at=None)
            .select_related("schedule")
        )
        return Response(ReminderListSerializer({"reminders": reminders}).data)

    @extend_schema(
        operation_id="create_reminder",
        tags=["care"],
        description="Add a reminder due on a date, at an odometer reading or at whichever comes "
        "first. With neither it is planned work. With repeat it is the next occurrence of a "
        "schedule, due as given or counted from last_done. Repeating a request returns the same "
        "reminder with 200 instead of 201. Viewers cannot add reminders.",
        request=NewReminderSerializer,
        responses={
            200: ReminderSerializer,
            201: ReminderSerializer,
            **_errors(400, 401, 403, 404, 409),
        },
    )
    def post(self, request: Request, garage_id: UUID) -> Response:
        garage = _garage(request, garage_id, write=True)
        data = NewReminderSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        reminder, created = services.create_reminder(
            garage, actor=_actor(request), **data.validated_data
        )
        return Response(
            ReminderSerializer(reminder).data,
            status=status.HTTP_201_CREATED if created else status.HTTP_200_OK,
        )


class ReminderView(APIView):
    @extend_schema(
        operation_id="replace_reminder",
        tags=["care"],
        description="Replace everything an owner writes. A different date or distance also ends "
        "a snooze. Changing how it repeats leaves the next date and distance as sent, and leaving "
        "repeat out makes it happen once." + CHANGE,
        parameters=[ExpectedVersionSerializer],
        request=ReminderDetailsSerializer,
        responses={200: ReminderSerializer, **_errors(400, 401, 403, 404, 409)},
    )
    def put(self, request: Request, garage_id: UUID, reminder_id: UUID) -> Response:
        garage = _garage(request, garage_id, write=True)
        version = _version(request)
        data = ReminderDetailsSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        reminder = services.replace_reminder(
            garage, reminder_id, version, actor=_actor(request), **data.validated_data
        )
        return Response(ReminderSerializer(reminder).data)

    @extend_schema(
        operation_id="delete_reminder",
        tags=["care"],
        description="Remove a reminder for good." + CHANGE,
        parameters=[ExpectedVersionSerializer],
        responses={204: None, **_errors(400, 401, 403, 404, 409)},
    )
    def delete(self, request: Request, garage_id: UUID, reminder_id: UUID) -> Response:
        garage = _garage(request, garage_id, write=True)
        services.delete_reminder(garage, reminder_id, _version(request), actor=_actor(request))
        return Response(status=status.HTTP_204_NO_CONTENT)


class SnoozeView(APIView):
    @extend_schema(
        operation_id="snooze_reminder",
        tags=["care"],
        description="Pause alerts until a day, or end the pause. The due date and distance stay "
        "as they are. Planned work has nothing to snooze." + CHANGE,
        parameters=[ExpectedVersionSerializer],
        request=SnoozeSerializer,
        responses={200: ReminderSerializer, **_errors(400, 401, 403, 404, 409)},
    )
    def post(self, request: Request, garage_id: UUID, reminder_id: UUID) -> Response:
        garage = _garage(request, garage_id, write=True)
        version = _version(request)
        data = SnoozeSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        reminder = services.snooze_reminder(
            garage, reminder_id, version, actor=_actor(request), **data.validated_data
        )
        return Response(ReminderSerializer(reminder).data)


class PauseView(APIView):
    @extend_schema(
        operation_id="pause_reminder",
        tags=["care"],
        description="Stop a schedule from warning anybody, or resume it. The next date and "
        "distance stay as they are, even if they pass meanwhile. Only repeating work can "
        "pause." + CHANGE,
        parameters=[ExpectedVersionSerializer],
        request=PauseSerializer,
        responses={200: ReminderSerializer, **_errors(400, 401, 403, 404, 409)},
    )
    def post(self, request: Request, garage_id: UUID, reminder_id: UUID) -> Response:
        garage = _garage(request, garage_id, write=True)
        version = _version(request)
        data = PauseSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        reminder = services.pause_reminder(
            garage, reminder_id, version, actor=_actor(request), **data.validated_data
        )
        return Response(ReminderSerializer(reminder).data)


class CompleteView(APIView):
    @extend_schema(
        operation_id="complete_reminder",
        tags=["care"],
        description="Mark a reminder done. No record is created, so history and spending stay "
        "unchanged. Repeating work gets 400, because it needs its next date or distance. Sending "
        "this again returns the same answer." + CHANGE,
        parameters=[ExpectedVersionSerializer],
        request=None,
        responses={200: ReminderSerializer, **_errors(400, 401, 403, 404, 409)},
    )
    def post(self, request: Request, garage_id: UUID, reminder_id: UUID) -> Response:
        garage = _garage(request, garage_id, write=True)
        reminder = services.complete_reminder(
            garage, reminder_id, _version(request), actor=_actor(request)
        )
        return Response(ReminderSerializer(reminder).data)
