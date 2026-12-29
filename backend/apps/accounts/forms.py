"""What an administrator may enter about an account at /admin/."""

from typing import TYPE_CHECKING, Any, ClassVar

from django import forms
from django.conf import settings
from django.contrib.auth import password_validation
from django.core.exceptions import ValidationError

from . import modes, services
from .models import OidcIdentity, User

if TYPE_CHECKING:
    UserModelForm = forms.ModelForm[User]
else:
    UserModelForm = forms.ModelForm

LABELS = {"is_superuser": "Administrator", "is_active": "Active"}
HELP = {
    "is_superuser": "Runs the installation. Gives no access to other people’s garages.",
    "is_active": "Turning an account off signs it out everywhere and keeps its garage.",
}


class ConfirmForm(forms.Form):
    password = forms.CharField(
        max_length=1024,
        strip=False,
        widget=forms.PasswordInput(attrs={"autocomplete": "current-password", "autofocus": True}),
    )


class NewUserForm(UserModelForm):
    password = forms.CharField(
        label="Starting password",
        required=False,
        strip=False,
        max_length=1024,
        widget=forms.PasswordInput(attrs={"autocomplete": "new-password"}),
        help_text="At least 12 characters. You know it until this person changes it under "
        "Settings > Sessions and security, so ask them to do that first.",
    )
    password_again = forms.CharField(
        required=False,
        strip=False,
        max_length=1024,
        widget=forms.PasswordInput(attrs={"autocomplete": "new-password"}),
    )
    oidc_subject = forms.CharField(
        required=False,
        max_length=255,
        help_text="The user ID at the identity provider. It opens this account from now on.",
    )

    class Meta:
        model = User
        fields = ("username", "display_name", "email", "is_superuser")
        labels = LABELS
        help_texts = HELP

    def __init__(self, *args: Any, **kwargs: Any) -> None:
        super().__init__(*args, **kwargs)
        self.fields["oidc_subject"].label = f"User ID at {settings.OIDC_PROVIDER_NAME}"
        for name in self.unavailable():
            del self.fields[name]

    @staticmethod
    def unavailable() -> tuple[str, ...]:
        """The fields for a way in that this installation does not have."""
        if not modes.allows_passwords():
            return ("password", "password_again")
        return () if modes.allows_oidc() else ("oidc_subject",)

    def clean_username(self) -> str:
        name: str = User.normalize_username(self.cleaned_data["username"])
        if User.objects.filter(username__iexact=name).exists():
            raise ValidationError("Another account has this username.")
        return name

    def clean_oidc_subject(self) -> str:
        subject: str = self.cleaned_data["oidc_subject"]
        known = OidcIdentity.objects.filter(issuer=settings.OIDC_ISSUER, subject=subject)
        if subject and known.exists():
            raise ValidationError("That identity already opens another account.")
        return subject

    def clean(self) -> dict[str, Any]:
        data = super().clean() or self.cleaned_data
        password = data.get("password", "")
        if password != data.get("password_again", ""):
            self.add_error("password_again", "The passwords differ.")
        elif password:
            names = ("username", "display_name", "email")
            person = User(**{name: data.get(name) or "" for name in names})
            try:
                password_validation.validate_password(password, person)
            except ValidationError as error:
                self.add_error("password", error)
        elif not data.get("oidc_subject") and "oidc_subject" not in self.errors:
            field = "password" if "password" in self.fields else "oidc_subject"
            self.add_error(field, "The account needs a way to sign in.")
        return data


class UserForm(UserModelForm):
    class Meta:
        model = User
        fields: ClassVar = ["display_name", "email", "is_active", "is_superuser"]
        labels = LABELS
        help_texts = HELP

    def clean(self) -> dict[str, Any]:
        data = super().clean() or self.cleaned_data
        # A field missing here is one this administrator may not change.
        stays = data.get("is_active", True) and data.get("is_superuser", True)
        if not stays and services.is_last_administrator(self.instance):
            raise ValidationError(
                "This is the last permanent administrator, so the account has to stay one."
            )
        return data
