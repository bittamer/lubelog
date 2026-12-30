"""Odometrix settings. Every deployment value comes from the environment."""

import os
import tomllib
from pathlib import Path
from urllib.parse import urlsplit

import django

from . import env, web

BASE_DIR = Path(__file__).resolve().parent.parent
DAY = 24 * 60 * 60
VERSION: str = tomllib.loads((BASE_DIR / "pyproject.toml").read_text())["project"]["version"]

DEBUG = False
SECRET_KEY = env.required("ODX_SECRET_KEY")

# The origin decides hosts, cookie flags and trusted origins. Forwarded headers never do.
PUBLIC_ORIGIN = env.public_origin("ODX_PUBLIC_ORIGIN")
SECURE = PUBLIC_ORIGIN.startswith("https://")
ALLOWED_HOSTS = [urlsplit(PUBLIC_ORIGIN).hostname or ""]
CSRF_TRUSTED_ORIGINS = [PUBLIC_ORIGIN]

# local: passwords. hybrid: passwords and one OIDC provider. oidc: the provider only.
AUTH_MODE = env.choice("ODX_AUTH_MODE", "local", ("local", "hybrid", "oidc"))
# Local mode has no provider and needs none of these.
OIDC_ISSUER = env.issuer("ODX_OIDC_ISSUER") if AUTH_MODE != "local" else ""
OIDC_CLIENT_ID = env.required("ODX_OIDC_CLIENT_ID") if AUTH_MODE != "local" else ""
OIDC_CLIENT_SECRET = (
    env.required("ODX_OIDC_CLIENT_SECRET")
    if AUTH_MODE != "local"
    else os.environ.get("ODX_OIDC_CLIENT_SECRET", "")
)
OIDC_ALLOWED_GROUP = os.environ.get("ODX_OIDC_ALLOWED_GROUP", "").strip()
OIDC_PROVIDER_NAME = os.environ.get("ODX_OIDC_PROVIDER_NAME", "").strip() or "Pocket ID"
SESSION_IDLE_SECONDS = env.positive_int("ODX_SESSION_IDLE_DAYS", 30) * DAY
SESSION_ABSOLUTE_SECONDS = env.positive_int("ODX_SESSION_ABSOLUTE_DAYS", 180) * DAY
# On a device its user called shared, and for a session begun with a recovery link.
SHARED_SESSION_IDLE_SECONDS = env.positive_int("ODX_SHARED_SESSION_IDLE_MINUTES", 60) * 60
SHARED_SESSION_ABSOLUTE_SECONDS = env.positive_int("ODX_SHARED_SESSION_ABSOLUTE_HOURS", 12) * 3600
# How long a sign-in or a confirmation counts as recent for a sensitive action.
REAUTH_SECONDS = env.positive_int("ODX_REAUTH_MINUTES", 10) * 60
# Administrators choose the ntfy server at /admin/. Its access token stays out of the database.
NTFY_TOKEN = os.environ.get("ODX_NTFY_TOKEN", "")

INSTALLED_APPS = [
    # The plain configuration looks for no admin modules, so only what
    # apps/operations/administration.py names has a page.
    "django.contrib.admin.apps.SimpleAdminConfig",
    "django.contrib.auth",
    "django.contrib.contenttypes",
    "django.contrib.messages",
    "django.contrib.sessions",
    "django.contrib.staticfiles",
    "rest_framework",
    "drf_spectacular",
    "apps.accounts",
    "apps.garages",
    "apps.vehicles",
    "apps.records",
    "apps.care",
    "apps.analytics",
    "apps.attachments",
    "apps.notifications",
    "apps.sync",
    "apps.operations",
    "apps.legacy",
]

MIDDLEWARE = [
    "django.middleware.security.SecurityMiddleware",
    "config.middleware.ResponseHeadersMiddleware",
    "whitenoise.middleware.WhiteNoiseMiddleware",
    "django.contrib.sessions.middleware.SessionMiddleware",
    "apps.accounts.middleware.SessionPolicyMiddleware",
    "django.middleware.common.CommonMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",
    "django.contrib.auth.middleware.AuthenticationMiddleware",
    "django.contrib.messages.middleware.MessageMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
]

