from django.urls import path

from .views import CompleteView, PauseView, ReminderListView, ReminderView, SnoozeView

_LIST = "garages/<uuid:garage_id>/reminders/"
_ONE = f"{_LIST}<uuid:reminder_id>/"

urlpatterns = [
    path(_LIST, ReminderListView.as_view()),
    path(_ONE, ReminderView.as_view()),
    path(f"{_ONE}snooze/", SnoozeView.as_view()),
    path(f"{_ONE}pause/", PauseView.as_view()),
    path(f"{_ONE}complete/", CompleteView.as_view()),
]
