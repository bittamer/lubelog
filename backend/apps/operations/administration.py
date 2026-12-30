"""The restricted Django Admin at /admin/. See docs/adr/0017-restricted-administration.md.

Everything it can open is registered at the end of this file. Never register a model that holds or
points at a garage, vehicle, record or file. Running the installation gives no access to those.
"""

from typing import TYPE_CHECKING, Any, cast
from urllib.parse import urlencode

from django.conf import settings
from django.contrib import admin, messages
from django.db.models import QuerySet
from django.http import HttpRequest, HttpResponse, HttpResponseRedirect
from django.shortcuts import render
from django.urls import URLPattern, URLResolver, path, reverse
from django.utils.decorators import method_decorator
from django.views.decorators.cache import never_cache
from django.views.decorators.http import require_safe

from apps.accounts import browser, modes, oidc, services, sessions
from apps.accounts.authentication import (
    InvalidCredentials,
    OidcSignInDisabled,
    PasswordSignInDisabled,
    ProviderNotLinked,
)
from apps.accounts.forms import LABELS, ConfirmForm, NewUserForm, UserForm
from apps.accounts.models import User

from . import configuration, installation, jobs
from .models import BackgroundJob, InstallationSettings, JobStatus

if TYPE_CHECKING:
    UserModelAdmin = admin.ModelAdmin[User]
    SettingsModelAdmin = admin.ModelAdmin[InstallationSettings]
else:
    UserModelAdmin = SettingsModelAdmin = admin.ModelAdmin

# Stock pages that would go around the app. They change a password without recent proof, search
# related tables, or tell whether any object of any kind exists.
_OFF = {"password_change", "password_change_done", "autocomplete", "view_on_site"}

# Why confirming at the identity provider did not work, as browser.py puts it in the address.
_OUTCOMES: dict[str, str] = {
    oidc.Reason.ACCESS_DENIED: "You didn’t confirm, so nothing changed.",
    oidc.Reason.DIFFERENT_ACCOUNT: "That was a different account at the identity provider.",
    oidc.Reason.PROVIDER_UNAVAILABLE: "The identity provider doesn’t answer. Try again later.",
    oidc.Reason.NOT_ALLOWED: "The identity provider account isn’t allowed in here.",
}


class InstallationSite(admin.AdminSite):
    site_header = site_title = "Odometrix administration"
    index_title = "Overview"
    index_template = "administration/overview.html"
    enable_nav_sidebar = False

    def has_permission(self, request: HttpRequest) -> bool:
        """The same rule as the API's. Django's staff flag alone opens nothing."""
        user = request.user
        return isinstance(user, User) and user.can_sign_in and user.is_administrator

    def get_urls(self) -> list[URLPattern | URLResolver]:
        stock = [url for url in super().get_urls() if getattr(url, "name", None) not in _OFF]
        return [
            path("confirm/", self.admin_view(self.confirm), name="confirm"),
            path(
                "confirm/provider/",
                self.admin_view(require_safe(self.confirm_with_provider)),
                name="confirm_with_provider",
            ),
            *stock,
        ]

    @method_decorator(never_cache)
    def login(
        self, request: HttpRequest, extra_context: dict[str, Any] | None = None
    ) -> HttpResponse:
        """Send visitors to the app's own sign-in. No form here takes a password from a stranger."""
        target = self._page(request.GET.get("next", ""))
        if self.has_permission(request):
            return HttpResponseRedirect(target)
        if request.user.is_authenticated:
            context = {"title": "For administrators only", "site_header": self.site_header}
            return render(request, "administration/refused.html", context, status=403)
        return HttpResponseRedirect(f"/sign-in?{urlencode({'next': target})}")

    def logout(  # type: ignore[override]  # The stock page answers with a template.
        self, request: HttpRequest, extra_context: dict[str, Any] | None = None
    ) -> HttpResponse:
        """Signing out belongs to the app, which knows about records it has not sent yet."""
        return HttpResponseRedirect("/settings")

    def index(  # type: ignore[override]
        self, request: HttpRequest, extra_context: dict[str, Any] | None = None
    ) -> HttpResponse:
        return super().index(request, _overview() | (extra_context or {}))

    # Recent proof

    def ask_for_proof(self, request: HttpRequest) -> HttpResponse:
        query = urlencode({"next": self._page(request.get_full_path())})
        return HttpResponseRedirect(f"{reverse('admin:confirm')}?{query}")

    def confirm(self, request: HttpRequest) -> HttpResponse:
        """Ask who is there, then open the page in next. The app's own session keeps the answer."""
        user = cast(User, request.user)
        target = self._page(request.GET.get("next", ""))
        form = ConfirmForm(request.POST or None)
        if request.method == "POST" and form.is_valid():
            try:
                services.confirm_with_password(request, user, form.cleaned_data["password"])
            except (InvalidCredentials, PasswordSignInDisabled) as error:
                form.add_error("password", str(error.detail))
        if sessions.has_recent_proof(request):
            return HttpResponseRedirect(target)
        outcome = request.GET.get("identity", "") if request.method == "GET" else ""
        problem = _OUTCOMES.get(outcome, "The answer couldn’t be verified.") if outcome else ""
        context = {
            **self.each_context(request),
            "title": "Confirm it’s you",
            "minutes": settings.REAUTH_SECONDS // 60,
            "form": form,
            "problem": problem,
            "can_use_password": services.has_password(user),
            "provider": settings.OIDC_PROVIDER_NAME if services.has_provider(user) else "",
            "provider_query": urlencode({"next": target}),
        }
        return render(request, "administration/confirm.html", context)

    def confirm_with_provider(self, request: HttpRequest) -> HttpResponse:
        """Leave for the provider. A link leads here, because the browser holds back a form that
        ends on another server."""
        query = {"next": self._page(request.GET.get("next", ""))}
        back = reverse("admin:confirm")
        try:
            url = services.start_confirmation(
                request, cast(User, request.user), f"{back}?{urlencode(query)}"
            )
        except (oidc.Refused, OidcSignInDisabled, ProviderNotLinked):
            query["identity"] = oidc.Reason.PROVIDER_UNAVAILABLE
            url = f"{back}?{urlencode(query)}"
        return HttpResponseRedirect(url)

    @staticmethod
    def _page(address: str) -> str:
        """An address within the administration. Anything else becomes the overview."""
        start = reverse("admin:index")
        address = browser.safe_path(address)
        return address if address.startswith(start) else start


