# Read legacy sources directly and never open them for writing

A migration preview has to show what LubeLogger holds without changing it. LiteDB is a .NET library that may create a log, merge changes or rebuild indexes in whatever file it opens. Adding .NET to the image, or asking owners to run a converter first, would cost more than the format does. Odometrix therefore reads LiteDB 5 itself, in about 300 lines of Python that load the file into memory and contain no way to write one.

The reader follows LiteDB 5.0.17, the version LubeLogger ships. It walks the index on `_id`, as LiteDB does, and compares the number of documents with what the data pages hold. It includes confirmed changes that still wait in `cartracker-log.db`, because a running or interrupted LubeLogger leaves its latest records there. It refuses an encrypted, damaged or older file, and one that changes while it is read. A preview that silently lacks records would be worse than none.

PostgreSQL is read in one `REPEATABLE READ, READ ONLY` transaction, so the server itself refuses a write and every count belongs to the same moment. The preview's look at this installation runs in a read-only transaction too.

## Secrets

Tables with secrets are read by named columns and fields alone. Of an account that is its number, its name and whether it administers. Tokens, API keys and preferences are only counted. A PostgreSQL role without access to the secret columns is enough, and the tests use one. The address of a PostgreSQL source comes from an environment variable, because arguments are visible to other processes, and an invalid address is never repeated in an error.

## Owners

LubeLogger knows who can open a vehicle, not who owns it. One person with direct access is taken as the owner once an operator has said which account they are. Several people, or nobody, need a decision for that vehicle. A household grant makes nobody an owner. Nothing is matched by username or email, even if the names are the same, for the reason in [ADR 14](0014-provider-sign-in.md).

## Consequences

One table in `apps/legacy/rules.py` says where each record goes and which fields it keeps. The imports have to follow it too, so that they do what the preview promised. A field the table does not list is reported as soon as it holds something, which covers versions of LubeLogger we have not seen.

A new major version of LiteDB would need a new reader. LubeLogger is a frozen source for us, so that is unlikely to matter.
