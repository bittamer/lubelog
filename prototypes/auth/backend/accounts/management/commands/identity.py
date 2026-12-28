"""Operator recovery. Needs shell access to the application host and adds no sign-in route."""

import uuid
from typing import Any

from django.contrib.auth.models import User
from django.core.management.base import BaseCommand, CommandError, CommandParser
from django.db import transaction

from accounts import services, sessions
from accounts.models import Identity


class Command(BaseCommand):
    help = "List and repair identity links, revoke sessions and create recovery links."

    def add_arguments(self, parser: CommandParser) -> None:
        actions = parser.add_subparsers(dest="action", required=True)
        actions.add_parser("list")
        revoke = actions.add_parser("revoke-sessions")
        target = revoke.add_mutually_exclusive_group(required=True)
        target.add_argument("--user")
        target.add_argument("--all", action="store_true")
        relink = actions.add_parser("relink")
        relink.add_argument("--user", required=True)
        relink.add_argument("--from-issuer", required=True)
        relink.add_argument("--from-subject", required=True)
        relink.add_argument("--issuer", required=True)
        relink.add_argument("--subject", required=True)
        link = actions.add_parser("recovery-link")
        account = link.add_mutually_exclusive_group(required=True)
        account.add_argument("--user")
        account.add_argument("--temporary-admin", action="store_true")
        link.add_argument("--minutes", type=int, default=15)

    def handle(self, *args: Any, **options: Any) -> None:
        getattr(self, options["action"].replace("-", "_"))(options)

    def _user(self, username: str) -> User:
        try:
            return User.objects.get(username=username)
        except User.DoesNotExist:
            raise CommandError(f"No account named {username}") from None

    def list(self, options: dict[str, Any]) -> None:
        for identity in Identity.objects.select_related("user").order_by("pk"):
            self.stdout.write(
                f"{identity.user.username}\t{identity.issuer}\t{identity.subject}"
                f"\t{identity.display_name}"
            )

    def revoke_sessions(self, options: dict[str, Any]) -> None:
        if options["all"]:
            count = sessions.revoke(lambda data: True)
        else:
            count = sessions.revoke_user(self._user(options["user"]))
        self.stdout.write(f"Revoked {count} session(s)")

    def relink(self, options: dict[str, Any]) -> None:
        user = self._user(options["user"])
        new = {"issuer": options["issuer"].rstrip("/"), "subject": options["subject"]}
        with transaction.atomic():
            if taken := Identity.objects.filter(**new).first():
                raise CommandError(f"That identity already belongs to {taken.user.username}")
            changed = Identity.objects.filter(
                user=user,
                issuer=options["from_issuer"],
                subject=options["from_subject"],
            ).update(**new)
            if not changed:
                raise CommandError("The account has no such identity link")
        count = sessions.revoke_user(user)
        self.stdout.write(f"Relinked {user.username} and revoked {count} session(s)")

    def recovery_link(self, options: dict[str, Any]) -> None:
        if not 1 <= options["minutes"] <= 60:
            raise CommandError("--minutes must be between 1 and 60")
        if options["temporary_admin"]:
            user = User(username=f"recovery-{uuid.uuid4()}", is_staff=True, is_superuser=True)
            user.set_unusable_password()
            user.save()
        else:
            user = self._user(options["user"])
        self.stdout.write(f"Account: {user.username}")
        self.stdout.write(f"Single-use link, valid for {options['minutes']} minutes:")
        self.stdout.write(services.create_recovery_link(user, options["minutes"]))
