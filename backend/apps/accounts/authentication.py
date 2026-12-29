from rest_framework import status
from rest_framework.authentication import SessionAuthentication
from rest_framework.exceptions import APIException, PermissionDenied
from rest_framework.permissions import SAFE_METHODS
from rest_framework.request import Request


class CsrfFailed(PermissionDenied):
    default_code = "csrf_failed"


class InvalidCredentials(APIException):
    status_code = status.HTTP_401_UNAUTHORIZED
    default_code = "invalid_credentials"
    default_detail = "The username and password do not match."


class ReauthenticationRequired(APIException):
    """The session is fine, but its latest proof is too old for what was asked."""

    status_code = status.HTTP_403_FORBIDDEN
    default_code = "reauthentication_required"
    default_detail = "Confirm who you are, then try again. Nothing was changed."


class PasswordSignInDisabled(APIException):
    status_code = status.HTTP_403_FORBIDDEN
    default_code = "password_sign_in_disabled"
    default_detail = "This installation does not accept passwords."


class OidcSignInDisabled(APIException):
    status_code = status.HTTP_403_FORBIDDEN
    default_code = "oidc_sign_in_disabled"
    default_detail = "This installation has no identity provider."


class NoPassword(APIException):
    status_code = status.HTTP_403_FORBIDDEN
    default_code = "no_password"
    default_detail = "This account has no password to change."


class ProviderNotLinked(APIException):
    status_code = status.HTTP_403_FORBIDDEN
    default_code = "provider_not_linked"
    default_detail = "No account at the identity provider opens this one."


class RecoveryLinkInvalid(APIException):
    """Unknown, expired and used links get one answer."""

    status_code = status.HTTP_403_FORBIDDEN
    default_code = "recovery_link_invalid"
    default_detail = "This recovery link has expired or was already used."


class CurrentSession(APIException):
    status_code = status.HTTP_409_CONFLICT
    default_code = "current_session"
    default_detail = "This is the session you are using. Sign out instead."


class ProviderUnavailable(APIException):
    status_code = status.HTTP_503_SERVICE_UNAVAILABLE
    default_code = "provider_unavailable"
    default_detail = "The identity provider does not answer. Try again later."


class CookieSessionAuthentication(SessionAuthentication):
    """Session cookie authentication that also protects anonymous writes such as sign-in.

    DRF checks CSRF only after it finds a signed-in user, which leaves login open to forgery.
    """

    def authenticate(self, request: Request):  # type: ignore[no-untyped-def]
        if request.method not in SAFE_METHODS:
            self.enforce_csrf(request)
        user = getattr(request._request, "user", None)
        return (user, None) if user is not None and user.is_active else None

    def enforce_csrf(self, request: Request) -> None:
        try:
            super().enforce_csrf(request)
        except PermissionDenied as error:
            raise CsrfFailed(str(error.detail)) from error

    def authenticate_header(self, request: Request) -> str:
        # Without a challenge DRF answers 403. This scheme name opens no browser prompt.
        return "Session"
