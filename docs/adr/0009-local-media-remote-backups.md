# Keep live media local and copy backups to S3

Serve private originals from the application host so normal use is independent of object storage availability. Odometrix creates complete local archives and replicates them to IDrive e2 using the S3 API, so recovery can survive loss of the application host without relying on a separate replication job.
