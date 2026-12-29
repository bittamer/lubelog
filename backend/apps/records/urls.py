from django.urls import path

from .views import HistorySummaryView, ReadingListView, RecordListView

_LIST = "garages/<uuid:garage_id>/records/"

urlpatterns = [
    path(_LIST, RecordListView.as_view()),
    path(f"{_LIST}summary/", HistorySummaryView.as_view()),
    path(f"{_LIST}readings/", ReadingListView.as_view()),
]
