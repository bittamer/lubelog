# Keep the tariff with the charging session

A tariff is a price per kWh in the garage currency. An owner can reuse one of the three most recent distinct rates at the chosen kind of location from the garage history on this device. This also works with pending sessions. Selecting a rate copies it into the new session. Later changes leave earlier sessions intact. Clearing cached history can temporarily remove suggestions until the next sync.

The app multiplies energy by the rate using decimal arithmetic and rounds the result half up to the record's three decimal places. A typed total takes precedence, including zero. The server applies the same rule when a client omits the total. Only the record total counts toward spending, and saving a known total locks the garage currency.

The server stores the charging detail and optional reading against the same record. Drift stores the typed charging payload as JSON alongside the existing total, currency and reading columns. This keeps one offline submission and lets a retry use the saved quantities without consulting the current tariff suggestions.
