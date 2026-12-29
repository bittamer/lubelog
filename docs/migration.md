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

Compare per-vehicle record counts by category, costs, fuel volume and spending, latest readings, reminder dates and thresholds, archived history and file counts and integrity. Reconcile vehicle counts across the import. Separate intentional calculation changes from missing data. Flag unresolved discrepancies before declaring success.
