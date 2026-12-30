#!/usr/bin/env python3
"""Generate the synthetic LubeLogger sources in this directory. Uses only the standard library.

The output depends on nothing but this file: no clock, no randomness and no real data.
    generate.py              rewrite the PostgreSQL scripts, media and facts
    generate.py --check      change nothing and fail if any of them is stale
    generate.py --documents  print every record as JSON, the input for the LiteDB files
    generate.py --record-litedb  note which records the LiteDB files and LubeLogger's figures are of
tools/legacy-fixtures.sh also rebuilds the LiteDB files and asks LubeLogger for its figures.
"""

import hashlib
import json
import sys
from collections import defaultdict
from datetime import date, timedelta
from decimal import Decimal
from itertools import pairwise
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
XSR_SWAP = date(2024, 5, 18)
AS_OF = date(2026, 6, 30)  # "Today" for the fixtures. Overdue work is overdue on this date.

Document = dict[str, Any]

# Integer values of the enums in the legacy application.
SERVICE, REPAIR, UPGRADE = 0, 1, 4
CRITICAL, NORMAL, LOW = 0, 1, 2
BACKLOG, IN_PROGRESS, DONE = 0, 1, 3
BY_DATE, BY_ODOMETER, BY_BOTH = 0, 1, 2

BY_VEHICLE = (
    "gasrecords", "servicerecords", "collisionrecords", "upgraderecords", "taxrecords",
    "odometerrecords", "notes", "reminderrecords", "planrecords", "supplyrecords",
    "equipmentrecords", "inspectionrecords",
)  # fmt: skip


class Source:
    """One legacy installation: its records by table and its media files."""

    def __init__(self, name: str) -> None:
        self.name = name
        self.tables: dict[str, list[Document]] = defaultdict(list)
        self.media: dict[str, bytes] = {}
        self.missing: list[str] = []
        self.scenarios: dict[str, dict[str, list[int]]] = defaultdict(lambda: defaultdict(list))
        self._distance: dict[int, list[tuple[date, int]]] = defaultdict(list)
        self.unadjusted_swap: dict[int, date] = {}

    def travelled(self, vehicle_id: int, day: date, km: int) -> None:
        """Record the true cumulative distance, in date order. Every other mileage follows it."""
        self._distance[vehicle_id].append((day, km))

    def distance(self, vehicle_id: int, day: date) -> int:
        """The true cumulative distance on a day, on a straight line between the known ones."""
        known = self._distance[vehicle_id]
        for (first, low), (last, high) in pairwise(known):
            if first <= day <= last:
                return low + (high - low) * (day - first).days // max((last - first).days, 1)
        return known[0][1] if day < known[0][0] else known[-1][1]

    def odometer(self, vehicle_id: int, day: date) -> int:
        """What the owner read and logged. It falls when a new meter was never accounted for."""
        swap = self.unadjusted_swap.get(vehicle_id)
        before = self.distance(vehicle_id, swap) if swap and day >= swap else 0
        return self.distance(vehicle_id, day) - before

    def add(self, table: str, record: Document, *scenarios: str) -> int:
        number = len(self.tables[table]) + 1
        self.tables[table].append({"Id": number, **record})
        for scenario in scenarios:
            self.scenarios[scenario][table].append(number)
        return number

    def attach(self, title: str, kind: str = "pdf", *, lost: bool = False) -> list[Document]:
        """A receipt on disk, or with lost=True a reference whose file is gone."""
        content = pdf(title) if kind == "pdf" else SVG.replace("TITLE", title).encode()
        folder = "documents" if kind == "pdf" else "images"
        name = hashlib.sha256(f"{self.name}/{title}".encode()).hexdigest()[:32]
        location = f"/{folder}/{name}.{kind}"
        if lost:
            self.missing.append(location)
        else:
            self.media[location] = content
        return [{"Name": f"{title}.{kind}", "Location": location, "IsPending": False}]


SVG = (
    '<svg xmlns="http://www.w3.org/2000/svg" width="320" height="180">'
    '<rect width="320" height="180" fill="#e8590c"/><text x="16" y="96">TITLE</text></svg>\n'
)


def pdf(title: str) -> bytes:
    """A one-page PDF with a correct cross-reference table."""
    text = f"BT /F1 14 Tf 40 150 Td (Synthetic receipt: {title}) Tj ET"
    objects = [
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 420 200] /Contents 4 0 R "
        "/Resources << /Font << /F1 5 0 R >> >> >>",
        f"<< /Length {len(text)} >>\nstream\n{text}\nendstream",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
    ]
    body = "%PDF-1.4\n"
    offsets = []
    for number, content in enumerate(objects, start=1):
        offsets.append(len(body))
        body += f"{number} 0 obj\n{content}\nendobj\n"
    table = "".join(f"{offset:010d} 00000 n \n" for offset in offsets)
    return (
        f"{body}xref\n0 6\n0000000000 65535 f \n{table}"
        f"trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n{len(body)}\n%%EOF\n"
    ).encode("ascii")


