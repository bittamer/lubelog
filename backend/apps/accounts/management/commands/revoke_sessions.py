from argparse import ArgumentParser
from typing import Any

from django.core.management.base import BaseCommand, CommandError

from apps.accounts import recovery


class Command(BaseCommand):
    help = "Sign one account, or everybody, out of every device. Also voids unused recovery links."

    def add_arguments(self, parser: ArgumentParser) -> None:
        who = parser.add_mutually_exclusive_group(required=True)
        who.add_argument("--username")
        who.add_argument("--all", action="store_true", help="Everybody on this installation.")

    def handle(self, *args: Any, **options: Any) -> None:
        try:
            user = None if options["all"] else recovery.find_account(options["username"].strip())
        except recovery.RecoveryRefused as error:
            raise CommandError(f"{error} Nothing was changed.") from error
        count = recovery.revoke_sessions(user)
        whose = f"of “{user.username}”" if user else "of every account"
        self.stdout.write(self.style.SUCCESS(f"Ended {count} session(s) {whose}."))
