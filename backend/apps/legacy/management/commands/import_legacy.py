import json
from typing import Any

from django.core.management.base import CommandError

from apps.legacy import importing, report
from apps.legacy.command import LegacyCommand
from apps.legacy.media import Media
from apps.legacy.preview import Choices
from apps.legacy.sources import Source


class Command(LegacyCommand):
    help = (
        "Add the vehicles of a LubeLogger installation to their owners' garages, with their "
        "records, reminders, files and photos. All of it or nothing. Takes the choices of "
        "preview_legacy and refuses while something is undecided. Never changes the source. "
        "Repeating it adds only what is missing."
    )

    def work(self, source: Source, media: Media, choices: Choices, options: Any) -> None:
        try:
            result = importing.run(source, media, choices)
        except importing.Unresolved as error:
            for problem in error.preview.problems:
                self.stderr.write(report.printable(problem.message))
            raise self.refuse(error.preview) from error
        except importing.ImportFailed as error:
            raise CommandError(f"{error} Nothing was imported.") from error
        if options["json"]:
            text = json.dumps(report.import_as_json(result), indent=2, ensure_ascii=False)
            self.stdout.write(text)
            return
        self.stdout.write(report.import_as_text(result))
        plans = result.preview.vehicles
        done = {
            "vehicles": len(result.added),
            "records": sum(len(plan.pending) for plan in plans),
            "reminders": sum(len(plan.new_works) for plan in plans),
            "files": sum(len(plan.files) for plan in plans),
            "photos": sum(plan.photo is not None for plan in plans),
        }
        summary = ", ".join(f"{name} {count}" for name, count in done.items())
        self.stdout.write(self.style.SUCCESS(f"Imported: {summary}."))
