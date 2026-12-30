#!/usr/bin/env bash
# Rehearse docs/reverse-proxy.md on this computer. A disposable Docker network plays the tailnet.
# On it are a reverse proxy configured like Nginx Proxy Manager, an identity provider and a
# stranger. The gate and the installation run as they would on the application host. Names,
# certificates and secrets are synthetic, and everything is deleted on exit.
#   tools/rehearse-proxy.sh [--no-build] [pytest arguments]
# It needs port 80 and 443 free on every address. CHROMIUM_PATH selects a browser binary, and
# COMPOSE_FILE may name another image.
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1
cd "$(dirname "$0")/.."
umask 077
work=$(mktemp -d)
name="odometrix-proxy-$$"
unset "${!ODX_DB@}" "${!ODX_OIDC@}" ODX_SECRET_KEY ODX_BIND_ADDRESS
export COMPOSE_PROJECT_NAME=$name COMPOSE_ENV_FILES="$work/env" ODX_RIG="$work/rig"
export COMPOSE_FILE="${COMPOSE_FILE:-compose.yaml}:deploy/gate.yaml:tools/proxy/rig.yaml"

cleanup() {
  status=$?
  [ "$status" -eq 0 ] || docker compose logs --tail 40 || true
  docker compose down --volumes --timeout 5 >/dev/null 2>&1 || true
  docker rm --force "$name-provider" "$name-proxy" >/dev/null 2>&1 || true
  docker network rm "$name-tailnet" >/dev/null 2>&1 || true
  rm -rf "$work"
}
trap cleanup EXIT
fail() { echo "$*" >&2; exit 1; }

# Containers of other users read these, so only the directory above keeps them private.
mkdir -m 755 "$ODX_RIG"
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 2 \
  -subj "/CN=Odometrix rehearsal" -addext "keyUsage=critical,keyCertSign" \
  -keyout "$work/ca.key" -out "$ODX_RIG/ca.crt" 2>/dev/null
openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 2 \
  -CA "$ODX_RIG/ca.crt" -CAkey "$work/ca.key" -subj "/CN=garage.odometrix.test" \
  -addext "basicConstraints=critical,CA:FALSE" -addext "authorityKeyIdentifier=keyid" \
  -addext "subjectAltName=DNS:garage.odometrix.test,DNS:careless.odometrix.test,DNS:id.pocket.test" \
  -keyout "$ODX_RIG/leaf.key" -out "$ODX_RIG/leaf.crt" 2>/dev/null
cp deploy/gate.conf.template tools/proxy/proxy.conf.template tools/proxy/provider.py tools/check_deployment.py "$ODX_RIG"
cp -r backend/tests "$ODX_RIG/tests"
chmod -R a+rX "$ODX_RIG"

docker network create "$name-tailnet" >/dev/null
ODX_TAILNET_ADDRESS=$(docker network inspect --format '{{(index .IPAM.Config 0).Gateway}}' "$name-tailnet")
ODX_PORT=$(python3 -c 'import socket; s = socket.socket(); s.bind(("", 0)); print(s.getsockname()[1])')
export ODX_TAILNET_ADDRESS ODX_PORT ODX_PUBLIC_ORIGIN=https://garage.odometrix.test
export ODX_AUTH_MODE=oidc ODX_OIDC_ISSUER=https://id.pocket.test
export ODX_OIDC_CLIENT_ID=odometrix-tests ODX_OIDC_CLIENT_SECRET=synthetic
docker run --detach --name "$name-proxy" --network "$name-tailnet" --tmpfs /tmp \
  --publish "$ODX_TAILNET_ADDRESS:80:80" --publish "$ODX_TAILNET_ADDRESS:443:443" \
  --add-host garage.odometrix.test:127.0.0.1 --env ODX_TAILNET_ADDRESS --env ODX_PORT \
  --volume "$ODX_RIG:/rig:ro" \
  --volume "$ODX_RIG/proxy.conf.template:/etc/nginx/templates/default.conf.template:ro" \
  nginx:1.29-alpine >/dev/null
ODX_PROXY_ADDRESS=$(docker inspect \
  --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "$name-proxy")

# Without the proxy's address nothing starts.
tools/init-env.sh "$work/env" >/dev/null
if docker compose config --quiet 2>/dev/null; then fail "The gate accepts no proxy address"; fi
export ODX_PROXY_ADDRESS

if [ "${1:-}" = --no-build ]; then shift; else docker compose build; fi
image=$(docker compose config --format json |
  python3 -c 'import json, sys; print(json.load(sys.stdin)["services"]["web"]["image"])')
docker run --detach --name "$name-provider" --network "container:$name-proxy" --read-only \
  --volume "$ODX_RIG:/rig:ro" --env PYTHONPATH=/rig --env REQUESTS_CA_BUNDLE=/rig/ca.crt \
  --entrypoint python "$image" /rig/provider.py >/dev/null
docker compose up --detach --wait --wait-timeout 120

export ODX_RIG_IMAGE=$image ODX_E2E_ORIGIN=$ODX_PUBLIC_ORIGIN ODX_E2E_PASSWORD=unused
uv run --project backend --locked --group e2e \
  pytest --config-file tools/proxy/pytest.ini tools/proxy "$@"
