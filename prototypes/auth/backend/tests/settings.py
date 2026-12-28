"""Deterministic settings. The values below are throwaway and only reach the in-process fake."""

import os

os.environ.update(
    ODX_SECRET_KEY="test-only",
    ODX_PUBLIC_ORIGIN="https://app.example.test",
    ODX_OIDC_ISSUER="http://127.0.0.1:9",
    ODX_OIDC_CLIENT_ID="odometrix-test",
    ODX_OIDC_CLIENT_SECRET="test-only",
    ODX_OIDC_ALLOWED_GROUPS="",
    ODX_OIDC_TIMEOUT_SECONDS="1",
    ODX_OIDC_PROBE_SECONDS="1",
)

from config.settings import *  # noqa: E402, F403
