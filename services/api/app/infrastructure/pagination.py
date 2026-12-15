from app.core.ports import Result
from app.infrastructure.postgres import Database


def cursor_page(db: Database, rows, scope, limit, project) -> Result:
    items = rows[:limit]
    return Result(
        200,
        {
            "items": [project(row) for row in items],
            "next_cursor": db.cursor(scope, items[-1])
            if len(rows) > limit
            else None,
        },
    )
