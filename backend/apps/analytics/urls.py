from django.urls import path

from .views import DistanceAnalyticsView

urlpatterns = [
    path("garages/<uuid:garage_id>/analytics/distance/", DistanceAnalyticsView.as_view()),
]
