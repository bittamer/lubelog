"""The settings administrators change at /admin/, for whatever has to follow them."""

from .models import InstallationSettings, Registration


def current() -> InstallationSettings:
    """What counts now. Until somebody saves them for the first time, the defaults do."""
    only = InstallationSettings.objects.filter(pk=InstallationSettings.ONLY).first()
    return only or InstallationSettings()


def provider_may_add_people() -> bool:
    return current().registration == Registration.PROVIDER


def max_upload_bytes() -> int:
    """The limit for one photo or file."""
    return current().attachment_max_mb * 1024 * 1024


def offline_seconds() -> int:
    """How long a personal device may open its copies without reaching the server."""
    return current().offline_days * 24 * 60 * 60