ROOT_URLCONF = "config.urls"
WSGI_APPLICATION = "config.wsgi.application"
TEMPLATES = [
    {
        "BACKEND": "django.template.backends.django.DjangoTemplates",
        "DIRS": [BASE_DIR / "templates"],
        "APP_DIRS": True,
        "OPTIONS": {
            "context_processors": [
                "django.template.context_processors.request",
                "django.contrib.auth.context_processors.auth",
                "django.contrib.messages.context_processors.messages",
            ]
        },
    }
]
# In the session, because a cookie would carry account names.
MESSAGE_STORAGE = "django.contrib.messages.storage.session.SessionStorage"
USE_TZ = True
TIME_ZONE = "UTC"
DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

DATABASES = {
    "default": {
        "ENGINE": "django.db.backends.postgresql",
        "HOST": env.required("ODX_DB_HOST"),
        "PORT": os.environ.get("ODX_DB_PORT") or "5432",
        "NAME": os.environ.get("ODX_DB_NAME") or "odometrix",
        "USER": os.environ.get("ODX_DB_USER") or "odometrix",
        "PASSWORD": env.required("ODX_DB_PASSWORD"),
        "CONN_MAX_AGE": 60,
        "CONN_HEALTH_CHECKS": True,
        "OPTIONS": {"connect_timeout": 5},
    }
}

AUTH_USER_MODEL = "accounts.User"
AUTHENTICATION_BACKENDS = ["apps.accounts.backends.AccountBackend"]
AUTH_PASSWORD_VALIDATORS = [
    {"NAME": f"django.contrib.auth.password_validation.{name}", "OPTIONS": options}
    for name, options in (
        ("UserAttributeSimilarityValidator", {"user_attributes": ("username", "display_name")}),
        ("MinimumLengthValidator", {"min_length": 12}),
        ("CommonPasswordValidator", {}),
        ("NumericPasswordValidator", {}),
    )
]

# A __Host- cookie must be Secure with Path=/ and no Domain, so a sibling host cannot plant one.
SESSION_COOKIE_NAME = "__Host-odx_session" if SECURE else "odx_session"
SESSION_COOKIE_SECURE = SECURE
SESSION_COOKIE_HTTPONLY = True
SESSION_COOKIE_SAMESITE = "Lax"  # Strict would lose the session on the return from a provider.
SESSION_COOKIE_AGE = SESSION_IDLE_SECONDS
CSRF_COOKIE_NAME = "__Host-odx_csrf" if SECURE else "odx_csrf"
CSRF_COOKIE_SECURE = SECURE
CSRF_COOKIE_HTTPONLY = True  # The client reads the token from the session endpoint.
CSRF_COOKIE_SAMESITE = "Lax"

# Django is the only source of these headers. The proxy must not add its own copies, because a
# duplicated opener policy turns cross-origin isolation off.
SECURE_CROSS_ORIGIN_OPENER_POLICY = "same-origin"
SECURE_REFERRER_POLICY = "same-origin"
X_FRAME_OPTIONS = "DENY"
CONTENT_SECURITY_POLICY = "; ".join(
    [
        "default-src 'self'",
        "script-src 'self' 'wasm-unsafe-eval'",
        "style-src 'self' 'unsafe-inline'",  # Flutter positions its text fields with inline styles.
        "img-src 'self' data: blob:",
        "worker-src 'self' blob:",  # Skwasm starts its render thread from a blob.
        "object-src 'none'",
        "base-uri 'self'",
        "form-action 'self'",
        "frame-ancestors 'none'",
    ]
)

# The built Flutter app, served from the same origin as the API.
WEB_ROOT = Path(os.environ.get("ODX_WEB_ROOT") or BASE_DIR.parent / "frontend" / "build" / "web")
# The administration's own files. WhiteNoise reads them in place, so nothing collects them.
STATIC_URL = "/django-static/"
STATICFILES_DIRS = [Path(django.__file__).parent / "contrib/admin/static", BASE_DIR / "static"]
STATICFILES_FINDERS = ["django.contrib.staticfiles.finders.FileSystemFinder"]
WHITENOISE_USE_FINDERS = True
WHITENOISE_ROOT = WEB_ROOT if WEB_ROOT.is_dir() else None
WHITENOISE_ALLOW_ALL_ORIGINS = False
WHITENOISE_IMMUTABLE_FILE_TEST = web.is_immutable
WHITENOISE_ADD_HEADERS_FUNCTION = web.add_static_headers

