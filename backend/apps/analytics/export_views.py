from typing import Any
from uuid import UUID
from zoneinfo import ZoneInfo

from django.db import models
from django.http import HttpResponse
from django.utils import timezone
from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import extend_schema
from rest_framework import serializers
from rest_framework.exceptions import NotFound
from rest_framework.request import Request
from rest_framework.views import APIView

from apps.notifications.models import MessageLanguage
from apps.records.models import ExpenseCategory, ReadingUnit, RecordType, VisitCategory
from apps.vehicles.views import AnyAccept

from .history import HistorySelection, selected_history
from .maintenance_view import MaintenanceFilterSerializer
from .periods import StatsPeriod, resolve_period
from .record_table import record_csv
from .stats_export import StatsDataset, StatsExport
from .views import _errors, _garage


class ExportContent(models.TextChoices):
    RECORDS = "records"
    RESULTS = "results"


class VolumeUnit(models.TextChoices):
    LITRE = "litre"
    GALLON = "gallon"


def _known_zone(name: str) -> str:
    """Refuse an unknown time zone. Another one would move entries to a different day unnoticed."""
    try:
        ZoneInfo(name)
    except (KeyError, ValueError, OSError) as error:
        raise serializers.ValidationError("Use an IANA name such as Asia/Jakarta.") from error
    return name


_ZONE_HELP = "Whose calendar days count, such as Asia/Jakarta. An unknown name gets 400."
_LANGUAGE_HELP = (
    "For headings and names. With id, decimals have a comma and cells are separated by semicolons."
)


class HistoryExportFilterSerializer(serializers.Serializer[Any]):
    """The filters of History, with its dates already worked out."""

    vehicle_id = serializers.UUIDField(
        required=False, help_text="Only this vehicle. Otherwise all, archived ones included."
    )
    search = serializers.CharField(
        required=False,
        allow_blank=True,
        max_length=500,
        help_text="Words that must all occur, as in the search field.",
    )
    types = serializers.ListField(
        child=serializers.ChoiceField(choices=RecordType.choices), required=False
    )
    maintenance_categories = serializers.ListField(
        child=serializers.ChoiceField(choices=VisitCategory.choices), required=False
    )
    expense_categories = serializers.ListField(
        child=serializers.ChoiceField(choices=ExpenseCategory.choices), required=False
    )
    tags = serializers.ListField(
        child=serializers.CharField(max_length=100),
        required=False,
        help_text="Records with any of these, ignoring case.",
    )
    fuel_grade = serializers.CharField(required=False, allow_blank=True, max_length=100)
    start = serializers.DateField(required=False, help_text="First day.")
    end = serializers.DateField(required=False, help_text="Last day, included.")
    time_zone = serializers.CharField(default="UTC", max_length=64, help_text=_ZONE_HELP)
    language = serializers.ChoiceField(
        choices=MessageLanguage.choices, default=MessageLanguage.ENGLISH, help_text=_LANGUAGE_HELP
    )

    def validate_time_zone(self, value: str) -> str:
        return _known_zone(value)

    def validate(self, attrs: dict[str, Any]) -> dict[str, Any]:
        start, end = attrs.get("start"), attrs.get("end")
        if start and end and start > end:
            raise serializers.ValidationError({"end": ["End date must be on or after start date."]})
        return attrs


class StatsExportFilterSerializer(MaintenanceFilterSerializer):
    dataset = serializers.ChoiceField(
        choices=StatsDataset.choices, help_text="The tab of Stats. Only maintenance uses task."
    )
    content = serializers.ChoiceField(
        choices=ExportContent.choices,
        default=ExportContent.RECORDS,
        help_text="records for the entries that count, results for totals, rates and chart values.",
    )
    time_zone = serializers.CharField(default="UTC", max_length=64, help_text=_ZONE_HELP)
    language = serializers.ChoiceField(
        choices=MessageLanguage.choices, default=MessageLanguage.ENGLISH, help_text=_LANGUAGE_HELP
    )
    distance_unit = serializers.ChoiceField(
        choices=ReadingUnit.choices,
        default=ReadingUnit.KM,
        help_text="For what is calculated. Entered values keep their own unit.",
    )
    volume_unit = serializers.ChoiceField(
        choices=VolumeUnit.choices, default=VolumeUnit.LITRE, help_text="US gallons."
    )

    def validate_time_zone(self, value: str) -> str:
        return _known_zone(value)


