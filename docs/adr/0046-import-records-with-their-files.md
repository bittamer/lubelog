# Import legacy records with their files, and let the source prove what it means

`import_legacy` brings fill-ups, charging sessions, visits, expenses, readings and notes with the vehicles that [ADR 44](0044-import-vehicles-once.md) covers, and with them their receipts and the photos of the vehicles. Whatever LubeLogger leaves open is decided by an operator or proven by the source itself. Otherwise it stays unknown and the report names it.

## What has to be decided

LubeLogger stores numbers without a unit. `--distance-unit` and `--fuel-unit` name them, and nothing is converted. The app keeps each reading and volume as it was entered. It has no imperial gallon, so neither has the import.

LubeLogger can add a number to each reading that its owner types, usually after an odometer was replaced. It then stores the vehicle's distance and forgets what the meter showed, and it notes nowhere since when. `--meter-replaced` names the first day with the new odometer. From then on the import takes the number out again and marks the first reading as a replacement, with the number as the old odometer's last reading. [Vehicle distance](0019-vehicle-distance.md) then arrives at what LubeLogger had, while History shows what the owner saw. A day that contradicts the readings is refused. With `unknown`, readings stay as they are stored. Multiplied readings always do, because LubeLogger rounded them.

Without that adjustment a replaced odometer looks like a drop. The import does not guess. The app marks the drop, or the operator names the day.

## Proven by the source

A list of prices in the notes of a visit becomes its work items only if the prices add up to the recorded total exactly. That also settles whether `1.240` means a thousand or one and a bit. Otherwise the notes alone keep the list. They stay complete either way. Only the total counts, as in [ADR 24](0024-maintenance-amounts.md). Stock that a visit used is already part of that total, so it is not added.

A tax becomes an expense under registration and tax with its description as the label. It gets another category only if the description is the name of that category, such as “Insurance”.

## Days, authors and unknown values

LubeLogger knows days. A record gets noon in the zone of `--time-zone`, plus a second for each one before it on that day. Readings decide that order. Notes have no date at all. They get the moment of the import instead of an invented day in the past.

`author` becomes optional for records and attachments, because a vehicle that several people could open does not tell who wrote what. The API returns null then. Nobody is named in their place, not even the new owner.

A cost, reading or quantity of 0 becomes unknown. An expense cannot do without an amount, so it keeps the 0. A record that has no place in History, such as one without a date, a refund or engine hours, counts as archive only.

## Once

A record's `client_id` is derived from the ID of the vehicle here, the legacy table and the number. The unique constraint that protects devices from saving twice therefore protects the import, without another table. A record or file that its owner removed left its ID behind and does not come back. If the whole vehicle was deleted, a new import creates a new ID for it and so for everything it holds. Nothing that is here is ever changed. A repeated import adds what is missing, such as the records of a vehicle that an earlier version imported alone, or a receipt that was found since. `ImportedVehicle` remembers the photo by its checksum, for the same reason.

## Files

Files are written and read back before the transaction starts, and rows name them inside it. Decoding photos takes the longest, and nobody has to wait for a lock meanwhile. After any failure, the files that no row names are deleted. If the server dies in between they stay, but no address serves them. PDFs are kept byte for byte and photos go through the same conversion as an upload. Two records that share a file each get a copy, because removing an attachment deletes its file.

Rows are written straight into the tables rather than through the services. Those refuse archived vehicles and records without an author, and rightly so for a device. PostgreSQL's constraints and the triggers of the [change feed](0021-garage-changes.md) apply all the same. Before the commit, each record, item and file is read back and compared with the plan. Any difference takes everything back.

## Consequences

A preview judges a photo by its header. One that breaks off later is only found during the import, which reports it and goes on without it.

If the first reading on the new odometer is not 0, the distance before it is missing, as it would be for an owner who enters the replacement by hand. The report says so.

Correcting a fill-up or visit in the app drops a meter change, because only a reading can carry one there. The import prefers a reading for it if several records of that day show the same number.

Choices are not stored. Whoever repeats an import has to give the same units and days again. [ADR 48](0048-import-reminders-as-open-work.md) checks them against the readings before it adds a distance.
