"""Publish one message to an ntfy server. See https://docs.ntfy.sh/publish/#publish-as-json."""

import requests
from django.conf import settings
from urllib3.exceptions import MaxRetryError, NewConnectionError

from .messages import Message

# To connect, and to wait for the answer. Both together have to stay well below worker.FRESH.
TIMEOUT_SECONDS = (4, 10)


class NotSent(Exception):
    """The message did not arrive, so sending it again cannot repeat it.

    The text never holds a topic or anything an owner wrote, because it goes to the log.
    """


class Unreachable(NotSent):
    """Nobody answers there. Other messages would fail as well."""


class Unconfirmed(Exception):
    """The message left, but no usable answer came back. It may have arrived."""


def publish(server: str, topic: str, message: Message) -> None:
    # The topic goes into the body, so that no address and no error text shows it.
    body = {
        "topic": topic,
        "title": message.title,
        "message": message.text,
        "click": message.link,
    }
    headers = {"Authorization": f"Bearer {settings.NTFY_TOKEN}"} if settings.NTFY_TOKEN else {}
    try:
        with requests.Session() as session:
            # Neither a .netrc file nor a proxy variable may change who gets the token.
            session.trust_env = False
            answer = session.post(
                server, json=body, headers=headers, timeout=TIMEOUT_SECONDS, allow_redirects=False
            )
    except (requests.ConnectTimeout, requests.exceptions.SSLError) as error:
        raise Unreachable(type(error).__name__) from None
    except requests.ConnectionError as error:
        if _never_connected(error):
            raise Unreachable(type(error).__name__) from None
        raise Unconfirmed(type(error).__name__) from None
    except requests.RequestException as error:
        raise Unconfirmed(type(error).__name__) from None
    # A gateway can lose the response after ntfy has accepted the message.
    if answer.status_code in (502, 504):
        raise Unconfirmed(f"HTTP {answer.status_code}")
    if not 200 <= answer.status_code < 300:
        raise NotSent(f"HTTP {answer.status_code}")


def _never_connected(error: requests.ConnectionError) -> bool:
    cause = error.args[0] if error.args else None
    return isinstance(cause, MaxRetryError) and isinstance(cause.reason, NewConnectionError)
