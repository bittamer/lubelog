from datetime import datetime
from typing import Any

from rest_framework import serializers

from .models import SessionMethod, User, UserSession
from .modes import AuthMode
from .sessions import expires_at

_SHARED = "End the session sooner, because other people use this device."


class UserSerializer(serializers.ModelSerializer[User]):
    is_administrator = serializers.BooleanField(
        read_only=True, help_text="Runs the installation. Grants no access to other garages."
    )

    class Meta:
        model = User
        fields = ("id", "username", "display_name", "email", "is_administrator")
        read_only_fields = fields


class SessionSerializer(serializers.Serializer[Any]):
    auth_mode = serializers.ChoiceField(choices=AuthMode.choices)
    csrf_token = serializers.CharField(
        help_text="Send in X-CSRFToken with every write. Changes at sign-in."
    )
    user = UserSerializer(allow_null=True, help_text="Null while signed out.")
    session_method = serializers.ChoiceField(
        choices=SessionMethod.choices, allow_null=True, help_text="Null while signed out."
    )
    is_shared_device = serializers.BooleanField(
        help_text="Whether this session ends sooner because the device is shared."
    )
    offline_access_seconds = serializers.IntegerField(
        help_text="How long from now this device may open its own copies without the server. "
        "Zero while signed out, on a shared device and after a recovery link. Then keep no copies."
    )
    reauthenticated_at = serializers.DateTimeField(
        allow_null=True, help_text="When this person last proved who they are. Null if unknown."
    )
    recently_authenticated = serializers.BooleanField(
        help_text="Whether that is recent enough for a sensitive action now."
    )
    can_use_password = serializers.BooleanField(
        help_text="Whether the account can confirm with a password, and change it."
    )
    can_use_provider = serializers.BooleanField(
        help_text="Whether the account can confirm at the identity provider."
    )
    oidc_provider_name = serializers.CharField(
        allow_null=True, help_text="Label for the provider's button. Null in local mode."
    )


class LogoutSerializer(serializers.Serializer[Any]):
    include_provider = serializers.BooleanField(
        default=False, help_text="Also end the session at the identity provider."
    )


class SignedOutSessionSerializer(SessionSerializer):
    logout_url = serializers.CharField(
        allow_null=True,
        help_text="Open this in the browser to finish signing out at the provider. Null when "
        "there is nothing more to do.",
    )


class OidcReauthenticateSerializer(serializers.Serializer[Any]):
    return_to = serializers.CharField(
        default="/",
        allow_blank=True,
        help_text="Path to open afterwards. Anything outside the app becomes Home.",
    )


class OidcLoginSerializer(OidcReauthenticateSerializer):
    shared_device = serializers.BooleanField(default=False, help_text=_SHARED)


class OidcAuthorizationSerializer(serializers.Serializer[Any]):
    authorization_url = serializers.CharField(help_text="Open this in the browser.")


class LoginSerializer(serializers.Serializer[Any]):
    username = serializers.CharField(max_length=150)
    password = serializers.CharField(max_length=1024, trim_whitespace=False, write_only=True)
    shared_device = serializers.BooleanField(default=False, help_text=_SHARED)


class ReauthenticateSerializer(serializers.Serializer[Any]):
    password = serializers.CharField(max_length=1024, trim_whitespace=False, write_only=True)


class RecoverySerializer(serializers.Serializer[Any]):
    token = serializers.CharField(max_length=128, write_only=True)


class PasswordChangeSerializer(serializers.Serializer[Any]):
    new_password = serializers.CharField(max_length=1024, trim_whitespace=False, write_only=True)
    revoke_others = serializers.BooleanField(
        default=True, help_text="Also sign this account out of its other devices."
    )


class ActiveSessionSerializer(serializers.ModelSerializer[UserSession]):
    is_current = serializers.SerializerMethodField(help_text="The session that asked.")
    device_label = serializers.CharField(help_text="Browser and system. Empty when unknown.")
    expires_at = serializers.SerializerMethodField(help_text="When it ends without further use.")

    class Meta:
        model = UserSession
        fields = (
            "id",
            "method",
            "device_label",
            "is_shared_device",
            "is_current",
            "established_at",
            "last_seen_at",
            "expires_at",
        )
        read_only_fields = fields

    def get_is_current(self, record: UserSession) -> bool:
        return bool(record.session_key == self.context["session_key"])

    def get_expires_at(self, record: UserSession) -> datetime:
        return expires_at(record)


class ActiveSessionListSerializer(serializers.Serializer[Any]):
    sessions = ActiveSessionSerializer(many=True)
