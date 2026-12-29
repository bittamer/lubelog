from typing import Any

from rest_framework import serializers

from .models import User
from .modes import AuthMode
from .sessions import Method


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
        choices=Method.choices, allow_null=True, help_text="Null while signed out."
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


class OidcLoginSerializer(serializers.Serializer[Any]):
    return_to = serializers.CharField(
        default="/",
        allow_blank=True,
        help_text="Path to open after signing in. Anything outside the app becomes Home.",
    )


class OidcAuthorizationSerializer(serializers.Serializer[Any]):
    authorization_url = serializers.CharField(help_text="Open this in the browser.")


class LoginSerializer(serializers.Serializer[Any]):
    username = serializers.CharField(max_length=150)
    password = serializers.CharField(max_length=1024, trim_whitespace=False, write_only=True)
