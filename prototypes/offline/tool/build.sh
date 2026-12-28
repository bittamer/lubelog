#!/usr/bin/env bash
# Fetches the pinned SQLite and Drift web assets, then builds a self-contained bundle.
set -euo pipefail
cd "$(dirname "$0")/.."

fetch() { # file, sha256, url
  if ! echo "$2  web/$1" | sha256sum --check --status 2>/dev/null; then
    curl --fail --silent --show-error --location --output "web/$1" "$3"
    echo "$2  web/$1" | sha256sum --check
  fi
}
fetch sqlite3.wasm fec1762150ee9d59a31c164b3b045fdf03f21e11420cb23c6ab174170e7918ca \
  https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-3.9.4/sqlite3.wasm &
fetch drift_worker.js cebb509de894b51b0d3afb424a4c7576de42f0b0929a2f9fa83711fc029ff46d \
  https://github.com/simolus3/drift/releases/download/drift-2.36.0/drift_worker.js &
wait -n; wait -n

# The default build loads CanvasKit from a CDN, which cannot start offline.
flutter build web --release --no-web-resources-cdn --no-wasm-dry-run
node tool/precache.mjs