def moment(day: date) -> str:
    return f"{day.isoformat()}T00:00:00"


def field(name: str, value: str) -> Document:
    return {"Name": name, "Value": value, "IsRequired": False, "FieldType": 0}


def vehicle(make: str, model: str, year: int, plate: str, bought: str, **extra: Any) -> Document:
    return {
        "ImageLocation": "/defaults/noimage.png",
        "MapLocation": "",
        "Year": year,
        "Make": make,
        "Model": model,
        "LicensePlate": plate,
        "PurchaseDate": bought,
        "SoldDate": "",
        "PurchasePrice": 0,
        "SoldPrice": 0,
        "IsElectric": False,
        "IsDiesel": False,
        "UseHours": False,
        "OdometerOptional": False,
        "ExtraFields": [],
        "Tags": [],
        "HasOdometerAdjustment": False,
        "OdometerMultiplier": "1",
        "OdometerDifference": "0",
        "DashboardMetrics": [0],
        "VehicleIdentifier": "LicensePlate",
        **extra,
    }


def work(
    vehicle_id: int, day: date, mileage: int, description: str, cost: int | Decimal, **extra: Any
) -> Document:
    """A service, repair or upgrade. They share one shape."""
    return {
        "VehicleId": vehicle_id,
        "Date": moment(day),
        "Mileage": mileage,
        "Description": description,
        "Cost": cost,
        "Notes": "",
        "Files": [],
        "Tags": [],
        "ExtraFields": [],
        "RequisitionHistory": [],
        **extra,
    }


def tax(vehicle_id: int, day: date, description: str, cost: int, **extra: Any) -> Document:
    return {
        "VehicleId": vehicle_id,
        "Date": moment(day),
        "Description": description,
        "Cost": cost,
        "Notes": "",
        "IsRecurring": False,
        "RecurringInterval": 12,
        "CustomMonthInterval": 0,
        "CustomMonthIntervalUnit": 1,
        "Files": [],
        "Tags": [],
        "ExtraFields": [],
        **extra,
    }


def reading(vehicle_id: int, day: date, before: int, after: int, **extra: Any) -> Document:
    return {
        "VehicleId": vehicle_id,
        "Date": moment(day),
        "InitialMileage": before,
        "Mileage": after,
        "DistanceTraveled": after - before,  # Computed, but the legacy app stores it too.
        "Notes": "",
        "Tags": [],
        "Files": [],
        "ExtraFields": [],
        "EquipmentRecordId": [],
        **extra,
    }


def note(vehicle_id: int, title: str, text: str, *, pinned: bool = False) -> Document:
    return {
        "VehicleId": vehicle_id,
        "Description": title,
        "NoteText": text,
        "Pinned": pinned,
        "Tags": [],
        "Files": [],
        "ExtraFields": [],
    }


def reminder(
    vehicle_id: int, day: date, mileage: int, description: str, metric: int, **extra: Any
) -> Document:
    return {
        "VehicleId": vehicle_id,
        "Date": moment(day),
        "Mileage": mileage,
        "Description": description,
        "Notes": "",
        "IsRecurring": False,
        "UseCustomThresholds": False,
        "FixedIntervals": False,
        "CustomThresholds": {
            "UrgentDays": 30,
            "VeryUrgentDays": 7,
            "UrgentDistance": 100,
            "VeryUrgentDistance": 50,
        },
        "CustomMileageInterval": 0,
        "CustomMonthInterval": 0,
        "CustomMonthIntervalUnit": 1,
        "ReminderMileageInterval": 5000,
        "ReminderMonthInterval": 12,
        "Metric": metric,
        "Tags": [],
        **extra,
    }


def plan(
    vehicle_id: int, made: date, description: str, kind: int, progress: int, cost: int, **extra: Any
) -> Document:
    return {
        "VehicleId": vehicle_id,
        "ReminderRecordId": 0,
        "ReminderRecordIds": [],
        "DateCreated": moment(made),
        "DateModified": moment(made + timedelta(days=3)),
        "Description": description,
        "Notes": "",
        "Files": [],
        "ImportMode": kind,
        "Priority": NORMAL,
        "Progress": progress,
        "Cost": cost,
        "ExtraFields": [],
        "RequisitionHistory": [],
        **extra,
    }


