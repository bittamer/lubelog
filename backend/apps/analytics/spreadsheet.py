"""CSV that a spreadsheet in the owner's language opens as it is meant.

See docs/adr/0043-exports.md.
"""

import csv
import io
import re
from collections.abc import Iterable, Sequence
from datetime import date
from decimal import Decimal
from fractions import Fraction

from apps.notifications.models import MessageLanguage

type Cell = str | int | Decimal | Fraction | date | None

# What makes a spreadsheet calculate a cell instead of showing it, in ASCII and in full width,
# also behind blanks and control characters that a program may drop.
_FORMULA = re.compile("[\\s\\x00-\\x1f\\ufeff]*[=+\\-@\\uff1d\\uff0b\\uff0d\\uff20]|[\\t\\r\\n]")
RATE_PLACES = 6


def harmless(text: str) -> str:
    """Text in front of which a spreadsheet sees an apostrophe instead of a formula."""
    return f"'{text}" if _FORMULA.match(text) else text


def plain(value: Decimal) -> str:
    """Every digit that says something, without an exponent or zeros behind the last one."""
    text = format(value, "f")
    return text.rstrip("0").rstrip(".") if "." in text else text


def rounded(value: Fraction) -> Decimal:
    """Half away from zero, for a value that is never negative."""
    scale = 10**RATE_PLACES
    return Decimal((2 * value.numerator * scale + value.denominator) // (2 * value.denominator)) / (
        Decimal(scale)
    )


def write_csv(header: Sequence[str], rows: Iterable[Sequence[Cell]], language: str) -> bytes:
    """UTF-8 with a byte order mark, so that Excel does not guess the encoding.

    Indonesian spreadsheets write a decimal comma and therefore separate cells with semicolons.
    """
    indonesian = language == MessageLanguage.INDONESIAN

    def written(cell: Cell) -> str:
        if cell is None:
            return ""
        if isinstance(cell, str):
            return harmless(cell)
        if isinstance(cell, date):
            return cell.isoformat()
        number = plain(rounded(cell) if isinstance(cell, Fraction) else Decimal(cell))
        return number.replace(".", ",") if indonesian else number

    out = io.StringIO()
    writer = csv.writer(out, delimiter=";" if indonesian else ",", quoting=csv.QUOTE_ALL)
    writer.writerow(header)
    writer.writerows([written(cell) for cell in row] for row in rows)
    return out.getvalue().encode("utf-8-sig")
