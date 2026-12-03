# /// script
# requires-python = ">=3.10"
# dependencies = ["mcp>=1.12,<2"]
# ///
"""Local stdio MCP server for MyDay's recorded work patterns."""

import sqlite3
from contextlib import closing
from datetime import date, datetime, time, timedelta
from pathlib import Path
from typing import Optional

from mcp.server.fastmcp import FastMCP

server = FastMCP("MyDay")
DATABASE = Path.home() / "Library/Application Support/MyDay/myday.sqlite"


def period_rows(first_day: date, last_day: date, query: str):
    if last_day < first_day:
        raise ValueError("end_date must be on or after start_date")
    start = datetime.combine(first_day, time.min).timestamp()
    end = datetime.combine(last_day + timedelta(days=1), time.min).timestamp()
    if not DATABASE.exists():
        return "no_database", []
    with closing(sqlite3.connect(DATABASE.as_uri() + "?mode=ro", uri=True)) as db:
        rows = db.execute(query, (start, end)).fetchall()
    return ("ok" if rows else "no_data"), rows


@server.tool()
def get_activity_blocks(start_date: Optional[date] = None, end_date: Optional[date] = None) -> dict:
    """Return original activity intervals and categories in chronological order.

    Dates are inclusive in Mac local time. Supply both for a range, either for a
    single day, or neither for today. Blocks crossing a boundary retain their
    original timestamps. All recorded categories are included.
    """
    first_day = start_date or end_date or date.today()
    last_day = end_date or first_day
    status, rows = period_rows(first_day, last_day, """
        SELECT id, start_time, end_time, category FROM timeline_cards
        WHERE start_time < ?2 AND (start_time >= ?1 OR end_time > ?1)
        ORDER BY start_time, id
    """)
    blocks = [
        dict(id=card_id, start=datetime.fromtimestamp(start).astimezone().isoformat(),
             end=datetime.fromtimestamp(end).astimezone().isoformat(), category=category)
        for card_id, start, end, category in rows
    ]
    return dict(start_date=str(first_day), end_date=str(last_day), status=status, blocks=blocks)


@server.tool()
def get_day_summary(day: Optional[date] = None) -> dict:
    """Get card count, frame count and recorded seconds by category for a local date (default today)."""
    day = day or date.today()
    status, rows = period_rows(day, day, """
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
    status, rows = period_rows(day, day, """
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
