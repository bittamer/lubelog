#!/usr/bin/env bash
# Keep contracts/openapi.yaml and the generated Dart client in step with Django.
#   tools/api.sh           regenerate both
#   tools/api.sh --check   change nothing and fail if either is stale
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cd "$root/backend"
DJANGO_SETTINGS_MODULE=tests.settings uv run --locked \
  python manage.py spectacular --validate --fail-on-warn --file "$work/openapi.yaml"

case "${1:-}" in
  --check)
    diff -u "$root/contracts/openapi.yaml" "$work/openapi.yaml" ||
      { echo "contracts/openapi.yaml is stale. Run tools/api.sh." >&2; exit 1; }
    cd "$root/frontend"
    dart run swagger_parser --check ||
      { echo "The Dart client is stale. Run tools/api.sh." >&2; exit 1; }
    echo "The schema and the Dart client are current."
    ;;
  '')
    cp "$work/openapi.yaml" "$root/contracts/openapi.yaml"
    cd "$root/frontend"
    dart run swagger_parser
    ;;
  *) echo "usage: tools/api.sh [--check]" >&2; exit 2 ;;
esac