# Owners' photos and attachments. No URL points here, so only views that check garage membership
# can serve them.
MEDIA_ROOT = Path(os.environ.get("ODX_MEDIA_ROOT") or BASE_DIR / "media")
# Where the worker puts scheduled backups. Compose mounts a volume there.
BACKUP_ROOT = Path(os.environ.get("ODX_BACKUP_ROOT") or BASE_DIR / "backups")
# Whether the worker copies them elsewhere. Only the worker knows where, from its own environment.
REPLICATE_BACKUPS = env.choice("ODX_REPLICATE_BACKUPS", "false", ("true", "false")) == "true"
FILE_UPLOAD_PERMISSIONS = 0o600
FILE_UPLOAD_DIRECTORY_PERMISSIONS = 0o700

REST_FRAMEWORK = {
    # Both defaults close new endpoints. A public endpoint has to say so.
    "DEFAULT_AUTHENTICATION_CLASSES": ["apps.accounts.authentication.CookieSessionAuthentication"],
    "DEFAULT_PERMISSION_CLASSES": ["rest_framework.permissions.IsAuthenticated"],
    "DEFAULT_RENDERER_CLASSES": ["rest_framework.renderers.JSONRenderer"],
    "DEFAULT_PARSER_CLASSES": ["rest_framework.parsers.JSONParser"],
    "DEFAULT_SCHEMA_CLASS": "drf_spectacular.openapi.AutoSchema",
    "EXCEPTION_HANDLER": "config.errors.exception_handler",
    "UNAUTHENTICATED_USER": "django.contrib.auth.models.AnonymousUser",
}

SPECTACULAR_SETTINGS = {
    "TITLE": "Odometrix API",
    "DESCRIPTION": "Same-origin API for the Odometrix client.",
    "VERSION": "1",
    # 3.0 cannot say "this object or null" in a way that client generators honor.
    "OAS_VERSION": "3.1.0",
    "SERVE_INCLUDE_SCHEMA": False,
    "COMPONENT_SPLIT_REQUEST": True,
    "SCHEMA_PATH_PREFIX": "/api/v1",
    "POSTPROCESSING_HOOKS": [
        "drf_spectacular.hooks.postprocess_schema_enums",
        "config.schema.drop_direction_flags",
    ],
    "ENUM_NAME_OVERRIDES": {
        "AnalyticsGranularity": "apps.analytics.periods.AnalyticsGranularity",
        "AttachmentKind": "apps.attachments.models.AttachmentKind",
        "AuthMode": "apps.accounts.modes.AuthMode",
        "BackupScope": "apps.operations.configuration.BackupScope",
        "GarageRole": "apps.garages.models.Role",
        "ReplicationStatus": "apps.operations.replication.ReplicationStatus",
        "SessionMethod": "apps.accounts.models.SessionMethod",
        "RepeatPeriod": "apps.care.recurrence.Period",
        "CompletionOutcome": "apps.care.models.Outcome",
        "StatsPeriod": "apps.analytics.periods.StatsPeriod",
        "DistanceProblem": "apps.records.distance.DistanceProblem",
        "HealthStatus": "config.health.HealthStatus",
        "MessageLanguage": "apps.notifications.models.MessageLanguage",
        "MeterChange": "apps.records.models.MeterChange",
        "VisitCategory": "apps.records.models.VisitCategory",
        "PhotoSize": "apps.vehicles.serializers.PhotoSize",
        "Powertrain": "apps.vehicles.models.Powertrain",
        "ReadingUnit": "apps.records.models.ReadingUnit",
        "ExpenseCategory": "apps.records.models.ExpenseCategory",
        "RecordType": "apps.records.models.RecordType",
        "VehicleClass": "apps.vehicles.models.VehicleClass",
        "WorkerStatus": "apps.operations.worker.WorkerStatus",
    },
}

LOGGING = {
    "version": 1,
    "disable_existing_loggers": False,
    "formatters": {
        "event": {"format": "%(asctime)s level=%(levelname)s logger=%(name)s %(message)s"},
    },
    "handlers": {"console": {"class": "logging.StreamHandler", "formatter": "event"}},
    "root": {"handlers": ["console"], "level": "WARNING"},
    "loggers": {"apps": {"level": "INFO"}},
}
