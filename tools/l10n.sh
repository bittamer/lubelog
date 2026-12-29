#!/usr/bin/env bash
# Generate the Dart strings from frontend/lib/core/l10n/arb.
#   tools/l10n.sh           regenerate
#   tools/l10n.sh --check   change nothing and fail if they are stale or a translation is missing
set -euo pipefail
cd "$(dirname "$0")/../frontend"
committed=lib/core/l10n/generated
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
flutter gen-l10n --arb-dir=lib/core/l10n/arb --template-arb-file=strings_en.arb --output-dir="$work/generated" \
  --output-localization-file=strings.dart --output-class=Strings --no-nullable-getter \
  --untranslated-messages-file="$work/missing.json" >/dev/null
dart format --page-width=120 --output=write "$work/generated" >/dev/null
if [ "$(tr -d '[:space:]' <"$work/missing.json")" != '{}' ]; then
  echo "Some strings are not translated:" >&2
  cat "$work/missing.json" >&2
  exit 1
fi
case "${1:-}" in
  --check)
    diff -ru "$committed" "$work/generated" || { echo "The strings are stale. Run tools/l10n.sh." >&2; exit 1; }
    ;;
  '')
    mkdir -p "$committed"
    cp "$work"/generated/*.dart "$committed/"
    ;;
  *) echo "usage: tools/l10n.sh [--check]" >&2; exit 2 ;;
esac
