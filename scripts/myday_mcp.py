# /// script
# requires-python = ">=3.10"
# dependencies = ["mcp>=1.12,<2"]
# ///
"""Local stdio MCP server for MyDay's recorded work patterns."""

import sqlite3
from collections import defaultdict
from contextlib import closing
from datetime import date, datetime, time, timedelta
from pathlib import Path
from typing import Literal, Optional

from mcp.server.fastmcp import FastMCP

server = FastMCP("MyDay")
DATABASE = Path.home() / "Library/Application Support/MyDay/myday.sqlite"
WEEKDAYS = ("Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday")


def summarize(database: Path, today: date, weekday: Optional[str]) -> dict:
    since = today - timedelta(days=28)
    start = datetime.combine(since, time.min).timestamp()
    end = datetime.combine(today, time.min).timestamp()
    result = dict(period_start=str(since), period_end_exclusive=str(today),
                  time_basis="Mac local time", weekday=weekday, windows=[])
    if not database.exists():
        return dict(result, status="no_database")

    query = """
        SELECT start_time, end_time FROM timeline_cards
        WHERE end_time > ? AND start_time < ? AND end_time > start_time
          AND category IN ('Work', 'Development', 'Writing', 'Research', 'Design')
        ORDER BY start_time
    """
    seconds = defaultdict(lambda: defaultdict(float))
    with closing(sqlite3.connect(database.as_uri() + "?mode=ro", uri=True)) as db:
        covered_until = start
        for card_start, card_end in db.execute(query, (start, end)):
            cursor = max(covered_until, card_start)
            stop = min(end, card_end)
            while cursor < stop:
                local = datetime.fromtimestamp(cursor)
                next_hour = cursor + 3600 - (local.minute * 60 + local.second + local.microsecond / 1e6)
                boundary = min(stop, next_hour)
                if weekday is None or WEEKDAYS[local.weekday()] == weekday:
                    seconds[local.hour][local.date()] += boundary - cursor
                cursor = boundary
            covered_until = max(covered_until, stop)

    windows = []
    for hour, days in seconds.items():
        minutes = [min(s, 3600) / 60 for s in days.values() if s >= 900]
        if len(minutes) >= 2:
            windows.append(dict(start_hour=hour, end_hour=hour + 1, days_observed=len(minutes),
                                average_minutes=round(sum(minutes) / len(minutes), 1)))
    windows.sort(key=lambda w: (-w['days_observed'], -w['average_minutes'], w['start_hour']))
    return dict(result, status="ok" if windows else "insufficient_history", windows=windows[:3])


@server.tool()
def get_work_windows(weekday: Optional[Literal['Monday', 'Tuesday', 'Wednesday', 'Thursday',
                                              'Friday', 'Saturday', 'Sunday']] = None) -> dict:
    """Suggest up to three local one-hour work windows from the last 28 complete days.

    Optionally restrict observations to a weekday. Each window had at least 15 minutes
    of work-related timeline cards on two or more distinct dates. Treat these historical
    patterns as suggestions. Current availability and personal preferences require confirmation.
    """
    return summarize(DATABASE, date.today(), weekday)


if __name__ == "__main__":
    server.run(transport="stdio")
