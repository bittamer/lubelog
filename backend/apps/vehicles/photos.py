"""Turn an upload into a plain JPEG. Nothing else from the uploaded file is ever stored."""

import io
from typing import Any

from django.core.files.uploadedfile import UploadedFile
from PIL import Image, ImageCms, ImageOps
from rest_framework import status
from rest_framework.exceptions import APIException

from apps.operations import installation

MAX_PIXELS = 64_000_000  # Decoding costs memory by the pixel, however small the file is.
LONGEST_EDGE = 1600
FORMATS = ("JPEG", "PNG", "WEBP")


class PhotoTooLarge(APIException):
    status_code = status.HTTP_413_REQUEST_ENTITY_TOO_LARGE
    default_code = "photo_too_large"
    default_detail = "That photo is over the size limit or 64 megapixels."


class InvalidPhoto(APIException):
    status_code = status.HTTP_400_BAD_REQUEST
    default_code = "invalid_photo"
    default_detail = "Use a JPEG, PNG or WebP photo."


def clean_photo(upload: "UploadedFile[Any]") -> bytes:
    """Decode the pixels and encode them again, which drops location and other metadata."""
    if (upload.size or 0) > installation.max_upload_bytes():
        raise PhotoTooLarge
    try:
        with Image.open(upload, formats=FORMATS) as image:
            if image.width * image.height > MAX_PIXELS:
                raise PhotoTooLarge
            # Lets the JPEG decoder skip detail that the resize below would throw away.
            image.draft("RGB", (LONGEST_EDGE, LONGEST_EDGE))
            image.load()
            picture = _on_white(_standard_colors(ImageOps.exif_transpose(image)))
    except Image.DecompressionBombError as error:
        raise PhotoTooLarge from error
    except APIException:
        raise
    except Exception as error:  # Pillow raises many kinds for damaged files.
        raise InvalidPhoto from error
    picture.thumbnail((LONGEST_EDGE, LONGEST_EDGE))
    # A fresh image carries no metadata over from the original.
    plain = Image.new("RGB", picture.size)
    plain.paste(picture)
    out = io.BytesIO()
    plain.save(out, "JPEG", quality=85, optimize=True, progressive=True)
    return out.getvalue()


def _standard_colors(image: Image.Image) -> Image.Image:
    """Convert a phone's wide colors to sRGB, because the profile is dropped with the metadata."""
    profile = image.info.get("icc_profile")
    if profile and image.mode in {"RGB", "CMYK"}:
        try:
            converted = ImageCms.profileToProfile(
                image,
                ImageCms.ImageCmsProfile(io.BytesIO(profile)),
                ImageCms.createProfile("sRGB"),
                outputMode="RGB",
            )
        except (ImageCms.PyCMSError, OSError):
            return image  # A broken profile only costs color accuracy.
        return converted or image
    return image


def _on_white(image: Image.Image) -> Image.Image:
    if not image.has_transparency_data:
        return image.convert("RGB")
    layer = image.convert("RGBA")
    return Image.alpha_composite(Image.new("RGBA", layer.size, "white"), layer).convert("RGB")
