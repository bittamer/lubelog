# Import legacy vehicles once, and only after every decision

`import_legacy` adds the vehicles of a LubeLogger installation to their owners' personal garages. It takes the same choices as [the preview](0040-read-legacy-sources-directly.md) and works from the same plan, so a preview with nothing left to decide is one the import accepts.

## What has to be decided

LubeLogger does not tell cars from motorcycles, names no currency and keeps purchase and sale days as text in the format of its server. A guess would look like something the owner entered. The operator therefore names the class of each vehicle, the currency of the prices and any day that is not written as year, month and day. `08/09/2022` is two days, so no format is tried. A day nobody remembers can be `unknown`. The vehicle still counts as sold, because LubeLogger treats any text in that field as a sale.

Prices are not converted. The import refuses a garage with another currency instead of relabelling an amount. A price or year of 0 is how LubeLogger stores an empty field, so it becomes unknown. Every vehicle that is not marked as electric becomes combustion, because LubeLogger does not mark hybrids. The report names every such conversion.

## All or nothing

The plan is first made in a read-only transaction, where PostgreSQL itself refuses a write. It is made again in the transaction that writes, under a lock that lets one import run at a time and keeps the garages' currencies still. Each vehicle goes through the same service as one added in the app. What was stored is then read back and compared with the plan. Any difference or error takes everything back.

## Repeating it

The source has no identity of its own, and every installation counts its vehicles from 1. `ImportedVehicle` keeps the operator's name for the installation, `lubelogger` unless given, with the legacy number. PostgreSQL allows each pair once. A repeated import leaves vehicles it finds there alone, including whatever their owners changed since. It works across LiteDB and PostgreSQL, because the numbers are the same in both.

A fingerprint of make, model, year and plate shows when a number suddenly means another vehicle, which is what a second installation without a name of its own looks like. The import then stops. It also stops rather than move a vehicle to another garage. Two installations whose vehicles share a number and all four values cannot be told apart without `--installation`.

Deleting a vehicle deletes its row, so another import brings it back.

## Authors

LubeLogger notes nobody as the author of a vehicle or record. If everybody with direct access is mapped to one account, that account is kept as the author, even if the vehicle goes to somebody else. Otherwise the author stays unknown and the report says so. The API shows neither the author nor the origin.

## Consequences

Importing records and reminders can find their vehicle and author in `ImportedVehicle`. They have to add their own guard against repeats. Until then the report says how many records and files, including photos of vehicles, are still only in the source.
