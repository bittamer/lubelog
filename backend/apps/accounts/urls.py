from django.urls import path

from config import web

from . import browser
from .views import (
    LoginView,
    LogoutView,
    MeView,
    OidcLoginView,
    OidcReauthenticateView,
    PasswordView,
    ReauthenticateView,
    RecoveryView,
    SessionListView,
    SessionRevokeOthersView,
    SessionRevokeView,
    SessionView,
)

urlpatterns = [
    path("auth/session/", SessionView.as_view()),
    path("auth/login/", LoginView.as_view()),
    path("auth/oidc/login/", OidcLoginView.as_view()),
    path("auth/logout/", LogoutView.as_view()),
    path("auth/recovery/", RecoveryView.as_view()),
    path("auth/reauthenticate/", ReauthenticateView.as_view()),
    path("auth/oidc/reauthenticate/", OidcReauthenticateView.as_view()),
    path("auth/password/", PasswordView.as_view()),
    path("auth/sessions/", SessionListView.as_view()),
    path("auth/sessions/revoke-others/", SessionRevokeOthersView.as_view()),
    path("auth/sessions/<uuid:session_id>/", SessionRevokeView.as_view()),
    path("me/", MeView.as_view()),
]

# Pages the browser or the provider opens directly, outside the API. SERVER_PAGE in
# frontend/web/sw.js lists them too.
browser_urlpatterns = [
    path("auth/callback", browser.callback),
    path("auth/provider-logout", browser.provider_logout),
    path("auth/backchannel-logout", browser.backchannel_logout),
    path("signed-out", browser.signed_out),
    # The app's own page, which asks before it uses the link up.
    path("auth/recovery", web.app),
]
