from django.urls import path

from .views import (
    ChargingListView,
    DistanceView,
    HistorySummaryView,
    ReadingListView,
    RecordListView,
)

_LIST = "garages/<uuid:garage_id>/records/"

urlpatterns = [
    path(_LIST, RecordListView.as_view()),
    path(f"{_LIST}summary/", HistorySummaryView.as_view()),
    path(f"{_LIST}readings/", ReadingListView.as_view()),
    path(f"{_LIST}charging/", ChargingListView.as_view()),
    path("garages/<uuid:garage_id>/vehicles/<uuid:vehicle_id>/distance/", DistanceView.as_view()),
]
