# Lock the garage currency after the first monetary record

Owners can choose a garage currency during setup and change it until the first monetary record is saved. Lock it then and preserve the original currency codes so later settings changes cannot reinterpret recorded spending. This keeps historical comparisons meaningful without requiring exchange rates or mixed-currency reporting.

The garage row carries the lock. Saving the first monetary record must lock that row and set the flag in the same transaction. The API then refuses another currency with `currency_locked`.
