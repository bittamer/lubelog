from django.urls import path, re_path

from accounts import views

urlpatterns = [
    path("api/v1/auth/session", views.session),
    path("api/v1/auth/login", views.login_start),
    path("api/v1/auth/logout", views.logout_view),
    path("api/v1/auth/recover", views.recover),
    path("api/v1/auth/sessions/revoke-others", views.revoke_other_sessions),
    path("api/v1/garage", views.garage),
    path("auth/callback", views.callback),
    path("auth/backchannel-logout", views.backchannel_logout),
    # Every other extensionless path is a Flutter route. Unknown API and file paths stay 404.
    re_path(r"^(?!api/|auth/)[^.]*$", views.flutter_index),
]
