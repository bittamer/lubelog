"""When to ask for an odometer reading. Pure rules, without the database or the clock.

The client computes the same in frontend/lib/features/notifications/domain/odometer_prompt.dart.
Both have to agree with fixtures/calculations/odometer_prompt.json.
"""

from datetime import date, timedelta


def asked_on(chosen: date, days: int, today: date) -> date | None:
    """The latest day to ask on, every [days] days from the day it was [chosen]. None before the
    first one."""
    periods = (today - chosen).days // days
    return chosen + timedelta(days=periods * days) if periods > 0 else None


def wants_reading(last: date, asked: date, days: int) -> bool:
    """Whether a vehicle read on [last] had gone [days] days without a reading by then. A reading
    noted since answers the question."""
    return (asked - last).days >= days
