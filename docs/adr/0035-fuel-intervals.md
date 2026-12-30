# Assign whole fuel intervals to the closing fill

A tank can span a calendar boundary. Splitting its purchases or estimated distance at midnight would change its economy. Stats includes the entire interval when the closing fill falls in the chosen period. It still shows the opening record, even when that record predates the period. Purchases outside vehicle ownership cannot establish boundaries.

Use only full tanks with counted odometer readings on the same continuous segment of vehicle distance. A confirmed full tank without a counted reading ends the chain. Known volumes on partial or unknown tank levels contribute without establishing boundaries. A missed purchase or unknown volume invalidates the incoming interval. The current full tank can still open a new interval because its own volume will be excluded. Ignore zero-distance intervals. Suppress economy for plug-in hybrids and when vehicle history is incomplete on this device.

Group intervals by the grades of the included purchases. Match names case-insensitively as in History. Keep unnamed and mixed grades distinct. Add exact kilometres and litres before converting to the owner's units and dividing. Never combine vehicles.

Unit prices use the purchase date independently of full tanks and readings. Weight pump prices by purchased volume within each grade and currency. When the unit price was calculated from the receipt, use the original amount to avoid rounding twice. This price calculation does not change recorded spending.

The interactive Drift calculation and the Django report share [fuel economy examples](../../fixtures/calculations/fuel_economy.json). Both recompute from current records, including corrections. The report returns exact decimal components and ordered client IDs so callers can convert and inspect the sources.
