#!/usr/bin/env bash
# Fetch SQLite for the browser and Drift's worker into frontend/.dart_tool/web-assets, unless they
# are there already. Their checksums are pinned in frontend/web-assets.sha256, and the versions
# belong to drift and sqlite3 in frontend/pubspec.yaml. Change all of them together, with the names
# in frontend/lib/core/storage/open_storage_web.dart.
set -euo pipefail
cd "$(dirname "$0")/../frontend"
pins=$PWD/web-assets.sha256
mkdir -p .dart_tool/web-assets
cd .dart_tool/web-assets
sha256sum --check --status "$pins" 2>/dev/null && exit 0
work=$(mktemp -d .fetch.XXXXXX)
trap 'rm -rf "$work"' EXIT
fetch() { curl --fail --silent --show-error --location --retry 3 --output "$work/$1" "$2"; }
fetch sqlite3.fec1762150ee.wasm \
  https://github.com/simolus3/sqlite3.dart/releases/download/sqlite3-3.9.4/sqlite3.wasm
fetch drift_worker.cebb509de894.js \
  https://github.com/simolus3/drift/releases/download/drift-2.36.0/drift_worker.js
(cd "$work" && sha256sum --check "$pins")
mv "$work"/*.wasm "$work"/*.js .
