from rest_framework.permissions import BasePermission
from rest_framework.request import Request
from rest_framework.views import APIView

from .models import User


class IsAdministrator(BasePermission):
    """Installation administrators only. Never use this to grant access to a garage."""

    message = "Only an installation administrator can do this."

    def has_permission(self, request: Request, view: APIView) -> bool:
        return isinstance(request.user, User) and request.user.is_administrator