def fuel(
    source: Source,
    vehicle_id: int,
    *,
    start: date,
    until: date,
    every: int,
    odometer: int,
    per_day: int,
    km_per_litre: Decimal,
    without_reading: int = 0,
) -> None:
    """Fill-ups at a steady pace with small, repeating variations.

    Every 9th is partial. Every 17th follows one the owner forgot to log. With without_reading=n,
    every nth has no odometer, which the legacy application stores as zero.
    """
    fills: list[tuple[date, int]] = []
    day = start
    while day <= until:
        number = len(fills) + 1
        gap = every + (number * 5) % 7 - 3
        distance = gap * per_day + (number * 37) % 41
        missed = number % 17 == 0
        odometer += distance * 2 if missed else distance
        fills.append((day, distance))
        source.travelled(vehicle_id, day, odometer)
        day += timedelta(days=gap * 2 if (number + 1) % 17 == 0 else gap)

    owed = Decimal(0)  # Fuel that a partial fill left out of the tank.
    for number, (day, distance) in enumerate(fills, start=1):
        partial, missed = number % 9 == 0, number % 17 == 0
        needed = distance / km_per_litre * (100 + (number * 13) % 11 - 5) / 100 + owed
        litres = (needed * (Decimal("0.6") if partial else 1)).quantize(Decimal("0.001"))
        owed = needed - litres if partial else Decimal(0)
        price = 12_000 + 100 * ((day.year - 2021) * 5 + (number * 3) % 8)
        silent = bool(without_reading) and number % without_reading == 0
        tags = [
            name
            for name, applies in (
                ("partial-fill", partial),
                ("missed-fill", missed),
                ("missing-reading", silent),
            )
            if applies
        ]
        source.add(
            "gasrecords",
            {
                "VehicleId": vehicle_id,
                "Date": moment(day),
                "Mileage": 0 if silent else source.odometer(vehicle_id, day),
                "Gallons": litres,  # Litres. The legacy field name never changes with the unit.
                "Cost": int(litres * price),
                "IsFillToFull": not partial,
                "MissedFuelUp": missed,
                "Notes": "",
                "StartingSoc": 20,
                "EndingSoc": 80,
                "Files": source.attach("Fuel receipt 12") if number == 12 else [],
                "Tags": [],
                "ExtraFields": [field("Station", "Example Station 3")] if number % 6 == 0 else [],
                "RequisitionHistory": [],
            },
            *tags,
        )


def charging(source: Source, vehicle_id: int, start: date, until: date) -> None:
    """Sessions on a 26.7 kWh battery. Gallons holds kWh for an electric vehicle."""
    day, odometer, number, level = start, 40, 0, 80
    while day <= until:
        number += 1
        used = 35 + (number * 11) % 25
        begin = level - used
        full = number % 8 == 0
        level = 100 if full else 80
        odometer += used * 2
        source.travelled(vehicle_id, day, odometer)
        source.add(
            "gasrecords",
            {
                "VehicleId": vehicle_id,
                "Date": moment(day),
                "Mileage": odometer,
                "Gallons": (Decimal("26.7") * (level - begin) / 100).quantize(Decimal("0.01")),
                # Every 5th session is at home and its cost was never logged.
                "Cost": 0 if number % 5 == 0 else (level - begin) * 26_700 * 2_466 // 100_000,
                "IsFillToFull": full,
                "MissedFuelUp": False,
                "Notes": "" if number % 5 else "Charged at home, cost unknown",
                "StartingSoc": begin,
                "EndingSoc": level,
                "Files": [],
                "Tags": ["home"] if number % 5 == 0 else ["public"],
                "ExtraFields": [],
                "RequisitionHistory": [],
            },
            "charging",
            *(["unknown-cost"] if number % 5 == 0 else []),
        )
        day += timedelta(days=11 + number % 5)


def add_people(source: Source, *names: str) -> None:
    """Accounts with credentials that an import must leave behind. None of them work anywhere."""
    for number, name in enumerate(names, start=1):
        source.add(
            "userrecords",
            {
                "UserName": name,
                "EmailAddress": f"{name}@example.com",
                "Password": f"synthetic-password-hash-{number}",
                "IsAdmin": number == 1,
                "IsRootUser": False,
            },
            "credentials",
        )
        source.tables["userconfigrecords"].append(
            {"Id": number, "UserConfig": user_config(dark=number == 1)}
        )


def user_config(*, dark: bool) -> Document:
    on = {
        "UseDescending", "EnableAuth", "EnableAutoOdometerInsert", "EnableShopSupplies",
        "ShowCalendar", "ShowSearch",
    }  # fmt: skip
    flags = (
        "UseDarkMode", "UseSystemColorMode", "EnableCsvImports", "UseMPG", "UseDescending",
        "EnableAuth", "HideZero", "UseUKMPG", "UseThreeDecimalGasCost",
        "UseThreeDecimalGasConsumption", "UseMarkDownOnSavedNotes", "EnableAutoReminderRefresh",
        "EnableAutoOdometerInsert", "EnableAutoFillOdometer", "EnableShopSupplies",
        "EnableExtraFieldColumns", "HideSoldVehicles", "AutomaticDecimalFormat",
        "UseUnitForFuelCost", "ShowCalendar", "ShowVehicleThumbnail", "ShowSearch",
        "DisableAutoZoom", "EnablePersistentDialog", "UseGridInMobile", "EnableNotesColumnWrap",
    )  # fmt: skip
    return {
        **{name: name in on or (name == "UseDarkMode" and dark) for name in flags},
        "PreferredGasUnit": "l",
        "PreferredGasMileageUnit": "km/l",
        "UserColumnPreferences": [],
        "UserNameHash": "",
        "UserPasswordHash": "",
        "UserLanguage": "id_ID",
        "UserTheme": "",
        "VisibleTabs": [8, 0, 1, 2, 4, 3, 5, 6, 7, 9, 10, 12, 13],
        "DefaultTab": 8,
        "TabOrder": [8, 9, 10, 0, 1, 4, 2, 7, 3, 6, 12, 13, 5],
    }


