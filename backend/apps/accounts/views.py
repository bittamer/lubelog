from typing import cast

from django.contrib.auth import logout
from django.middleware.csrf import get_token
from drf_spectacular.utils import extend_schema
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from config.errors import ApiErrorSerializer

from . import modes, services
from .models import User
from .serializers import LoginSerializer, SessionSerializer, UserSerializer


def _session(request: Request) -> Response:
    user = request._request.user
    return Response(
        SessionSerializer(
            {
                "auth_mode": modes.current(),
                "csrf_token": get_token(request._request),
                "user": user if user.is_authenticated else None,
            }
        ).data
    )


class SessionView(APIView):
    """The browser's own session. Clients start here."""

    permission_classes = (AllowAny,)

    @extend_schema(
        operation_id="get_session", tags=["auth"], auth=[], responses={200: SessionSerializer}
    )
    def get(self, request: Request) -> Response:
        return _session(request)


class LoginView(APIView):
    """Sign in with a local password. Refused when the installation is OIDC-only."""

    permission_classes = (AllowAny,)

    @extend_schema(
        operation_id="login",
        tags=["auth"],
        auth=[],
        request=LoginSerializer,
        responses={
            200: SessionSerializer,
            400: ApiErrorSerializer,
            401: ApiErrorSerializer,
            403: ApiErrorSerializer,
        },
    )
    def post(self, request: Request) -> Response:
        data = LoginSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        services.sign_in_with_password(request._request, **data.validated_data)
        return _session(request)


class LogoutView(APIView):
    """End this browser's session. Repeating it is harmless."""

    permission_classes = (AllowAny,)

    @extend_schema(
        operation_id="logout",
        tags=["auth"],
        auth=[],
        request=None,
        responses={200: SessionSerializer, 403: ApiErrorSerializer},
    )
    def post(self, request: Request) -> Response:
        logout(request._request)
        return _session(request)


class MeView(APIView):
    """The signed-in account."""

    @extend_schema(
        operation_id="get_me",
        tags=["accounts"],
        responses={200: UserSerializer, 401: ApiErrorSerializer},
    )
    def get(self, request: Request) -> Response:
        # The default permission has already refused anonymous requests.
        return Response(UserSerializer(cast(User, request.user)).data)
