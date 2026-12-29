from django.urls import path

from .views import AttachmentContentView, AttachmentListView, AttachmentView

_LIST = "garages/<uuid:garage_id>/attachments/"
_ONE = f"{_LIST}<uuid:client_id>/"

urlpatterns = [
    path(_LIST, AttachmentListView.as_view()),
    path(_ONE, AttachmentView.as_view()),
    path(f"{_ONE}content/", AttachmentContentView.as_view()),
]
