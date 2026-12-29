from argparse import ArgumentParser
from typing import Any

from django.core.exceptions import ValidationError
from django.core.management.base import BaseCommand, CommandError

from apps.accounts import recovery

MAX_HOURS = 72


class Command(BaseCommand):
    help = (
        "Print a link that signs an administrator in once, in every sign-in mode. Use it when the "
        "identity provider is down or a password is lost. Whoever has the link has the account, "
        "so open it yourself and do not send it."
    )

    def add_arguments(self, parser: ArgumentParser) -> None:
        who = parser.add_mutually_exclusive_group(required=True)
        who.add_argument("--username", help="An administrator that exists.")
        who.add_argument(
            "--temporary",
            metavar="USERNAME",
            help="Create an administrator that expires by itself, or renew one of that name.",
        )
        parser.add_argument(
            "--hours",
            type=int,
            help=f"How long --temporary lasts. 4 unless given, {MAX_HOURS} at most.",
        )

    def handle(self, *args: Any, **options: Any) -> None:
        hours = options["hours"]
        if hours is not None and not options["temporary"]:
            raise CommandError("--hours belongs to --temporary.")
        if hours is not None and not 1 <= hours <= MAX_HOURS:
            raise CommandError(f"--hours must be from 1 to {MAX_HOURS}.")
        try:
            if options["temporary"]:
                user = recovery.temporary_administrator(options["temporary"].strip(), hours or 4)
            else:
                user = recovery.find_account(options["username"].strip())
            link = recovery.create_link(user)
        except recovery.RecoveryRefused as error:
            raise CommandError(f"{error} Nothing was changed.") from error
        except ValidationError as error:
            raise CommandError(["Nothing was changed.", *error.messages]) from error
        if user.expires_at:
            self.stdout.write(
                f"“{user.username}” is an administrator until {user.expires_at:%Y-%m-%d %H:%M} UTC."
            )
        self.stdout.write(
            f"This link signs in as “{user.username}” once, "
            f"within {recovery.LINK_MINUTES} minutes:\n{link}"
        )
