"""Settings for tests, type checks and schema generation. Nothing here reaches a deployment."""

import os

os.environ.update(
    ODX_SECRET_KEY="tests-only-key-that-protects-nothing-at-all-000000",
    ODX_PUBLIC_ORIGIN="http://localhost:8080",
    ODX_AUTH_MODE="local",
    ODX_REPLICATE_BACKUPS="false",
    ODX_OIDC_CLIENT_SECRET="tests-only-client-credential",
    ODX_NTFY_TOKEN="tk_tests-only-ntfy-credential",
)
for _name, _value in {
    "ODX_DB_HOST": "127.0.0.1",
    "ODX_DB_PASSWORD": "tests-only",
}.items():
    os.environ.setdefault(_name, _value)

from config.settings import *  # noqa: E402, F403

PASSWORD_HASHERS = ["django.contrib.auth.hashers.MD5PasswordHasher"]
