from django.urls import path

from . import browser
from .views import LoginView, LogoutView, MeView, OidcLoginView, SessionView

urlpatterns = [
    path("auth/session/", SessionView.as_view()),
    path("auth/login/", LoginView.as_view()),
    path("auth/oidc/login/", OidcLoginView.as_view()),
    path("auth/logout/", LogoutView.as_view()),
    path("me/", MeView.as_view()),
]

# Pages the browser or the provider opens directly, outside the API. SERVER_PAGE in
# frontend/web/sw.js lists them too.
browser_urlpatterns = [
    path("auth/callback", browser.callback),
    path("auth/provider-logout", browser.provider_logout),
    path("auth/backchannel-logout", browser.backchannel_logout),
    path("signed-out", browser.signed_out),
]
