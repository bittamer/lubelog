# Run background work from PostgreSQL

One worker process from the application image claims jobs from a PostgreSQL table with SELECT FOR UPDATE SKIP LOCKED. It holds an advisory lock while a job runs, so a job is retried only after its worker's connection is gone. Jobs may therefore run more than once and must be safe to repeat. This avoids a separate broker and scheduler, keeps the queue inside every backup, and suits the low volume of a self-hosted installation.
