# Recording vehicle activity

Use the [mobile capture flow](mobile-experience.md). Show the target vehicle and default the timestamp to now. Preserve incomplete drafts. Distinguish missing data from an explicit zero and suggestions from confirmed inputs.

## Fuel and charging

Review the [fuel form](design/fuel.html) in both Signal themes. The ten-second target runs from Add to confirmation of the local save. In History, tap a grade to show purchases of that grade. Tap it again to clear the filter.

`POST /api/v1/garages/{garage}/records/fuel/` takes the same client ID, vehicle ID, timestamp and optional notes as a reading. Put `total_amount` and `currency` on the record, with currency required for a total including a calculated one. Send `reading` with `entered_value` and `entered_unit` only when known. The nested `fuel` holds `unit` (litre or gallon), optional volume, unit price, grade, station, fill level and missed flag. See [fuel amounts](adr/0022-fuel-amounts.md) for precision and the calculation marker. The first total locks the garage currency, including an explicit zero.

- Accept a fill-up with volume or total cost. Keep odometer visible and optional. Any two of volume, unit price and total calculate the third. Label calculated fields. Suggest the previous price for that fuel type without confirming it automatically.
- Offer Full, Partial and Unknown. Default to Unknown even on Repeat. Remember the last fuel type. Allow missed fills, receipts and notes. Suggest recent fuel types and stations, accept free text and support filtering by fuel type. Skip external prices and automatic location tracking.
- Use one charging form for home, public, workplace and other locations. Require energy delivered in kWh or a known cost, including explicitly free sessions. Support reusable tariffs, calculated cost, odometer, start and end battery percentages, duration, power in kW and AC/DC.
- Offer up to three [recent tariffs](adr/0023-charging-tariffs.md) for the selected location type. Selecting one or typing a rate calculates the cost when energy is known. A typed total overrides the calculation. Leave both rate and total blank for unknown cost. Enter zero for free charging.
- Count partial information wherever valid. Unknown fuel volume invalidates consumption for the affected interval. See [analytics](analytics.md).

## Maintenance

The [maintenance form](design/maintenance.html) starts on Service. Choose Repair or Upgrade when appropriate. A description alone is enough. Show work performed, odometer, total, date and receipt action up front. Expand for workshop, notes, itemization, tags and exact time. Allow zero-cost work.

Offer common tasks suited to the vehicle class and powertrain, recent choices first. Allow custom tasks. Use task history to find replacements without registering parts.

Use one visit category. Allow several task descriptions and optional item amounts. The final saved total is authoritative. Count it once. Leave it blank when unknown, even with priced items. Enter zero for free work. The [visit currency](adr/0024-maintenance-amounts.md) applies to every amount.

**Schedule the next one** opens a [schedule](care.md#schedules) for the same work after the save. Undo remains available for four seconds. Removing the visit also cancels the unsaved schedule form.

Show an inline [completion option](care.md#completion) for linked schedules. Preselect unambiguous matches, preview the next threshold and require confirmation before a backdated entry changes a schedule. A visit that moves a schedule on does not offer **Schedule the next one**. Restart actual-completion intervals from the service date and reading. Preserve fixed targets for fixed schedules.

## Expenses, readings and notes

Offer insurance, registration and tax, parking, tolls, washing and detailing, accessories, fines and other. Allow custom labels and remember frequent choices. Record energy and maintenance in their own forms. Recurring expenses are [payments in Care](care.md#payments) with prefilled details. Only confirmed payments create expenses.

The [expense form](design/expense.html) starts on Parking. Enter the amount in the garage currency and choose another category when needed. The three most frequent category and label pairs for this vehicle appear first, with recent choices winning ties. Choosing one only fills the category and label.

Every supplied odometer reading contributes to chronological history. Validate adjacent readings and avoid duplicating the source entry in the timeline. Support standalone readings.

A reading below an earlier one or above a later one gets a warning that names the neighbour. Saving again keeps it anyway. The device warns, because the server must accept what was confirmed offline. A backdated reading never replaces the latest one. The same form records a replacement, with the old odometer's last reading if known, or a rollover, with the number at which it starts again.

The [note form](design/note.html) needs only an observation. It starts with the current date and time. Mileage, comma-separated tags, a [related record](adr/0027-note-references.md) and files are optional. Open the note and follow its link from History. Linking to subsequent work uses the same reference when editing. Turning a note into a reminder belongs to Care.

`POST /api/v1/garages/{garage}/records/notes/` takes `client_id`, `vehicle_id`, `occurred_at` and nonblank `notes` up to 5000 characters. Optional `note.tags` holds strings up to 100 characters each. Use the server UUID in `note.related_id` for a live record on the same vehicle. Optional `reading` takes `entered_value` and `entered_unit`. Exact retries return 200, changed submissions with the same client ID return 409 and unavailable references return 400.

## Reuse, attachments and saving

Reopen the same kind of entry on the same vehicle to [resume a draft](adr/0030-capture-drafts.md) after Back or restart. Start over asks before discarding the draft and its files. Changing vehicles opens that vehicle’s own form. A successful local save clears the draft even while waiting to sync. A failed save keeps the form open.

From History, open a record and choose **Repeat**. Review or change the suggestions, then save. If that vehicle already has a draft of this kind, finish it or start over first. Repeat uses a new ID and the current time. It leaves readings, meter changes, links, attachments and reminder completion behind. A reminder that fits is offered without being chosen.

- Expenses suggest the category, label and amount. Fuel suggests grade and station with Unknown tank status and no missed fill. Charging suggests location, AC/DC and tariff. Amounts and tariffs only carry over in the same currency.
- Maintenance suggests the kind of visit, work, workshop, tags and task descriptions. Notes suggest the observation and tags. Standalone readings open blank on the original vehicle.

Support camera capture, existing photos and PDFs, multiple files, preview, individual removal and queued offline uploads. Compress oversized photos while keeping receipts readable. Preserve original PDFs. Defer OCR. When storage cannot take a record with its files, save neither, say so and keep the form. A record that is already saved takes further files one by one.

Prevent duplicate submissions. Return to the previous screen with updated data, a brief confirmation and short undo window. Distinguish local saves pending sync from server confirmation.

Offer Undo for four seconds after a new reading, fill-up, charging session, visit, expense or note. Include the files saved with it. Unsent entries can disappear offline. Once sending starts, require online confirmation against the original version. If removal cannot be confirmed, say so and direct the owner to check History after sync. Keep edits out of this shortcut. See [ADR 31](adr/0031-undo-capture.md).

## Usability targets to validate

Aim for five seconds to update a reading or repeat an expense, ten seconds to log a familiar fill-up or parking charge and fifteen seconds for a basic oil change.