def grant(source: Source, user: int, *vehicles: int) -> None:
    for number in vehicles:
        source.tables["useraccessrecords"].append({"Id": {"UserId": user, "VehicleId": number}})


def primary() -> Source:
    """Five vehicles, 2019 to mid-2026, with the awkward parts a migration has to handle."""
    s = Source("primary")
    add_people(s, "sari", "budi")
    avanza = s.add(
        "vehicles",
        vehicle(
            "Toyota", "Avanza 1.5 G", 2021, "B 0001 SYN", "2021-03-10",
            PurchasePrice=238_000_000,
            ImageLocation=s.attach("Avanza photo", "svg")[0]["Location"],
            Tags=["family"],
            ExtraFields=[field("Tyre size", "195/60 R16")],
        ),
    )  # fmt: skip
    xsr = s.add(
        "vehicles",
        vehicle(
            "Yamaha", "XSR 155", 2022, "B 0002 SYN", "2022-01-15",
            PurchasePrice=37_500_000,
            HasOdometerAdjustment=True,
            OdometerDifference="0",  # Set below, once the distance is known.
        ),
        "odometer-replacement-adjusted",
    )  # fmt: skip
    vario = s.add(
        "vehicles",
        # Typed in the browser, so the date follows the server's locale.
        vehicle("Honda", "Vario 160", 2022, "B 0003 SYN", "17/08/2022", OdometerOptional=True),
        "locale-date",
    )
    electric = s.add(
        "vehicles",
        vehicle(
            "Wuling", "Air EV Long Range", 2023, "B 0004 SYN", "2023-06-01",
            PurchasePrice=299_500_000,
            IsElectric=True,
        ),
    )  # fmt: skip
    ertiga = s.add(
        "vehicles",
        vehicle(
            "Suzuki", "Ertiga GL", 2015, "B 0005 SYN", "2019-02-01",
            PurchasePrice=128_000_000,
            SoldDate="2022-11-20",
            SoldPrice=119_000_000,
        ),
        "archived",
    )  # fmt: skip
    # Both people can open the Avanza, so its owner has to be chosen before an import.
    grant(s, 1, avanza, xsr, electric, ertiga)
    grant(s, 2, avanza, vario)
    s.scenarios["ambiguous-owner"]["vehicles"].append(avanza)
    s.tables["userhouseholdrecords"].append(
        {"Id": {"ParentUserId": 1, "ChildUserId": 2}, "Permissions": [0, 1]}
    )
    s.add(
        "apikeyrecords",
        {"UserId": 1, "Name": "Phone shortcut", "Key": "synthetic-api-key", "Permissions": [0]},
        "credentials",
    )
    s.add(
        "tokenrecords",
        {"Body": "synthetic-token", "EmailAddress": "invited@example.com"},
        "credentials",
    )
    s.tables["extrafields"].append(
        {"Id": 2, "ExtraFields": [{**field("Station", ""), "FieldType": 5}]}
    )

    s.unadjusted_swap[ertiga] = date(2021, 8, 21)
    fuel(s, avanza, start=date(2021, 3, 14), until=AS_OF, every=16, odometer=12, per_day=38,
         km_per_litre=Decimal("12.4"))  # fmt: skip
    fuel(s, xsr, start=date(2022, 1, 20), until=AS_OF, every=20, odometer=4, per_day=18,
         km_per_litre=Decimal("41"))  # fmt: skip
    fuel(s, vario, start=date(2022, 8, 21), until=AS_OF, every=24, odometer=3, per_day=14,
         km_per_litre=Decimal("46"), without_reading=3)  # fmt: skip
    fuel(s, ertiga, start=date(2019, 2, 6), until=date(2022, 11, 20), every=21, odometer=48_200,
         per_day=30, km_per_litre=Decimal("11.6"))  # fmt: skip
    charging(s, electric, date(2023, 6, 9), AS_OF)
    # The legacy application adds this to what the owner types, so stored values keep rising.
    old_meter = s.distance(xsr, XSR_SWAP)
    s.tables["vehicles"][xsr - 1]["OdometerDifference"] = str(old_meter)

    stock(s, avanza)
    maintenance(s, avanza, xsr, vario, electric, ertiga)
    expenses(s, avanza, xsr, vario, electric, ertiga)
    readings(s, avanza, xsr, vario, electric, ertiga)
    care(s, avanza, xsr, vario, electric, ertiga)
    s.add("notes", note(avanza, "Tyre pressure", "Front 33 psi\nRear 33 psi", pinned=True))
    s.add("notes", note(xsr, "Meter replaced", f"The new meter started at 0. Add {old_meter} km."))
    s.add("notes", note(vario, "Kunci cadangan", "Disimpan di laci 🔑 “kecil”"), "unicode")
    s.add("notes", note(ertiga, "Sold", "Handed over with both keys."))
    return s


