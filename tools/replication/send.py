"""Copy one backup and count the parts that leave. Runs inside the worker's image.

python send.py <archive> [parts after which the process kills itself]
"""

import os
import signal
import sys
from pathlib import Path
from typing import Any

sys.path.insert(0, "/app")
os.environ.setdefault("DJANGO_SETTINGS_MODULE", "config.settings")

import django

django.setup()

from apps.operations import replication  # noqa: E402
from apps.operations.remote import Destination  # noqa: E402

archive, last = Path(sys.argv[1]), int(sys.argv[2]) if len(sys.argv) > 2 else None
original, sent = Destination.send, 0


def send(self: Destination, *args: Any) -> str:
    global sent
    if sent == last:
        os.kill(os.getpid(), signal.SIGKILL)
    sent += 1
    return original(self, *args)


Destination.send = send  # type: ignore[method-assign]
copy = replication.send(archive)
print(sent, -(-copy.bytes // replication._PART))
