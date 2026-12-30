"""Words in exported files and on the printable page. The app's own texts are in its arb files.

Names the app shows too must stay the same, because History searches them. The tests compare them.
"""

from typing import Final

from apps.notifications.models import MessageLanguage

_EN, _ID = MessageLanguage.ENGLISH, MessageLanguage.INDONESIAN

# By the value the API uses.
TYPES: Final = {
    _EN: {
        "reading": "Odometer",
        "maintenance": "Maintenance",
        "fuel": "Fuel",
        "charging": "Charging",
        "expense": "Expense",
        "note": "Note",
    },
    _ID: {
        "reading": "Odometer",
        "maintenance": "Perawatan",
        "fuel": "Bahan bakar",
        "charging": "Pengisian daya",
        "expense": "Pengeluaran",
        "note": "Catatan",
    },
}
VISITS: Final = {
    _EN: {"service": "Service", "repair": "Repair", "upgrade": "Upgrade"},
    _ID: {"service": "Servis", "repair": "Perbaikan", "upgrade": "Modifikasi"},
}
EXPENSES: Final = {
    _EN: {
        "insurance": "Insurance",
        "registration_tax": "Registration and tax",
        "parking": "Parking",
        "tolls": "Tolls",
        "washing_detailing": "Washing and detailing",
        "accessories": "Accessories",
        "fines": "Fines",
        "other": "Other",
    },
    _ID: {
        "insurance": "Asuransi",
        "registration_tax": "Registrasi dan pajak",
        "parking": "Parkir",
        "tolls": "Tol",
        "washing_detailing": "Cuci dan salon kendaraan",
        "accessories": "Aksesori",
        "fines": "Denda",
        "other": "Lainnya",
    },
}
PLACES: Final = {
    _EN: {"home": "Home", "workplace": "Work", "public": "Public", "other": "Other"},
    _ID: {"home": "Rumah", "workplace": "Kantor", "public": "Umum", "other": "Lainnya"},
}
FILLS: Final = {
    _EN: {"unknown": "Unknown", "partial": "Partial", "full": "Full"},
    _ID: {"unknown": "Tidak tahu", "partial": "Sebagian", "full": "Penuh"},
}

