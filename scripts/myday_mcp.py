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


def daily_rows(day: date, query: str):
    """Use the same local start-of-day boundaries as the timeline view."""
    start = datetime.combine(day, time.min).timestamp()
    end = datetime.combine(day + timedelta(days=1), time.min).timestamp()
    if not DATABASE.exists():
        return "no_database", []
    with closing(sqlite3.connect(DATABASE.as_uri() + "?mode=ro", uri=True)) as db:
        rows = db.execute(query, (start, end)).fetchall()
    return ("ok" if rows else "no_data"), rows


@server.tool()
def get_day_summary(day: Optional[date] = None) -> dict:
    """Get card count, frame count and recorded seconds by category for a local date (default today)."""
    day = day or date.today()
    status, rows = daily_rows(day, """
        SELECT category, count(*), sum(frame_count), sum(max(1, end_time - start_time))
        FROM timeline_cards WHERE start_time >= ? AND start_time < ?
        GROUP BY category ORDER BY 4 DESC, category
    """)
    return dict(date=str(day), status=status, cards=sum(r[1] for r in rows),
                frames=sum(r[2] or 0 for r in rows), seconds=sum(r[3] for r in rows),
                categories=[dict(category=category, seconds=seconds)
                            for category, _, _, seconds in rows])


@server.tool()
def get_app_usage(day: Optional[date] = None) -> dict:
    """List apps by recorded usage in seconds for a local date (default today)."""
    day = day or date.today()
    status, rows = daily_rows(day, """
        SELECT json_extract(u.value, '$.appName') AS name,
               json_extract(u.value, '$.bundleId') AS bundle,
               sum(json_extract(u.value, '$.durationSeconds')) AS seconds
        FROM timeline_cards AS c
        JOIN json_each(CASE WHEN json_valid(c.app_usages) THEN c.app_usages END) AS u
        WHERE start_time >= ? AND start_time < ? AND u.type = 'object'
        GROUP BY coalesce(nullif(bundle, ''), name)
        ORDER BY seconds DESC, name, bundle
    """)
    return dict(date=str(day), status=status,
                apps=[dict(app=name, bundle_id=bundle, seconds=seconds)
                      for name, bundle, seconds in rows])


if __name__ == "__main__":
    server.run(transport="stdio")