def _overview() -> dict[str, Any]:
    chosen = installation.current()
    accounts = User.objects.all()
    runs = BackgroundJob.objects.exclude(status=JobStatus.PENDING).order_by("-id")
    return {
        "configuration": configuration.current(),
        "installation": chosen,
        "provider_name": settings.OIDC_PROVIDER_NAME if modes.allows_oidc() else "",
        "accounts": accounts.count(),
        "accounts_off": accounts.filter(is_active=False).count(),
        "administrators": accounts.filter(is_superuser=True, is_active=True).count(),
        # Without the error, whose text may come from somebody's records. The worker's log has it.
        "jobs": [(name, runs.filter(name=name).first()) for name in jobs.JOBS],
    }


class ProofRequired:
    """Opening or saving a form needs recent proof of who is there. Mix into a ModelAdmin."""

    def changeform_view(self, request: HttpRequest, *args: Any, **kwargs: Any) -> HttpResponse:
        if sessions.has_recent_proof(request):
            return cast(HttpResponse, super().changeform_view(request, *args, **kwargs))  # type: ignore[misc]
        if request.method == "POST":
            messages.warning(request, "Nothing was saved. Confirm it’s you, then enter it again.")
        return site.ask_for_proof(request)


class NamedFilter(admin.BooleanFieldListFilter):
    """A yes or no filter under the name the forms use."""

    def __init__(self, field: Any, *args: Any, **kwargs: Any) -> None:
        super().__init__(field, *args, **kwargs)
        self.title = LABELS[field.name].lower()


