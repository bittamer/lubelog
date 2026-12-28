#!/usr/bin/env bash
# Release build with both renderers, no CDN and content-hashed files.
set -euo pipefail
cd "$(dirname "$0")/.."
flutter build web --wasm --release --no-web-resources-cdn --web-content-hash "$@"
id=$(sha256sum build/web/precache_manifest.json | cut -c1-12)
sed -i "s/BUILD_ID/$id/" build/web/sw.js
echo "Build $id"
