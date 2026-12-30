"""Shared period presets, adaptive granularity and calendar bucketing for Stats analytics.

Mirrored in frontend/lib/features/statistics/domain/stats_period.dart.
"""

from calendar import monthrange
from dataclasses import dataclass
from datetime import date, timedelta

from django.db import models


class StatsPeriod(models.TextChoices):
    THIS_MONTH = "this_month"
    LAST_MONTH = "last_month"
    LAST_3_MONTHS = "last_3_months"
    LAST_6_MONTHS = "last_6_months"
    LAST_12_MONTHS = "last_12_months"
    THIS_YEAR = "this_year"
    ALL_TIME = "all_time"
    CUSTOM = "custom"


class AnalyticsGranularity(models.TextChoices):
    DAILY = "daily"
    WEEKLY = "weekly"
    MONTHLY = "monthly"
    YEARLY = "yearly"


# Inclusive calendar-day thresholds for adaptive chart granularity.
DAILY_MAX_DAYS = 31
WEEKLY_MAX_DAYS = 120
MONTHLY_MAX_DAYS = 731


@dataclass(frozen=True)
class DateSpan:
    """Inclusive calendar date range [start, end]."""

    start: date
    end: date

    @property
    def days(self) -> int:
        return (self.end - self.start).days + 1


def _shift_months(year: int, month: int, delta: int) -> tuple[int, int]:
    zero_based = (year * 12 + (month - 1)) + delta
    return zero_based // 12, (zero_based % 12) + 1


def resolve_period(
    preset: StatsPeriod,
    today: date,
    *,
    custom_start: date | None = None,
    custom_end: date | None = None,
) -> DateSpan | None:
    """Resolve a Stats preset to an inclusive [start, end] span.

    Returns None for ALL_TIME, which resolves from available data bounds.
    """
    if preset is StatsPeriod.ALL_TIME:
        return None
    if preset is StatsPeriod.CUSTOM:
        if custom_start is None or custom_end is None or custom_start > custom_end:
            raise ValueError("Custom period requires start <= end.")
        return DateSpan(custom_start, custom_end)
    if preset is StatsPeriod.THIS_MONTH:
        return DateSpan(date(today.year, today.month, 1), today)
    if preset is StatsPeriod.LAST_MONTH:
        y, m = _shift_months(today.year, today.month, -1)
        return DateSpan(date(y, m, 1), date(y, m, monthrange(y, m)[1]))
    if preset is StatsPeriod.LAST_3_MONTHS:
        y, m = _shift_months(today.year, today.month, -2)
        return DateSpan(date(y, m, 1), today)
    if preset is StatsPeriod.LAST_6_MONTHS:
        y, m = _shift_months(today.year, today.month, -5)
        return DateSpan(date(y, m, 1), today)
    if preset is StatsPeriod.LAST_12_MONTHS:
        y, m = _shift_months(today.year, today.month, -11)
        return DateSpan(date(y, m, 1), today)
    if preset is StatsPeriod.THIS_YEAR:
        return DateSpan(date(today.year, 1, 1), today)
    raise ValueError(f"Unsupported period: {preset}")


def choose_granularity(span: DateSpan) -> AnalyticsGranularity:
    """Pick chart bucket granularity from the inclusive number of days in [span]."""
    days = span.days
    if days <= DAILY_MAX_DAYS:
        return AnalyticsGranularity.DAILY
    if days <= WEEKLY_MAX_DAYS:
        return AnalyticsGranularity.WEEKLY
    if days <= MONTHLY_MAX_DAYS:
        return AnalyticsGranularity.MONTHLY
    return AnalyticsGranularity.YEARLY


def buckets_for_span(
    span: DateSpan, granularity: AnalyticsGranularity | None = None
) -> list[DateSpan]:
    """Partition [span] into contiguous, non-overlapping inclusive date buckets."""
    level = granularity or choose_granularity(span)
    buckets: list[DateSpan] = []
    cursor = span.start
    while cursor <= span.end:
        if level is AnalyticsGranularity.DAILY:
            bucket_end = cursor
        elif level is AnalyticsGranularity.WEEKLY:
            # Monday = 0 .. Sunday = 6; finish the current ISO week clipped to span.end.
            bucket_end = min(span.end, cursor + timedelta(days=6 - cursor.weekday()))
        elif level is AnalyticsGranularity.MONTHLY:
            last_day = monthrange(cursor.year, cursor.month)[1]
            bucket_end = min(span.end, date(cursor.year, cursor.month, last_day))
        else:
            bucket_end = min(span.end, date(cursor.year, 12, 31))
        buckets.append(DateSpan(cursor, bucket_end))
        cursor = bucket_end + timedelta(days=1)
    return buckets
