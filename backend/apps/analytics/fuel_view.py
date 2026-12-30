from collections import defaultdict
from collections.abc import Collection, Iterable
from datetime import datetime, time, tzinfo
from typing import Any
from uuid import UUID

from django.db.models import Q
from django.utils import timezone
from drf_spectacular.utils import extend_schema
from rest_framework import serializers
from rest_framework.exceptions import NotFound
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.garages.models import Garage
from apps.records.distance import Observation
from apps.records.models import Record
from apps.vehicles.models import Powertrain, Vehicle

from .distance import resolve_zone
from .fuel import Fill, FuelReport, fuel_report
from .periods import DateSpan, StatsPeriod, resolve_period
from .serializers import DistanceAnalyticsFilterSerializer
from .views import _errors, _garage


class FuelIntervalSerializer(serializers.Serializer[Any]):
    grade = serializers.CharField(
        allow_null=True, allow_blank=True, help_text="Null for mixed grades, empty for unnamed."
    )
    distance_km = serializers.CharField()
    litres = serializers.CharField()
    client_ids = serializers.ListField(
        child=serializers.UUIDField(),
        help_text="Opening boundary first, then purchases included in litres.",
    )


class FuelPriceSerializer(serializers.Serializer[Any]):
    grade = serializers.CharField(allow_blank=True)
    currency = serializers.CharField()
    amount = serializers.CharField(
        help_text="Sum of pump price times entered volume for priced fills."
    )
    litres = serializers.CharField()
    client_ids = serializers.ListField(child=serializers.UUIDField())


class FuelReportSerializer(serializers.Serializer[Any]):
    vehicle_id = serializers.UUIDField()
    distance_km = serializers.CharField(allow_null=True)
    litres = serializers.CharField(allow_null=True)
    intervals = FuelIntervalSerializer(many=True)
    prices = FuelPriceSerializer(many=True)


def garage_fuel(
    garage: Garage,
    vehicles: Iterable[Vehicle],
    span: DateSpan | None,
    zone: tzinfo,
    only: Collection[UUID] | None = None,
) -> list[tuple[Vehicle, FuelReport]]:
    """The fuel report of every given vehicle that burns fuel. With client IDs, of those alone."""
    vehicles = list(vehicles)
    start = datetime.combine(span.start, time.min, zone) if span else None
    end = datetime.combine(span.end, time.max, zone) if span else None
    grouped: dict[UUID, list[Record]] = defaultdict(list)
    records = Record.objects.filter(
        Q(fuel__isnull=False) | Q(reading__isnull=False),
        garage=garage,
        vehicle__in=vehicles,
        deleted_at=None,
    ).select_related("fuel", "reading")
    if only is not None:
        records = records.filter(client_id__in=only)
    for record in records:
        grouped[record.vehicle_id].append(record)
    results: list[tuple[Vehicle, FuelReport]] = []
    for vehicle in vehicles:
        if vehicle.powertrain == Powertrain.BATTERY_ELECTRIC:
            continue
        fills = []
        readings = []
        for record in grouped[vehicle.pk]:
            at = record.occurred_at.replace(
                microsecond=record.occurred_at.microsecond // 1000 * 1000
            )
            cid = str(record.client_id)
            if hasattr(record, "reading"):
                r = record.reading
                readings.append(
                    Observation.entered(
                        cid,
                        at,
                        r.entered_value,
                        r.entered_unit,
                        r.meter_change,
                        r.meter_end_value,
                    )
                )
            day = at.astimezone(zone).date()
            if (
                not hasattr(record, "fuel")
                or (vehicle.purchased_at and day < vehicle.purchased_at)
                or (vehicle.sold_at and day > vehicle.sold_at)
                or (not vehicle.sold_at and vehicle.archived_at and at >= vehicle.archived_at)
            ):
                continue
            f = record.fuel
            fills.append(
                Fill(
                    cid,
                    at,
                    f.volume,
                    f.unit,
                    f.grade,
                    f.fill,
                    f.missed,
                    f.unit_price,
                    record.currency,
                    record.total_amount if f.calculated == "unit_price" else None,
                )
            )
        report = fuel_report(
            fills,
            readings,
            start=start,
            end=end,
            economy=vehicle.powertrain != Powertrain.PLUG_IN_HYBRID,
        )
        results.append((vehicle, report))
    return results


class FuelAnalyticsView(APIView):
    @extend_schema(
        operation_id="get_fuel_analytics",
        tags=["analytics"],
        description="Exact decimal totals per vehicle for intervals ending in the period "
        "and priced purchases by grade. Divide after aggregation.",
        parameters=[DistanceAnalyticsFilterSerializer],
        responses={200: FuelReportSerializer(many=True), **_errors(400, 401, 404)},
    )
    def get(self, request: Request, garage_id: UUID) -> Response:
        garage = _garage(request, garage_id)
        wanted = DistanceAnalyticsFilterSerializer(data=request.query_params)
        wanted.is_valid(raise_exception=True)
        params = wanted.validated_data
        vehicles = garage.vehicles.all()
        if vehicle_id := params.get("vehicle_id"):
            vehicles = vehicles.filter(pk=vehicle_id)
            if not vehicles.exists():
                raise NotFound
        elif params["active_only"]:
            vehicles = vehicles.filter(archived_at=None)
        _, zone = resolve_zone(params["time_zone"])
        span = resolve_period(
            StatsPeriod(params["period"]),
            timezone.now().astimezone(zone).date(),
            custom_start=params.get("start"),
            custom_end=params.get("end"),
        )
        results = [
            {
                "vehicle_id": vehicle.pk,
                "distance_km": report.distance_km,
                "litres": report.litres,
                "intervals": report.intervals,
                "prices": report.prices,
            }
            for vehicle, report in garage_fuel(garage, vehicles, span, zone)
        ]
        return Response(FuelReportSerializer(results, many=True).data)
