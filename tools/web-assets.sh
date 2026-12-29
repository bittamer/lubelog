#!/usr/bin/env bash
# Fetch SQLite for the browser, Drift's worker and PDF.js into frontend/.dart_tool/web-assets, unless
# they are there already. Their checksums are pinned in frontend/web-assets.sha256. The versions of the
# first two belong to drift and sqlite3 in frontend/pubspec.yaml. Change all of them together, with the
# names in frontend/lib/core/storage/open_storage_web.dart and frontend/lib/app/platform/pdf_web.dart.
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
# The build for older browsers, and the decoders for two picture formats scanners put into PDFs.
pdfjs=pdfjs-6.5.438
mkdir "$work/$pdfjs"
source=https://cdn.jsdelivr.net/npm/pdfjs-dist@${pdfjs#pdfjs-}
fetch $pdfjs/pdf.js "$source/legacy/build/pdf.min.mjs"
fetch $pdfjs/pdf.worker.js "$source/legacy/build/pdf.worker.min.mjs"
fetch $pdfjs/jbig2.wasm "$source/wasm/jbig2.wasm"
fetch $pdfjs/openjpeg.wasm "$source/wasm/openjpeg.wasm"
(cd "$work" && sha256sum --check "$pins")
rm -rf ./*.wasm ./*.js pdfjs-*
mv "$work"/* .
