from argparse import ArgumentParser
from typing import Any

from django.conf import settings
from django.core.exceptions import ValidationError
from django.core.management.base import BaseCommand, CommandError

from apps.accounts import recovery
from apps.accounts.models import User


class Command(BaseCommand):
    help = (
        "List accounts and the provider identities that open them, or repair a link. Nothing is "
        "ever linked by email. An account is found by username, an identity by issuer and subject."
    )

    def add_arguments(self, parser: ArgumentParser) -> None:
        actions = parser.add_subparsers(dest="action", required=True)
        actions.add_parser("list", help="Show every account and its identities.")
        link = actions.add_parser("link", help="Let an identity open an account.")
        unlink = actions.add_parser(
            "unlink", help="Stop an identity from opening an account, and end its sessions."
        )
        for action in (link, unlink):
            action.add_argument("--username", required=True)
            action.add_argument(
                "--subject", required=True, help="Pocket ID shows it as the user's ID."
            )
            action.add_argument("--issuer", default="", help="ODX_OIDC_ISSUER unless given.")
        link.add_argument(
            "--move",
            action="store_true",
            help="Take the identity from the account it opens now, and end its sessions.",
        )

    def handle(self, *args: Any, **options: Any) -> None:
        if options["action"] == "list":
            self._list()
            return
        issuer = options["issuer"].strip().rstrip("/") or settings.OIDC_ISSUER
        if not issuer:
            raise CommandError("ODX_AUTH_MODE is local, so pass --issuer.")
        subject = options["subject"].strip()
        try:
            user = recovery.find_account(options["username"].strip())
            if options["action"] == "unlink":
                recovery.unlink_identity(user, issuer, subject)
                self.stdout.write(self.style.SUCCESS(f"Unlinked it from “{user.username}”."))
                self._warn_if_stranded(user)
                return
            before = recovery.link_identity(user, issuer, subject, move=options["move"])
        except recovery.RecoveryRefused as error:
            raise CommandError(f"{error} Nothing was changed.") from error
        except ValidationError as error:
            raise CommandError(["Nothing was changed.", *error.messages]) from error
        self.stdout.write(self.style.SUCCESS(f"The identity now opens “{user.username}”."))
        if before:
            self.stdout.write(f"“{before.username}” keeps its garage.")
            self._warn_if_stranded(before)

    def _list(self) -> None:
        for user in User.objects.order_by("username").prefetch_related("oidc_identities"):
            notes = ["administrator" if user.is_administrator else "ordinary"]
            if user.expires_at:
                notes.append(f"temporary until {user.expires_at:%Y-%m-%d %H:%M} UTC")
            if not user.can_sign_in:
                notes.append("cannot sign in")
            notes.append("password" if user.has_usable_password() else "no password")
            self.stdout.write(f"{user.username}  ({', '.join(notes)})")
            for identity in user.oidc_identities.all():
                self.stdout.write(f"    issuer {identity.issuer}  subject {identity.subject}")

    def _warn_if_stranded(self, user: User) -> None:
        if not user.has_usable_password() and not user.oidc_identities.exists():
            self.stdout.write(
                self.style.WARNING(f"Nothing opens “{user.username}” until you link an identity.")
            )
