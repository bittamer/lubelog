# Put Odometrix behind Nginx Proxy Manager

This guide serves an installation at one HTTPS address. Nginx Proxy Manager runs on one host and Odometrix on another, joined by Tailscale. Complete the [local setup](local-setup.md) first. Keep your real names and addresses in private notes, not in Git.

```text
browser ── HTTPS ──> Nginx Proxy Manager ── Tailscale ──> gate ──> web ──> PostgreSQL
                     certificate, HSTS                    application host, private network
```

The gate is a small nginx on the application host. It listens on the host's Tailscale address only, accepts connections from the proxy only and removes every forwarded header. Web listens on localhost. [ADR 41](adr/0041-gate-for-the-proxy.md) explains why Docker's own port publishing can't do this over Tailscale.

## Application host

Run `tailscale ip -4` on both hosts, then set these in `.env`:

| Setting | Value |
| --- | --- |
| `COMPOSE_FILE` | `compose.yaml:deploy/gate.yaml`. Add `:deploy/ntfy.yaml` if you use ntfy. |
| `ODX_PUBLIC_ORIGIN` | The address people open, such as `https://garage.example.com` |
| `ODX_TAILNET_ADDRESS` | The Tailscale IPv4 address of this host |
| `ODX_PROXY_ADDRESS` | The Tailscale IPv4 address of the proxy host |

```sh
# The unprivileged gate must be able to read this public template even with umask 077.
chmod a+r deploy/gate.conf.template
docker compose up --detach --wait
tools/check_deployment.py server
```

Limit the path in the Tailscale policy too, so that other devices can't even connect. This rule has no effect while a broader one, such as the default that allows everything, remains:

```json
{"grants": [{"src": ["tag:proxy"], "dst": ["tag:odometrix"], "ip": ["tcp:8080"]}]}
```

## Nginx Proxy Manager

Add a proxy host:

| Field | Value |
| --- | --- |
| Scheme, host and port | `http`, `ODX_TAILNET_ADDRESS`, `ODX_PORT` (8080). Tailscale encrypts this part. |
| Cache Assets | **Off.** It would keep old versions of the app and hide its cache rules. |
| Block Common Exploits, Websockets Support | Off. The app needs neither. |
| Access List | Publicly Accessible. A password here breaks sign-out from Pocket ID. |
| SSL certificate, Force SSL, HSTS | On. Browsers remember HSTS for two years, so turn it on last. |
| Advanced | Empty. Never add opener, embedder or content security policies. |

The default upload limit of Nginx Proxy Manager is far above what Odometrix accepts. If you set `client_max_body_size` yourself, keep it at 16 MB or more.

For Pocket ID, register the addresses in the [Pocket ID guide](pocket-id.md#create-the-client-in-pocket-id). Then check that web can reach it, which should print 200:

```sh
docker compose exec web python -c 'import os, urllib.request as r
print(r.urlopen(os.environ["ODX_OIDC_ISSUER"] + "/.well-known/openid-configuration", timeout=5).status)'
```

## Check it

`tools/check_deployment.py` needs only Python and changes nothing. It prints no names or addresses and exits with 1 if anything fails.

| Run it | Command | Shows |
| --- | --- | --- |
| On the application host | `tools/check_deployment.py server` | Containers are healthy, web is on localhost and PostgreSQL is private. |
| Anywhere | `tools/check_deployment.py public https://garage.example.com` | Certificate, redirect, headers, caching, readiness, cookies, form origin and callback |
| On a tailnet device other than the proxy, and once outside the tailnet | `tools/check_deployment.py direct <ODX_TAILNET_ADDRESS>:8080` | Nothing answers around the proxy, even with forged headers. |

Then sign in through Pocket ID on a phone, reload the app and sign out. End the session from Pocket ID once to test the back-channel address.

## When it does not work

| What you see | Cause and remedy |
| --- | --- |
| 502 | The proxy can't reach the gate, or the gate can't reach web. Look at `docker compose ps`, then Tailscale on both hosts and its policy. |
| 403 on every page | The gate doesn't know the proxy. `docker compose logs gate` shows the address it saw as `peer=`. If that is your proxy, correct `ODX_PROXY_ADDRESS`. |
| 421 | The request reached the proxy without HTTPS. Turn on Force SSL. |
| 400 on every page | `ODX_PUBLIC_ORIGIN` differs from the address people open. |
| Sign-in or saving answers 403 | The same, or the scheme or port differs. |
| `health/` answers 503 | PostgreSQL is down. `ready/` answers 503 without the worker too. |
| `gate` keeps restarting | The host doesn't have `ODX_TAILNET_ADDRESS`. It recovers by itself once Tailscale is up. |

After changing `.env`, run `docker compose up --detach --wait` and the checks again.

**Pocket ID is down.** Open sessions go on. Get in with a [recovery link](local-setup.md#recover-access), which works through the proxy as usual.

**The proxy is down.** Nobody can sign in, because cookies belong to the public address. Phones keep working [offline](offline.md) and send their records later. The server itself can still be checked with `tools/check_deployment.py server`.

**The proxy moved.** Set its new `ODX_PROXY_ADDRESS`. The old one is refused from then on.

**Undo the gate.** Take `deploy/gate.yaml` out of `COMPOSE_FILE` and run `docker compose up --detach --wait --remove-orphans`. Keep `ODX_BIND_ADDRESS=127.0.0.1`, or web is open to everyone who can reach the host.

## Rehearse it

`tools/rehearse-proxy.sh` builds this whole path on one computer with synthetic names, certificates and secrets, and deletes it afterwards. A Docker network plays the tailnet. The gate, web, worker and PostgreSQL are the real ones. It signs in, tries to get around the gate, misconfigures the proxy and stops PostgreSQL, the gate and the provider in turn.

It does not cover Tailscale itself, the interface of Nginx Proxy Manager, a publicly trusted certificate or Pocket ID. An nginx with the same proxy settings and a small test provider take their place. `tools/pocket-id.sh` covers Pocket ID. Check the rest on the staging installation.

The rehearsal needs containers to reach a temporary high port on their Docker bridge gateway. If the first check times out and the gate logs show no requests, run it on a development host that permits this traffic. Keep the production firewall in place.
