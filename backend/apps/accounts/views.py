import logging
from typing import Any, cast

from django.conf import settings
from django.contrib.auth import logout
from django.middleware.csrf import get_token
from drf_spectacular.utils import extend_schema
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from config.errors import ApiErrorSerializer

from . import browser, modes, oidc, services, sessions
from .authentication import OidcSignInDisabled, ProviderUnavailable
from .models import User
from .serializers import (
    LoginSerializer,
    LogoutSerializer,
    OidcAuthorizationSerializer,
    OidcLoginSerializer,
    SessionSerializer,
    SignedOutSessionSerializer,
    UserSerializer,
)

logger = logging.getLogger(__name__)


def _session(request: Request) -> dict[str, Any]:
    user = request._request.user
    signed_in = user.is_authenticated
    return {
        "auth_mode": modes.current(),
        "csrf_token": get_token(request._request),
        "user": user if signed_in else None,
        "session_method": sessions.method_of(request._request.session) if signed_in else None,
        "oidc_provider_name": settings.OIDC_PROVIDER_NAME if modes.allows_oidc() else None,
    }


class SessionView(APIView):
    """The browser's own session. Clients start here."""

    permission_classes = (AllowAny,)

    @extend_schema(
        operation_id="get_session", tags=["auth"], auth=[], responses={200: SessionSerializer}
    )
    def get(self, request: Request) -> Response:
        return Response(SessionSerializer(_session(request)).data)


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
        return Response(SessionSerializer(_session(request)).data)


class OidcLoginView(APIView):
    """Begin a sign-in through the identity provider. Refused in local mode.

    The provider has to answer first, so an outage shows in the app instead of on a dead page.
    """

    permission_classes = (AllowAny,)

    @extend_schema(
        operation_id="start_oidc_login",
        tags=["auth"],
        auth=[],
        request=OidcLoginSerializer,
        responses={
            200: OidcAuthorizationSerializer,
            400: ApiErrorSerializer,
            403: ApiErrorSerializer,
            503: ApiErrorSerializer,
        },
    )
    def post(self, request: Request) -> Response:
        if not modes.allows_oidc():
            raise OidcSignInDisabled
        data = OidcLoginSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        return_to = browser.safe_path(data.validated_data["return_to"])
        try:
            url = oidc.start(request._request, return_to)
        except oidc.Refused as refusal:
            logger.warning("oidc.unavailable detail=%s", refusal)
            raise ProviderUnavailable from refusal
        browser.expire_anonymous(request._request, browser.FLOW_SECONDS)
        return Response(OidcAuthorizationSerializer({"authorization_url": url}).data)


class LogoutView(APIView):
    """End this browser's session. Repeating it is harmless.

    The session here always ends first. Ending the provider's session is a second, optional step.
    """

    permission_classes = (AllowAny,)

    @extend_schema(
        operation_id="logout",
        tags=["auth"],
        auth=[],
        request=LogoutSerializer,
        responses={
            200: SignedOutSessionSerializer,
            400: ApiErrorSerializer,
            403: ApiErrorSerializer,
        },
    )
    def post(self, request: Request) -> Response:
        data = LogoutSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        id_token = request._request.session.get(sessions.POLICY, {}).get("id_token")
        logout(request._request)
        logout_url = None
        if data.validated_data["include_provider"] and id_token:
            logout_url = browser.prepare_provider_logout(request._request, id_token)
        return Response(
            SignedOutSessionSerializer({**_session(request), "logout_url": logout_url}).data
        )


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
