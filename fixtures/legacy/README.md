# Synthetic LubeLogger sources

Two invented installations of the legacy application, for testing the [one-way migration](../../docs/migration.md). No person, vehicle, plate or credential here is real.

| Source | Contents |
| --- | --- |
| `primary` | Avanza 1.5 G, XSR 155, Vario 160, an electric Wuling Air EV and an archived Ertiga, from 2019 to mid-2026. |
| `sparse` | A Honda Beat with two services a year. No fuel, costs or readings. |

Each source has the same records in both formats the legacy application supports:

- `data/cartracker.db`: the LiteDB database, beside its `images/` and `documents/`
- `postgres.sql`: a script that creates the PostgreSQL schema `app` in an empty database. Use it with the same `data/` directory.
- `facts.json`: record counts, costs and quantities per vehicle, file checksums, and record ids by scenario
- `lubelogger.json`: total cost, highest and lowest reading and average economy per vehicle, as the frozen application's own code calculates them

"Today" is 30 June 2026. Distances are in kilometers, fuel in liters, charging in kWh and money in rupiah. The legacy database names no unit or currency.

## Scenarios

`facts.json` lists the ids for each. These need the most care:

| Scenario | What the source holds |
| --- | --- |
| `odometer-replacement-adjusted` | The XSR has an adjustment, so stored readings keep rising and notes give the displayed value. |
| `odometer-replacement-unadjusted` | The Ertiga has none, so its readings fall to almost zero. |
| `missing-reading` | A mileage of 0. |
| `unknown-cost` | A cost of 0. The legacy application cannot tell unknown from free. |
| `itemized-invoice` | One total that already includes the oil taken from inventory. |
| `ambiguous-owner` | Two people can open the Avanza. |
| `locale-date` | A purchase date in the format of the server's locale. |
| `missing-file` | A receipt whose file is gone. |
| `credentials` | Password hashes, a token, an API key and an administrator flag. An import must leave them behind. |
| `unsupported` | Inventory, equipment and an inspection. |

`backend/tests/test_legacy_preview.py` holds what a [preview](../../docs/migration.md#preview) must say about them, `test_legacy_import.py` what becomes of the vehicles, `test_legacy_records.py` what becomes of their records and files, and `test_legacy_reminders.py` what becomes of their reminders and plans. `test_legacy_reconcile.py` compares both sides with `lubelogger.json`, and `test_legacy_archive.py` holds what the archive keeps.

The two formats differ in three ways. LiteDB stores empty strings as null, enums by name and dates in UTC. PostgreSQL keeps empty strings, enum numbers and dates without a zone.

## Change them

Edit `generate.py`, then run `tools/legacy-fixtures.sh`. It needs Docker, because only .NET can write LiteDB. It compiles the frozen application's own models, stores the records through them and reads them back. It also runs that application's calculations for `lubelogger.json`. `tools/legacy-fixtures.sh --check` changes nothing.

`tools/check-backend.sh` checks everything else without .NET, including that the LiteDB files and `lubelogger.json` were made from the current records.
