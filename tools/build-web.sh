#!/usr/bin/env bash
# Build the Flutter app into frontend/build/web, ready for Django to serve.
set -euo pipefail
cd "$(dirname "$0")/../frontend"
flutter pub get --enforce-lockfile
rm -rf build/web
flutter build web --release --no-pub --wasm --csp --no-web-resources-cdn --no-source-maps --web-content-hash

# Flutter leaves the renderer unhashed. Name its directory after the engine instead, so the files
# can be cached for good and an update never mixes versions.
cd build/web
engine=$(grep -o '"engineRevision":"[0-9a-f]\{40\}"' flutter_bootstrap.js | grep -o '[0-9a-f]\{40\}')
mv canvaskit "canvaskit-$engine"
sed -i "s#'canvaskit/'#'canvaskit-$engine/'#" flutter_bootstrap.js
grep -q "'canvaskit-$engine/'" flutter_bootstrap.js
# The service worker that needs this list comes later and has to know the renamed directory.
rm -f precache_manifest.json flutter_service_worker.js
find . -name '*.symbols' -delete
rm -f .last_build_id flutter.js.map
sed -i '/^\/\/# sourceMappingURL=/d' flutter_bootstrap.js flutter.js
