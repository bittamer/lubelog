# Pocket ID v3 sign-in prototype

Disposable M0 evidence for [issue #4](https://github.com/bittamer/lubelog/issues/4). A Flutter Web client and Django share one origin and sign in through a real, isolated Pocket ID v3.5.0. The code answers feasibility questions and is not a base for M1. The screens borrow Signal orange colors and are not a design proposal.

## Result

**Go.** Django with Authlib and server-side sessions meets the access rules with Pocket ID v3. Results from 2026-12-28 are in [evidence/results.md](evidence/results.md).

| Acceptance criterion | Checked against real Pocket ID | Checked against a misbehaving fake |
| --- | --- | --- |
| Discovery, return, reload, sign-out | Passkey round trip, second tab, local and provider sign-out | PKCE, nonce, state, open redirects |
| Recovery from expiration | Unsaved text returns to the same account and page | Idle, sliding and absolute limits |
| Issuer and subject identity | Email and name change keep the account | Same email or same subject elsewhere stays separate |
| Denied access | Cancel, group policy, group scope withheld, disabled account | Group rule creates no account |
| Provider outage | Stopped, frozen, stopped during callback, signing key replaced | Hanging port, cached discovery |
| Setup without credentials | Every secret is random and deleted on exit | Test constants reach only the fake |

## How it works

1. Flutter posts to `/api/v1/auth/login`. Django checks that the provider answers, stores state, nonce and PKCE verifier in the session and returns the authorization URL.
2. Pocket ID returns to `/auth/callback`. Authlib validates the response and Django finds the account by issuer and subject, or creates it with a personal garage.
3. The browser keeps an opaque HttpOnly cookie. Flutter never receives an OIDC token.
4. `/auth/backchannel-logout` ends app sessions when Pocket ID ends access.
5. `manage.py identity` lists and repairs identity links, revokes sessions and creates single-use recovery links. It adds no password form.

## Run it

Needs Flutter 3.50, uv, Docker and OpenSSL. Run from `prototypes/auth`.

```bash
(cd frontend && flutter build web --release --csp --no-web-resources-cdn --no-source-maps)

(cd backend && uv run pytest)
(cd frontend && flutter analyze && flutter test)
uv run --project backend ruff check . && uv run --project backend ruff format --check .

# Browsers go to a private directory so other projects keep theirs.
export PLAYWRIGHT_BROWSERS_PATH="$HOME/.cache/odometrix-auth-browsers"
uv run --project backend playwright install chromium firefox webkit
uv run --project backend e2e/run.sh

# A stack to click through. It prints one-time login codes for two synthetic people.
uv run --project backend python e2e/stack.py
```

`run.sh` starts one Pocket ID and one app per file, all in parallel, and takes about 90 seconds. Set `ODX_SCREENSHOTS=<dir>` to save screens. To repeat the backend tests on PostgreSQL, set `ODX_DATABASE_URL` to an empty disposable database server. WebKit needs Ubuntu libraries, so on other distributions use Playwright's container or supply ICU 74 and libxml2.

Everything listens on loopback. Pocket ID runs from an image pinned by digest, read-only and without capabilities, with its external lookups turned off. `app.localhost` and `id.localhost` are different sites to a browser, so the return trip exercises SameSite cookies.

## Pocket ID client settings

| Setting | Value |
| --- | --- |
| Callback URL | `https://<app>/auth/callback` |
| Logout callback URL | `https://<app>/signed-out` |
| Back-channel logout URL | `https://<app>/auth/backchannel-logout` |
| Public client | Off |
| PKCE | On |
| Allowed groups | Optional. Prefer this over the app-side group rule. |

The app needs the issuer, client ID and client secret through its environment. See [settings.py](backend/config/settings.py).

## What Pocket ID v3 does that matters here

- **Refusals by group stay on Pocket ID.** The app hears `access_denied` only if the person chooses Cancel.
- **People can untick scopes at consent.** An app-side group rule must treat missing groups as a refusal. Restricting the client in Pocket ID avoids this.
- **Back can lead to a dead page.** After a sign-in where Pocket ID showed a page, such as first consent, browser Back opens its "Sign-in failed" page. The app cannot remove that entry. Sign-ins that pass straight through do not have this problem.
- **Local sign-out is shallow.** While the Pocket ID session lasts, the next sign-in asks for nothing. Shared devices need provider sign-out too.
- **Ended access reaches the app.** Signing out everywhere and disabling an account ended the app session within seconds. By source reading, natural expiry of a Pocket ID session sends nothing, so it does not cut a 30-day app session short.
- **A crash can look like a hang.** After a kill, Pocket ID held its port for more than 55 seconds without serving. Its log says up to 90. After a clean stop it was ready in 0.5 seconds.
- **The admin API moved** to `/api/admin/...`. Automation written for v2 fails with 404.

## Recommendations for M1

1. Use Authlib 1.10 with Django sessions. Of the alternatives read, mozilla-django-oidc 5.0.2 has no discovery or issuer check. django-allauth 65.23 has discovery and back-channel logout, but keys accounts by a configured provider ID rather than the issuer and does not check a nonce.
2. Require back-channel logout in the Pocket ID guide. Without it, a disabled person keeps access until the app session ends.
3. Probe the provider before redirecting. Authlib caches discovery, so without a probe an outage sends people to a dead page. This prototype had that defect until the end-to-end run exposed it.
4. Build callback and logout URLs from one configured origin, never from request headers.
5. Keep unsent work keyed by account. The prototype proves the rule with one text field. Join it with the queue from issue #3.
6. Decide the absolute session limit. The access rules leave it open. The prototype uses 180 days, and 1 hour idle with 12 hours absolute on shared devices.
7. Offer "Sign out of Pocket ID too" as the default on shared devices.
8. Bundle fonts and build with `--csp --no-web-resources-cdn`. Flutter otherwise fetches fonts and CanvasKit from Google.
9. Turn on Flutter semantics in browser tests and type through the keyboard. Playwright's `fill()` can miss Flutter's text editing.

## Limits

- **No phone was tested.** The Android emulator did not boot on this host and no iOS simulator is available here. Installed PWAs, iOS Safari and real authenticators remain open. WebKit on Linux is not iOS Safari.
- Passkeys used Chromium's virtual authenticator with Pocket ID's real ceremony. Firefox and WebKit used login codes.
- TLS ran through nginx with a throwaway authority, not Nginx Proxy Manager, Tailscale or a public certificate. Python 3.13 rejects a private authority without a key usage extension.
- Pocket ID ran only as 3.5.0 on SQLite with rate limiting off. Other v3 releases, PostgreSQL storage and high availability were not tried.
- End-to-end runs used SQLite for the app. The backend tests also ran on PostgreSQL 17, including parallel first sign-ins.
- Session revocation scans every session row. That suits one garage installation. A session list needs an index table.
- The ID token stays in the server-side session row for provider sign-out and passes through the browser's address in that one redirect.
- Not built: local and hybrid sign-in modes, Django Admin, a session list, rate limits, OpenAPI, cached offline access and type checking with mypy.
