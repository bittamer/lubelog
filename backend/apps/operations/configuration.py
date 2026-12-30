"""What an administrator may see of the deployment's settings."""

from collections.abc import Callable
from typing import Any

from django.conf import settings
from django.db import models

from apps.accounts import modes

MASK = "********"
# Setting name in the environment, and where Django keeps the value. Add every new secret here.
SECRETS: dict[str, Callable[[], object]] = {
    "ODX_SECRET_KEY": lambda: settings.SECRET_KEY,
    "ODX_DB_PASSWORD": lambda: settings.DATABASES["default"]["PASSWORD"],
    "ODX_OIDC_CLIENT_SECRET": lambda: settings.OIDC_CLIENT_SECRET,
    "ODX_NTFY_TOKEN": lambda: settings.NTFY_TOKEN,
}


# What else a deployment is started with, as the environment would say it. Backups carry this, so
# that a lost .env can be written again. A setting belongs either here or in SECRETS, never in both.
# Where the database and files are is left out, because each installation decides that anew.
PUBLIC: dict[str, Callable[[], object]] = {
    "ODX_PUBLIC_ORIGIN": lambda: settings.PUBLIC_ORIGIN,
    "ODX_AUTH_MODE": lambda: settings.AUTH_MODE,
    "ODX_OIDC_ISSUER": lambda: settings.OIDC_ISSUER,
    "ODX_OIDC_CLIENT_ID": lambda: settings.OIDC_CLIENT_ID,
    "ODX_OIDC_ALLOWED_GROUP": lambda: settings.OIDC_ALLOWED_GROUP,
    "ODX_OIDC_PROVIDER_NAME": lambda: settings.OIDC_PROVIDER_NAME,
    "ODX_SESSION_IDLE_DAYS": lambda: settings.SESSION_IDLE_SECONDS // settings.DAY,
    "ODX_SESSION_ABSOLUTE_DAYS": lambda: settings.SESSION_ABSOLUTE_SECONDS // settings.DAY,
    "ODX_SHARED_SESSION_IDLE_MINUTES": lambda: settings.SHARED_SESSION_IDLE_SECONDS // 60,
    "ODX_SHARED_SESSION_ABSOLUTE_HOURS": lambda: settings.SHARED_SESSION_ABSOLUTE_SECONDS // 3600,
    "ODX_REAUTH_MINUTES": lambda: settings.REAUTH_SECONDS // 60,
    "ODX_REPLICATE_BACKUPS": lambda: str(settings.REPLICATE_BACKUPS).lower(),
}


class BackupScope(models.TextChoices):
    """What a backup contains."""

    DATABASE_ONLY = "database-only"
    COMPLETE = "complete"


def public() -> dict[str, str]:
    return {name: str(read()) for name, read in PUBLIC.items()}


def configured_secrets() -> list[str]:
    """Names only."""
    return [name for name, read in SECRETS.items() if read()]


def current() -> dict[str, Any]:
    from . import replication, worker  # Both run backups, which need this module.

    database: dict[str, Any] = settings.DATABASES["default"]
    seen_at = worker.last_seen()
    copies = replication.status()
    return {
        "version": settings.VERSION,
        "auth_mode": modes.current(),
        "public_origin": settings.PUBLIC_ORIGIN,
        "session_idle_days": settings.SESSION_IDLE_SECONDS // settings.DAY,
        "session_absolute_days": settings.SESSION_ABSOLUTE_SECONDS // settings.DAY,
        "shared_session_idle_minutes": settings.SHARED_SESSION_IDLE_SECONDS // 60,
        "shared_session_absolute_hours": settings.SHARED_SESSION_ABSOLUTE_SECONDS // 3600,
        "reauth_minutes": settings.REAUTH_SECONDS // 60,
        "database": {
            "host": database["HOST"],
            "port": int(database["PORT"]),
            "name": database["NAME"],
        },
        "worker": {"status": worker.status_at(seen_at), "last_seen_at": seen_at},
        "backup": {
            "scope": BackupScope.COMPLETE,
            "includes_media": True,
            "replicated": copies["status"] == replication.ReplicationStatus.OK,
            "replication": copies,
        },
        # The same mask whatever the value, so neither its length nor any part of it shows.
        "secrets": [
            {"name": name, "configured": bool(read()), "value": MASK if read() else ""}
            for name, read in SECRETS.items()
        ],
    }
