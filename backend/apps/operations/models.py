from typing import ClassVar

from django.db import models
from django.db.models import Q


class JobStatus(models.TextChoices):
    PENDING = "pending"
    RUNNING = "running"
    SUCCEEDED = "succeeded"
    FAILED = "failed"


class BackgroundJob(models.Model):
    """One run of a job from jobs.JOBS. A retry reuses the row."""

    name = models.CharField(max_length=100)
    status = models.CharField(max_length=10, choices=JobStatus.choices, default=JobStatus.PENDING)
    recurring = models.BooleanField(default=False)
    scheduled_for = models.DateTimeField()
    attempts = models.PositiveSmallIntegerField(default=0)
    error = models.TextField(blank=True, help_text="Why the latest attempt failed.")
    created_at = models.DateTimeField(auto_now_add=True)
    started_at = models.DateTimeField(null=True)
    finished_at = models.DateTimeField(null=True)

    class Meta:
        indexes: ClassVar = [
            models.Index(
                fields=["scheduled_for", "id"],
                name="operations_job_due",
                condition=Q(status=JobStatus.PENDING),
            ),
        ]
        constraints: ClassVar = [
            # Several workers may plan the same recurring job. Only one open run can exist.
            models.UniqueConstraint(
                fields=["name"],
                name="operations_job_one_open_run",
                condition=Q(recurring=True, status__in=[JobStatus.PENDING, JobStatus.RUNNING]),
            ),
        ]

    def __str__(self) -> str:
        return f"{self.name} #{self.pk} {self.status}"


class WorkerHeartbeat(models.Model):
    """When each worker container last completed a turn of its loop."""

    worker = models.CharField(max_length=255, primary_key=True)
    seen_at = models.DateTimeField()

    def __str__(self) -> str:
        return f"{self.worker} at {self.seen_at:%Y-%m-%d %H:%M:%S}"