# Everything else, in English and Indonesian.
_WORDS: Final = {
    # Columns of a record
    "date": ("Date", "Tanggal"),
    "time": ("Time", "Waktu"),
    "time_zone": ("Time zone", "Zona waktu"),
    "vehicle": ("Vehicle", "Kendaraan"),
    "type": ("Type", "Jenis"),
    "category": ("Category", "Kategori"),
    "description": ("Description", "Keterangan"),
    "amount": ("Amount", "Jumlah"),
    "currency": ("Currency", "Mata uang"),
    "odometer": ("Odometer", "Odometer"),
    "odometer_unit": ("Odometer unit", "Satuan odometer"),
    "meter_change": ("Odometer change", "Perubahan odometer"),
    "meter_end": ("Odometer before change", "Odometer sebelum perubahan"),
    "volume": ("Fuel volume", "Volume BBM"),
    "volume_unit": ("Fuel unit", "Satuan BBM"),
    "unit_price": ("Fuel unit price", "Harga satuan BBM"),
    "grade": ("Fuel grade", "Jenis BBM"),
    "station": ("Station", "SPBU"),
    "fill": ("Tank after fill-up", "Tangki setelah pengisian"),
    "missed": ("Missed a previous fill-up", "Ada pengisian yang belum dicatat"),
    "calculated": ("Calculated value", "Nilai hasil hitungan"),
    "energy": ("Energy (kWh)", "Energi (kWh)"),
    "power": ("Power (kW)", "Daya (kW)"),
    "tariff": ("Price per kWh", "Harga per kWh"),
    "battery_start": ("Battery at start (%)", "Baterai awal (%)"),
    "battery_end": ("Battery at end (%)", "Baterai akhir (%)"),
    "minutes": ("Duration (minutes)", "Durasi (menit)"),
    "current": ("Current", "Arus"),
    "workshop": ("Workshop", "Bengkel"),
    "items": ("Work items", "Rincian pekerjaan"),
    "tags": ("Tags", "Tag"),
    "notes": ("Notes", "Catatan"),
    "files": ("Files", "Berkas"),
    "record": ("Record ID", "ID catatan"),
    "related": ("Related record ID", "ID catatan terkait"),
    # Extra columns behind Stats
    "trip": ("Distance since last reading", "Jarak sejak angka sebelumnya"),
    "distance_then": ("Vehicle distance", "Jarak kendaraan"),
    "distance_unit": ("Distance unit", "Satuan jarak"),
    "reading_note": ("Reading status", "Status odometer"),
    "interval_days": ("Days since previous visit", "Hari sejak kunjungan sebelumnya"),
    "interval_distance": ("Distance since previous visit", "Jarak sejak kunjungan sebelumnya"),
    # Values
    "yes": ("Yes", "Ya"),
    "replacement": ("Replaced", "Diganti"),
    "rollover": ("Rolled over", "Kembali ke nol"),
    "litre": ("L", "L"),
    "gallon": ("US gal", "gal AS"),
    "total": ("Total", "Total"),
    "unit_price_value": ("Unit price", "Harga satuan"),
    "volume_value": ("Volume", "Volume"),
    "out_of_line": ("Not counted", "Tidak dihitung"),
    "unexplained_drop": ("Distance before it unknown", "Jarak sebelumnya tidak diketahui"),
    "end_unknown": ("Distance before it unknown", "Jarak sebelumnya tidak diketahui"),
    "boundary": ("Outside the period, used to estimate", "Di luar periode, untuk perkiraan"),
    # Columns and values of the results
    "section": ("Section", "Bagian"),
    "group": ("Group", "Kelompok"),
    "start": ("From", "Dari"),
    "end": ("To", "Sampai"),
    "measure": ("Measure", "Ukuran"),
    "value": ("Value", "Nilai"),
    "unit": ("Unit", "Satuan"),
    "count": ("Records", "Catatan"),
    "remark": ("Remark", "Keterangan"),
    "by_vehicle": ("By vehicle", "Per kendaraan"),
    "by_category": ("By category", "Per kategori"),
    "by_period": ("By period", "Per periode"),
    "all_vehicles": ("All vehicles", "Semua kendaraan"),
    "energy_cost": ("Energy cost", "Biaya energi"),
    "running_cost": ("Running cost", "Biaya operasional"),
    "total_cost": ("Total cost", "Biaya total"),
    "energy_rate": ("Energy cost per distance", "Biaya energi per jarak"),
    "running_rate": ("Running cost per distance", "Biaya operasional per jarak"),
    "total_rate": ("Total cost per distance", "Biaya total per jarak"),
    "spending": ("Recorded spending", "Belanja tercatat"),
    "distance": ("Distance", "Jarak"),
    "fuel_volume": ("Fuel", "Bahan bakar"),
    "fuel_cost": ("Fuel cost", "Biaya bahan bakar"),
    "charged": ("Energy charged", "Energi terisi"),
    "charging_cost": ("Charging cost", "Biaya pengisian daya"),
    "charging_efficiency": ("Charging efficiency", "Efisiensi daya"),
    "fuel_interval": ("Full-tank interval", "Interval tangki penuh"),
    "fuel_economy": ("Fuel economy", "Konsumsi bahan bakar"),
    "average_price": ("Average unit price", "Harga satuan rata-rata"),
    "mixed": ("Mixed grades", "Campuran jenis BBM"),
    "unnamed": ("Unspecified grade", "Jenis BBM tidak dicatat"),
    "visits": ("Visits", "Kunjungan"),
    "unknown_totals": ("Visits without a total", "Kunjungan tanpa total"),
    "since_days": ("Days since last visit", "Hari sejak kunjungan terakhir"),
    "since_distance": ("Distance since last visit", "Jarak sejak kunjungan terakhir"),
    "days": ("days", "hari"),
    "estimated": ("Estimated at the edge of the period", "Diperkirakan di batas periode"),
    "minimum": ("At least, because of a meter gap", "Minimal, karena ada celah odometer"),
    "partial": ("Partial coverage", "Cakupan sebagian"),
    "other_currency": (
        "Amounts in other currencies left out",
        "Jumlah dalam mata uang lain tidak disertakan",
    ),
    # The printable page
    "title": ("Vehicle history", "Riwayat kendaraan"),
    "back": ("Back to Odometrix", "Kembali ke Odometrix"),
    "print": ("Print", "Cetak"),
    "dates": ("Dates", "Tanggal"),
    "all_time": ("All time", "Semua waktu"),
    "from_date": ("From {}", "Dari {}"),
    "until_date": ("Until {}", "Sampai {}"),
    "filters": ("Filters", "Filter"),
    "none": ("None", "Tidak ada"),
    "entry": ("Entry", "Entri"),
    "nothing": ("No records match this selection.", "Tidak ada catatan yang cocok."),
    "prepared": ("Prepared {} ({}).", "Disiapkan {} ({})."),
    "blank": (
        "A blank amount or reading was not recorded and is not zero.",
        "Jumlah atau odometer yang kosong berarti tidak dicatat, bukan nol.",
    ),
    "at_price": ("{} at {}/{}", "{} @ {}/{}"),
    "minutes_value": ("{} minutes", "{} menit"),
    "before_change": ("{} at {}", "{} pada {}"),
}


def word(key: str, language: str) -> str:
    english, indonesian = _WORDS[key]
    return indonesian if language == _ID else english


def category_of(kind: str, value: str, language: str) -> str:
    """The name of a visit, expense or charging place, as the app shows it."""
    names = {"maintenance": VISITS, "expense": EXPENSES, "charging": PLACES}[kind]
    return names[MessageLanguage(language)][value]
