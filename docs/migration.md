# One-way migration

Provide a Django management command for a read-only LiteDB or PostgreSQL source plus the original media directory. Dry-run first, validate, import, then reconcile. Report each conversion, omission and unsupported field. Never modify the source.

| Source | Destination |
| --- | --- |
| Vehicles and archived history | Explicitly selected garages, preserving ownership periods |
| Gas | Fuel entries |
| Service, repair and upgrade | Maintenance with corresponding category |
| Taxes | Standalone expenses |
| Readings, notes and attachments | Corresponding records and original files |
| Reminders | One-offs and recurring schedules |
| Planner, unless finished | Planned work |
| Inventory, equipment and unsupported custom data | [Portable legacy archive](#the-archive) |

Map legacy users explicitly to existing identities and preserve authorship where possible. Require resolution of ambiguous ownership before import. Exclude passwords, tokens and administrator grants.

Develop and test against the [synthetic legacy sources](../fixtures/legacy/README.md), which hold the same records as LiteDB and PostgreSQL.

## Preview

`preview_legacy` shows what an import would do and changes neither installation. [ADR 40](adr/0040-read-legacy-sources-directly.md) explains how it reads the sources, and `backend/apps/legacy/rules.py` holds the mapping. See [local setup](local-setup.md#preview-a-move-from-lubelogger) for the commands.

It reports:

- each vehicle with its owner, garage, period, spending and the number of records by destination
- the number of records in every legacy category, whether or not they have a destination
- fields that hold something and have no counterpart, with their records and whether the archive keeps them
- files that are missing, too large, unreadable or neither a PDF nor a JPEG, PNG or WebP photo, and how many files no record names
- each reminder and plan with its date, distance and how it repeats, to compare with LubeLogger
- values the source leaves uncertain, such as a cost or reading of 0, a note without a date or a purchase date in the format of the old server
- how many passwords, tokens, API keys and grants stay behind, never what they are

| Who can open the vehicle in LubeLogger | Its owner here |
| --- | --- |
| One person | The account named for that person with `--user` |
| Several people | The account chosen with `--vehicle`, unless `--user` names the same account for all of them |
| Nobody, as without sign-in or for the root user | The account chosen with `--vehicle` |

If a direct grant names a missing user or several source users share a username, omit the ambiguous `--user` mapping and choose the owner with `--vehicle`. The author stays unknown. A household grant counts as access but makes nobody an owner. The report names everybody who would lose access, because garages are personal in 1.0. The command fails while something is undecided, and the import refuses then too.

The source names no currency, no units and no vehicle class. It can hold purchase and sale days in the format of the old server, and readings that no longer say what the meter showed. These need a decision as well:

| Open in the source | Decided with |
| --- | --- |
| Whether each vehicle is a car or a motorcycle | `--class` |
| A purchase or sale day that is not written as year, month and day, or a sale before the purchase | `--purchased` and `--sold`, with a day or `unknown` |
| The currency of prices and costs | `--currency`, which has to be the one of each garage that receives an amount |
| The unit of readings, and of fuel | `--distance-unit` with `km` or `mi`, and `--fuel-unit` with `litre` or `gallon` for US gallons |
| Since when LubeLogger adjusted the readings of a vehicle | `--meter-replaced`, with the first day of the new odometer or `unknown` |

A finished plan goes to the archive, because LubeLogger made a visit of it when it was finished. The report lists them, in case somebody deleted that visit there. How a tax repeats goes there as well, while the payment itself becomes an expense.

## Import

`import_legacy` takes the same options and adds each vehicle to the personal garage of its owner, with its records, reminders, files and photo, or changes nothing at all. [ADR 44](adr/0044-import-vehicles-once.md) explains the rules for vehicles, [ADR 46](adr/0046-import-records-with-their-files.md) those for records and [ADR 48](adr/0048-import-reminders-as-open-work.md) those for reminders.

### Vehicles

| In LubeLogger | Here |
| --- | --- |
| Make, model, year, plate | The same. Make and model also form the name. Text that is too long ends in “…”. |
| Purchase and sale day | The same day |
| Purchase and sale price | The same amount in the garage's currency. 0 becomes unknown. |
| Any sale date | An archived vehicle. All others are active. |
| Electric | Battery electric. Everything else becomes combustion, and an owner corrects a hybrid in the app. |
| The one account that everybody with direct access is mapped to | The author, kept for the records. Unknown if several accounts shared the vehicle. |

| Photo | The same photo without its metadata, if it is a JPEG, PNG or WebP |

### Records

| In LubeLogger | Here |
| --- | --- |
| Gas | A fill-up, or a charging session for an electric vehicle. Volume and total are kept, and the unit price follows from them. |
| Service, repair, upgrade | One visit of that category with its total. Prices listed in its notes become work items if they add up to that total. |
| Tax | An expense for registration and tax, labelled with its description. “Insurance” and the like get their own category. |
| Odometer | A reading |
| Note | A note with title and text, dated at the import because the source keeps no date |
| Attachments | The original PDF, or the photo without its metadata |
| Any day | Noon in the zone of `--time-zone`, in the order of the readings |
| A cost, reading or quantity of 0 | Unknown. An expense keeps the 0. |
| Battery levels of 20 to 80 percent | Unknown, because the form filled them in |
| Where a session was charged | Home, workplace or public if a tag says so, otherwise other |
| Stock used in a visit | Archive only. Its cost is already in the total. |

These records go to the archive alone: those without a date, refunds and other amounts below zero among taxes, readings in engine hours, and what is higher than the app can store.

### Reminders and plans

Owners who have enabled ntfy can receive one message for each imported reminder that is already due. Review overdue work in the preview before importing.

| In LubeLogger | Here |
| --- | --- |
| Reminder by date, odometer or whichever comes first | A reminder due then. Nothing is marked as done, however old it is. |
| Recurring | A schedule with the same interval. Twelve months become a year. |
| Fixed intervals | Fixed recurrence. Otherwise the next one counts from when the work is done. |
| An interval that is missing, unknown or too large | Something to do once, with its date and distance |
| A due reading of 0 | Unknown. Repeating work gets a distance once it is logged with a reading. |
| A due reading, if `--meter-replaced` names a day | What the new odometer will show, or the reading of the old one if it was due before |
| A due reading in engine hours | Archive only. A date is kept. |
| No date or distance that can be kept | Planned work |
| Custom thresholds | A warning from the first level on |
| Unfinished plan | Planned work with its notes. Estimated cost, priority, stage, type and files go to the archive. |
| Finished plan | Archive only. The visit that LubeLogger made of it is among the records. |
| Reminder of a sold vehicle | Kept with the archived vehicle, where it warns nobody |

None of this adds a visit, a completion or an expense.

### What the report says

The report lists every value that changed. It never repeats an amount or the title of a reminder. Before the import counts as done, it reads each vehicle, record, reminder and file back and compares them with the plan. For each vehicle it then shows how many records and reminders of each kind the source has, how many were added, were here already or were removed here since, and the distance its readings add up to. Missing and unusable files are listed with their records.

Repeating an import with the same choices adds only what is missing, also from the other database format. It never touches a vehicle, record, reminder or file that is already here, and brings back nothing that its owner removed. If an earlier version imported records alone, run it again with the units and `--meter-replaced` you chose then, and the reminders follow. It refuses others. If a missing receipt turns up, put it in place and run the import again. What was changed or moved in LubeLogger after the first import is not followed, so stop logging there before you import, and [compare both](#reconcile) before you switch. Name a second legacy installation with `--installation`, because both count their vehicles from 1.

## Reconcile

`reconcile_legacy` answers whether you can switch. It takes the options of the import and `--archive`, compares everything here with the source, and writes the [archive](#the-archive). It changes neither installation. [ADR 50](adr/0050-reconcile-and-keep-a-legacy-archive.md) explains the rules, and [local setup](local-setup.md#compare-both-and-archive-lubelogger) has the commands.

Every record, reminder and file is compared with what the import should have stored. For each vehicle the report then shows LubeLogger's figures beside those of Odometrix:

| Figure | LubeLogger | Odometrix |
| --- | --- | --- |
| Spending | Every cost except stock | The recorded totals. A second line follows if Stats leaves out payments from before the purchase or after the sale. |
| Fuel, energy charged | The sum of all fill-ups or sessions | The same |
| Cumulative distance | The highest reading | [Vehicle distance](adr/0019-vehicle-distance.md), across replaced odometers |
| Distance while logged | The highest reading less the lowest | The trips between the first and the last reading that count |
| Odometer now | The highest reading | The latest reading |
| Fuel economy | From fill-up to fill-up, also across missing readings | [Between full tanks](adr/0035-fuel-intervals.md) with a reading |
| Efficiency | Distance by an estimate from the battery levels | Distance by the energy that was charged |

It also lists the period of ownership, the first and last day, where the records of each kind are, how many due dates, distances and intervals are the same, and what became of each file.

A figure that differs needs a reason that names its records. The report keeps these apart:

| Section | What it lists |
| --- | --- |
| Different on purpose | Other rules and conversions |
| Missing in LubeLogger already | What nobody ever entered, such as a reading of 0 |
| Only in the archive | Records and fields without a counterpart |
| Changed here since the import | What an owner corrected, completed or deleted |
| Settle first | Whatever is lost, unexplained or not in the archive |

While anything is left to settle, the command fails and says “Do not switch yet”. These need an action:

| It says | What to do |
| --- | --- |
| A vehicle, record or file is not here | Run `import_legacy` again |
| Records are not what the import stored | Check that every option is the one the import had. Otherwise restore a backup, or correct them in the app. |
| A file here is gone or damaged | Restore it from a backup. Its original is in the archive. |
| Files are not in the archive | Put back what you can find and import again. Then accept the rest with `--accept-lost-files` and their number. |
| An unknown table | Look at it in the database, then accept it with `--without-table` |
| The archive is of another source or moment | Choose a new name |

### The archive

The archive is a ZIP file that opens without Odometrix and LubeLogger. It holds the whole installation without its secrets, and not only what has no counterpart here:

| In it | Contents |
| --- | --- |
| `README.txt` | What this is, for whoever finds it in ten years |
| `records/` | One JSON file for each table with every field, such as `supplyrecords.json`, `equipmentrecords.json`, `inspectionrecords.json` and `extrafields.json` |
| `files/` | Everything in `images/` and `documents/` as it was uploaded, including photos with their metadata and files that no record names |
| `manifest.json` | Size and SHA-256 of each part, which file belongs to which record, units and currency, the meaning of the codes, who could open each vehicle and what was left out |

In `records/`, days are written as `2022-08-17`, with a time only if there was one. An empty text is `null`. A number that JSON readers would round is written as text.

The archive excludes account passwords, tokens, API keys, email addresses, administrator and household grants and preferences. Copies of the database among the files, fields that sound like secrets, and the name, password and query of web addresses stay out too. The report lists each. Notes and uploaded documents can still contain private information, including credentials an owner wrote there. Keep the archive private.

The archive gets its name only after it was read back and compared with the source. If you run the command again with the same file, it is compared again and left as it is. `read_legacy_archive` checks every byte, prints the records of a table or unpacks everything.
