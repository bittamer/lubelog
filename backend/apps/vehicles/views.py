from typing import Any, cast
from uuid import UUID

from django.http import FileResponse, HttpResponse, HttpResponseBase, HttpResponseNotModified
from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import OpenApiParameter, extend_schema
from rest_framework import status
from rest_framework.exceptions import NotFound
from rest_framework.negotiation import DefaultContentNegotiation
from rest_framework.parsers import MultiPartParser
from rest_framework.renderers import BaseRenderer
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.models import User
from apps.garages.models import Garage
from apps.operations import installation
from config.errors import ApiErrorSerializer

from . import services
from .models import Vehicle
from .photos import InvalidPhoto, PhotoTooLarge, thumbnail
from .serializers import (
    NewVehicleSerializer,
    PhotoSize,
    PhotoSizeSerializer,
    PhotoUploadSerializer,
    VehicleDetailsSerializer,
    VehicleListSerializer,
    VehicleSerializer,
)

MULTIPART_OVERHEAD = 64 * 1024


def _errors(*codes: int) -> dict[int, Any]:
    return dict.fromkeys(codes, ApiErrorSerializer)


def _actor(request: Request) -> User:
    return cast(User, request.user)


def _garage(request: Request, garage_id: UUID) -> Garage:
    # Someone else's garage gets the same answer as one that does not exist.
    garage = Garage.objects.visible_to(_actor(request)).filter(pk=garage_id).first()
    if garage is None:
        raise NotFound
    return garage


def _vehicle(request: Request, garage_id: UUID, vehicle_id: UUID) -> Vehicle:
    vehicle = _garage(request, garage_id).vehicles.filter(pk=vehicle_id).first()
    if vehicle is None:
        raise NotFound
    return vehicle


class VehicleListView(APIView):
    """The vehicles in one garage."""

    @extend_schema(
        operation_id="list_vehicles",
        tags=["vehicles"],
        description="Active vehicles, and archived ones on request.",
        parameters=[
            OpenApiParameter(
                "include_archived", bool, description="Also list archived vehicles.", default=False
            )
        ],
        responses={200: VehicleListSerializer, **_errors(401, 404)},
    )
    def get(self, request: Request, garage_id: UUID) -> Response:
        vehicles = _garage(request, garage_id).vehicles.all()
        if request.query_params.get("include_archived", "").lower() != "true":
            vehicles = vehicles.filter(archived_at=None)
        return Response(VehicleListSerializer({"vehicles": vehicles}).data)

    @extend_schema(
        operation_id="create_vehicle",
        tags=["vehicles"],
        description="Only the name, class and powertrain are required. Only the owner can.",
        request=NewVehicleSerializer,
        responses={201: VehicleSerializer, **_errors(400, 401, 403, 404)},
    )
    def post(self, request: Request, garage_id: UUID) -> Response:
        garage = _garage(request, garage_id)
        services.require_owner(garage.pk, _actor(request))
        data = NewVehicleSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        vehicle = services.create_vehicle(garage, actor=_actor(request), **data.validated_data)
        return Response(VehicleSerializer(vehicle).data, status=status.HTTP_201_CREATED)


class VehicleView(APIView):
    """One vehicle in a garage the signed-in account belongs to."""

    @extend_schema(
        operation_id="get_vehicle",
        tags=["vehicles"],
        responses={200: VehicleSerializer, **_errors(401, 404)},
    )
    def get(self, request: Request, garage_id: UUID, vehicle_id: UUID) -> Response:
        return Response(VehicleSerializer(_vehicle(request, garage_id, vehicle_id)).data)

    @extend_schema(
        operation_id="update_vehicle",
        tags=["vehicles"],
        description="Change the fields that are sent. Null or an empty string clears an "
        "optional one. Only the owner can.",
        request=VehicleDetailsSerializer(partial=True),
        responses={200: VehicleSerializer, **_errors(400, 401, 403, 404)},
    )
    def patch(self, request: Request, garage_id: UUID, vehicle_id: UUID) -> Response:
        vehicle = _vehicle(request, garage_id, vehicle_id)
        services.require_owner(garage_id, _actor(request))
        data = VehicleDetailsSerializer(data=request.data, partial=True)
        data.is_valid(raise_exception=True)
        updated = services.update_vehicle(vehicle, actor=_actor(request), **data.validated_data)
        return Response(VehicleSerializer(updated).data)

    @extend_schema(
        operation_id="delete_vehicle",
        tags=["vehicles"],
        description="Delete the vehicle with its records, reminders, attachments and photo for "
        "good. Only the owner can, and only with recent proof. Without it the answer is 403 with "
        "the code reauthentication_required and nothing changes.",
        responses={204: None, **_errors(401, 403, 404)},
    )
    def delete(self, request: Request, garage_id: UUID, vehicle_id: UUID) -> Response:
        vehicle = _vehicle(request, garage_id, vehicle_id)
        services.delete_vehicle(vehicle, actor=_actor(request), request=request._request)
        return Response(status=status.HTTP_204_NO_CONTENT)


