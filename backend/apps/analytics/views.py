from typing import Any, cast
from uuid import UUID

from django.utils import timezone
from drf_spectacular.utils import extend_schema
from rest_framework.exceptions import NotFound
from rest_framework.request import Request
from rest_framework.response import Response
from rest_framework.views import APIView

from apps.accounts.models import User
from apps.garages.models import Garage
from config.errors import ApiErrorSerializer

from .distance import garage_distance_analytics, resolve_zone
from .periods import StatsPeriod
from .serializers import DistanceAnalyticsFilterSerializer, DistanceAnalyticsSerializer


def _errors(*codes: int) -> dict[int, Any]:
    return dict.fromkeys(codes, ApiErrorSerializer)


def _garage(request: Request, garage_id: UUID) -> Garage:
    user = cast(User, request.user)
    garage = Garage.objects.visible_to(user).filter(pk=garage_id).first()
    if garage is None:
        raise NotFound
    return garage


class DistanceAnalyticsView(APIView):
    """Distance, coverage, adaptive chart buckets and source readings for a period."""

    @extend_schema(
        operation_id="get_distance_analytics",
        tags=["analytics"],
        description="Compute period distance, boundary interpolation flags, coverage dates, "
        "adaptive granularity buckets and source readings for a garage or single vehicle.",
        parameters=[DistanceAnalyticsFilterSerializer],
        responses={200: DistanceAnalyticsSerializer, **_errors(400, 401, 404)},
    )
    def get(self, request: Request, garage_id: UUID) -> Response:
        garage = _garage(request, garage_id)
        wanted = DistanceAnalyticsFilterSerializer(data=request.query_params)
        wanted.is_valid(raise_exception=True)
        params = wanted.validated_data

        vehicle = None
        if vehicle_id := params.get("vehicle_id"):
            vehicle = garage.vehicles.filter(pk=vehicle_id).first()
            if vehicle is None:
                raise NotFound

        tz_name, zone = resolve_zone(params["time_zone"])
        today = timezone.now().astimezone(zone).date()
        period = StatsPeriod(params["period"])

        resolved_tz, result, details = garage_distance_analytics(
            garage,
            preset=period,
            today=today,
            custom_start=params.get("start"),
            custom_end=params.get("end"),
            vehicle=vehicle,
            active_only=params["active_only"],
            time_zone=tz_name,
        )

        reading_rows = []
        for item in result.readings:
            detail = details[item.measured.reading.id]
            reading_rows.append(
                {
                    "client_id": item.measured.reading.id,
                    "vehicle_id": item.vehicle_id,
                    "occurred_at": detail.record.occurred_at,
                    "entered_value": detail.entered_value,
                    "entered_unit": detail.entered_unit,
                    "odometer_km": detail.odometer_km,
                    "meter_change": detail.meter_change,
                    "meter_end_value": detail.meter_end_value,
                    "trip_km": item.measured.trip_km,
                    "distance_km": item.measured.distance_km,
                    "problem": item.measured.problem,
                    "boundary": item.boundary,
                }
            )

        payload = {
            "period": period.value,
            "start": result.start,
            "end": result.end,
            "time_zone": resolved_tz,
            "granularity": result.granularity.value,
            "distance_km": result.distance_km,
            "estimated": result.estimated,
            "minimum": result.minimum,
            "has_discontinuity": result.has_discontinuity,
            "covered_start": result.covered_start,
            "covered_end": result.covered_end,
            "buckets": result.buckets,
            "vehicles": result.vehicles,
            "readings": reading_rows,
        }
        return Response(DistanceAnalyticsSerializer(payload).data)
