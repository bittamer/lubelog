# Keep provider sign-in on the server

Django completes OpenID Connect sign-in with Authlib and gives the browser only its own opaque session cookie. Flutter never receives a provider token, so the ID token needed for provider sign-out goes out in one redirect from Django instead of through the API. An account is found by issuer and subject. Email never links accounts, because an address can pass to another person. Each sign-in reads the provider's discovery document again. That costs one small request, reports an outage before the person leaves the app, and needs no cache of signing keys.
