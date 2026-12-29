from typing import Any

from django.db import DatabaseError, connection, models
from drf_spectacular.utils import extend_schema
from rest_framework import serializers
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView


class HealthStatus(models.TextChoices):
    OK = "ok"
    UNAVAILABLE = "unavailable"


class HealthSerializer(serializers.Serializer[Any]):
    status = serializers.ChoiceField(choices=HealthStatus.choices)


class HealthView(APIView):
    """Ready when the process answers and PostgreSQL does too."""

    authentication_classes = ()
    permission_classes = (AllowAny,)

    @extend_schema(
        operation_id="get_health",
        tags=["system"],
        auth=[],
        responses={200: HealthSerializer, 503: HealthSerializer},
    )
    def get(self, request: Request) -> Response:
        try:
            with connection.cursor() as cursor:
                cursor.execute("SELECT 1")
        except DatabaseError:
            return Response({"status": HealthStatus.UNAVAILABLE}, status=503)
        return Response({"status": HealthStatus.OK})
