from django.urls import path

from .fuel_view import FuelAnalyticsView
from .views import DistanceAnalyticsView

urlpatterns = [
    path("garages/<uuid:garage_id>/analytics/fuel/", FuelAnalyticsView.as_view()),
    path("garages/<uuid:garage_id>/analytics/distance/", DistanceAnalyticsView.as_view()),
]
