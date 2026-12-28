# Local verification, 2026-12-28

Linux 7.2 x86-64, Flutter 3.50.2, Dart 3.14.2, Python 3.13, Django 5.2.20, Authlib 1.10.0, joserfc 1.8.0, Playwright 1.66.1, Docker 29.9.2.

Pocket ID 3.5.0, `ghcr.io/pocket-id/pocket-id@sha256:020da8d8b8c851c068fde0aa57940dd4cf85570d0970288fe6b838870b54b72b`. GitHub build attestation verified for the release image.

Initial prototype results before the account-switch review.

| Check | Result |
| --- | --- |
| Backend tests, SQLite | 82 passed, 1 skipped. The skipped test needs PostgreSQL. |
| Backend tests, PostgreSQL 17 | 83 passed |
| Flutter widget tests | 11 passed |
| End-to-end against Pocket ID | 20 passed |
| Flutter analyze, Dart format, Ruff lint and format | Clean |
| Release web build | Built |

## End-to-end files

| File | Tests | Covers |
| --- | --- | --- |
| `test_round_trip.py` | 3 | Passkey enrolment and sign-in, consent, reload, second tab, both sign-outs, Back, shared device, no outside requests, no CSP violations |
| `test_reauthentication.py` | 1 | Fresh passkey ceremony before signing out other devices |
| `test_denial.py` | 6 | Cancel, Pocket ID group policy, three forged callbacks, profile change keeps the account |
| `test_group_rule.py` | 2 | App-side group refusal, groups withheld at consent |
| `test_outage.py` | 1 | Frozen and stopped provider, outage during callback, app restart, recovery link and its reuse, sign-out during outage, signing key replaced |
| `test_expiry.py` | 1 | Unsaved text across expiry, another account locked out of it |
| `test_provider_sessions.py` | 2 | Sign out everywhere and account disabled in Pocket ID |
| `test_tls_and_engines.py` | 4 | HTTPS proxy with `__Host-` cookies in Chromium, Firefox and WebKit, back-channel logout over TLS |

## Do the tests notice a broken check?

Nineteen security checks were removed one at a time from a private copy of the backend. The backend suite caught 17. The other two are covered twice: Authlib derives the expected issuer from the discovery URL, and the URL parser also rejects `//host` return paths.

## Screens

![Signed out, signed in, denied by Pocket ID, denied by Odometrix, outage and expired](screens.png)

## Account-switch review

After the isolation fixes, 83 SQLite tests passed with one PostgreSQL-only skip.
All 12 widget tests and five Chromium tests against Pocket ID 3.5.0 passed
(`test_expiry.py` and `test_round_trip.py`). The second expiry test switches
accounts in a second tab and checks that the stale tab cannot rename the new
owner’s garage. The first checks that discarding one owner’s changes preserves
the other owner’s draft. Drafts use separate local storage keys. They are
plaintext on the device. This prototype does not protect them from someone
with access to browser storage. PostgreSQL and the other engines were not
rerun after these changes.
