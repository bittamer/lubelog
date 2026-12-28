# Migrate LubeLogger data once

Provide a validated one-way import from LiteDB and PostgreSQL with a migration report, preserving vehicle data, records and attachments. Account for database contents and filesystem assets separately because a backup archive may omit PostgreSQL data. Allow breaking changes to the database schema and external API so the new domain model can evolve independently.
