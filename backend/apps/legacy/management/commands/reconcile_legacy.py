import json
from argparse import ArgumentParser
from pathlib import Path
from typing import Any

from django.core.management.base import CommandError

from apps.legacy import archive, reconcile, verdict
from apps.legacy.command import LegacyCommand
from apps.legacy.importing import Unresolved
from apps.legacy.media import Media
from apps.legacy.preview import Choices
from apps.legacy.report import printable
from apps.legacy.sources import Source


class Command(LegacyCommand):
    help = (
        "Compare an import from LubeLogger with its source, and put everything the source holds "
        "into an archive without passwords, tokens and keys. Takes the options of the import. "
        "Changes neither installation. Fails while anything is lost, unexplained or not in the "
        "archive, so that you know when to switch."
    )

    def add_arguments(self, parser: ArgumentParser) -> None:
        super().add_arguments(parser)
        parser.add_argument(
            "--archive",
            type=Path,
            required=True,
            metavar="FILE",
            help="Where to write the archive, such as /backups/lubelogger.zip. One that is there "
            "already is compared with the source and left as it is.",
        )
        parser.add_argument(
            "--accept-lost-files",
            type=int,
            default=0,
            metavar="NUMBER",
            help="How many files may be missing for good. The report lists them.",
        )
        parser.add_argument(
            "--without-table",
            nargs="+",
            action="extend",
            default=[],
            metavar="NAME",
            help="Unknown tables that the archive may lack.",
        )

    def work(self, source: Source, media: Media, choices: Choices, options: Any) -> None:
        try:
            result = reconcile.run(source, media, choices)
        except Unresolved as error:
            for problem in error.preview.problems:
                self.stderr.write(printable(problem.message))
            raise self.refuse(error.preview) from error
        path: Path = options["archive"]
        found = verdict.Verdict(
            result,
            path,
            existed=path.exists(),
            accepted_files=options["accept_lost_files"],
            accepted_tables=frozenset(options["without_table"]),
        )
        try:
            wanted = archive.describe(source, media, choices)
            found.omissions = wanted.omissions
            if found.existed:
                contents = archive.read(path)
                if differences := archive.compare(contents, wanted):
                    raise archive.ArchiveError(
                        f"{path} is of another source or moment. Choose a new name. "
                        + " ".join(differences[:3])
                    )
            else:
                contents = archive.write(path, wanted)
            found.archive = contents
        except archive.ArchiveError as error:
            found.archive_error = str(error)
        if options["json"]:
            text = json.dumps(verdict.as_json(found), indent=2, ensure_ascii=False)
            self.stdout.write(text)
        else:
            self.stdout.write(verdict.as_text(found))
        if not found.ready:
            count = len(found.problems)
            things = "1 thing is" if count == 1 else f"{count} things are"
            raise CommandError(f"Do not switch yet. {things} left to settle.")
        if not options["json"]:
            self.stdout.write(
                self.style.SUCCESS("Everything is here or in the archive. You can switch.")
            )
