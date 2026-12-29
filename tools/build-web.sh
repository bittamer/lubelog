#!/usr/bin/env bash
# Build the Flutter app into frontend/build/web, ready for Django to serve.
set -euo pipefail
cd "$(dirname "$0")/../frontend"
flutter pub get --enforce-lockfile
../tools/web-assets.sh
rm -rf build/web
flutter build web --release --no-pub --wasm --csp --no-web-resources-cdn --no-source-maps --web-content-hash

# Flutter leaves the renderer unhashed. Name its directory after the engine instead, so the files
# can be cached for good and an update never mixes versions.
cd build/web
engine=$(grep -o '"engineRevision":"[0-9a-f]\{40\}"' flutter_bootstrap.js | grep -o '[0-9a-f]\{40\}')
mv canvaskit "canvaskit-$engine"
sed -i "s#'canvaskit/'#'canvaskit-$engine/'#" flutter_bootstrap.js
grep -q "'canvaskit-$engine/'" flutter_bootstrap.js
# SQLite, its worker and PDF.js, served from here like everything else. The app asks for these exact
# names, or for the directory they are in.
while read -r _ name; do
  grep -q "'${name%%/*}'" ../../lib/core/storage/open_storage_web.dart ../../lib/app/platform/pdf_web.dart ||
    { echo "Neither open_storage_web.dart nor pdf_web.dart names $name" >&2; exit 1; }
  install -D --mode 644 "../../.dart_tool/web-assets/$name" "$name"
done <../../web-assets.sha256
# Flutter's own list predates the rename above and cannot serve the worker below.
rm -f precache_manifest.json flutter_service_worker.js
find . -name '*.symbols' -delete
rm -f .last_build_id flutter.js.map
sed -i '/^\/\/# sourceMappingURL=/d' flutter_bootstrap.js flutter.js

# Flutter hashes everything except the two boot scripts. Name their content in the page that loads
# them, so a page and a worker from different builds never mix files.
for script in boot.js flutter_bootstrap.js; do
  sed -i "s#src=\"$script\"#src=\"$script?v=$(sha256sum "$script" | cut -c1-12)\"#" index.html
  grep -q "src=\"$script?v=" index.html
done

# Tell the service worker which build this is and which files an offline launch may need. License
# texts, the version file and the unused loader stay out.
files=$(find . -type f ! -name sw.js ! -name index.html ! -name version.json ! -name flutter.js \
  ! -name 'NOTICES*' ! -name 'OFL*' ! -name boot.js ! -name flutter_bootstrap.js -printf '%P\n' | LC_ALL=C sort)
files=$(printf '%s\n' '' $(grep -o '[a-z_]*\.js?v=[0-9a-f]*' index.html) $files | sed "s/.*/'&'/" | paste -sd,)
build=$(find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum | cut -c1-12)
sed -i -e "s#'__FILES__'#$files#" -e "s#__BUILD__#$build#" sw.js
if grep -q '__FILES__\|__BUILD__' sw.js; then echo "sw.js was not filled in" >&2; exit 1; fi
grep -q "'canvaskit-$engine/skwasm.wasm'" sw.js
