"""Attachment operations. Sending the same file again returns what the first request stored."""

import os
from typing import Any
from uuid import UUID, uuid4

from django.core.files.base import File
from django.core.files.storage import FileSystemStorage, Storage
from django.core.files.uploadedfile import UploadedFile
from django.db import IntegrityError, transaction
from django.utils import timezone
from rest_framework import status
from rest_framework.exceptions import APIException, NotFound

from apps.accounts.models import User
from apps.garages.models import Garage
from apps.records.models import Record
from apps.records.services import SubmissionConflict, VehicleArchived, require_writer
from apps.vehicles.models import Vehicle

from .files import digest, prepare
from .models import Attachment


class AttachmentRemoved(APIException):
    status_code = status.HTTP_410_GONE
    default_code = "attachment_removed"
    default_detail = "This file was removed. Nothing was stored."


def add_attachment(
    garage: Garage,
    *,
    actor: User,
    client_id: UUID,
    vehicle_id: UUID,
    upload: "UploadedFile[Any]",
    record_client_id: UUID | None = None,
) -> Attachment:
    """Store a file, or return what an earlier request with this client_id stored."""
    require_writer(garage.pk, actor)
    upload_sha256 = digest(upload)

    def saved_before() -> Attachment | None:
        return _saved_before(garage, client_id, vehicle_id, record_client_id, upload_sha256)

    # A repeat needs no decoding, and stays accepted even if the vehicle was archived since.
    if attachment := saved_before():
        return attachment
    prepared = prepare(upload)
    with transaction.atomic():
        # Whoever archives or deletes the vehicle takes this lock too.
        vehicle = garage.vehicles.select_for_update(of=("self",)).filter(pk=vehicle_id).first()
        if attachment := saved_before():
            return attachment
        if vehicle is None:
            raise NotFound
        if vehicle.is_archived:
            raise VehicleArchived
        record = None
        if record_client_id is not None:
            records = vehicle.records.filter(client_id=record_client_id, deleted_at=None)
            if (record := records.first()) is None:
                raise NotFound
        # Nothing the owner typed, including the uploaded file's name, reaches the disk.
        path = f"garages/{garage.pk}/attachments/{uuid4()}.{prepared.kind.extension}"
        try:
            with transaction.atomic():
                attachment = Attachment.objects.create(
                    garage=garage,
                    client_id=client_id,
                    vehicle=vehicle,
                    record=record,
                    kind=prepared.kind,
                    name=prepared.name,
                    file=path,
                    size=prepared.size,
                    upload_sha256=upload_sha256,
                    author=actor,
                )
        except IntegrityError:
            # The same client_id was removed or used for another vehicle at the same moment.
            if existing := saved_before():
                return existing
            raise
        # Last, so that only storage itself can fail between here and the commit.
        _store(attachment.file.storage, path, prepared.content)
    return attachment


def remove_attachment(garage: Garage, *, actor: User, client_id: UUID) -> None:
    """Delete a file for good. Its client_id stays taken, even if no upload ever arrived."""
    require_writer(garage.pk, actor)
    rows = garage.attachments.select_for_update(of=("self",)).filter(client_id=client_id)
    with transaction.atomic():
        attachment = rows.first()
        if attachment is None:
            try:
                with transaction.atomic():
                    Attachment.objects.create(
                        garage=garage, client_id=client_id, removed_at=timezone.now()
                    )
                return
            except IntegrityError:  # Its upload arrived just now.
                attachment = rows.get()
        _clear(attachment)


def remove_attachments_of(owner: Vehicle | Record) -> None:
    """Part of deleting a vehicle or record. Runs in that transaction, which locks the vehicle."""
    for attachment in owner.attachments.select_for_update(of=("self",)):
        _clear(attachment)


def _saved_before(
    garage: Garage,
    client_id: UUID,
    vehicle_id: UUID,
    record_client_id: UUID | None,
    upload_sha256: str,
) -> Attachment | None:
    """The attachment this client_id already made. Refuses one that is something else."""
    attachment = garage.attachments.select_related("record").filter(client_id=client_id).first()
    if attachment is None:
        return None
    if attachment.removed_at is not None:
        raise AttachmentRemoved
    owner = attachment.record.client_id if attachment.record else None
    if (attachment.vehicle_id, owner, attachment.upload_sha256) != (
        vehicle_id,
        record_client_id,
        upload_sha256,
    ):
        raise SubmissionConflict(
            "This client_id already belongs to a different file. Nothing changed."
        )
    return attachment


def _store(storage: Storage, path: str, content: "File[Any]") -> None:
    """Write the file and wait for the disk. The device that sent it may delete its own copy."""
    try:
        storage.save(path, content)
        if isinstance(storage, FileSystemStorage):
            file = storage.path(path)
            for entry in (file, os.path.dirname(file)):
                descriptor = os.open(entry, os.O_RDONLY)
                try:
                    os.fsync(descriptor)
                finally:
                    os.close(descriptor)
    except Exception:
        storage.delete(path)
        raise


def _clear(attachment: Attachment) -> None:
    if attachment.removed_at is not None:
        return
    storage, path = attachment.file.storage, attachment.file.name
    attachment.removed_at = timezone.now()
    attachment.vehicle = attachment.record = attachment.author = None
    attachment.kind = attachment.name = attachment.file = attachment.upload_sha256 = ""
    attachment.size = 0
    attachment.save()
    # A rolled back change still needs the file.
    transaction.on_commit(lambda: storage.delete(path), robust=True)
