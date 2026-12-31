"""Decides whether students can see results yet."""
from datetime import datetime
from zoneinfo import ZoneInfo

UK = ZoneInfo("Europe/London")


def parse_release_time(text):
    """RESULTS_RELEASE is UK local time, for example 2027-01-20T09:00."""
    return datetime.fromisoformat(text).replace(tzinfo=UK)


def is_released(now, release_at, override=None):
    if override == "open":
        return True
    if override == "closed":
        return False
    return now >= release_at
