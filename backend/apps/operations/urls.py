from django.urls import path

from .views import ConfigurationView, LiveView, ReadyView

urlpatterns = [
    path("live/", LiveView.as_view()),
    path("ready/", ReadyView.as_view()),
    path("operations/config/", ConfigurationView.as_view()),
]
