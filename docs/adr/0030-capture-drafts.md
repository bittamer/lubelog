# Keep one local draft per vehicle and capture form

An owner can leave a form before its numbers are valid, including by closing the browser. On input changes, keep raw text, selections, the original timestamp, currency, input language and units, and a fresh client ID in the account’s existing Drift database. The metadata key is `draft:<garage ID>:<vehicle ID>:<record type>`. The record type uses the API spelling. A draft stays out of History, totals and the upload queue. [Proposed corrections](0028-record-corrections.md) remain separate.

The JSON object includes an optional `files` list. Each item holds `name`, `kind` and base64 `bytes`. This costs extra space and rewrites the object when inputs change, but keeps each draft self-contained for export and discard. Clearing replaceable copies preserves the entire object. Only Save creates attachment rows and pending file references. Commit the record, file references and draft deletion together, so a failed transaction leaves the previous draft available. Report a failed draft write in the form.

Repeat inserts a draft only if the slot is empty. It copies an explicit subset of the original fields described in [record creation](../record-creation.md). This keeps a new form independent of later changes to its source and prevents a repeated charge from using the original submission ID.
