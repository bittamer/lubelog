# Let a record name the occurrences it completes, and derive the rest

An owner finishes work by logging it. A visit or a payment therefore carries `completes`: the reminders it completes and the owner's calendar day. The server saves the record, closes each occurrence and adds the schedule's next one in one transaction under the vehicle's lock. One visit can complete several reminders, because one service covers several tasks. A payment is a reminder too, with a category, a label and a usual amount for the expense form. That amount is a suggestion. It never counts as spending and locks no currency.

`Completion` in `apps/care` links a record to an occurrence with what came of it. **completed** closed it. **already_done** changed nothing, because another record or Mark done had. **gone** means the reminder had been deleted. The last two leave the record valid, since whatever a device confirmed offline did happen. The database allows one completion per occurrence.

The next occurrence gets a UUID derived from the one before: version 5 with that ID as the namespace and `next` as the name. A device knows it without asking. It can complete the next one as well while it is offline, and two submissions can never make two.

A device stores no change to its reminders. Its list is what the server last said, and [the records on the device](0008-local-first-record-creation.md) that name a reminder decide what is left, in the order in which they go out. Undo, an offline correction and a restart then need no code of their own, and a retry moves nothing. `apps/care/completion.py` and `lib/features/care/domain/completion.dart` agree with the same [examples](../../fixtures/calculations/completion_next.json).

## Corrections

The occurrence that was completed keeps its date and distance. The next one can thus be worked out again from the corrected record, which is how a reading that was missing arrives later. The date and the distance each move only if they still are what the record had made of them. Anything the owner has chosen since stays, and nothing changes once the next one is done as well. No correction completes anything twice.

Removing a record takes its completion back: the next occurrence goes and the earlier one opens again under its old ID. If the owner has changed the next one since, or ended the schedule, both stay as they are. When another record names the same occurrence, that one takes over instead. This happens when an owner removes one of two duplicates.

In a correction `null` takes the completion back and leaving `completes` out keeps it, so an app from before this decision cannot break a link it does not know.

## What needs a yes

Saving is the confirmation when the entry is from today. A form chooses a reminder by itself only if exactly one fits, the entry is from today and it was not started with Repeat. It leaves a fixed schedule alone while the period paid last still runs, because every further payment would skip one. An entry from an earlier day has to be ticked and then confirmed with the new date and distance in view. So has a correction that moves a schedule.
