from typing import ClassVar

from django.core.exceptions import ValidationError
from django.core.validators import MaxValueValidator, MinValueValidator
from django.db import models
from django.db.models import Q

from config import env


class Registration(models.TextChoices):
    """How somebody without an account gets one. No mode has a public sign-up page."""

    CLOSED = "closed", "Only accounts an administrator creates"
    PROVIDER = "provider", "Whoever the identity provider lets in"


class DefaultLanguage(models.TextChoices):
    DEVICE = "device", "Each person’s device"
    ENGLISH = "en", "English"
    INDONESIAN = "id", "Bahasa Indonesia"


class BackupSchedule(models.TextChoices):
    OFF = "off", "Off"
    DAILY = "daily", "Daily"
    WEEKLY = "weekly", "Weekly"


def validate_server(value: str) -> None:
    try:
        env.origin(value)
    except ValueError as error:
        raise ValidationError(f"The address {error}") from error


def _between(low: int, high: int) -> list[MinValueValidator | MaxValueValidator]:
    return [MinValueValidator(low), MaxValueValidator(high)]


class InstallationSettings(models.Model):
    """What administrators decide for everybody at /admin/. Read it through installation.current().

    There is one row at most. Secrets do not belong here, because backups contain this table.
    """

    ONLY = 1

    id = models.PositiveSmallIntegerField(primary_key=True, default=ONLY, editable=False)
    registration = models.CharField(
        "new accounts",
        max_length=10,
        choices=Registration.choices,
        default=Registration.PROVIDER,
        help_text="There is no sign-up page. In local mode only administrators create accounts, "
        "whatever this says.",
    )
    offline_days = models.PositiveSmallIntegerField(
        "days of offline access",
        default=30,
        validators=_between(1, 365),
        help_text="How long a device may be used since it last reached this server.",
    )
    default_language = models.CharField(
        max_length=6,
        choices=DefaultLanguage.choices,
        default=DefaultLanguage.DEVICE,
        help_text="Used in each browser until somebody chooses a language in Settings.",
    )
    attachment_max_mb = models.PositiveSmallIntegerField(
        "largest upload in MB",
        default=15,
        validators=_between(1, 50),
        help_text="For each photo or file. The reverse proxy has to accept slightly more.",
    )
    ntfy_enabled = models.BooleanField("offer ntfy notifications", default=False)
    ntfy_server = models.CharField(
        "ntfy server", max_length=255, blank=True, validators=[validate_server]
    )
    backup_schedule = models.CharField(
        max_length=6, choices=BackupSchedule.choices, default=BackupSchedule.OFF
    )
    backup_keep = models.PositiveSmallIntegerField(
        "backups to keep", default=7, validators=_between(1, 365)
    )

    class Meta:
        verbose_name = verbose_name_plural = "installation settings"
        constraints: ClassVar = [
            models.CheckConstraint(condition=Q(id=1), name="operations_one_installation"),
        ]

    def __str__(self) -> str:
        return "Installation settings"

    def clean(self) -> None:
        self.ntfy_server = self.ntfy_server.rstrip("/")
        if self.ntfy_enabled and not self.ntfy_server:
            raise ValidationError({"ntfy_server": "Enter the server that sends them."})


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


class CopyState(models.TextChoices):
    WAITING = "waiting"
    SENDING = "sending"  # In parts. An upload that is not finished has an upload_id.
    CHECKING = "checking"  # Everything arrived and is being read back.
    DAMAGED = "damaged"  # It differs from the archive and will be sent again.
    COPIED = "copied"


class BackupCopy(models.Model):
    """How far one archive is on its way to the destination, and that it arrived.

    Backups contain this table, so it never says where the destination is.
    """

    name = models.CharField(max_length=255, primary_key=True)
    state = models.CharField(max_length=8, choices=CopyState.choices, default=CopyState.WAITING)
    bytes = models.PositiveBigIntegerField(default=0)
    sha256 = models.CharField(max_length=64, blank=True, help_text="Empty until it was verified.")
    upload_id = models.TextField(blank=True)
    checked_bytes = models.PositiveBigIntegerField(default=0)
    copied_at = models.DateTimeField(null=True)

    def __str__(self) -> str:
        return f"{self.name} {self.state}"


class WorkerHeartbeat(models.Model):
    """When each worker container last completed a turn of its loop."""

    worker = models.CharField(max_length=255, primary_key=True)
    seen_at = models.DateTimeField()

    def __str__(self) -> str:
        return f"{self.worker} at {self.seen_at:%Y-%m-%d %H:%M:%S}"
