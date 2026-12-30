#!/usr/bin/env bash
# Regenerate or check the synthetic legacy sources in fixtures/legacy, LiteDB files included.
#   tools/legacy-fixtures.sh           rewrite everything
#   tools/legacy-fixtures.sh --check   change nothing and fail if anything is stale
# Needs Docker for the LiteDB files and for lubelogger.json, because only .NET can write the first
# and run the calculations of the frozen application for the second. The PostgreSQL scripts, media
# and facts need Python alone, and tools/check-backend.sh checks those.
set -euo pipefail
cd "$(dirname "$0")/.."
mode=write
case "${1:-}" in
  --check) mode=check ;;
  '') ;;
  *) echo "usage: tools/legacy-fixtures.sh [--check]" >&2; exit 2 ;;
esac
# The frozen legacy application. See docs/architecture.md.
legacy=b515838bf084d5c26a759b1d33ed476df6d93db8
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

python3 fixtures/legacy/generate.py ${1:+"$1"}
python3 fixtures/legacy/generate.py --documents >"$work/documents.json"
mkdir "$work/build"
cp fixtures/legacy/litedb/Fixtures.csproj fixtures/legacy/litedb/Program.cs "$work/build"
git archive "$legacy" Enum Models External/Interfaces Logic/VehicleLogic.cs \
  Helper/{Config,Gas,Reminder,Static}Helper.cs |
  tar --extract --directory "$work/build"
mkdir "$work/out"
for source in primary sparse; do
  mkdir -p "$work/out/$source/data"
  if [ "$mode" = check ]; then
    cp "fixtures/legacy/$source/data/cartracker.db" "$work/out/$source/data/"
    cp "fixtures/legacy/$source/lubelogger.json" "$work/out/$source/"
  fi
done
docker run --rm --user "$(id -u):$(id -g)" --env HOME=/tmp --env DOTNET_NOLOGO=1 \
  --env DOTNET_CLI_TELEMETRY_OPTOUT=1 --env TZ=UTC --volume "$work:/work" --workdir /work/build \
  mcr.microsoft.com/dotnet/sdk:10.0 dotnet run -- "$mode" /work/documents.json /work/out
if [ "$mode" = write ]; then
  for source in primary sparse; do
    install -D --mode 644 "$work/out/$source/data/cartracker.db" \
      "fixtures/legacy/$source/data/cartracker.db"
    install --mode 644 "$work/out/$source/lubelogger.json" "fixtures/legacy/$source/"
  done
  python3 fixtures/legacy/generate.py --record-litedb
fi
