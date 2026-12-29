from django.db import DatabaseError
from drf_spectacular.utils import extend_schema
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.permissions import IsAdministrator
from config.errors import ApiErrorSerializer
from config.health import HealthSerializer, HealthStatus

from . import configuration, installation, worker
from .models import DefaultLanguage
from .serializers import ConfigurationSerializer, InstallationSerializer, ReadinessSerializer


class LiveView(APIView):
    """The web process answers. Says nothing about PostgreSQL or the worker."""

    authentication_classes = ()
    permission_classes = (AllowAny,)

    @extend_schema(
        operation_id="get_liveness", tags=["system"], auth=[], responses={200: HealthSerializer}
    )
    def get(self, request: Request) -> Response:
        return Response({"status": HealthStatus.OK})


class ReadyView(APIView):
    """The whole installation works: web, PostgreSQL and a worker with a recent heartbeat."""

    authentication_classes = ()
    permission_classes = (AllowAny,)

    @extend_schema(
        operation_id="get_readiness",
        tags=["system"],
        auth=[],
        responses={200: ReadinessSerializer, 503: ReadinessSerializer},
    )
    def get(self, request: Request) -> Response:
        try:
            worker_status = worker.status_at(worker.last_seen())
        except DatabaseError:
            down = HealthStatus.UNAVAILABLE
            return Response(
                {"status": down, "database": down, "worker": worker.WorkerStatus.UNKNOWN},
                status=503,
            )
        ready = worker_status is worker.WorkerStatus.OK
        return Response(
            {
                "status": HealthStatus.OK if ready else HealthStatus.UNAVAILABLE,
                "database": HealthStatus.OK,
                "worker": worker_status,
            },
            status=200 if ready else 503,
        )


class InstallationView(APIView):
    """What administrators decided for every client. The sign-in screen needs it too, so anybody
    may ask."""

    authentication_classes = ()
    permission_classes = (AllowAny,)

    @extend_schema(
        operation_id="get_installation",
        tags=["system"],
        auth=[],
        responses={200: InstallationSerializer},
    )
    def get(self, request: Request) -> Response:
        chosen = installation.current()
        language = chosen.default_language
        return Response(
            {
                "default_language": None if language == DefaultLanguage.DEVICE else language,
                "offline_days": chosen.offline_days,
                "attachment_max_mb": chosen.attachment_max_mb,
            }
        )


class ConfigurationView(APIView):
    """Deployment settings for installation administrators. Secrets are always masked."""

    permission_classes = (IsAdministrator,)

    @extend_schema(
        operation_id="get_configuration",
        tags=["operations"],
        responses={
            200: ConfigurationSerializer,
            401: ApiErrorSerializer,
            403: ApiErrorSerializer,
        },
    )
    def get(self, request: Request) -> Response:
        return Response(ConfigurationSerializer(configuration.current()).data)
