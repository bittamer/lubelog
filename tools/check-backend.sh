#!/usr/bin/env bash
# Formatting, lint, types and behavior tests for Django. The tests use a real PostgreSQL.
set -euo pipefail
export PYTHONDONTWRITEBYTECODE=1
cd "$(dirname "$0")/../backend"
uv sync --locked --quiet
uv run --locked ruff format --config pyproject.toml --check . ../tools/e2e ../tools/pocket_id \
  ../tools/pwa_upgrade ../tools/proxy ../tools/replication ../tools/check_deployment.py \
  ../tools/upgrade.py ../fixtures
uv run --locked ruff check . ../fixtures
# The allowed character is the apostrophe the app itself shows.
uv run --locked ruff check --config pyproject.toml --extend-ignore S \
  --config "lint.allowed-confusables = ['’']" ../tools/e2e ../tools/pocket_id ../tools/proxy \
  ../tools/pwa_upgrade ../tools/replication ../tools/check_deployment.py ../tools/upgrade.py
uv run --locked mypy .
../tools/with-postgres.sh uv run --locked pytest "$@"
