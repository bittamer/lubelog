#!/usr/bin/env bash
# Playwright's WebKit is built for Ubuntu 24.04. On another distribution this makes a
# private copy with the two missing libraries. Nothing is installed system-wide.
# Usage: tool/webkit_libs.sh <playwright webkit directory> <new empty target directory>
set -euo pipefail
source=$(realpath "$1"); mkdir -p "$2"; target=$(realpath "$2")
[ -z "$(ls -A "$target")" ] || { echo "$target is not empty" >&2; exit 1; }
mirror=https://archive.ubuntu.com/ubuntu
mkdir "$target/packages" "$target/libs"
for suite in noble-updates noble; do
  curl --fail --silent --show-error "$mirror/dists/$suite/main/binary-amd64/Packages.gz" | gunzip > "$target/packages/$suite" &
done
wait
for package in libicu74 libxml2; do
  read -r file sum < <(awk -v name="$package" 'BEGIN { RS = ""; FS = "\n" }
    $1 == "Package: " name { for (i = 2; i <= NF; i++) { if ($i ~ /^Filename: /) f = substr($i, 11); if ($i ~ /^SHA256: /) s = substr($i, 9) } print f, s; exit }' \
    "$target/packages/noble-updates" "$target/packages/noble")
  curl --fail --silent --show-error --output "$target/packages/$package.deb" "$mirror/$file"
  echo "$sum  $target/packages/$package.deb" | sha256sum --check --quiet
  bsdtar -xOf "$target/packages/$package.deb" data.tar.zst | bsdtar -xf - -C "$target/libs"
done
cp -a --reflink=auto "$source" "$target/webkit"
cp -a "$target"/libs/usr/lib/x86_64-linux-gnu/*.so* "$target/webkit/minibrowser-wpe/sys/lib/"
echo "export WEBKIT_PATH=$target/webkit/pw_run.sh"
