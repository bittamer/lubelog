"""A synthetic owner's records and originals, through the API as the app uses it.

  household.py <origin> <file> seed      make them and note what the server answers
  household.py <origin> <file> add       one more receipt
  household.py <origin> <file> compare   fail unless the server at origin answers the same
The password for the account "owner" comes from ODX_E2E_PASSWORD.
"""

import hashlib
import io
import json
import os
import sys
from pathlib import Path
from typing import Any
from uuid import uuid4

import requests
from PIL import Image

origin, noted, command = sys.argv[1], Path(sys.argv[2]), sys.argv[3]
api = f"{origin}/api/v1"
http = requests.Session()


def call(method: str, path: str, **more: Any) -> requests.Response:
    token = http.get(f"{api}/auth/session/", timeout=30).json()["csrf_token"]
    headers = {"X-CSRFToken": token, "Referer": origin}
    answer = http.request(method, f"{api}/{path}", headers=headers, timeout=60, **more)
    assert answer.ok, (method, path, answer.status_code)
    return answer


def attach(size: int, **more: str) -> None:
    """Random bytes, so that no compression makes a large archive small."""
    pdf = b"%PDF-1.7\n" + os.urandom(size) + b"\n%%EOF\n"
    files = {"file": ("receipt.pdf", pdf, "application/pdf")}
    call("PUT", f"{garage}/attachments/{uuid4()}/", files=files, data={"vehicle_id": car, **more})


def digest(path: str) -> str:
    return hashlib.sha256(call("GET", path).content).hexdigest()


def answers() -> dict[str, Any]:
    vehicles = call("GET", f"{garage}/vehicles/").json()["vehicles"]
    files = call("GET", f"{garage}/attachments/").json()["attachments"]
    records = call("GET", f"{garage}/records/").json()["records"]
    ids = sorted(file["client_id"] for file in files)
    return {
        "vehicles": [vehicle["name"] for vehicle in vehicles],
        "records": sorted(records, key=lambda record: str(record["client_id"])),
        "photos": [digest(f"{garage}/vehicles/{vehicle['id']}/photo/") for vehicle in vehicles],
        "attachments": {name: digest(f"{garage}/attachments/{name}/content/") for name in ids},
    }


login = {"username": "owner", "password": os.environ["ODX_E2E_PASSWORD"]}
call("POST", "auth/login/", json=login)
garage = f"garages/{call('GET', 'garages/').json()['garages'][0]['id']}"
if command == "seed":
    profile = {"name": "Avanza", "vehicle_class": "car", "powertrain": "combustion"}
    car = call("POST", f"{garage}/vehicles/", json=profile).json()["id"]
    picture = io.BytesIO()
    Image.effect_noise((900, 600), 80).convert("RGB").save(picture, "JPEG")
    photo = {"photo": ("photo.jpg", picture.getvalue(), "image/jpeg")}
    call("PUT", f"{garage}/vehicles/{car}/photo/", files=photo)
    reading = str(uuid4())
    body = {"vehicle_id": car, "entered_value": "18204", "entered_unit": "km"}
    when = "2026-12-01T03:00:00Z"
    call(
        "POST",
        f"{garage}/records/readings/",
        json={**body, "client_id": reading, "occurred_at": when},
    )
    attach(2000, record_id=reading)
    for _ in range(3):
        attach(14_000_000)
else:
    car = call("GET", f"{garage}/vehicles/").json()["vehicles"][0]["id"]
if command == "add":
    attach(3000)
found = answers()
if command == "compare":
    assert found == json.loads(noted.read_text()), "The answers differ."
    print(
        f"Same answers: {len(found['records'])} record, {len(found['photos'])} photo and "
        f"{len(found['attachments'])} attachments, compared by checksum."
    )
else:
    noted.write_text(json.dumps(found))