class UserAdmin(ProofRequired, UserModelAdmin):
    """Accounts, without anything they own and without a way into an existing one."""

    list_display = (
        "username",
        "display_name",
        "ways_in",
        "administrator",
        "active",
        "last_login",
    )
    list_filter = (("is_active", NamedFilter), ("is_superuser", NamedFilter))
    show_facets = admin.ShowFacets.NEVER
    search_fields = ("username", "display_name", "email")
    ordering = ("username",)
    actions = None
    readonly_fields = (
        "username",
        "ways_in",
        "administrator",
        "active",
        "last_login",
        "created_at",
        "expires_at",
    )

    @admin.display(description="Signs in with")
    def ways_in(self, user: User) -> str:
        """Only what this installation accepts now."""
        ways = ["Password"] if services.has_password(user) else []
        if modes.allows_oidc() and any(
            identity.issuer == settings.OIDC_ISSUER for identity in user.oidc_identities.all()
        ):
            ways.append(settings.OIDC_PROVIDER_NAME)
        return ", ".join(ways) or "Nothing"

    @admin.display(description="Administrator", boolean=True, ordering="is_superuser")
    def administrator(self, user: User) -> bool:
        return user.is_administrator

    @admin.display(description="Active", boolean=True, ordering="is_active")
    def active(self, user: User) -> bool:
        return user.is_active

    def get_queryset(self, request: HttpRequest) -> QuerySet[User]:
        return super().get_queryset(request).prefetch_related("oidc_identities")

    def lookup_allowed(self, lookup: str, value: str, request: HttpRequest | None = None) -> bool:
        """Django accepts any field of this table and one step beyond it in the address. That would
        answer guesses about password hashes and about who owns which garage."""
        return lookup in {f"{name}__exact" for name, _ in self.list_filter}

    def changelist_view(
        self, request: HttpRequest, extra_context: dict[str, Any] | None = None
    ) -> HttpResponse:
        return super().changelist_view(request, {"title": "Users", **(extra_context or {})})

    def get_readonly_fields(self, request: HttpRequest, obj: User | None = None) -> Any:
        return self.readonly_fields if obj else ()

    def get_fieldsets(self, request: HttpRequest, obj: User | None = None) -> Any:
        if obj is None:
            ways = ("password", "password_again", "oidc_subject")
            off = NewUserForm.unavailable()
            return [
                (None, {"fields": ["username", "display_name", "email"]}),
                ("Signing in", {"fields": [name for name in ways if name not in off]}),
                ("Access", {"fields": ["is_superuser"]}),
            ]
        # Nobody can lock themselves out, and a temporary administrator stays what it is.
        own = obj.pk == request.user.pk
        role = "administrator" if own or obj.expires_at else "is_superuser"
        expiry = ["expires_at"] if obj.expires_at else []
        return [
            (None, {"fields": ["username", "display_name", "email"]}),
            ("Access", {"fields": ["active" if own else "is_active", role, *expiry]}),
            (
                "Signing in",
                {
                    "fields": ["ways_in", "last_login", "created_at"],
                    "description": "This can’t change here. Whoever could change it could sign "
                    "in as this person and open their garage. On the server, use changepassword "
                    "or identity link.",
                },
            ),
        ]

    def get_form(
        self, request: HttpRequest, obj: User | None = None, change: bool = False, **kwargs: Any
    ) -> Any:
        kwargs["form"] = UserForm if obj else NewUserForm
        return super().get_form(request, obj, change=change, **kwargs)

    def save_model(self, request: HttpRequest, obj: User, form: Any, change: bool) -> None:
        if change:
            services.change_account(obj, form.changed_data)
        else:
            services.add_account(
                obj,
                password=form.cleaned_data.get("password") or None,
                oidc_subject=form.cleaned_data.get("oidc_subject", ""),
            )

    def has_delete_permission(self, request: HttpRequest, obj: User | None = None) -> bool:
        """Deleting would take a garage along, and the page asking first would name it."""
        return False


class SettingsAdmin(ProofRequired, SettingsModelAdmin):
    fieldsets = (
        ("Accounts", {"fields": ["registration"]}),
        ("For everybody", {"fields": ["offline_days", "default_language", "attachment_max_mb"]}),
        (
            "Notifications",
            {
                "fields": ["ntfy_enabled", "ntfy_server", "ntfy_token"],
                "description": "Owners choose for themselves whether to get messages. Titles, "
                "dates and vehicle names pass through this server. The worker has to reach it.",
            },
        ),
        (
            "Backups",
            {
                "fields": ["backup_schedule", "backup_keep"],
                "description": "The worker writes complete backups, with photos and attachments, "
                "to its backups directory. If the server is set up for it, it also copies each one "
                "elsewhere, and those copies are never deleted. "
                "Backups made by hand are never deleted.",
            },
        ),
    )
    readonly_fields = ("ntfy_token",)
    actions = None

    @admin.display(description="ntfy access token")
    def ntfy_token(self, chosen: InstallationSettings) -> str:
        state = configuration.MASK if settings.NTFY_TOKEN else "Not set"
        return f"{state} (ODX_NTFY_TOKEN on the server)"

    def changelist_view(
        self, request: HttpRequest, extra_context: dict[str, Any] | None = None
    ) -> HttpResponse:
        only = InstallationSettings.ONLY
        return HttpResponseRedirect(
            reverse("admin:operations_installationsettings_change", args=[only])
        )

    def changeform_view(
        self,
        request: HttpRequest,
        object_id: str | None = None,
        form_url: str = "",
        extra_context: dict[str, Any] | None = None,
    ) -> HttpResponse:
        InstallationSettings.objects.get_or_create(pk=InstallationSettings.ONLY)
        titles = {"title": "Installation settings", "subtitle": None}
        shown = titles | {"show_save_and_continue": False} | (extra_context or {})
        return super().changeform_view(request, object_id, form_url, shown)

    def response_post_save_change(
        self, request: HttpRequest, obj: InstallationSettings
    ) -> HttpResponseRedirect:
        return HttpResponseRedirect(reverse("admin:index"))

    def has_add_permission(self, request: HttpRequest) -> bool:
        return False

    def has_delete_permission(
        self, request: HttpRequest, obj: InstallationSettings | None = None
    ) -> bool:
        return False


site = InstallationSite(name="admin")
site.register(User, UserAdmin)
site.register(InstallationSettings, SettingsAdmin)
