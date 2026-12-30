import uuid
from decimal import ROUND_HALF_UP, Decimal
from typing import ClassVar

from django.conf import settings
from django.core.validators import MinValueValidator
from django.db import models
from django.db.models import F, Q

from apps.garages.models import Garage
from apps.vehicles.models import Vehicle

KM_PER_MILE = Decimal("1.609344")
TENTH = Decimal("0.1")


def tenths(value: Decimal) -> Decimal:
    return value.quantize(TENTH, rounding=ROUND_HALF_UP)


class RecordType(models.TextChoices):
    """What a record describes. Each type joins with the table that holds its details."""

    READING = "reading"
    MAINTENANCE = "maintenance"
    FUEL = "fuel"
    CHARGING = "charging"
    EXPENSE = "expense"
    NOTE = "note"


class ReadingUnit(models.TextChoices):
    KM = "km"
    MI = "mi"

    def exact_km(self, value: Decimal) -> Decimal:
        return value * KM_PER_MILE if self is ReadingUnit.MI else value

    def to_km(self, value: Decimal) -> Decimal:
        """Kilometres to one decimal, rounded half away from zero as Formats does in Dart."""
        return tenths(self.exact_km(value))


class MeterChange(models.TextChoices):
    """What happened to the odometer since the reading before, if anything."""

    NONE = "none"
    REPLACEMENT = "replacement"
    ROLLOVER = "rollover"


class Record(models.Model):
    """One entry on a vehicle's timeline, whatever its type. Create it through services.

    See docs/adr/0010-shared-record-with-typed-details.md.
    """

    id = models.UUIDField(primary_key=True, default=uuid.uuid4, editable=False)
    garage = models.ForeignKey(Garage, on_delete=models.PROTECT, related_name="records")
    vehicle = models.ForeignKey(Vehicle, on_delete=models.PROTECT, related_name="records")
    record_type = models.CharField(max_length=12, choices=RecordType.choices)
    occurred_at = models.DateTimeField()
    description = models.CharField(max_length=200, blank=True)
    notes = models.TextField(blank=True)

    # Three decimals cover every currency a garage can use. Null means unknown, never zero.
    total_amount = models.DecimalField(
        max_digits=17,
        decimal_places=3,
        null=True,
        blank=True,
        validators=[MinValueValidator(Decimal(0))],
    )
    currency = models.CharField(max_length=3, blank=True)

    # Null for an imported record if its source does not tell whose it was.
    author = models.ForeignKey(
        settings.AUTH_USER_MODEL, null=True, on_delete=models.PROTECT, related_name="records"
    )
    # Chosen by the device that saved it first, so sending it again adds nothing.
    client_id = models.UUIDField(editable=False)
    version = models.PositiveIntegerField(default=1)
    deleted_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        constraints: ClassVar = [
            models.UniqueConstraint(
                fields=("garage", "client_id"), name="records_one_per_client_id"
            ),
            models.CheckConstraint(
                condition=Q(record_type__in=RecordType.values), name="records_known_type"
            ),
            models.CheckConstraint(
                condition=~Q(record_type="expense") | Q(total_amount__isnull=False),
                name="records_expense_paid",
            ),
            models.CheckConstraint(
                condition=Q(total_amount__gte=0), name="records_amount_not_negative"
            ),
            models.CheckConstraint(
                condition=Q(total_amount__isnull=True, currency="")
                | Q(total_amount__isnull=False, currency__regex=r"^[A-Z]{3}$")
                | Q(record_type="maintenance", currency__regex=r"^[A-Z]{3}$"),
                name="records_amount_has_currency",
            ),
        ]
        indexes: ClassVar = [
            models.Index(
                fields=("garage", "vehicle", "occurred_at", "id"), name="records_vehicle_timeline"
            ),
            models.Index(fields=("garage", "occurred_at", "id"), name="records_garage_timeline"),
        ]

    def __str__(self) -> str:
        return f"{self.record_type} at {self.occurred_at:%Y-%m-%d %H:%M}"


