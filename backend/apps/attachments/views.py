from typing import Any, cast
from uuid import UUID

from django.http import FileResponse
from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import extend_schema
from rest_framework import status
from rest_framework.exceptions import NotFound
from rest_framework.parsers import MultiPartParser
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.models import User
from apps.garages.models import Garage
from apps.operations import installation
from apps.records.services import require_writer
from apps.vehicles.views import MULTIPART_OVERHEAD, AnyAccept
from config.errors import ApiErrorSerializer

from . import services
from .files import FileTooLarge, UnsupportedFile
from .models import AttachmentKind
from .serializers import (
    AttachmentListSerializer,
    AttachmentSerializer,
    AttachmentUploadSerializer,
)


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


class AttachmentListView(APIView):
    """What is attached in one garage. The files themselves are elsewhere."""

    @extend_schema(
        operation_id="list_attachments",
        tags=["attachments"],
        description="Every photo and PDF kept with the garage's records and vehicles, archived "
        "vehicles included.",
        responses={200: AttachmentListSerializer, **_errors(401, 404)},
    )
    def get(self, request: Request, garage_id: UUID) -> Response:
        attachments = _garage(request, garage_id).attachments.all()
        removed = attachments.exclude(removed_at=None).values_list("client_id", flat=True)
        present = attachments.present().select_related("record")
        return Response(AttachmentListSerializer({"attachments": present, "removed": removed}).data)


class AttachmentView(APIView):
    """One attachment, under the ID its device chose."""

    parser_classes = (MultiPartParser,)

    @extend_schema(
        operation_id="upload_attachment",
        tags=["attachments"],
        description="Attach a file to a record or to a vehicle. A PDF is kept exactly as it is. "
        "A photo is encoded again, which removes its location and keeps its print legible. "
        "Choose a new random UUID for each file. Repeating a request changes nothing and gets the "
        "same answer. An ID that already belongs to something else gets 409 with the code "
        "conflict, an archived vehicle 409 with vehicle_archived, and an ID whose file was "
        "removed 410. Viewers cannot add files.",
        request={"multipart/form-data": AttachmentUploadSerializer},
        responses={
            200: AttachmentSerializer,
            **_errors(400, 401, 403, 404, 409, 410, 413),
        },
    )
    def put(self, request: Request, garage_id: UUID, client_id: UUID) -> Response:
        garage = _garage(request, garage_id)
        require_writer(garage.pk, _actor(request))
        # Refuse before parsing, which would store the whole body first. This is a PUT because
        # Django's CSRF check already parses the body of a POST.
        limit = installation.max_upload_bytes() + MULTIPART_OVERHEAD
        if int(request.META.get("CONTENT_LENGTH") or 0) > limit:
            raise FileTooLarge
        data = AttachmentUploadSerializer(data=request.data)
        if not data.is_valid():
            if set(data.errors) == {"file"}:
                raise UnsupportedFile
            data.is_valid(raise_exception=True)
        fields = data.validated_data
        attachment = services.add_attachment(
            garage,
            actor=_actor(request),
            client_id=client_id,
            vehicle_id=fields["vehicle_id"],
            record_client_id=fields.get("record_client_id"),
            upload=fields["file"],
        )
        return Response(AttachmentSerializer(attachment).data)

    @extend_schema(
        operation_id="remove_attachment",
        tags=["attachments"],
        description="Delete the file for good. Repeating this changes nothing. An upload with "
        "the same ID that arrives later is refused. Viewers cannot remove files.",
        responses={204: None, **_errors(401, 403, 404)},
    )
    def delete(self, request: Request, garage_id: UUID, client_id: UUID) -> Response:
        garage = _garage(request, garage_id)
        services.remove_attachment(garage, actor=_actor(request), client_id=client_id)
        return Response(status=status.HTTP_204_NO_CONTENT)


class AttachmentContentView(APIView):
    """The stored file, for members of its garage only. No other address serves it."""

    content_negotiation_class = AnyAccept

    @extend_schema(
        operation_id="get_attachment_content",
        tags=["attachments"],
        description="The original PDF, or the photo as a JPEG without metadata. Browsers must "
        "not keep it.",
        responses={
            (200, "application/octet-stream"): OpenApiTypes.BINARY,
            **_errors(401, 404),
        },
    )
    def get(self, request: Request, garage_id: UUID, client_id: UUID) -> FileResponse:
        attachments = _garage(request, garage_id).attachments.present()
        attachment = attachments.filter(client_id=client_id).first()
        if attachment is None:
            raise NotFound
        try:
            content = attachment.file.open("rb")
        except FileNotFoundError:  # A database restored without its files.
            raise NotFound from None
        # Offered as a download, so a PDF opened by its address never runs on this origin. The API's
        # own no-store keeps it out of the browser's cache. The app keeps copies it can account for.
        return FileResponse(
            content,
            as_attachment=True,
            filename=attachment.name,
            content_type=AttachmentKind(attachment.kind).content_type,
        )
