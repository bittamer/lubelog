from typing import Any

from rest_framework import serializers

from .models import User
from .modes import AuthMode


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


class LoginSerializer(serializers.Serializer[Any]):
    username = serializers.CharField(max_length=150)
    password = serializers.CharField(max_length=1024, trim_whitespace=False, write_only=True)
