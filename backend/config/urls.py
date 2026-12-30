from django.urls import URLPattern, URLResolver, include, path, re_path

from apps.accounts.urls import browser_urlpatterns
from apps.analytics.print_view import print_history
from apps.operations.administration import site
from apps.sync.views import ChangesView

from .health import HealthView
from .web import app

api_v1: list[URLPattern | URLResolver] = [
    path("health/", HealthView.as_view()),
    path("garages/<uuid:garage_id>/changes/", ChangesView.as_view()),
    path("", include("apps.accounts.urls")),
    path("", include("apps.garages.urls")),
    path("", include("apps.vehicles.urls")),
    path("", include("apps.records.urls")),
    path("", include("apps.care.urls")),
    path("", include("apps.analytics.urls")),
    path("", include("apps.attachments.urls")),
    path("", include("apps.notifications.urls")),
    path("", include("apps.operations.urls")),
]

urlpatterns = [
    path("api/v1/", include(api_v1)),
    path("admin/", site.urls),
    path("print/garages/<uuid:garage_id>/history/", print_history),
    *browser_urlpatterns,
    # Every other path belongs to the client's router, except unknown API, sign-in,
    # administration and print paths.
    re_path(r"^(?!api/|auth/|(?:admin|print)(?:/|$))(?P<path>.*)$", app),
]

handler404 = "config.errors.not_found"
handler500 = "config.errors.server_error"
