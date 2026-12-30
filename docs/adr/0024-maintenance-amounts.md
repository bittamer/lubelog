# Keep a visit total independent of its work items

One visit makes one record. It can include a reading and several ordered work items. Only the record's total contributes to spending. A blank total stays unknown even if every item has a price. An explicit zero means the work was free. Owners can therefore enter part of a receipt, or record a discounted final price, without reconciling the lines.

An item amount needs a currency even when the total is unknown. Such a visit keeps the garage currency on the record and locks it in the same transaction under [ADR 12](0012-garage-currency.md). A visit without any amounts leaves the currency empty. A device sends the currency it showed at entry so a later settings change cannot silently reprice offline work.

Drift keeps the typed visit detail as JSON alongside the common fields and optional reading. This keeps local saves atomic with their files and avoids another queue for work items. On the server the detail and items have their own tables under [ADR 10](0010-shared-record-with-typed-details.md).

In [Maintenance Stats](../analytics.md#maintenance), selecting a task filters visits. It cannot allocate invoice amounts to individual tasks because itemization is optional. A visit that matches through several items or tags still contributes once. Totals for different task selections can overlap.
