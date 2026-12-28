# Use a shared record with typed details

One timeline needs efficient filtering across vehicle activity while each record type has distinct constraints. Store common fields once and link specialized detail tables in the same transaction. This trades extra joins for a unified history without a large set of unrelated nullable columns.
