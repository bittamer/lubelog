from django.urls import path

from .views import PreferencesView, TopicView

urlpatterns = [
    path("notifications/preferences/", PreferencesView.as_view()),
    path("notifications/topic/", TopicView.as_view()),
]
