from django.urls import path

from .views import GarageListView, GarageView

urlpatterns = [
    path("garages/", GarageListView.as_view()),
    path("garages/<uuid:garage_id>/", GarageView.as_view()),
]
