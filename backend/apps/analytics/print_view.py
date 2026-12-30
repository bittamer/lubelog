"""The printable vehicle history. Django draws it, because browsers print pages and not a canvas."""

from collections.abc import Iterable
from decimal import Decimal
from typing import Any
from uuid import UUID
from zoneinfo import ZoneInfo

from django.http import Http404, HttpRequest, HttpResponse, HttpResponseRedirect
from django.shortcuts import render
from django.utils import timezone
from django.views.decorators.http import require_GET
from rest_framework import serializers

from apps.garages.models import Garage
from apps.notifications.messages import calendar_day
from apps.notifications.models import MessageLanguage
from apps.records.models import Record
from apps.vehicles.models import Vehicle

from .export_views import HistoryExportFilterSerializer, history_selection
from .export_words import EXPENSES, FILLS, TYPES, VISITS, category_of, word
from .history import HistorySelection, at_of, selected_history, tags_of
from .spreadsheet import plain

_SPACE = "\u00a0"
_LABELS = (
    "title", "back", "print", "dates", "filters", "none", "count", "spending", "date", "vehicle",
    "entry", "odometer", "amount", "files", "nothing", "blank",
)  # fmt: skip


class PrintFilterSerializer(HistoryExportFilterSerializer):
    theme = serializers.ChoiceField(choices=["dark", "light"], required=False)


@require_GET
def print_history(request: HttpRequest, garage_id: UUID) -> HttpResponse:
    if not request.user.is_authenticated:
        return HttpResponseRedirect("/sign-in")
    # Someone else's garage gets the same answer as one that does not exist.
    garage = Garage.objects.visible_to(request.user).filter(pk=garage_id).first()
    if garage is None:
        raise Http404
    wanted = PrintFilterSerializer(data=request.GET)
    if not wanted.is_valid():
        return HttpResponse(
            "This address has an unknown filter.", status=400, content_type="text/plain"
        )
    filters = wanted.validated_data
    selection = history_selection(filters)
    vehicle = None
    if selection.vehicle_id:
        vehicle = garage.vehicles.filter(pk=selection.vehicle_id).first()
        if vehicle is None:
            raise Http404
    zone = ZoneInfo(filters["time_zone"])
    page = _Page(MessageLanguage(filters["language"]), zone)
    records = selected_history(garage, selection, zone, page.language)
    context = {
        "say": {key: page.say(key) for key in _LABELS},
        "language": page.language.value,
        "theme": filters.get("theme", ""),
        "name": vehicle.name if vehicle else page.say("all_vehicles"),
        "about": _about(vehicle) if vehicle else garage.name,
        "named": vehicle is None,
        "back": f"/vehicles/{vehicle.pk}/history"
        if vehicle and vehicle.is_archived
        else "/history",
        "dates": page.dates(selection),
        "chosen": page.filters(selection),
        "totals": page.totals(records),
        "rows": [page.row(record) for record in records],
        "prepared": page.say("prepared").format(page.moment(timezone.now()), filters["time_zone"]),
    }
    return render(request, "print/history.html", context)


def _about(vehicle: Vehicle) -> str:
    model = " ".join(part for part in (vehicle.make, vehicle.model) if part)
    known = [model, str(vehicle.year or ""), vehicle.license_plate]
    return " · ".join(part for part in known if part)