def _distance() -> "models.DecimalField[Decimal, Decimal]":
    return models.DecimalField(
        max_digits=12, decimal_places=1, validators=[MinValueValidator(Decimal(0))]
    )


class ReadingDetail(models.Model):
    """What the odometer showed, as it was entered and in kilometres for calculations."""

    record = models.OneToOneField(
        Record, primary_key=True, on_delete=models.CASCADE, related_name="reading"
    )
    entered_value = _distance()
    entered_unit = models.CharField(max_length=2, choices=ReadingUnit.choices)
    odometer_km = _distance()
    # A replacement or a rollover belongs to the first reading after it.
    meter_change = models.CharField(
        max_length=11, choices=MeterChange.choices, default=MeterChange.NONE
    )
    # In entered_unit: the old odometer's last reading, or the number at which it rolls over. Null
    # when nobody noted the last reading, which leaves the distance up to the change unknown.
    meter_end_value = models.DecimalField(
        max_digits=12,
        decimal_places=1,
        null=True,
        blank=True,
        validators=[MinValueValidator(Decimal(0))],
    )

    class Meta:
        constraints: ClassVar = [
            models.CheckConstraint(
                condition=Q(entered_value__gte=0), name="records_reading_not_negative"
            ),
            models.CheckConstraint(
                condition=Q(odometer_km__gte=0), name="records_reading_km_not_negative"
            ),
            models.CheckConstraint(
                condition=Q(entered_unit__in=("km", "mi")), name="records_reading_known_unit"
            ),
            models.CheckConstraint(
                condition=Q(meter_change="none", meter_end_value__isnull=True)
                | Q(meter_change="replacement", meter_end_value__isnull=True)
                | Q(meter_change="replacement", meter_end_value__gte=0)
                | Q(
                    meter_change="rollover",
                    meter_end_value__isnull=False,
                    meter_end_value__gt=F("entered_value"),
                ),
                name="records_reading_possible_change",
            ),
        ]

    def __str__(self) -> str:
        return f"{self.entered_value} {self.entered_unit}"


class NoteDetail(models.Model):
    record = models.OneToOneField(
        Record, primary_key=True, on_delete=models.CASCADE, related_name="note"
    )
    tags = models.JSONField(default=list, blank=True)
    related = models.ForeignKey(
        Record, null=True, blank=True, on_delete=models.SET_NULL, related_name="referring_notes"
    )

    def __str__(self) -> str:
        return f"Note {self.record_id}"


class VisitCategory(models.TextChoices):
    SERVICE = "service"
    REPAIR = "repair"
    UPGRADE = "upgrade"


class MaintenanceDetail(models.Model):
    record = models.OneToOneField(
        Record, primary_key=True, on_delete=models.CASCADE, related_name="maintenance"
    )
    category = models.CharField(max_length=7, choices=VisitCategory.choices)
    workshop = models.CharField(max_length=200, blank=True)
    tags = models.JSONField(default=list, blank=True)

    class Meta:
        constraints: ClassVar = [
            models.CheckConstraint(
                condition=Q(category__in=VisitCategory.values), name="records_visit_category"
            )
        ]

    def __str__(self) -> str:
        return self.get_category_display()


class WorkItem(models.Model):
    visit = models.ForeignKey(MaintenanceDetail, on_delete=models.CASCADE, related_name="items")
    position = models.PositiveIntegerField()
    description = models.CharField(max_length=200)
    amount = models.DecimalField(max_digits=17, decimal_places=3, null=True, blank=True)

    class Meta:
        ordering = ("position",)
        constraints: ClassVar = [
            models.UniqueConstraint(fields=("visit", "position"), name="records_item_position"),
            models.CheckConstraint(condition=Q(amount__gte=0), name="records_item_not_negative"),
        ]

    def __str__(self) -> str:
        return self.description


class ExpenseCategory(models.TextChoices):
    INSURANCE = "insurance"
    REGISTRATION_TAX = "registration_tax"
    PARKING = "parking"
    TOLLS = "tolls"
    WASHING_DETAILING = "washing_detailing"
    ACCESSORIES = "accessories"
    FINES = "fines"
    OTHER = "other"


