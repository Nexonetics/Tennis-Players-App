"""Create the device_tokens table in the database DATABASE_URL points at.

The Lambda deployment runs with AUTO_CREATE_TABLES=0, so the table has to be created
once by hand before the /api/notifications endpoints are deployed:

    cd backend && python create_device_token_tables.py

Safe to re-run: an existing table is left untouched. Needs the users table
(create_auth_tables.py) first.
"""
from sqlalchemy import inspect

from app.db.session import engine
from app.models.device_token import DeviceToken


def main() -> None:
    print(f"Database: {engine.url.render_as_string(hide_password=True)}")
    table = DeviceToken.__table__
    if table.name in set(inspect(engine).get_table_names()):
        print(f"  {table.name}: already exists, left as is")
    else:
        table.create(bind=engine)
        print(f"  {table.name}: created")


if __name__ == "__main__":
    main()
