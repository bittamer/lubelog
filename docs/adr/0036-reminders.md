# Keep a reminder apart from records, and let only the server change it

A reminder says what is still to do. A record says what happened. Finishing a one-off therefore sets its completion time and creates nothing in History, so spending cannot change by accident. Work worth recording is logged as its own record. Without a date or a distance a reminder is planned work, and adding either one schedules it. No second type or conversion is needed.

One row in `apps/care` is one occasion. A recurring schedule can later own several of them and add the next one, and a record can point at the one it completed. Both are additions for [#37](https://github.com/bittamer/lubelog/issues/37) and [#38](https://github.com/bittamer/lubelog/issues/38).

An owner enters the number the odometer should show. After a replacement that number means nothing on the new odometer. The reminder therefore notes when the number was chosen. The distance left is measured in [vehicle distance](0019-vehicle-distance.md) from the reading the vehicle had then. Renaming a reminder keeps that moment, and choosing another number renews it. Status is computed and never stored. Today it is needed only on the device. The server must agree with the same [examples](../../fixtures/calculations/reminder_due.json) before it sends alerts.

A snooze is one date beside the thresholds, never a change to them. Moving a threshold ends it, because otherwise the new target could pass in silence.

Changes need the server, as [offline use](../offline.md#device-access) already says for schedules. Each names the version its owner saw, and a newer one is shown instead of overwritten. Devices keep the open list as one replaceable copy under [ADR 18](0018-offline-garage-copies.md), without a table or an upload queue. The [change feed](0021-garage-changes.md) only says that reminders changed, and the device fetches the list, which is short. Archiving a vehicle hides its reminders the same way and restoring it returns them unchanged. A device also leaves out archived vehicles by itself, because its copy may be older.
