#!/usr/bin/env bash
# Create .env with fresh random secrets. Never touches an existing one.
set -euo pipefail
cd "$(dirname "$0")/.."
target=${1:-.env}
umask 077
set -o noclobber
secret() { head -c 48 /dev/urandom | base64 --wrap 0 | tr '+/' '-_'; }
contents=$(sed -e "s|^ODX_SECRET_KEY=$|ODX_SECRET_KEY=$(secret)|" \
  -e "s|^ODX_DB_PASSWORD=$|ODX_DB_PASSWORD=$(secret)|" .env.example)
{ printf '%s\n' "$contents" >"$target"; } 2>/dev/null ||
  { echo "$target already exists or cannot be written. Nothing was changed." >&2; exit 1; }
echo "Wrote $target. Check ODX_PUBLIC_ORIGIN and ODX_AUTH_MODE before the first start."
