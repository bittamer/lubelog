import uuid
from typing import ClassVar

from django.db import models

from apps.garages.models import Garage


class Change(models.Model):
    """An ordered invalidation. Keep identities only, never a copy of private contents."""

    id = models.BigAutoField(primary_key=True)
    garage = models.ForeignKey(Garage, on_delete=models.CASCADE)
    cursor = models.UUIDField(unique=True, default=uuid.uuid4)
    kind = models.CharField(max_length=12)
    target = models.UUIDField()

    class Meta:
        indexes: ClassVar = [models.Index(fields=["garage", "id"])]

    def __str__(self) -> str:
        return f"{self.kind} {self.target} at {self.pk}"