class _Page:
    def __init__(self, language: MessageLanguage, zone: ZoneInfo) -> None:
        self.language, self.zone = language, zone

    def say(self, key: str) -> str:
        return word(key, self.language)

    def number(self, value: Decimal) -> str:
        """Every digit as entered, grouped as this language writes numbers."""
        whole, _, rest = plain(value).partition(".")
        text = f"{int(whole):,}" + (f".{rest}" if rest else "")
        if self.language is MessageLanguage.ENGLISH:
            return text
        return text.translate(str.maketrans(",.", ".,"))

    def money(self, amount: Decimal, currency: str) -> str:
        return f"{currency}{_SPACE}{self.number(amount)}"

    def moment(self, at: Any) -> str:
        here = at.astimezone(self.zone)
        clock = f"{here:%H:%M}"
        if self.language is MessageLanguage.INDONESIAN:
            clock = clock.replace(":", ".")
        return f"{calendar_day(here.date(), self.language)}{_SPACE}{clock}"

    def dates(self, selection: HistorySelection) -> str:
        start, end = (
            day and calendar_day(day, self.language) for day in (selection.start, selection.end)
        )
        if start and end:
            return f"{start} \u2013 {end}"
        if start:
            return self.say("from_date").format(start)
        return self.say("until_date").format(end) if end else self.say("all_time")

    def filters(self, selection: HistorySelection) -> str:
        def names(table: Any, chosen: Iterable[str]) -> list[str]:
            return [name for value, name in table[self.language].items() if value in chosen]

        chosen = [
            *names(TYPES, selection.types),
            *names(VISITS, selection.maintenance_categories),
            *names(EXPENSES, selection.expense_categories),
            *(f"#{tag}" for tag in selection.tags),
        ]
        if selection.fuel_grade.strip():
            chosen.append(selection.fuel_grade.strip())
        if selection.search.strip():
            chosen.append(f"“{selection.search.strip()}”")
        return " · ".join(chosen) or self.say("none")

    def totals(self, records: list[Record]) -> list[str]:
        """Each saved total once. Another currency has its own sum and is never converted."""
        sums: dict[str, Decimal] = {}
        for record in records:
            if record.total_amount is not None:
                sums[record.currency] = sums.get(record.currency, Decimal(0)) + record.total_amount
        return [self.money(amount, currency) for currency, amount in sums.items()]

    def row(self, record: Record) -> dict[str, Any]:
        reading = record.reading if hasattr(record, "reading") else None
        amount = record.total_amount
        return {
            "moment": self.moment(at_of(record)),
            "vehicle": record.vehicle.name,
            "title": self._title(record),
            "details": " · ".join(part for part in self._details(record) if part),
            "notes": record.notes,
            # Names only. Nothing here opens a file.
            "files": ", ".join(file.name for file in record.attachments.all()),
            "odometer": reading
            and f"{self.number(reading.entered_value)}{_SPACE}{reading.entered_unit}",
            "amount": None if amount is None else self.money(amount, record.currency),
        }

    def _title(self, record: Record) -> str:
        first, second = TYPES[self.language][record.record_type], record.description
        if hasattr(record, "maintenance"):
            first = category_of("maintenance", record.maintenance.category, self.language)
        elif hasattr(record, "expense"):
            first = category_of("expense", record.expense.category, self.language)
            second = record.expense.label
        elif hasattr(record, "charging"):
            second = category_of("charging", record.charging.location, self.language)
        elif hasattr(record, "fuel"):
            second = record.fuel.grade
        return " · ".join(part for part in (first, second) if part)

    def _details(self, record: Record) -> list[str]:
        parts: list[str] = []
        if hasattr(record, "fuel"):
            parts += self._fuel(record)
        if hasattr(record, "charging"):
            parts += self._charging(record)
        if hasattr(record, "maintenance"):
            visit = record.maintenance
            for item in visit.items.all():
                cost = "" if item.amount is None else self.money(item.amount, record.currency)
                parts.append(f"{item.description} {cost}".strip())
            parts.append(visit.workshop)
        if hasattr(record, "reading") and record.reading.meter_change != "none":
            change, end = self.say(record.reading.meter_change), record.reading.meter_end_value
            if end is not None:
                unit = record.reading.entered_unit
                where = f"{self.number(end)}{_SPACE}{unit}"
                change = self.say("before_change").format(change, where)
            parts.append(change)
        return [*parts, *(f"#{tag}" for tag in tags_of(record))]

    def _fuel(self, record: Record) -> list[str]:
        fuel, unit = record.fuel, self.say(record.fuel.unit)
        parts = []
        price = "" if fuel.unit_price is None else self.money(fuel.unit_price, record.currency)
        if fuel.volume is not None:
            volume = f"{self.number(fuel.volume)}{_SPACE}{unit}"
            parts.append(self.say("at_price").format(volume, price, unit) if price else volume)
        elif price:
            parts.append(f"{price}/{unit}")
        if fuel.fill != "unknown":
            parts.append(FILLS[self.language][fuel.fill])
        if fuel.missed:
            parts.append(self.say("missed"))
        return [*parts, fuel.station]

    def _charging(self, record: Record) -> list[str]:
        charge = record.charging
        parts = []
        if charge.energy_kwh is not None:
            parts.append(f"{self.number(charge.energy_kwh)}{_SPACE}kWh")
        if charge.tariff_per_kwh is not None:
            parts.append(f"{self.money(charge.tariff_per_kwh, record.currency)}/kWh")
        if charge.power_kw is not None:
            parts.append(f"{self.number(charge.power_kw)}{_SPACE}kW")
        if charge.battery_start is not None or charge.battery_end is not None:
            ends = (
                "?" if e is None else f"{e}%" for e in (charge.battery_start, charge.battery_end)
            )
            parts.append(" → ".join(ends))
        if charge.duration_minutes is not None:
            minutes = self.number(Decimal(charge.duration_minutes))
            parts.append(self.say("minutes_value").format(minutes))
        return [*parts, (charge.current or "").upper()]
