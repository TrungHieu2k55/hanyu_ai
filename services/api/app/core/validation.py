from unicodedata import category, normalize

from app.core.errors import ApiError, invalid_input


def uuid_str(value):
    return str(value) if value is not None else None


def clean_text(value: str | None) -> str | None:
    if value is None:
        return None
    value = normalize("NFC", value.strip())
    if not value or any(category(c) == "Cs" or c == "\0" for c in value):
        raise invalid_input()
    return value


def check_version(row: dict, expected: int) -> None:
    if row["version"] != expected:
        raise ApiError(409, "STALE_VERSION", "Dữ liệu đã thay đổi. Hãy tải lại.")
