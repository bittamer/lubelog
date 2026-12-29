import logging
from collections.abc import Callable
from typing import Any, cast
from uuid import UUID

from django.conf import settings
from django.middleware.csrf import get_token
from drf_spectacular.utils import extend_schema
from rest_framework import status
from rest_framework.exceptions import NotFound
from rest_framework.permissions import AllowAny
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from config.errors import ApiErrorSerializer

from . import browser, modes, oidc, recovery, services, sessions
from .authentication import CurrentSession, OidcSignInDisabled, ProviderUnavailable
from .models import User
from .serializers import (
    ActiveSessionListSerializer,
    LoginSerializer,
    LogoutSerializer,
    OidcAuthorizationSerializer,
    OidcLoginSerializer,
    OidcReauthenticateSerializer,
    PasswordChangeSerializer,
    ReauthenticateSerializer,
    RecoverySerializer,
    SessionSerializer,
    SignedOutSessionSerializer,
    UserSerializer,
)

logger = logging.getLogger(__name__)


def _session(request: Request) -> dict[str, Any]:
    user = request._request.user
    signed_in = isinstance(user, User)
    record = sessions.current(request._request) if signed_in else None
    return {
        "auth_mode": modes.current(),
        "csrf_token": get_token(request._request),
        "user": user if signed_in else None,
        "session_method": record.method if record else None,
        "is_shared_device": record is not None and record.is_shared_device,
        "offline_access_seconds": sessions.offline_seconds(record) if record else 0,
        "reauthenticated_at": record.reauthenticated_at if record else None,
        "recently_authenticated": record is not None and sessions.is_recent(record),
        "can_use_password": isinstance(user, User) and services.has_password(user),
        "can_use_provider": isinstance(user, User) and services.has_provider(user),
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


def _user(request: Request) -> User:
    # The default permission has already refused anonymous requests.
    return cast(User, request.user)


def _leave_for_provider(start: Callable[[], str]) -> Response:
    try:
        url = start()
    except oidc.Refused as refusal:
        logger.warning("oidc.unavailable detail=%s", refusal)
        raise ProviderUnavailable from refusal
    return Response(OidcAuthorizationSerializer({"authorization_url": url}).data)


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
        answer = _leave_for_provider(
            lambda: oidc.start(
                request._request,
                browser.safe_path(data.validated_data["return_to"]),
                shared_device=data.validated_data["shared_device"],
            )
        )
        browser.expire_anonymous(request._request, browser.FLOW_SECONDS)
        return answer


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
        id_token = sessions.end_current(request._request)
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
        return Response(UserSerializer(_user(request)).data)


class RecoveryView(APIView):
    """Sign an administrator in with a link an operator made on the server.

    Opening the link only shows a page, so a link preview cannot use it up. This does.
    """

    permission_classes = (AllowAny,)

    @extend_schema(
        operation_id="use_recovery_link",
        tags=["auth"],
        auth=[],
        request=RecoverySerializer,
        responses={200: SessionSerializer, 400: ApiErrorSerializer, 403: ApiErrorSerializer},
    )
    def post(self, request: Request) -> Response:
        data = RecoverySerializer(data=request.data)
        data.is_valid(raise_exception=True)
        recovery.redeem(request._request, data.validated_data["token"])
        return Response(SessionSerializer(_session(request)).data)


class ReauthenticateView(APIView):
    """Confirm with the account's password. The session goes on, with fresh proof."""

    @extend_schema(
        operation_id="reauthenticate",
        tags=["auth"],
        request=ReauthenticateSerializer,
        responses={
            200: SessionSerializer,
            400: ApiErrorSerializer,
            401: ApiErrorSerializer,
            403: ApiErrorSerializer,
        },
    )
    def post(self, request: Request) -> Response:
        data = ReauthenticateSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        services.confirm_with_password(request._request, _user(request), **data.validated_data)
        return Response(SessionSerializer(_session(request)).data)


class OidcReauthenticateView(APIView):
    """Begin confirming at the identity provider, which asks the person to sign in again.

    The browser returns to return_to with identity=confirmed, or with the reason it was not.
    Either way the session here goes on.
    """

    @extend_schema(
        operation_id="start_oidc_reauthentication",
        tags=["auth"],
        request=OidcReauthenticateSerializer,
        responses={
            200: OidcAuthorizationSerializer,
            400: ApiErrorSerializer,
            401: ApiErrorSerializer,
            403: ApiErrorSerializer,
            503: ApiErrorSerializer,
        },
    )
    def post(self, request: Request) -> Response:
        data = OidcReauthenticateSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        return_to = browser.safe_path(data.validated_data["return_to"])
        return _leave_for_provider(
            lambda: services.start_confirmation(request._request, _user(request), return_to)
        )


class PasswordView(APIView):
    """Change the password. Needs recent proof. Refused when the installation is OIDC-only."""

    @extend_schema(
        operation_id="change_password",
        tags=["accounts"],
        request=PasswordChangeSerializer,
        responses={
            200: SessionSerializer,
            400: ApiErrorSerializer,
            401: ApiErrorSerializer,
            403: ApiErrorSerializer,
        },
    )
    def post(self, request: Request) -> Response:
        data = PasswordChangeSerializer(data=request.data)
        data.is_valid(raise_exception=True)
        services.change_password(
            request._request,
            _user(request),
            data.validated_data["new_password"],
            revoke_others=data.validated_data["revoke_others"],
        )
        return Response(SessionSerializer(_session(request)).data)


class SessionListView(APIView):
    """Where the signed-in account is signed in."""

    @extend_schema(
        operation_id="list_sessions",
        tags=["accounts"],
        responses={200: ActiveSessionListSerializer, 401: ApiErrorSerializer},
    )
    def get(self, request: Request) -> Response:
        records = sessions.open_sessions(_user(request))
        context = {"session_key": request._request.session.session_key}
        return Response(ActiveSessionListSerializer({"sessions": records}, context=context).data)


class SessionRevokeView(APIView):
    @extend_schema(
        operation_id="revoke_session",
        tags=["accounts"],
        description="Sign the account out of one other device. Needs recent proof.",
        responses={
            204: None,
            401: ApiErrorSerializer,
            403: ApiErrorSerializer,
            404: ApiErrorSerializer,
            409: ApiErrorSerializer,
        },
    )
    def delete(self, request: Request, session_id: UUID) -> Response:
        sessions.require_recent_authentication(request._request)
        # Someone else's session gets the same answer as one that does not exist.
        record = _user(request).sessions.filter(pk=session_id).first()
        if record is None:
            raise NotFound
        if record.session_key == request._request.session.session_key:
            raise CurrentSession
        sessions.revoke_one(record)
        return Response(status=status.HTTP_204_NO_CONTENT)


class SessionRevokeOthersView(APIView):
    @extend_schema(
        operation_id="revoke_other_sessions",
        tags=["accounts"],
        description="Sign the account out of every device but this one. Needs recent proof.",
        request=None,
        responses={204: None, 401: ApiErrorSerializer, 403: ApiErrorSerializer},
    )
    def post(self, request: Request) -> Response:
        sessions.require_recent_authentication(request._request)
        sessions.revoke_others(request._request, _user(request))
        return Response(status=status.HTTP_204_NO_CONTENT)
