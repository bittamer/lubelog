# Keep session limits and proof in their own table

Django's session row is an opaque blob that every request may rewrite as a whole. Listing, revoking and confirming all need to read or change one fact about a session, so each signed-in session has a `UserSession` row, and that row alone decides its limits and its latest proof. A slow request can no longer write an old proof back or revive a revoked session. This costs one small query per signed-in request.

Recent proof belongs to a session and is checked on the server. A provider sign-in counts from the provider's `auth_time` and not from its arrival, because a remembered provider session proves nothing about who holds the phone. Recovery is a command that prints a single-use link instead of a page or a standing password, so OIDC-only mode has no second way in between incidents.
