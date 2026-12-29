from django.urls import URLPattern, URLResolver, include, path, re_path

from .health import HealthView
from .web import app

api_v1: list[URLPattern | URLResolver] = [
    path("health/", HealthView.as_view()),
    path("", include("apps.accounts.urls")),
    path("", include("apps.garages.urls")),
    path("", include("apps.vehicles.urls")),
    path("", include("apps.operations.urls")),
]

urlpatterns = [
    path("api/v1/", include(api_v1)),
    # Every other path belongs to the client's router, except unknown API paths.
    re_path(r"^(?!api/)(?P<path>.*)$", app),
]

handler404 = "config.errors.not_found"
handler500 = "config.errors.server_error"
