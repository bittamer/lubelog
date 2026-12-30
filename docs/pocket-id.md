# Sign in with Pocket ID

Odometrix signs people in through one OpenID Connect provider. This guide uses [Pocket ID](https://pocket-id.org) v3 and was tested with 3.5.0. Any provider with discovery, PKCE and signed ID tokens should work, but no other one has been tested.

Replace `https://garage.example.com` with your `ODX_PUBLIC_ORIGIN` and `https://id.example.com` with the address of Pocket ID.

## Create the client in Pocket ID

Add an OIDC client with these settings:

| Setting | Value |
| --- | --- |
| Callback URL | `https://garage.example.com/auth/callback` |
| Logout callback URL | `https://garage.example.com/signed-out` |
| Back-channel logout URL | `https://garage.example.com/auth/backchannel-logout` |
| Public client | Off |
| PKCE | On |
| Allowed groups | Optional. See [Limit who may sign in](#limit-who-may-sign-in). |

**Set the back-channel logout URL.** Without it, somebody you disable in Pocket ID stays signed in to Odometrix until their session ends, which can take 180 days.

## Configure Odometrix

Edit `.env`, then run `docker compose up --detach --wait`:

| Setting | Value |
| --- | --- |
| `ODX_AUTH_MODE` | `hybrid` or `oidc` |
| `ODX_OIDC_ISSUER` | `https://id.example.com`. It must use HTTPS unless the host is `localhost`. |
| `ODX_OIDC_CLIENT_ID` | From the Pocket ID client |
| `ODX_OIDC_CLIENT_SECRET` | From the Pocket ID client. Keep it out of Git. |
| `ODX_OIDC_ALLOWED_GROUP` | Optional. One group name. |
| `ODX_OIDC_PROVIDER_NAME` | Optional. The name on the sign-in button, `Pocket ID` by default. |

The server refuses to start in `hybrid` or `oidc` mode without the issuer, client ID and secret. Local mode ignores them.

| Mode | Sign-in screen | Sessions that end when you switch to it |
| --- | --- | --- |
| `local` | Password | Those begun through Pocket ID |
| `hybrid` | Pocket ID first, password below | None |
| `oidc` | Pocket ID only | Those begun with a password |

Changing the issuer ends every session begun through the old one.

## Create an administrator

Create the first administrator before anyone signs in. Copy that person's user ID from Pocket ID, which is the subject it sends:

```sh
docker compose exec web python manage.py bootstrap_admin --username owner --oidc-subject <user-id>
```

In `oidc` mode this account has no password. In `hybrid` mode the command also asks for one.

The command cannot link an existing account. If the person has already signed in through Pocket ID, it creates nothing. Use the commands below instead.

## Accounts

The first sign-in creates an account and its personal garage. Later sign-ins return to both, on any device.

Odometrix recognizes a person by issuer and subject only. A new name or email at Pocket ID updates the account and never splits it. An equal email never joins two accounts, so somebody with a local account who signs in through Pocket ID gets a second, separate one.

The name shown is the first and last name from Pocket ID. The username is copied once. If it is taken, the new account gets a random ending.

## Link and repair accounts

Nothing is linked automatically. An operator does it by user ID, with these commands after `docker compose exec web python manage.py`:

```sh
identity list
identity link --username sari --subject <user-id>
identity unlink --username sari --subject <user-id>
```

After Pocket ID was set up again, everybody has a new user ID. Whoever signs in then gets a second, empty account. Add `--move` to take the new ID from that account and give it to the old one. Sessions of the second account that began through Pocket ID end, and it keeps its garage. `--issuer` names an issuer other than `ODX_OIDC_ISSUER`.

## Confirm who you are

Sensitive actions ask Pocket ID to check again. It asks for a passkey even while it remembers the person, so **everybody needs a passkey**, not only a login code. Confirming with another Pocket ID account is refused and leaves the session here as it was.

## When Pocket ID is down

Open sessions go on. An administrator without one gets in with a [recovery link](local-setup.md#recover-access) from the server. No password or permanent second sign-in is needed.

## Limit who may sign in

**New accounts** at `/admin/` decides whether a first sign-in creates an account. When it is closed, an administrator adds each person there with their user ID from Pocket ID. People who already have an account are not affected.

Prefer **Allowed groups** on the Pocket ID client. Pocket ID then refuses other people itself, and nobody has to share their groups.

`ODX_OIDC_ALLOWED_GROUP` makes Odometrix check instead. It asks for the person's groups at sign-in and refuses anyone outside that group without creating an account. People can untick groups on the Pocket ID consent screen. That counts as a refusal too. Removing somebody from the group takes effect at their next sign-in and does not end a running session.

## Sign out

**Sign out** ends the session on this device in Odometrix. While Pocket ID still remembers the person, the next sign-in asks for nothing. **Sign out of Pocket ID too** ends both. Use it on shared devices.

Signing somebody out everywhere, or disabling them, in Pocket ID ends their Odometrix sessions within seconds.

## Network and proxy

- The web container must reach the issuer's address, and Pocket ID must reach `ODX_PUBLIC_ORIGIN` for back-channel logout. If either name resolves only on your private network, check it from inside the containers.
- Callback and logout addresses always come from `ODX_PUBLIC_ORIGIN`, never from forwarded headers. It must match the address people open.
- The [reverse proxy guide](reverse-proxy.md) has the proxy settings and a check of the callback.
- The proxy must pass `/auth/` and `/signed-out` to Odometrix like every other path.
- Certificates must be trusted by the web container. A private certificate authority is not supported yet.

## When it does not work

The sign-in screen says what happened. `docker compose logs web` has the detail, without tokens.

| Message | Likely cause |
| --- | --- |
| Can't reach Pocket ID | It is down, the web container cannot resolve or trust its address, or `ODX_OIDC_ISSUER` differs from the issuer it announces. |
| Couldn't verify the answer | The client secret is wrong, or the clocks differ by more than two minutes. |
| That was a different account | Somebody else is signed in at Pocket ID in this browser. |
| That sign-in expired | It took over an hour, or finished in another browser. |
| New accounts are closed here | Nobody added this person, and **New accounts** at `/admin/` is closed. |
| Isn't allowed in here | The group rule refused the person. |
| Pocket ID shows its own error | The callback URL does not match, or the client's allowed groups refused the person. |

## Check a change

`tools/pocket-id.sh` runs these flows against a disposable Pocket ID 3.5.0 that listens only on this computer. It needs Docker, uv and Chromium, and deletes everything afterwards.