class ExpenseDetail(models.Model):
    record = models.OneToOneField(
        Record, primary_key=True, on_delete=models.CASCADE, related_name="expense"
    )
    category = models.CharField(max_length=20, choices=ExpenseCategory.choices)
    label = models.CharField(max_length=80, blank=True)

    class Meta:
        constraints: ClassVar = [
            models.CheckConstraint(
                condition=Q(category__in=ExpenseCategory.values), name="records_expense_category"
            ),
        ]

    def __str__(self) -> str:
        return self.label or self.get_category_display()


class FuelDetail(models.Model):
    """One fill-up. Its total, currency and optional reading belong to the same record."""

    record = models.OneToOneField(
        Record, primary_key=True, on_delete=models.CASCADE, related_name="fuel"
    )
    volume = models.DecimalField(max_digits=14, decimal_places=6, null=True, blank=True)
    unit = models.CharField(max_length=6, choices=[("litre", "Litre"), ("gallon", "US gallon")])
    unit_price = models.DecimalField(max_digits=20, decimal_places=6, null=True, blank=True)
    calculated = models.CharField(
        max_length=10,
        default="none",
        choices=[
            ("none", "None"),
            ("volume", "Volume"),
            ("unit_price", "Unit price"),
            ("total", "Total"),
        ],
    )
    grade = models.CharField(max_length=100, blank=True)
    station = models.CharField(max_length=200, blank=True)
    fill = models.CharField(
        max_length=7,
        choices=[("unknown", "Unknown"), ("partial", "Partial"), ("full", "Full")],
        default="unknown",
    )
    missed = models.BooleanField(default=False)

    class Meta:
        constraints: ClassVar = [
            models.CheckConstraint(
                condition=Q(volume__gt=0, unit_price__gte=0), name="records_fuel_quantities"
            ),
            models.CheckConstraint(
                condition=Q(
                    unit__in=("litre", "gallon"),
                    fill__in=("unknown", "partial", "full"),
                    calculated__in=("none", "total", "volume", "unit_price"),
                ),
                name="records_fuel_choices",
            ),
        ]

    def __str__(self) -> str:
        return f"Fuel at {self.record.occurred_at:%Y-%m-%d %H:%M}"


class ChargingLocation(models.TextChoices):
    HOME = "home"
    WORKPLACE = "workplace"
    PUBLIC = "public"
    OTHER = "other"


class ChargingCurrent(models.TextChoices):
    AC = "ac", "AC"
    DC = "dc", "DC"


class ChargingDetail(models.Model):
    record = models.OneToOneField(
        Record, primary_key=True, on_delete=models.CASCADE, related_name="charging"
    )
    location = models.CharField(max_length=9, choices=ChargingLocation.choices)
    energy_kwh = models.DecimalField(max_digits=9, decimal_places=3, null=True, blank=True)
    power_kw = models.DecimalField(max_digits=9, decimal_places=3, null=True, blank=True)
    tariff_per_kwh = models.DecimalField(max_digits=14, decimal_places=6, null=True, blank=True)
    battery_start = models.PositiveSmallIntegerField(null=True, blank=True)
    battery_end = models.PositiveSmallIntegerField(null=True, blank=True)
    duration_minutes = models.PositiveIntegerField(null=True, blank=True)
    current = models.CharField(max_length=2, choices=ChargingCurrent.choices, null=True, blank=True)  # noqa: DJ001

    class Meta:
        constraints: ClassVar = [
            models.CheckConstraint(
                condition=Q(location__in=ChargingLocation.values), name="charging_location"
            ),
            models.CheckConstraint(
                condition=Q(current__in=ChargingCurrent.values), name="charging_current"
            ),
            models.CheckConstraint(
                condition=Q(
                    energy_kwh__gt=0, power_kw__gt=0, duration_minutes__gt=0, tariff_per_kwh__gte=0
                ),
                name="charging_quantities",
            ),
            models.CheckConstraint(
                condition=Q(battery_start__lte=100, battery_end__lte=100),
                name="charging_percentages",
            ),
        ]

    def __str__(self) -> str:
        return f"{self.location} ({self.record_id})"
