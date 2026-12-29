"""Exact fill-up arithmetic, shared with Flutter through fixtures/calculations/fuel.json."""

from decimal import ROUND_HALF_UP, Decimal, localcontext
from typing import Any

from rest_framework import serializers

from .models import FuelDetail


class Exact(serializers.DecimalField):
    def to_internal_value(self, data: Any) -> Decimal:
        if not isinstance(data, str):
            raise serializers.ValidationError("Send a decimal string.")
        return super().to_internal_value(data)


class FuelSerializer(serializers.ModelSerializer[FuelDetail]):
    volume = Exact(
        max_digits=14,
        decimal_places=6,
        min_value=Decimal("0.000001"),
        allow_null=True,
        required=False,
        default=None,
    )
    unit_price = Exact(
        max_digits=20,
        decimal_places=6,
        min_value=Decimal(0),
        allow_null=True,
        required=False,
        default=None,
    )
    grade = serializers.CharField(max_length=100, allow_blank=True, default="")
    station = serializers.CharField(max_length=200, allow_blank=True, default="")
    missed = serializers.BooleanField(default=False)

    class Meta:
        model = FuelDetail
        fields = (
            "volume",
            "unit",
            "unit_price",
            "grade",
            "station",
            "fill",
            "missed",
            "calculated",
        )

    def validate(self, attrs: dict[str, Any]) -> dict[str, Any]:
        attrs.setdefault("fill", "unknown")
        attrs.setdefault("calculated", "none")
        return attrs


def complete_purchase(data: dict[str, Any]) -> None:
    fuel = data["fuel"]
    derived = fuel["calculated"]
    volume = None if derived == "volume" else fuel["volume"]
    price = None if derived == "unit_price" else fuel["unit_price"]
    total = None if derived == "total" else data["total_amount"]
    if volume is None and total is None:
        raise serializers.ValidationError("Supply volume or total.")
    with localcontext() as ctx:
        ctx.prec = 40
        ctx.rounding = ROUND_HALF_UP
        if total is None and price is not None and volume is not None:
            field, value = "total", (volume * price).quantize(Decimal(".001"))
        elif price is None and total is not None and volume is not None:
            field, value = "unit_price", (total / volume).quantize(Decimal(".000001"))
        elif volume is None and price is not None and total is not None:
            if not price:
                raise serializers.ValidationError("Cannot infer volume from a zero price.")
            field, value = "volume", (total / price).quantize(Decimal(".000001"))
        elif derived != "none":
            raise serializers.ValidationError("Missing inputs for calculation.")
        else:
            field, value = "", Decimal(0)
    if field:
        if value >= 10**14 or (field == "volume" and not 0 < value < 10**8):
            raise serializers.ValidationError("Calculation outside supported range.")
        target, key = (data, "total_amount") if field == "total" else (fuel, field)
        if derived != "none" and target[key] not in (None, value):
            raise serializers.ValidationError("Incorrect calculated amount.")
        fuel["calculated"] = field
        target[key] = value
    if (data["total_amount"] is not None) != bool(data["currency"]):
        raise serializers.ValidationError("Supply currency with a paid or calculated total.")
