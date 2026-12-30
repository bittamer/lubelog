from typing import cast

from drf_spectacular.utils import extend_schema
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.models import User
from config.errors import ApiErrorSerializer

from . import services
from .serializers import NotificationChangeSerializer, NotificationPreferencesSerializer


def _answer(user: User) -> Response:
    return Response(NotificationPreferencesSerializer(services.described(user)).data)


class PreferencesView(APIView):
    """What the signed-in account wants to hear about. Nobody else's can be asked for."""

    @extend_schema(
        operation_id="get_notification_preferences",
        tags=["notifications"],
        responses={200: NotificationPreferencesSerializer, 401: ApiErrorSerializer},
    )
    def get(self, request: Request) -> Response:
        return _answer(cast(User, request.user))

    @extend_schema(
        operation_id="update_notification_preferences",
        tags=["notifications"],
        description="Change what is sent and keep the rest. Turning ntfy on makes a private topic, "
        "or gets 409 with ntfy_unavailable where the installation has no ntfy. Messages use the "
        "language and time zone sent last.",
        request=NotificationChangeSerializer,
        responses={
            200: NotificationPreferencesSerializer,
            400: ApiErrorSerializer,
            401: ApiErrorSerializer,
            403: ApiErrorSerializer,
            409: ApiErrorSerializer,
        },
    )
    def patch(self, request: Request) -> Response:
        user = cast(User, request.user)
        data = NotificationChangeSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        services.change(user, data.validated_data)
        return _answer(user)


class TopicView(APIView):
    @extend_schema(
        operation_id="replace_ntfy_topic",
        tags=["notifications"],
        description="Make a new private topic. Messages stop going to the old one.",
        request=None,
        responses={
            200: NotificationPreferencesSerializer,
            400: ApiErrorSerializer,
            401: ApiErrorSerializer,
            403: ApiErrorSerializer,
        },
    )
    def post(self, request: Request) -> Response:
        user = cast(User, request.user)
        services.replace_topic(user)
        return _answer(user)