def history_selection(filters: dict[str, Any]) -> HistorySelection:
    names = set(HistorySelection.__dataclass_fields__)
    return HistorySelection(**{name: filters[name] for name in filters if name in names})


def _csv(content: bytes, name: str) -> HttpResponse:
    return HttpResponse(
        content,
        content_type="text/csv; charset=utf-8",
        headers={"Content-Disposition": f'attachment; filename="odometrix-{name}.csv"'},
    )


class HistoryExportView(APIView):
    """The records History shows, as a spreadsheet."""

    content_negotiation_class = AnyAccept

    @extend_schema(
        operation_id="export_history",
        tags=["exports"],
        description="Every record that matches, newest first, with values and units as entered. "
        "Without filters this is the whole garage. Files are listed by name. Without a match only "
        "the headings remain. Text that a spreadsheet would calculate starts with an apostrophe.",
        parameters=[HistoryExportFilterSerializer],
        responses={(200, "text/csv"): OpenApiTypes.BINARY, **_errors(400, 401, 404)},
    )
    def get(self, request: Request, garage_id: UUID) -> HttpResponse:
        garage = _garage(request, garage_id)
        wanted = HistoryExportFilterSerializer(data=request.query_params)
        wanted.is_valid(raise_exception=True)
        filters = wanted.validated_data
        selection = history_selection(filters)
        if selection.vehicle_id and not garage.vehicles.filter(pk=selection.vehicle_id).exists():
            raise NotFound
        zone, language = ZoneInfo(filters["time_zone"]), filters["language"]
        records = selected_history(garage, selection, zone, language)
        return _csv(record_csv(records, filters["time_zone"], zone, language), "history")


class StatsExportView(APIView):
    """One tab of Stats, as a spreadsheet."""

    content_negotiation_class = AnyAccept

    @extend_schema(
        operation_id="export_stats",
        tags=["exports"],
        description="The records that count in one tab of Stats, or its results with one value in "
        "each row. The selection follows the other analytics. Missing results have no row. Without "
        "a match only the headings remain.",
        parameters=[StatsExportFilterSerializer],
        responses={(200, "text/csv"): OpenApiTypes.BINARY, **_errors(400, 401, 404)},
    )
    def get(self, request: Request, garage_id: UUID) -> HttpResponse:
        garage = _garage(request, garage_id)
        wanted = StatsExportFilterSerializer(data=request.query_params)
        wanted.is_valid(raise_exception=True)
        filters = wanted.validated_data
        vehicles = garage.vehicles.all()
        vehicle = None
        if vehicle_id := filters.get("vehicle_id"):
            vehicle = vehicles.filter(pk=vehicle_id).first()
            if vehicle is None:
                raise NotFound
            vehicles = vehicles.filter(pk=vehicle_id)
        elif filters["active_only"]:
            vehicles = vehicles.filter(archived_at=None)
        zone = ZoneInfo(filters["time_zone"])
        today = timezone.now().astimezone(zone).date()
        export = StatsExport(
            garage=garage,
            vehicles=list(vehicles),
            vehicle=vehicle,
            active_only=filters["active_only"],
            span=resolve_period(
                StatsPeriod(filters["period"]),
                today,
                custom_start=filters.get("start"),
                custom_end=filters.get("end"),
            ),
            today=today,
            zone_name=filters["time_zone"],
            zone=zone,
            language=filters["language"],
            distance_unit=filters["distance_unit"],
            volume_unit=filters["volume_unit"],
            task=filters["task"],
        )
        dataset, content = filters["dataset"], filters["content"]
        made = export.records if content == ExportContent.RECORDS else export.results
        return _csv(made(dataset), f"{dataset}-{content}")
