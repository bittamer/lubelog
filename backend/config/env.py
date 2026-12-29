"""Read deployment settings from the environment and explain what is wrong with them."""

import os
from collections.abc import Collection
from urllib.parse import urlsplit

from django.core.exceptions import ImproperlyConfigured


def required(name: str) -> str:
    value = os.environ.get(name, "")
    if not value:
        raise ImproperlyConfigured(f"Set {name}. See .env.example.")
    return value


def choice(name: str, default: str, allowed: Collection[str]) -> str:
    value = os.environ.get(name) or default
    if value not in allowed:
        raise ImproperlyConfigured(f"{name} must be one of: {', '.join(allowed)}.")
    return value


def positive_int(name: str, default: int) -> int:
    raw = os.environ.get(name) or str(default)
    if not raw.isdecimal() or int(raw) == 0:
        raise ImproperlyConfigured(f"{name} must be a whole number above zero.")
    return int(raw)


def public_origin(name: str) -> str:
    """The one web and API origin. Plain HTTP is accepted only on this computer."""
    value = _web_address(name)
    parts = urlsplit(value)
    if value != f"{parts.scheme}://{parts.netloc}":
        raise ImproperlyConfigured(f"{name} must hold only a scheme, host and optional port.")
    return value


def issuer(name: str) -> str:
    """The identity provider's address, which may include a path."""
    value = _web_address(name)
    if any(mark in value for mark in "?#") or "/.well-known/" in value or len(value) > 255:
        raise ImproperlyConfigured(f"{name} must be the issuer itself, without a query.")
    return value


def _web_address(name: str) -> str:
    value = required(name).rstrip("/")
    parts = urlsplit(value)
    if parts.scheme not in {"http", "https"} or not parts.hostname or "@" in parts.netloc:
        raise ImproperlyConfigured(f"{name} must look like https://garage.example.com.")
    loopback = parts.hostname in {"localhost", "127.0.0.1"} or parts.hostname.endswith(".localhost")
    if parts.scheme == "http" and not loopback:
        raise ImproperlyConfigured(f"{name} must use https unless the host is localhost.")
    return value
