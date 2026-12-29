"""Container health check. Asks the running server under the one host name it accepts."""

import os
import sys
from urllib.error import URLError
from urllib.parse import urlsplit
from urllib.request import Request, urlopen

host = urlsplit(os.environ["ODX_PUBLIC_ORIGIN"]).netloc
try:
    with urlopen(
        Request("http://127.0.0.1:8000/api/v1/health/", headers={"Host": host}), timeout=4
    ):
        pass
except (URLError, TimeoutError) as error:
    sys.exit(f"unhealthy: {error}")
