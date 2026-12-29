# Run Odometrix locally

You need Docker with Compose 2.24 or newer. The first build downloads the pinned Flutter SDK and takes several minutes. The image stays on this computer. Compose never pulls or pushes it.

## Start

```sh
tools/init-env.sh           # writes .env with fresh secrets, never overwrites one
docker compose build
docker compose up --detach --wait
```

Before the first start, open `.env` and check two settings:

- `ODX_PUBLIC_ORIGIN` is the exact address people open. It must use HTTPS unless the host is `localhost`. Every other host name is refused.
- `ODX_AUTH_MODE` is `local`, `hybrid` or `oidc`.

The web process migrates the database, then serves the app and its API at `ODX_PUBLIC_ORIGIN`, by default <http://localhost:8080>. PostgreSQL has no published port.

## Install on a phone

Open the app in Chrome on Android or Safari on iOS and add it to the home screen. Browsers allow this only over HTTPS or on `localhost`. After one complete visit the app also opens without a connection. Until offline records arrive it then shows that Odometrix can't be reached.

Language, units and appearance are kept in each browser. Account settings come later.

## Create the first administrator

No sign-up page or endpoint exists in any mode. Create the first account with an operator command:

```sh
docker compose exec web python manage.py bootstrap_admin --username owner --display-name "Your name"
```

It asks for the password twice. Passwords need at least 12 characters. For unattended setup, send the password through standard input instead, so it stays out of process lists and shell history:

```sh
docker compose exec -T web python manage.py bootstrap_admin --username owner --password-stdin < password-file
```

`ODX_BOOTSTRAP_USERNAME` and `ODX_BOOTSTRAP_PASSWORD` also work when set for that one command. Keep them out of `.env`.

The command runs once. If any administrator exists, it changes nothing and exits with an error. Add `--if-missing` to make repeated setup scripts succeed instead. It never promotes or edits an existing account.

An administrator runs the installation. That role gives no access to another person's vehicles.

## Sign-in modes

| Mode | Passwords | First administrator |
| --- | --- | --- |
| `local` | Accepted | `bootstrap_admin` asks for a password. |
| `hybrid` | Accepted, beside one OIDC provider | The same as `local`. |
| `oidc` | Refused | `bootstrap_admin` creates the account without a password and refuses one if supplied. |

**OIDC sign-in is not built yet.** [Issue #6](https://github.com/bittamer/lubelog/issues/6) adds it. Until then `hybrid` behaves like `local`, and nobody can sign in to an `oidc` installation. To change mode, edit `.env` and run `docker compose up --detach --wait`. Moving to `oidc` ends every session that began with a password.

## Sessions

The browser holds an opaque HttpOnly cookie. Sessions live in PostgreSQL. One ends after 30 days without use, and after 180 days in any case. Change these with `ODX_SESSION_IDLE_DAYS` and `ODX_SESSION_ABSOLUTE_DAYS`.

## Stop or start over

```sh
docker compose down             # keeps the database
docker compose down --volumes   # deletes the database and every account in it
```

A new `ODX_DB_PASSWORD` in `.env` does not reach an existing database volume. Change the PostgreSQL role as well.

## Checks

Development also needs Flutter 3.50.2 and [uv](https://docs.astral.sh/uv/). All checks run on your computer.

| Command | Checks |
| --- | --- |
| `tools/check-backend.sh` | Ruff, mypy, and pytest against a disposable PostgreSQL |
| `tools/api.sh --check` | The OpenAPI schema is valid, and the committed schema and Dart client match Django |
| `tools/check-frontend.sh` | Dart formatting, translations, analysis, widget tests and goldens |
| `tools/e2e.sh` | Builds the image, starts a disposable installation, bootstraps it and drives it with a phone-sized Chromium |
| `tools/check.sh` | All of the above |

After changing an endpoint, run `tools/api.sh` and commit `contracts/openapi.yaml` with the client. After changing text in `frontend/lib/core/l10n/arb/`, run `tools/l10n.sh` and commit the generated files. After an intended visual change, run `flutter test --update-goldens` in `frontend/` and compare the images with the [sign-in](design/auth-signin.html) and [app shell](design/app-shell.html) mockups.

The browser test needs Chromium. Run `uv run --project backend --group e2e playwright install chromium` once, or set `CHROMIUM_PATH`.