class ArchiveView(APIView):
    @extend_schema(
        operation_id="archive_vehicle",
        tags=["vehicles"],
        description="Hide the vehicle from active use and keep everything it holds. Repeating "
        "this changes nothing. Only the owner can.",
        request=None,
        responses={200: VehicleSerializer, **_errors(401, 403, 404)},
    )
    def post(self, request: Request, garage_id: UUID, vehicle_id: UUID) -> Response:
        vehicle = _vehicle(request, garage_id, vehicle_id)
        updated = services.set_archived(vehicle, actor=_actor(request), archived=True)
        return Response(VehicleSerializer(updated).data)


class UnarchiveView(APIView):
    @extend_schema(
        operation_id="unarchive_vehicle",
        tags=["vehicles"],
        description="Return the vehicle to active use. Repeating this changes nothing. Only the "
        "owner can.",
        request=None,
        responses={200: VehicleSerializer, **_errors(401, 403, 404)},
    )
    def post(self, request: Request, garage_id: UUID, vehicle_id: UUID) -> Response:
        vehicle = _vehicle(request, garage_id, vehicle_id)
        updated = services.set_archived(vehicle, actor=_actor(request), archived=False)
        return Response(VehicleSerializer(updated).data)


class AnyAccept(DefaultContentNegotiation):
    """Answer a request for image/jpeg too. Errors stay JSON, whatever was asked for."""

    def select_renderer(
        self, request: Request, renderers: Any, format_suffix: str | None = None
    ) -> tuple[BaseRenderer, str]:
        return renderers[0], renderers[0].media_type


class PhotoView(APIView):
    """A vehicle's photo, for members of its garage only. No other address serves the file."""

    parser_classes = (MultiPartParser,)
    content_negotiation_class = AnyAccept

    @extend_schema(
        operation_id="get_vehicle_photo",
        tags=["vehicles"],
        description="The photo as a JPEG without metadata. 404 when there is none.",
        parameters=[PhotoSizeSerializer],
        responses={(200, "image/jpeg"): OpenApiTypes.BINARY, **_errors(400, 401, 404)},
    )
    def get(self, request: Request, garage_id: UUID, vehicle_id: UUID) -> HttpResponseBase:
        vehicle = _vehicle(request, garage_id, vehicle_id)
        wanted = PhotoSizeSerializer(data=request.query_params)
        wanted.is_valid(raise_exception=True)
        size = wanted.validated_data["size"]
        etag = f'"{vehicle.photo_version}-{size}"'
        response: HttpResponseBase
        if vehicle.photo and request.headers.get("If-None-Match") == etag:
            response = HttpResponseNotModified()
        else:
            try:
                photo = vehicle.photo.open("rb")
                if size == PhotoSize.THUMBNAIL:
                    with photo:
                        response = HttpResponse(thumbnail(photo), content_type="image/jpeg")
                else:
                    response = FileResponse(photo, content_type="image/jpeg")
            except (ValueError, FileNotFoundError):  # No photo, or a database restored without it.
                raise NotFound from None
        # A browser may keep it, but has to ask again every time, so signing out hides it.
        response["Cache-Control"] = "private, no-cache"
        response["ETag"] = etag
        return response

    @extend_schema(
        operation_id="replace_vehicle_photo",
        tags=["vehicles"],
        description="Store a photo in place of any earlier one. It is resized and encoded "
        "again, which removes its location and other metadata. Only the owner can.",
        request={"multipart/form-data": PhotoUploadSerializer},
        responses={200: VehicleSerializer, **_errors(400, 401, 403, 404, 413)},
    )
    def put(self, request: Request, garage_id: UUID, vehicle_id: UUID) -> Response:
        vehicle = _vehicle(request, garage_id, vehicle_id)
        services.require_owner(garage_id, _actor(request))
        # Refuse before parsing, which would store the whole body first. This is a PUT because
        # Django's CSRF check already parses the body of a POST.
        limit = installation.max_upload_bytes() + MULTIPART_OVERHEAD
        if int(request.META.get("CONTENT_LENGTH") or 0) > limit:
            raise PhotoTooLarge
        data = PhotoUploadSerializer(data=request.data)
        if not data.is_valid():
            raise InvalidPhoto
        updated = services.replace_photo(
            vehicle, actor=_actor(request), upload=data.validated_data["photo"]
        )
        return Response(VehicleSerializer(updated).data)

    @extend_schema(
        operation_id="remove_vehicle_photo",
        tags=["vehicles"],
        description="Delete the photo. Repeating this changes nothing. Only the owner can.",
        responses={200: VehicleSerializer, **_errors(401, 403, 404)},
    )
    def delete(self, request: Request, garage_id: UUID, vehicle_id: UUID) -> Response:
        vehicle = _vehicle(request, garage_id, vehicle_id)
        updated = services.remove_photo(vehicle, actor=_actor(request))
        return Response(VehicleSerializer(updated).data)
