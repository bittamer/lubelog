from typing import cast
from uuid import UUID

from drf_spectacular.utils import extend_schema
from rest_framework.exceptions import NotFound
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.models import User
from config.errors import ApiErrorSerializer

from . import services
from .models import Garage
from .serializers import GarageListSerializer, GarageSerializer, GarageSettingsSerializer


def _visible(request: Request, garage_id: UUID) -> Garage:
    # Someone else's garage gets the same answer as one that does not exist.
    garage = Garage.objects.visible_to(cast(User, request.user)).filter(pk=garage_id).first()
    if garage is None:
        raise NotFound
    return garage


class GarageListView(APIView):
    """The garages the signed-in account belongs to."""

    @extend_schema(
        operation_id="list_garages",
        tags=["garages"],
        responses={200: GarageListSerializer, 401: ApiErrorSerializer},
    )
    def get(self, request: Request) -> Response:
        user = cast(User, request.user)
        # Covers a session that began before personal garages existed.
        personal = services.ensure_personal_garage(user)
        garages = list(Garage.objects.visible_to(user).order_by("created_at", "pk"))
        return Response(
            GarageListSerializer(
                {
                    "personal_garage": next(g for g in garages if g.pk == personal.pk),
                    "garages": garages,
                }
            ).data
        )


class GarageView(APIView):
    """One garage the signed-in account belongs to."""

    @extend_schema(
        operation_id="get_garage",
        tags=["garages"],
        responses={200: GarageSerializer, 401: ApiErrorSerializer, 404: ApiErrorSerializer},
    )
    def get(self, request: Request, garage_id: UUID) -> Response:
        return Response(GarageSerializer(_visible(request, garage_id)).data)

    @extend_schema(
        operation_id="update_garage",
        tags=["garages"],
        description="Change the name or currency. Only the owner can.",
        request=GarageSettingsSerializer(partial=True),
        responses={
            200: GarageSerializer,
            400: ApiErrorSerializer,
            401: ApiErrorSerializer,
            403: ApiErrorSerializer,
            404: ApiErrorSerializer,
            409: ApiErrorSerializer,
        },
    )
    def patch(self, request: Request, garage_id: UUID) -> Response:
        garage = _visible(request, garage_id)
        data = GarageSettingsSerializer(data=request.data, partial=True)
        data.is_valid(raise_exception=True)
        services.update_garage(garage, actor=cast(User, request.user), **data.validated_data)
        return Response(GarageSerializer(_visible(request, garage_id)).data)
