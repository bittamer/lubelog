from typing import Any

from rest_framework import serializers

from .models import Attachment, AttachmentKind


class AttachmentSerializer(serializers.ModelSerializer[Attachment]):
    client_id = serializers.UUIDField(
        read_only=True, help_text="Chosen by the device that added it. Names it in every address."
    )
    vehicle_id = serializers.UUIDField(read_only=True)
    record_client_id = serializers.UUIDField(
        source="record.client_id",
        default=None,
        read_only=True,
        allow_null=True,
        help_text="The client_id of its record. Null for a document of the vehicle itself.",
    )
    kind = serializers.ChoiceField(choices=AttachmentKind.choices, read_only=True)
    name = serializers.CharField(read_only=True, help_text="For people. It may not be unique.")
    size = serializers.IntegerField(read_only=True, help_text="Bytes in the stored file.")
    author_id = serializers.UUIDField(
        read_only=True,
        allow_null=True,
        help_text="Null for an imported file if nobody knows who added it.",
    )

    class Meta:
        model = Attachment
        fields = (
            "client_id",
            "vehicle_id",
            "record_client_id",
            "kind",
            "name",
            "size",
            "author_id",
            "created_at",
        )
        read_only_fields = fields


class AttachmentListSerializer(serializers.Serializer[Any]):
    attachments = AttachmentSerializer(many=True, help_text="Oldest first.")
    removed = serializers.ListField(
        child=serializers.UUIDField(),
        help_text="The client_id of every removed file, so that devices drop their copies. A "
        "file in neither list was never here, as after restoring an older backup.",
    )


class AttachmentUploadSerializer(serializers.Serializer[Any]):
    file = serializers.FileField(help_text="A PDF, or a JPEG, PNG or WebP photo, up to 15 MB.")
    vehicle_id = serializers.UUIDField()
    record_client_id = serializers.UUIDField(
        required=False, help_text="Leave out for a document of the vehicle itself."
    )
