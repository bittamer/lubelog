from django.urls import path

from .views import (
    ChargingListView,
    DistanceView,
    ExpenseListView,
    FuelListView,
    HistorySummaryView,
    MaintenanceListView,
    NoteListView,
    ReadingListView,
    RecordListView,
    RecordView,
)

_LIST = "garages/<uuid:garage_id>/records/"

urlpatterns = [
    path(f"{_LIST}<uuid:record_id>/", RecordView.as_view()),
    path(f"{_LIST}fuel/", FuelListView.as_view()),
    path(f"{_LIST}charging/", ChargingListView.as_view()),
    path(f"{_LIST}notes/", NoteListView.as_view()),
    path(_LIST, RecordListView.as_view()),
    path(f"{_LIST}summary/", HistorySummaryView.as_view()),
    path(f"{_LIST}readings/", ReadingListView.as_view()),
    path(f"{_LIST}maintenance/", MaintenanceListView.as_view()),
    path(f"{_LIST}expenses/", ExpenseListView.as_view()),
    path("garages/<uuid:garage_id>/vehicles/<uuid:vehicle_id>/distance/", DistanceView.as_view()),
]
