"""Create the website account tables in the database DATABASE_URL points at.

The Lambda deployment runs with AUTO_CREATE_TABLES=0, so new tables have to be created
once by hand before the /auth endpoints are deployed:

    cd backend && python create_auth_tables.py

Safe to re-run: tables that already exist are left untouched. In the Neon database
`users` already exists (made by the earlier auth system), so only `auth_sessions` is new.
"""
from sqlalchemy import inspect

from app.db.session import engine
from app.models.user import AuthSession, User

TABLES = (User.__table__, AuthSession.__table__)  # users first: sessions reference it


def main() -> None:
    print(f"Database: {engine.url.render_as_string(hide_password=True)}")
    existing = set(inspect(engine).get_table_names())
    for table in TABLES:
        if table.name in existing:
            print(f"  {table.name}: already exists, left as is")
        else:
            table.create(bind=engine)
            print(f"  {table.name}: created")


if __name__ == "__main__":
    main()
