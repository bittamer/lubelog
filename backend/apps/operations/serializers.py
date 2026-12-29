from typing import Any

from rest_framework import serializers

from apps.accounts.modes import AuthMode
from config.health import HealthStatus

from .configuration import BackupScope
from .worker import WorkerStatus


class ReadinessSerializer(serializers.Serializer[Any]):
    status = serializers.ChoiceField(
        choices=HealthStatus.choices, help_text="ok when every part below is ok."
    )
    database = serializers.ChoiceField(choices=HealthStatus.choices)
    worker = serializers.ChoiceField(choices=WorkerStatus.choices)


class InstallationSerializer(serializers.Serializer[Any]):
    default_language = serializers.CharField(
        allow_null=True,
        help_text="en or id, for browsers where nobody chose a language. Null follows the device.",
    )
    offline_days = serializers.IntegerField(
        help_text="How long a device may work without reaching the server."
    )
    attachment_max_mb = serializers.IntegerField(
        help_text="The largest photo or file, in units of 1,048,576 bytes."
    )


class DatabaseConfigSerializer(serializers.Serializer[Any]):
    host = serializers.CharField()
    port = serializers.IntegerField()
    name = serializers.CharField()


class WorkerConfigSerializer(serializers.Serializer[Any]):
    status = serializers.ChoiceField(choices=WorkerStatus.choices)
    last_seen_at = serializers.DateTimeField(allow_null=True)


class BackupConfigSerializer(serializers.Serializer[Any]):
    scope = serializers.ChoiceField(choices=BackupScope.choices)
    includes_media = serializers.BooleanField()
    replicated = serializers.BooleanField(help_text="Whether archives are copied off this host.")


class SecretConfigSerializer(serializers.Serializer[Any]):
    name = serializers.CharField(help_text="Environment variable that supplies it.")
    configured = serializers.BooleanField()
    value = serializers.CharField(help_text="A fixed mask, or empty when not configured.")


class ConfigurationSerializer(serializers.Serializer[Any]):
    version = serializers.CharField()
    auth_mode = serializers.ChoiceField(choices=AuthMode.choices)
    public_origin = serializers.CharField()
    session_idle_days = serializers.IntegerField()
    session_absolute_days = serializers.IntegerField()
    shared_session_idle_minutes = serializers.IntegerField()
    shared_session_absolute_hours = serializers.IntegerField()
    reauth_minutes = serializers.IntegerField()
    database = DatabaseConfigSerializer()
    worker = WorkerConfigSerializer()
    backup = BackupConfigSerializer()
    secrets = SecretConfigSerializer(many=True)
