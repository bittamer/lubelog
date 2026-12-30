import uuid
from typing import ClassVar

from django.conf import settings
from django.db import models
from django.db.models import Q

from apps.garages.models import Garage
from apps.records.models import Record
from apps.vehicles.models import Vehicle


class AttachmentKind(models.TextChoices):
    IMAGE = "image"
    PDF = "pdf"

    @property
    def content_type(self) -> str:
        return "application/pdf" if self is AttachmentKind.PDF else "image/jpeg"

    @property
    def extension(self) -> str:
        return "pdf" if self is AttachmentKind.PDF else "jpg"


class AttachmentQuerySet(models.QuerySet["Attachment"]):
    def present(self) -> "AttachmentQuerySet":
        """Everything that can be opened. A deleted record takes its files out of sight with it."""
        return self.filter(removed_at=None).exclude(record__deleted_at__isnull=False)


class Attachment(models.Model):
    """A photo or PDF kept with a record or with a vehicle itself. Change it through services.

    Removing one deletes its file and everything it said, but leaves the client_id behind. An
    upload that was still on its way then finds the place taken and cannot bring the file back.
    """

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    garage = models.ForeignKey(Garage, on_delete=models.PROTECT, related_name="attachments")
    # Chosen by the device that added it, so sending it again adds nothing. The API's only name
    # for an attachment.
    client_id = models.UUIDField(editable=False)
    vehicle = models.ForeignKey(
        Vehicle, null=True, on_delete=models.PROTECT, related_name="attachments"
    )
    # Null for a document that belongs to the vehicle itself.
    record = models.ForeignKey(
        Record, null=True, on_delete=models.PROTECT, related_name="attachments"
    )
    kind = models.CharField(max_length=5, choices=AttachmentKind.choices, blank=True)
    # Shown to people and offered when saving a copy. It never reaches the disk.
    name = models.CharField(max_length=120, blank=True)
    file = models.FileField(max_length=200, blank=True, editable=False)
    size = models.PositiveIntegerField(default=0)
    # Of the upload, before a photo was encoded again. Tells a repeat from a different file.
    upload_sha256 = models.CharField(max_length=64, blank=True, editable=False)
    # Null for an imported file if nobody knows who added it.
    author = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, on_delete=models.PROTECT, related_name="attachments"
    )
    created_at = models.DateTimeField(auto_now_add=True)
    removed_at = models.DateTimeField(null=True, blank=True)

    objects = AttachmentQuerySet.as_manager()

    class Meta:
        ordering: ClassVar = ["created_at", "pk"]
        constraints: ClassVar = [
            models.UniqueConstraint(
                fields=("garage", "client_id"), name="attachments_one_per_client_id"
            ),
            models.CheckConstraint(
                condition=Q(
                    removed_at__isnull=True,
                    vehicle__isnull=False,
                    kind__in=("image", "pdf"),
                    size__gt=0,
                )
                & ~Q(file="")
                & ~Q(name="")
                | Q(
                    removed_at__isnull=False,
                    vehicle__isnull=True,
                    record__isnull=True,
                    author__isnull=True,
                    kind="",
                    name="",
                    file="",
                    size=0,
                    upload_sha256="",
                ),
                name="attachments_whole_or_removed",
            ),
        ]

    def __str__(self) -> str:
        return self.name or "Removed attachment"
