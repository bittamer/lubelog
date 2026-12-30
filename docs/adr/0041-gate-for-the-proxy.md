# Admit the proxy at a gate on the host network

An optional nginx service on the host's own network is the only listener on the tailnet. It admits one address, the reverse proxy's, judged by the connection. Tailscale masquerades what it forwards from the tailnet into a Docker network, so behind a published port every device looks like the Docker gateway and neither Django nor a proxy container can tell them apart. Host firewall rules could, but they live outside Compose, need root and are easily lost.

The gate requires `X-Forwarded-Proto: https` from the proxy, which catches a missing redirect to HTTPS, and then removes every forwarded header. Django still trusts none and derives its addresses from `ODX_PUBLIC_ORIGIN`. A shared secret in a header was rejected, because Nginx Proxy Manager would need custom configuration to send it.

This costs a fourth container on such installations. Other installations keep three.
