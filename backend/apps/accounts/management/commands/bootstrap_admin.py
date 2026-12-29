import os
import sys
from argparse import ArgumentParser
from getpass import getpass
from typing import Any

from django.core.exceptions import ValidationError
from django.core.management.base import BaseCommand, CommandError

from apps.accounts import modes, services


class Command(BaseCommand):
    help = (
        "Create the first permanent administrator. Refuses once an administrator exists and never "
        "changes an existing account. The password comes from ODX_BOOTSTRAP_PASSWORD, "
        "--password-stdin or a prompt, never from an argument that other processes could read."
    )

    def add_arguments(self, parser: ArgumentParser) -> None:
        parser.add_argument("--username", default=os.environ.get("ODX_BOOTSTRAP_USERNAME", ""))
        parser.add_argument("--display-name", default="")
        parser.add_argument("--email", default="")
        parser.add_argument(
            "--oidc-subject",
            default="",
            help="Let this person sign in through the provider as well. Pocket ID shows the "
            "subject as the user's ID.",
        )
        parser.add_argument(
            "--password-stdin", action="store_true", help="Read the password from standard input."
        )
        parser.add_argument(
            "--if-missing",
            action="store_true",
            help="Succeed without changes when an administrator already exists.",
        )

    def handle(self, *args: Any, **options: Any) -> None:
        username = options["username"].strip()
        if not username:
            raise CommandError("Pass --username or set ODX_BOOTSTRAP_USERNAME.")
        subject = options["oidc_subject"].strip()
        if subject and not modes.allows_oidc():
            raise CommandError("ODX_AUTH_MODE is local, so --oidc-subject has no provider.")
        try:
            services.refuse_second_administrator()  # Before asking for a password.
            user = services.bootstrap_administrator(
                username=username,
                password=self._password(options["password_stdin"]),
                display_name=options["display_name"].strip(),
                email=options["email"].strip(),
                oidc_subject=subject,
            )
        except services.AdministratorExists as error:
            message = f"Administrator “{error.username}” already exists. Nothing was changed."
            if not options["if_missing"]:
                raise CommandError(message) from error
            self.stdout.write(message)
            return
        except ValidationError as error:
            raise CommandError(["Nothing was created.", *error.messages]) from error
        self.stdout.write(self.style.SUCCESS(f"Created administrator “{user.username}”."))
        if not user.has_usable_password() and not subject:
            self.stdout.write(
                "OIDC-only mode: the account has no password and cannot sign in until it is "
                "linked to a provider identity."
            )

    def _password(self, from_stdin: bool) -> str | None:
        supplied = os.environ.get("ODX_BOOTSTRAP_PASSWORD")
        if not modes.allows_passwords():
            if supplied or from_stdin:
                raise CommandError("ODX_AUTH_MODE is oidc, so do not supply a password.")
            return None
        if from_stdin:
            supplied = sys.stdin.readline().rstrip("\r\n")
        elif not supplied and sys.stdin.isatty():
            supplied = getpass("Password: ")
            if getpass("Password again: ") != supplied:
                raise CommandError("The passwords differ. Nothing was created.")
        if not supplied:
            raise CommandError("Supply a password with ODX_BOOTSTRAP_PASSWORD or --password-stdin.")
        return supplied
