# Keep the payment on the record and its category in one expense detail

A parking charge may be the only thing an owner logs. Store its exact total and currency on the [shared record](0010-shared-record-with-typed-details.md). Its expense detail carries one stable category and an optional owner label. A supplied reading belongs to that record too, so there is one timeline entry and one contribution to total cost.

The device keeps the typed expense detail as JSON beside the common Drift columns. The detail has no independent lifecycle. Payment amounts remain decimal strings throughout storage and transport. Frequent choices come from the vehicle’s saved records, including pending payments, so no second list needs synchronization.

A device can save while another changes the garage currency. The server checks the submitted code under the [garage lock](0012-garage-currency.md) and refuses a mismatch. The payment remains on the originating device with the code the owner saw.
