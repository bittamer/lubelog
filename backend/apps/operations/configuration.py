"""What an administrator may see of the deployment's settings."""

from collections.abc import Callable
from typing import Any

from django.conf import settings
from django.db import models

from apps.accounts import modes

from . import worker

MASK = "********"
# Setting name in the environment, and where Django keeps the value. Add every new secret here.
SECRETS: dict[str, Callable[[], object]] = {
    "ODX_SECRET_KEY": lambda: settings.SECRET_KEY,
    "ODX_DB_PASSWORD": lambda: settings.DATABASES["default"]["PASSWORD"],
    "ODX_OIDC_CLIENT_SECRET": lambda: settings.OIDC_CLIENT_SECRET,
}


class BackupScope(models.TextChoices):
    """What a backup contains. Complete backups with media arrive with issue #47."""

    DATABASE_ONLY = "database-only"


def current() -> dict[str, Any]:
    database: dict[str, Any] = settings.DATABASES["default"]
    seen_at = worker.last_seen()
    return {
        "version": settings.VERSION,
        "auth_mode": modes.current(),
        "public_origin": settings.PUBLIC_ORIGIN,
        "session_idle_days": settings.SESSION_IDLE_SECONDS // settings.DAY,
        "session_absolute_days": settings.SESSION_ABSOLUTE_SECONDS // settings.DAY,
        "shared_session_idle_minutes": settings.SHARED_SESSION_IDLE_SECONDS // 60,
        "shared_session_absolute_hours": settings.SHARED_SESSION_ABSOLUTE_SECONDS // 3600,
        "reauth_minutes": settings.REAUTH_SECONDS // 60,
        "offline_days": settings.OFFLINE_SECONDS // settings.DAY,
        "database": {
            "host": database["HOST"],
            "port": int(database["PORT"]),
            "name": database["NAME"],
        },
        "worker": {"status": worker.status_at(seen_at), "last_seen_at": seen_at},
        "backup": {
            "scope": BackupScope.DATABASE_ONLY,
            "includes_media": False,
            "replicated": False,
        },
        # The same mask whatever the value, so neither its length nor any part of it shows.
        "secrets": [
            {"name": name, "configured": bool(read()), "value": MASK if read() else ""}
            for name, read in SECRETS.items()
        ],
    }
