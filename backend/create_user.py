"""Create a website account in the database DATABASE_URL points at.

    cd backend && python create_user.py --name "Alex Demo" --email alex@example.com

A strong password is generated and printed once; pass --ask-password to type your own
instead (it isn't taken as an argument, so it stays out of shell history). Uses the same
rules as the registration form. Run create_auth_tables.py first on a fresh database.
"""
import argparse
import getpass
import secrets
import string
import sys

from app.db.session import SessionLocal, engine
from app.services import auth_service

ALPHABET = string.ascii_letters + string.digits


def generate_password(length: int = 16) -> str:
    return "".join(secrets.choice(ALPHABET) for _ in range(length))


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--name", required=True)
    parser.add_argument("--email", required=True)
    parser.add_argument("--ask-password", action="store_true", help="type the password instead of generating one")
    args = parser.parse_args()

    password = getpass.getpass("Password: ") if args.ask_password else generate_password()
    print(f"Database: {engine.url.render_as_string(hide_password=True)}")
    db = SessionLocal()
    try:
        user = auth_service.register(db, args.name, args.email, password)
    except auth_service.AuthError as e:
        print(f"Not created: {e.message}", file=sys.stderr)
        return 1
    finally:
        db.close()

    print(f"Created user {user.id}: {user.full_name} <{user.email}> (username {user.username})")
    if not args.ask_password:
        print(f"Password: {password}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
