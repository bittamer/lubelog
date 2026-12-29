from typing import Any


def drop_direction_flags(result: dict[str, Any], **kwargs: Any) -> dict[str, Any]:
    """Remove readOnly and writeOnly.

    Requests and responses already have separate components, so the flags add nothing. They make
    the Dart generator split every model a second time.
    """
    for component in result.get("components", {}).get("schemas", {}).values():
        for field in component.get("properties", {}).values():
            field.pop("readOnly", None)
            field.pop("writeOnly", None)
    return result
