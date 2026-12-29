from django.urls import path

from .views import ArchiveView, PhotoView, UnarchiveView, VehicleListView, VehicleView

_LIST = "garages/<uuid:garage_id>/vehicles/"
_ONE = f"{_LIST}<uuid:vehicle_id>/"

urlpatterns = [
    path(_LIST, VehicleListView.as_view()),
    path(_ONE, VehicleView.as_view()),
    path(f"{_ONE}archive/", ArchiveView.as_view()),
    path(f"{_ONE}unarchive/", UnarchiveView.as_view()),
    path(f"{_ONE}photo/", PhotoView.as_view()),
]
