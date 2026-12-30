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
| Planner | Planned work |
| Inventory, equipment and unsupported custom data | Portable legacy archive |

Map legacy users explicitly to existing identities and preserve authorship where possible. Require resolution of ambiguous ownership before import. Exclude passwords, tokens and administrator grants.

Develop and test against the [synthetic legacy sources](../fixtures/legacy/README.md), which hold the same records as LiteDB and PostgreSQL.

## Preview

`preview_legacy` shows what an import would do and changes neither installation. It only previews. Importing [vehicles](https://github.com/bittamer/lubelog/issues/42), [records](https://github.com/bittamer/lubelog/issues/43) and [reminders](https://github.com/bittamer/lubelog/issues/44) follows. [ADR 40](adr/0040-read-legacy-sources-directly.md) explains how it reads the sources, and `backend/apps/legacy/rules.py` holds the mapping. See [local setup](local-setup.md#preview-a-move-from-lubelogger) for the commands.

It reports:

- each vehicle with its owner, garage, period, spending and the number of records by destination
- the number of records in every legacy category, whether or not they have a destination
- fields that hold something and have no counterpart, with their records and whether the archive keeps them
- files that are missing, too large, unreadable or neither a PDF nor a JPEG, PNG or WebP photo, and how many files no record names
- values the source leaves uncertain, such as a cost or reading of 0, a note without a date or a purchase date in the format of the old server
- how many passwords, tokens, API keys and grants stay behind, never what they are

| Who can open the vehicle in LubeLogger | Its owner here |
| --- | --- |
| One person | The account named for that person with `--user` |
| Several people | The account chosen with `--vehicle`, unless `--user` names the same account for all of them |
| Nobody, as without sign-in or for the root user | The account chosen with `--vehicle` |

A household grant counts as access but makes nobody an owner. The report names everybody who would lose access, because garages are personal in 1.0. The command fails while a vehicle has no owner, and an import has to refuse then too.

The source names no currency, no units and no vehicle class. The preview says so and leaves these choices to the import. A finished plan goes to the archive, so that no completion is invented. How a tax repeats goes there as well, while the payment itself becomes an expense.

## Reconcile

Compare per-vehicle record counts by category, costs, fuel volume and spending, latest readings, reminder dates and thresholds, archived history and file counts and integrity. Reconcile vehicle counts across the import. Separate intentional calculation changes from missing data. Flag unresolved discrepancies before declaring success.
