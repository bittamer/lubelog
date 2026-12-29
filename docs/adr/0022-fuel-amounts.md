# Keep the entered fuel figures and identify the calculation

A receipt can differ from the product of its printed volume and unit price. Keep all three when supplied. Only a missing value is calculated. Keep that value too, marked by `calculated`, so an offline purchase has the same total before and after sync. The server repeats the calculation from the other two numbers and rejects a different result. A suggested price is absent until the owner chooses it.

Use exact decimal strings. Volume and unit price have up to six fractional digits, the common record total up to three. Round a derived value once, halfway up, at that precision. The unit belongs to both the quantity and the price. A gallon is a US gallon. The saved total is the sole contribution to spending. A missing volume stays missing even when the owner confirms a full tank.

Use [one record with typed details](0010-shared-record-with-typed-details.md). A fuel purchase has one fuel detail and at most one reading detail. Both use the record's identity and timestamp. Drift stores the typed fuel payload as JSON text on the same local row. The reading, currency and total use their existing columns. The cost of decoding the payload for grade choices is acceptable for now because the timeline is already read as a whole.