def stock(s: Source, avanza: int) -> None:
    """Inventory and equipment. The new application has no counterpart, so they are archived."""
    s.add(
        "supplyrecords",
        {
            "VehicleId": avanza,
            "Date": moment(date(2023, 1, 8)),
            "PartNumber": "SYN-0W20-4",
            "PartSupplier": "Example Parts",
            "Quantity": 4,  # What is left of 8 after the visit that used 4.
            "Description": "Engine oil 0W-20, litres",
            "Cost": 440_000,
            "Notes": "",
            "Files": [],
            "Tags": [],
            "ExtraFields": [],
            "RequisitionHistory": [
                {
                    "Id": 1,
                    "Date": moment(date(2023, 3, 11)),
                    "PartNumber": "SYN-0W20-4",
                    "Description": "Servis 30.000 km",
                    "Quantity": 4,
                    "Cost": 440_000,
                }
            ],
        },
        "unsupported",
    )
    for description, equipped in (("Roof box", False), ("All-season tyres", True)):
        s.add(
            "equipmentrecords",
            {
                "VehicleId": avanza,
                "Description": description,
                "IsEquipped": equipped,
                "Notes": "",
                "Tags": [],
                "Files": [],
                "ExtraFields": [],
            },
            "unsupported",
        )
    s.add(
        "inspectionrecords",
        {
            "VehicleId": avanza,
            "Date": moment(date(2025, 12, 13)),
            "Mileage": s.odometer(avanza, date(2025, 12, 13)),
            "Cost": 0,
            "Description": "Before the holiday trip",
            "Files": [],
            "Tags": [],
            "Results": [
                {
                    "Description": "Brake pads",
                    "Values": [
                        {"Description": "Good", "IsSelected": False, "IsFail": False},
                        {"Description": "Worn", "IsSelected": True, "IsFail": True},
                    ],
                    "Failed": True,
                    "Notes": "About 3 mm left",
                    "FieldType": 2,
                }
            ],
            "Failed": True,
        },
        "unsupported",
    )


