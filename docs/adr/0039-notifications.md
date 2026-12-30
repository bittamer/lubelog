# Remember what was told, and derive what is still to send

A person hears once about each occurrence that becomes due soon, due or overdue. The worker looks at every open reminder of the people who turned messages on, every five minutes, with the same [`due_of`](0037-maintenance-schedules.md) rule the app uses. It compares the status with `ReminderAlert`, which holds what this person has been told about this occurrence, and sends a message only if the work has become more urgent since.

Nothing waits in a queue. Work that was completed, snoozed, paused, moved, archived or deleted before a retry is not sent, because the next round no longer finds a reason to. No other module has to cancel anything. After an outage people hear where work stands now, not every step on the way.

## Once

What is told is saved before the message leaves, under the locks that completing, snoozing, archiving and changing preferences take. It is taken back only if the message certainly did not arrive: nobody answered at the address, or ntfy refused. If the connection breaks after sending, a proxy returns 502 or 504, or the worker dies, the message counts as told. ntfy has no way to recognize a repeated request, so a choice is needed between a rare loss and a rare repeat. A loss is the smaller harm, because Care still shows the work and the next status sends its own message.

`ReminderAlert` names the occurrence by its ID and not by a foreign key. Undo opens an occurrence again [under the same ID](0038-completion-by-record.md), and the next one keeps its ID when the work is logged again. Neither is announced twice. A new date or distance starts again, as it also ends a snooze. So does work that moved out of reach because a reading was corrected. Otherwise a typing error of one digit would use up the message for the real date.

A snooze or pause holds messages back. When it ends, only a status that is new since the last message is sent. Care and Home show the rest.

## Topics

An administrator chooses the ntfy server, and each person turns messages on for themselves. Whoever knows an ntfy topic can read it, so the server makes one with 80 random bits, shows it only to its owner and keeps it out of the browser's storage. The owner can replace it. Topics begin with `odometrix_`, so that an ntfy server can limit the access token to them.

A message holds the title, the vehicle's name, the status and the date or distance, in the owner's language. It never holds notes or amounts. The log names the account and the kind of failure, never a topic or a title.

## The odometer prompt

It is off by default. Its days count from the day it was chosen. On each of them the worker asks once about the vehicles whose odometer has not been noted for the whole interval, in one message, and leaves out days nobody looked. Care works out the same from its own records and the same [examples](../../fixtures/calculations/odometer_prompt.json).

The count on Care needs none of this. The device derives it from the reminders it has, so it follows offline work at once.

## Consequences

Preferences belong to a person, not to a garage or a device. A change sends only what changed, so two devices don't undo each other. Restoring an older backup also restores what had been told, and a message can then repeat.

The worker has [no route to the internet](../deployment.md#routing-and-services) by default. Installations that use ntfy add one with `deploy/ntfy.yaml`.
