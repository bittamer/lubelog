import json
from typing import Any

from apps.legacy import report
from apps.legacy.command import LegacyCommand
from apps.legacy.media import Media
from apps.legacy.preview import Choices, build
from apps.legacy.sources import Source


class Command(LegacyCommand):
    help = (
        "Show what an import from LubeLogger would do: whose garage each vehicle goes to, how many "
        "records of each kind, which fields have no counterpart and which files are missing. "
        "Imports nothing and changes neither installation. Fails while something is undecided."
    )

    def work(self, source: Source, media: Media, choices: Choices, options: Any) -> None:
        preview = build(source, media, choices)
        if options["json"]:
            text = json.dumps(report.as_json(preview), indent=2, ensure_ascii=False)
            self.stdout.write(text)
        else:
            self.stdout.write(report.as_text(preview))
        if not preview.ready:
            raise self.refuse(preview)
        if not options["json"]:
            self.stdout.write(self.style.SUCCESS("Nothing is left to decide."))