def maintenance(s: Source, avanza: int, xsr: int, vario: int, electric: int, ertiga: int) -> None:
    add = s.add
    for index in range(10):  # Twice a year.
        day = date(2021 + (index + 1) // 2, 9 if index % 2 == 0 else 3, 11)
        km = s.odometer(avanza, day)
        if index == 3:
            # One invoice of 1,240,000 that already contains the oil taken from stock.
            add(
                "servicerecords",
                work(
                    avanza, day, km, "Servis 30.000 km", 1_240_000,
                    Notes="- Oli mesin 440.000\n- Filter oli 65.000\n- Kampas rem 485.000\n"
                    "- Jasa 250.000",
                    Files=s.attach("Invoice 30000 km"),
                    Tags=["dealer"],
                    RequisitionHistory=[
                        {
                            "Id": 1,
                            "Date": moment(day),
                            "PartNumber": "SYN-0W20-4",
                            "Description": "Engine oil 0W-20, litres",
                            "Quantity": 4,
                            "Cost": 440_000,
                        }
                    ],
                ),
                "itemized-invoice",
            )  # fmt: skip
        else:
            cost = 620_000 + index * 35_000
            add("servicerecords", work(avanza, day, km, "Oil change and inspection", cost))
    for index in range(8):
        day = date(2022, 4, 2) + timedelta(days=190 * index)
        lost = index == 5
        add(
            "servicerecords",
            work(
                xsr, day, s.odometer(xsr, day), "Oil change", 95_000 + index * 5_000,
                Files=s.attach("Oil change 6", lost=True) if lost else [],
            ),
            *(["missing-file"] if lost else []),
        )  # fmt: skip
    for index in range(4):
        # The workshop never wrote the reading down.
        day = date(2023, 2, 4) + timedelta(days=300 * index)
        add("servicerecords", work(vario, day, 0, "Servis ringan", 85_000), "missing-reading")
    for day, cost in ((date(2024, 6, 3), 0), (date(2025, 6, 7), 350_000)):
        add("servicerecords", work(electric, day, s.odometer(electric, day), "Annual check", cost))
    for index in range(6):
        day = date(2019, 6, 15) + timedelta(days=200 * index)
        add("servicerecords", work(ertiga, day, s.odometer(ertiga, day), "Oil change", 540_000))
    for table, number, day, title, cost, files in (
        ("collisionrecords", avanza, date(2024, 2, 17), "Rear bumper repaint", 1_850_000,
         s.attach("Bumper estimate")),
        ("collisionrecords", xsr, XSR_SWAP, "Instrument cluster", 2_150_000, []),
        ("collisionrecords", ertiga, date(2021, 8, 21), "Meter swap", 1_400_000, []),
        ("upgraderecords", xsr, date(2022, 9, 10), "Touring screen", Decimal("675000.50"), []),
        ("upgraderecords", avanza, date(2022, 1, 8), "Dash camera", 1_150_000, []),
    ):  # fmt: skip
        add(table, work(number, day, s.odometer(number, day), title, cost, Files=files))


def expenses(s: Source, avanza: int, xsr: int, vario: int, electric: int, ertiga: int) -> None:
    for number, name, first, last, cost in (
        (avanza, "Pajak tahunan", 2022, 2026, 3_120_000),
        (xsr, "Pajak tahunan", 2023, 2026, 412_000),
        (vario, "Pajak tahunan", 2023, 2025, 348_000),
        (electric, "Pajak tahunan", 2024, 2026, 143_000),
        (ertiga, "Pajak tahunan", 2020, 2022, 2_640_000),
    ):
        for year in range(first, last + 1):
            latest = year == last and number != ertiga
            s.add(
                "taxrecords",
                tax(number, date(year, 3, 5), name, cost, IsRecurring=latest),
                *(["recurring-tax"] if latest else []),
            )
    for year in range(2021, 2026):
        s.add("taxrecords", tax(avanza, date(year, 4, 1), "Insurance", 4_750_000))
    s.add("taxrecords", tax(avanza, date(2023, 4, 22), "Toll, holiday trip", 387_500))


def readings(s: Source, avanza: int, xsr: int, vario: int, electric: int, ertiga: int) -> None:
    def every(months: int, first: date, until: date) -> list[date]:
        """The first of the month at a fixed interval."""
        count = (until.year - first.year) * 12 + until.month - first.month
        return [
            date(first.year + (first.month - 1 + n) // 12, (first.month - 1 + n) % 12 + 1, 1)
            for n in range(0, count + 1, months)
        ]

    def log(number: int, days: list[date], special: dict[date, tuple[str, str]]) -> None:
        before = 0
        for day in days:
            after = s.odometer(number, day)
            text, scenario = special.get(day, ("", ""))
            s.add(
                "odometerrecords",
                reading(number, day, before or after, after, Notes=text),
                *([scenario] if scenario else []),
            )
            before = after

    log(avanza, every(1, date(2021, 4, 1), AS_OF), {})
    old_meter = s.distance(xsr, XSR_SWAP)
    after_swap = [date(2024, 9, 1), date(2026, 5, 2)]
    adjusted = "odometer-replacement-adjusted"
    log(
        xsr,
        [*every(3, date(2022, 2, 1), date(2024, 4, 30)), XSR_SWAP, *after_swap],
        {XSR_SWAP: (f"Old meter {old_meter}. New meter 0.", adjusted)}
        | {
            day: (f"The meter shows {s.odometer(xsr, day) - old_meter}.", adjusted)
            for day in after_swap
        },
    )
    # Nobody wrote the Vario down for almost two years.
    log(vario, [date(2022, 9, 1), date(2024, 8, 1)], {date(2024, 8, 1): ("", "missing-reading")})
    log(electric, every(6, date(2023, 7, 1), AS_OF), {})
    # Here the swap was never entered as an adjustment, so the numbers simply fall.
    swap = s.unadjusted_swap[ertiga]
    log(
        ertiga,
        [date(2019, 2, 6), swap - timedelta(days=1), swap + timedelta(days=1), date(2022, 11, 20)],
        {swap + timedelta(days=1): ("", "odometer-replacement-unadjusted")},
    )


def care(s: Source, avanza: int, xsr: int, vario: int, electric: int, ertiga: int) -> None:
    def remind(record: Document, *scenarios: str) -> int:
        return s.add("reminderrecords", record, *scenarios)

    soon = s.odometer(avanza, AS_OF) + 1_900
    passed = s.odometer(xsr, AS_OF) - 400
    remind(
        reminder(
            avanza,
            date(2026, 9, 11),
            soon,
            "Oil change",
            BY_BOTH,
            IsRecurring=True,
            ReminderMonthInterval=6,
        ),
        "recurring-reminder",
    )
    insurance = remind(
        reminder(
            avanza,
            date(2026, 4, 1),
            0,
            "Renew insurance",
            BY_DATE,
            IsRecurring=True,
            FixedIntervals=True,
        ),
        "overdue",
        "recurring-reminder",
    )
    remind(reminder(xsr, AS_OF, passed, "Replace chain set", BY_ODOMETER), "overdue")
    remind(
        reminder(
            vario,
            date(2026, 7, 9),
            0,
            "CVT cleaning",
            BY_DATE,
            IsRecurring=True,
            ReminderMonthInterval=0,
            CustomMonthInterval=45,
            CustomMonthIntervalUnit=2,
            UseCustomThresholds=True,
        ),
        "recurring-reminder",
        "custom-interval",
    )
    remind(reminder(electric, date(2027, 6, 7), 0, "Annual check", BY_DATE))
    remind(reminder(ertiga, date(2022, 12, 1), 0, "Oil change", BY_DATE), "archived-reminder")

    s.add(
        "planrecords",
        plan(
            avanza,
            date(2026, 5, 4),
            "Renew insurance",
            SERVICE,
            IN_PROGRESS,
            4_750_000,
            ReminderRecordId=insurance,
            ReminderRecordIds=[insurance],
            Priority=CRITICAL,
        ),
        "planned-work",
    )
    brake_line = plan(xsr, date(2026, 2, 9), "Braided brake line", UPGRADE, BACKLOG, 0)
    brake_line |= {"Priority": LOW, "Notes": "Compare prices first"}
    s.add("planrecords", brake_line, "planned-work")
    s.add(
        "planrecords",
        plan(avanza, date(2024, 2, 1), "Rear bumper repaint", REPAIR, DONE, 1_850_000),
        "completed-plan",
    )


def sparse() -> Source:
    """One vehicle, two services a year. No fuel, no costs and nothing else."""
    s = Source("sparse")
    add_people(s, "rina")
    number = s.add("vehicles", vehicle("Honda", "Beat", 2020, "", ""))
    grant(s, 1, number)
    for year in (2023, 2024, 2025):
        for month in (2, 8):
            s.add("servicerecords", work(number, date(year, month, 12), 0, "Servis rutin", 0),
                  "missing-reading", "unknown-cost")  # fmt: skip
    return s


# Tables whose rows are columns rather than one JSON document.
COLUMNS = {
    "useraccessrecords": ("userId", "vehicleId"),
    "userhouseholdrecords": ("parentUserId", "childUserId"),
}
IDENTITY = "id INT GENERATED BY DEFAULT AS IDENTITY primary key"
SCHEMA = {
    "vehicles": f"{IDENTITY}, data jsonb not null",
    **{name: f"{IDENTITY}, vehicleId INT not null, data jsonb not null" for name in BY_VEHICLE},
    "userrecords": f"{IDENTITY}, username TEXT not null, emailaddress TEXT not null, "
    "password TEXT not null, isadmin BOOLEAN",
    "userconfigrecords": "id INT primary key, data jsonb not null",
    "useraccessrecords": "userId INT, vehicleId INT, PRIMARY KEY(userId, vehicleId)",
    "userhouseholdrecords": "parentUserId INT, childUserId INT, data jsonb not null, "
    "PRIMARY KEY(parentUserId, childUserId)",
    "extrafields": "id INT primary key, data jsonb not null",
    "tokenrecords": f"{IDENTITY}, body TEXT not null, emailaddress TEXT not null",
    "apikeyrecords": f"{IDENTITY}, userId INT not null, apiKey TEXT not null, data jsonb not null",
}


def plain(value: Any) -> Any:
    """Write decimals the way the legacy application does, as JSON numbers without padding."""
    if isinstance(value, Decimal | float):
        number = Decimal(str(value)).normalize()
        return int(number) if number == number.to_integral_value() else float(number)
    raise TypeError(type(value).__name__)


def literal(value: Any) -> str:
    if isinstance(value, bool):
        return str(value).lower()
    if isinstance(value, int):
        return str(value)
    if isinstance(value, dict):
        value = json.dumps(value, default=plain, ensure_ascii=False, separators=(",", ":"))
    return "'" + value.replace("'", "''") + "'"


def row(table: str, record: Document) -> dict[str, Any]:
    if table in COLUMNS:
        keys = dict(zip(COLUMNS[table], record["Id"].values(), strict=True))
        return keys | ({"data": record} if table == "userhouseholdrecords" else {})
    if table == "userrecords":
        return {
            "id": record["Id"],
            "username": record["UserName"],
            "emailaddress": record["EmailAddress"],
            "password": record["Password"],
            "isadmin": record["IsAdmin"],
        }
    if table == "tokenrecords":
        return {"id": record["Id"], "body": record["Body"], "emailaddress": record["EmailAddress"]}
    values: dict[str, Any] = {"id": record["Id"]}
    if table in BY_VEHICLE:
        values["vehicleId"] = record["VehicleId"]
    if table == "apikeyrecords":
        values |= {"userId": record["UserId"], "apiKey": record["Key"]}
    return values | {"data": record}


def postgres(source: Source) -> str:
    lines = [
        "-- Synthetic LubeLogger data. Generated by fixtures/legacy/generate.py. Do not edit.",
        "CREATE SCHEMA app;",
    ]
    for table, columns in SCHEMA.items():
        lines.append(f"CREATE TABLE app.{table} ({columns});")
        for record in source.tables[table]:
            values = row(table, record)
            lines.append(
                f"INSERT INTO app.{table} ({', '.join(values)}) "  # noqa: S608
                f"VALUES ({', '.join(map(literal, values.values()))});"
            )
        if IDENTITY in columns and source.tables[table]:
            count = len(source.tables[table])
            lines.append(f"SELECT setval(pg_get_serial_sequence('app.{table}', 'id'), {count});")
    return "\n".join(lines) + "\n"


def facts(source: Source) -> Document:
    """What the source holds, stated independently of how anything imports it."""
    vehicles = []
    for car in source.tables["vehicles"]:
        own = {
            table: [r for r in source.tables[table] if r["VehicleId"] == car["Id"]]
            for table in BY_VEHICLE
        }
        energy = own["gasrecords"]
        dates = [
            record["Date"][:10]
            for table, records in own.items()
            if table != "reminderrecords"  # Those dates lie ahead.
            for record in records
            if "Date" in record
        ]
        vehicles.append(
            {
                "id": car["Id"],
                "name": f"{car['Make']} {car['Model']}",
                "sold": car["SoldDate"],
                "records": {table: len(records) for table, records in own.items()},
                "cost": {
                    table: str(sum(Decimal(str(r["Cost"])) for r in own[table]))
                    for table in (
                        "gasrecords",
                        "servicerecords",
                        "collisionrecords",
                        "upgraderecords",
                        "taxrecords",
                    )
                },
                "energy": {
                    "unit": "kWh" if car["IsElectric"] else "L",
                    "quantity": str(sum((Decimal(str(r["Gallons"])) for r in energy), Decimal(0))),
                },
                "first_date": min(dates),
                "last_date": max(dates),
            }
        )
    return {
        "as_of": AS_OF.isoformat(),
        "distance_unit": "km",
        "currency": "IDR",
        "tables": {table: len(source.tables[table]) for table in SCHEMA},
        "vehicles": vehicles,
        "scenarios": source.scenarios,
        "files": {path: hashlib.sha256(data).hexdigest() for path, data in source.media.items()},
        "missing_files": source.missing,
        "documents_sha256": hashlib.sha256(documents(source).encode()).hexdigest(),
    }


def documents(source: Source) -> str:
    tables = {table: source.tables[table] for table in SCHEMA}
    return json.dumps(tables, default=plain, ensure_ascii=False, separators=(",", ":"))


def outputs(source: Source) -> dict[Path, bytes]:
    home = HERE / source.name
    files = {home / f"data{path}": content for path, content in source.media.items()}
    files[home / "postgres.sql"] = postgres(source).encode()
    files[home / "facts.json"] = (json.dumps(facts(source), indent=2) + "\n").encode()
    return files


SOURCES = (primary, sparse)
LITEDB = "data/cartracker.db"
FIGURES = "lubelogger.json"  # What the frozen application calculates. Only .NET can say.


def main(arguments: list[str]) -> int:
    if arguments == ["--documents"]:
        print(json.dumps({make().name: json.loads(documents(make())) for make in SOURCES}))
        return 0
    if arguments == ["--record-litedb"]:
        built = {
            source.name: {
                "documents_sha256": facts(source)["documents_sha256"],
                "file_sha256": hashlib.sha256(
                    (HERE / source.name / LITEDB).read_bytes()
                ).hexdigest(),
                "figures_sha256": hashlib.sha256(
                    (HERE / source.name / FIGURES).read_bytes()
                ).hexdigest(),
            }
            for source in (make() for make in SOURCES)
        }
        (HERE / "litedb" / "built.json").write_text(json.dumps(built, indent=2) + "\n")
        return 0
    if arguments not in ([], ["--check"]):
        print(__doc__, file=sys.stderr)
        return 2
    stale = []
    for make in SOURCES:
        expected = outputs(make())
        media = {p for p in (HERE / make().name / "data").rglob("*") if p.is_file()}
        for path in media - expected.keys() - {HERE / make().name / LITEDB}:
            stale.append(path)
            if not arguments:
                path.unlink()
        for path, content in expected.items():
            if path.is_file() and path.read_bytes() == content:
                continue
            stale.append(path)
            if not arguments:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(content)
    for path in stale:
        print(f"{'stale' if arguments else 'wrote'} {path.relative_to(HERE)}")
    return 1 if arguments and stale else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
