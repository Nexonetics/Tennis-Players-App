"""Outgoing email through Gmail's SMTP server.

Needs GMAIL_USER (the sending account) and GMAIL_APP_PASSWORD, a Google app password
(Google Account > Security > 2-Step Verification > App passwords), not the account's
normal password. Without both, is_configured() is False and callers skip sending.
"""
import os
import smtplib
import ssl
from contextlib import contextmanager
from email.message import EmailMessage
from email.utils import formataddr
from typing import Iterator, Optional

SMTP_HOST = "smtp.gmail.com"
SMTP_PORT = 465  # implicit TLS
TIMEOUT_SECONDS = 20
FROM_NAME = "SportsSearch Alerts"


def is_configured() -> bool:
    return bool(os.getenv("GMAIL_USER") and os.getenv("GMAIL_APP_PASSWORD"))


class Outbox:
    """An open, logged-in SMTP connection."""

    def __init__(self, smtp: smtplib.SMTP, sender: str):
        self._smtp = smtp
        self._sender = sender

    def send(self, to: str, subject: str, text: str, html: Optional[str] = None) -> None:
        msg = EmailMessage()
        msg["From"] = formataddr((FROM_NAME, self._sender))
        msg["To"] = to
        msg["Subject"] = subject
        msg.set_content(text)
        if html:
            msg.add_alternative(html, subtype="html")
        self._smtp.send_message(msg)


@contextmanager
def connect() -> Iterator[Outbox]:
    """Log in once for a batch of emails."""
    sender = os.environ["GMAIL_USER"].strip()
    # Google shows app passwords in groups of four ("abcd efgh ..."); the spaces aren't part of it.
    password = os.environ["GMAIL_APP_PASSWORD"].replace(" ", "")
    with smtplib.SMTP_SSL(SMTP_HOST, SMTP_PORT, timeout=TIMEOUT_SECONDS, context=ssl.create_default_context()) as smtp:
        smtp.login(sender, password)
        yield Outbox(smtp, sender)
