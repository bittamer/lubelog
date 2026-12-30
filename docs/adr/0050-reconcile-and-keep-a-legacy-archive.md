# Account for every difference before a switch, and keep a complete legacy archive

`reconcile_legacy` compares what [the imports](0046-import-records-with-their-files.md) brought here with the LubeLogger installation it came from, and writes the legacy archive. It takes the options of the import and changes neither side. It fails while anything is lost, unexplained or not in the archive, so its exit status answers whether somebody can switch.

## Both programs' rules

LubeLogger's figures are calculated by LubeLogger's rules in `apps/legacy/figures.py`, and ours by the code behind Stats. To know that the first are right, `tools/legacy-fixtures.sh` compiles the frozen application's own `VehicleLogic` and `GasHelper`, runs them over the synthetic sources and stores what they say in `lubelogger.json`. The tests hold our version to that.

Equal totals alone prove little, because two mistakes can cancel out. Each record, reminder and file is therefore compared with what the import should have stored. Only then are totals put side by side.

## A difference needs a reason

Every reason names its records, and has one of these kinds:

| Kind | Meaning |
| --- | --- |
| Rule | Odometrix counts or stores it another way on purpose, such as distance across a replaced odometer |
| Missing | LubeLogger does not have it either, such as the reading of a full tank |
| Archived | Only the archive has it, such as a refund |
| Owner | Somebody corrected or deleted it here since. The record's version shows that. |
| Lost | Nothing explains it |

Sums of money and fuel are followed record by record, so nothing can be left over. For fuel economy, each fill-up that counts in one average and not in the other needs a rule that says why. Those rules are checked against the intervals Stats really used. If they disagree, the difference is lost and not explained away.

A vehicle keeps no version. If a detail such as its name or powertrain is another one now, the report shows both values and asks whether somebody meant that. A record that vanished without a trace is lost, and another import mends it.

## The archive holds everything

An archive of only what has no counterpart here would depend on this installation: a receipt that its owner deletes next year would be gone from both. It would also lack what conversions change, such as `08/09/2022` as somebody typed it. The archive therefore holds every document of every table with all fields, and every file in `images/` and `documents/` byte for byte, including the originals of photos that are stored here without metadata.

It is a ZIP file with JSON, because its readers may have neither program in ten years. The manifest lists each part with its size and SHA-256, which file belongs to which record, the units and currency that the operator named, and what LubeLogger's codes mean. LiteDB and PostgreSQL give the same archive.

It is read back in full and compared with the source before it gets its name. If the file is there already, it is compared and never replaced. `read_legacy_archive` checks one, prints records and unpacks it without a database. It checks everything before it unpacks anything, and refuses a name that leads out of the directory.

## What stays out

Passwords, tokens, API keys, email addresses, administrator and household grants and preferences are not even read, as [ADR 40](0040-read-legacy-sources-directly.md) says. These are cut as well, and the report says where:

- a field or custom field whose name sounds like a secret
- the name, password, query and fragment of a web address, because they can open what it leads to
- a file that is or contains a copy of the database or its settings, such as a backup that LubeLogger made
- files outside of the two folders, unless a record names a PDF or photo there

What owners wrote in notes is kept as it is, so the archive is private all the same.

## Nothing is accepted silently

A file that a record names and nobody has cannot stop a switch forever. The operator has to say how many of those they accept with `--accept-lost-files`, which also catches a wrong media directory. A table from an unknown version is not read, because it could hold secrets, and has to be named with `--without-table`.

## Consequences

Choices are still not stored, so the comparison needs those of the import again. Another unit of distance or meter day is recognized from the readings. Another fuel unit shows up as a difference in every fill-up.

A vehicle that its owner deleted here looks like one that was never imported. The comparison then fails, and its report is all there is to decide with.

Reading planner and inspection templates had to become tolerant of days as text. One saved template made the preview and the import refuse the whole source before.
