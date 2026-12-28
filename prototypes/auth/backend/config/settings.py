"""Settings for the disposable auth prototype. Every deployment value comes from the environment."""

import os
from pathlib import Path
from urllib.parse import unquote, urlsplit

BASE_DIR = Path(__file__).resolve().parent.parent


def _int(name: str, default: int) -> int:
    return int(os.environ.get(name, default))


DEBUG = False
SECRET_KEY = os.environ["ODX_SECRET_KEY"]

# The one public web and API origin. Callback and logout URLs are built from this value and never
# from the request, so a proxy that forwards the wrong scheme or host cannot change them.
PUBLIC_ORIGIN = os.environ["ODX_PUBLIC_ORIGIN"].rstrip("/")
_origin = urlsplit(PUBLIC_ORIGIN)
SECURE = _origin.scheme == "https"
_loopback = _origin.hostname in {"localhost", "127.0.0.1"} or _origin.hostname.endswith(
    ".localhost"
)
if not SECURE and not _loopback:
    raise RuntimeError("ODX_PUBLIC_ORIGIN must use https unless it is a loopback address")
ALLOWED_HOSTS = [_origin.hostname]
CSRF_TRUSTED_ORIGINS = [PUBLIC_ORIGIN]

OIDC_ISSUER = os.environ["ODX_OIDC_ISSUER"].rstrip("/")
OIDC_CLIENT_ID = os.environ["ODX_OIDC_CLIENT_ID"]
OIDC_CLIENT_SECRET = os.environ["ODX_OIDC_CLIENT_SECRET"]
OIDC_ALLOWED_GROUPS = frozenset(
    filter(None, os.environ.get("ODX_OIDC_ALLOWED_GROUPS", "").split(","))
)
OIDC_TIMEOUT_SECONDS = _int("ODX_OIDC_TIMEOUT_SECONDS", 5)
OIDC_PROBE_SECONDS = _int("ODX_OIDC_PROBE_SECONDS", 2)

DAY = 24 * 60 * 60
SESSION_IDLE_SECONDS = _int("ODX_SESSION_IDLE_SECONDS", 30 * DAY)
SESSION_ABSOLUTE_SECONDS = _int("ODX_SESSION_ABSOLUTE_SECONDS", 180 * DAY)
SHARED_IDLE_SECONDS = _int("ODX_SHARED_IDLE_SECONDS", 60 * 60)
SHARED_ABSOLUTE_SECONDS = _int("ODX_SHARED_ABSOLUTE_SECONDS", 12 * 60 * 60)
RECOVERY_SESSION_SECONDS = _int("ODX_RECOVERY_SESSION_SECONDS", 60 * 60)
RECENT_AUTH_SECONDS = _int("ODX_RECENT_AUTH_SECONDS", 5 * 60)

INSTALLED_APPS = [
    "django.contrib.auth",
    "django.contrib.contenttypes",
    "django.contrib.sessions",
    "accounts",
]

MIDDLEWARE = [
    "django.middleware.security.SecurityMiddleware",
    "accounts.middleware.ContentSecurityPolicyMiddleware",
    "whitenoise.middleware.WhiteNoiseMiddleware",
    "django.contrib.sessions.middleware.SessionMiddleware",
    "django.middleware.csrf.CsrfViewMiddleware",
    "django.contrib.auth.middleware.AuthenticationMiddleware",
    "accounts.middleware.SessionPolicyMiddleware",
    "django.middleware.clickjacking.XFrameOptionsMiddleware",
]

ROOT_URLCONF = "config.urls"
WSGI_APPLICATION = "config.wsgi.application"
USE_TZ = True
DEFAULT_AUTO_FIELD = "django.db.models.BigAutoField"

# PostgreSQL is the supported production database (ADR 0004). SQLite keeps the prototype light.
if _database := os.environ.get("ODX_DATABASE_URL"):
    _db = urlsplit(_database)
    DATABASES = {
        "default": {
            "ENGINE": "django.db.backends.postgresql",
            "NAME": _db.path.lstrip("/"),
            "USER": unquote(_db.username or ""),
            "PASSWORD": unquote(_db.password or ""),
            "HOST": _db.hostname,
            "PORT": _db.port,
        }
    }
else:
    DATABASES = {
        "default": {
            "ENGINE": "django.db.backends.sqlite3",
            "NAME": os.environ.get("ODX_SQLITE_PATH", BASE_DIR / "prototype.sqlite3"),
            "OPTIONS": {"transaction_mode": "IMMEDIATE", "timeout": 10},
        }
    }

# __Host- cookies must be Secure, have Path=/ and carry no Domain, so sibling hosts cannot set them.
SESSION_COOKIE_NAME = "__Host-odx_session" if SECURE else "odx_session"
SESSION_COOKIE_SECURE = SECURE
SESSION_COOKIE_HTTPONLY = True
SESSION_COOKIE_SAMESITE = "Lax"  # Strict would drop the cookie on the return from the provider.
SESSION_COOKIE_AGE = SESSION_IDLE_SECONDS
CSRF_COOKIE_NAME = "__Host-odx_csrf" if SECURE else "odx_csrf"
CSRF_COOKIE_SECURE = SECURE
CSRF_COOKIE_HTTPONLY = True  # Flutter reads the token from the session endpoint instead.
CSRF_COOKIE_SAMESITE = "Lax"
CSRF_FAILURE_VIEW = "accounts.views.csrf_failure"

SECURE_HSTS_SECONDS = 3600 if SECURE else 0
SECURE_REFERRER_POLICY = "same-origin"
X_FRAME_OPTIONS = "DENY"
CONTENT_SECURITY_POLICY = "; ".join(
    [
        "default-src 'self'",
        "script-src 'self' 'wasm-unsafe-eval'",
        "style-src 'self' 'unsafe-inline'",
        "img-src 'self' data: blob:",
        "worker-src 'self' blob:",
        "object-src 'none'",
        "base-uri 'self'",
        "form-action 'self'",
        "frame-ancestors 'none'",
    ]
)

STATIC_URL = "/django-static/"
WEB_ROOT = Path(os.environ.get("ODX_WEB_ROOT", BASE_DIR.parent / "frontend" / "build" / "web"))
WHITENOISE_ROOT = WEB_ROOT if WEB_ROOT.is_dir() else None

LOGGING = {
    "version": 1,
    "disable_existing_loggers": False,
    "handlers": {"console": {"class": "logging.StreamHandler"}},
    "loggers": {"accounts": {"handlers": ["console"], "level": "INFO"}},
}
