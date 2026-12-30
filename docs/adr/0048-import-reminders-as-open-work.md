# Import legacy reminders and plans as open work, and remember that they came

`import_legacy` brings reminders, how they repeat and unfinished plans with the vehicles and [records](0046-import-records-with-their-files.md). Each becomes one [reminder](0036-reminders.md), with a [schedule](0037-maintenance-schedules.md) if it repeats. A plan has no date in LubeLogger, so it is planned work here.

## Open, and nothing else

LubeLogger never notes that a reminder was done. It moves a repeating one to its next date and leaves a one-off until somebody deletes it. Whatever the source still holds is therefore open, even if its date passed years ago. The import marks nothing as done, links no visit to a reminder and makes no last completion up, although a visit with the same name may exist.

LubeLogger adds a visit with the cost of a plan when somebody finishes the plan on its board. That visit is imported as a record. The finished plan itself goes to the archive, because importing both would count the work twice. The source does not link the two, so the report lists finished plans in case a visit was deleted there. What an unfinished plan may cost is an estimate. It stays in the archive too and never becomes an expense or a payment reminder. A title such as “Renew insurance” does not make a payment reminder either. Its owner can change that in the app.

## Rules

What LubeLogger looks at decides: a date, a reading or whichever comes first. A value in the form that it ignores is ignored here. Its named and own intervals become months, years or days, and a distance. “Fixed intervals” becomes fixed recurrence, which here also skips targets that have passed. Everything else counts from when the work is done, as there.

A rule that is incomplete, unknown or too large for the app is not replaced by a similar one. The work keeps its next date and distance, happens once and is named in the report. Engine hours are no distance, so only a date survives them. Without any date or distance the reminder becomes planned work, which keeps the intention without a false alarm.

A reading of 0 means that nobody entered one. A repeating reminder then waits for the reading of the next visit. Custom warnings begin at the first of LubeLogger's two levels. The levels that apply to all its reminders are in its configuration and not in the database, so reminders without their own follow the app's rules.

## Which odometer

LubeLogger compares a reminder with stored readings, which go on across a replaced odometer. If `--meter-replaced` turns those back into what the meter showed, the number of a reminder has to follow. A number past the replacement becomes what the new odometer will show. One from before it keeps its value and means the old odometer, through the moment that ADR 36 stores with it. The distance left is the same as in LubeLogger either way. If nobody has read the new odometer yet, all numbers still mean the old one.

## Once

An owner deletes a reminder for good, unlike a record, which leaves its ID behind. `ImportedReminder` therefore keeps the ID of each one that an import added, until the vehicle is deleted. A repeated import adds what is missing, brings back nothing that was deleted and changes nothing that was completed, moved or edited here.

Installations that imported records before this version get their reminders by running the import again. A wrong unit or meter day would now make every distance wrong without touching a reading. Readings that are still as the first import left them show what was chosen then, and the import refuses anything else.

## Archived vehicles and authors

Reminders of an archived vehicle are stored, but Care, cues, counts and messages leave them out as they do for any archived vehicle. Restoring the vehicle brings them back. `author` becomes optional for reminders, for the reason in ADR 46. The API never showed it.

## Consequences

An account with messages turned on gets one for each imported reminder that is due, as it would for any other.

A plan that names reminders in LubeLogger moves them on when it is finished. Here both stay in Care, and one visit can complete them together.
