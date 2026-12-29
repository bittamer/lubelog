# Lock the garage currency after the first monetary record

Owners can choose a garage currency during setup and change it until the first monetary record is saved. Lock it then and preserve the original currency codes so later settings changes cannot reinterpret recorded spending. This keeps historical comparisons meaningful without requiring exchange rates or mixed-currency reporting.

A vehicle's purchase and sale prices are not monetary records. They stay outside every total and do not lock the garage. Each one keeps the currency it was saved in, so a later change of the garage's currency does not reinterpret it.

The garage row carries the lock. Saving the first monetary record must lock that row and set the flag in the same transaction. The API then refuses another currency with `currency_locked`.
