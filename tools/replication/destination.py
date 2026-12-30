"""Look after the rehearsal's own part of a destination. Runs inside the worker's image.

It touches only prefixes the rehearsal made up, and never prints where the destination is.
  make    create the bucket of the disposable service
  parts   count the parts of unfinished uploads
  clear   delete everything under the rehearsal's prefix
  leaks   fail if standard input names the destination or a credential
"""

import os
import re
import sys

sys.path.insert(0, "/app")

from apps.operations.remote import PREFIX, REQUIRED, Destination, _asking

OURS = "odometrix-rehearsal-"


def main(command: str) -> None:
    if command == "leaks":
        private = [os.environ[name] for name in (*REQUIRED, PREFIX) if name != "AWS_DEFAULT_REGION"]
        private.append(os.environ["AWS_ENDPOINT_URL_S3"].split("//")[-1])
        text = sys.stdin.read()
        # A bucket may share the product name. Ignore only the known local file,
        # Compose project and database names when checking that particular value.
        bucket = os.environ["ODOMETRIX_BACKUP_BUCKET"]
        private.remove(bucket)
        other = re.sub(
            r"odometrix-(?:(?:scheduled|before-upgrade|fetched)-\d{8}T\d{6}Z\.tar\.gz"
            r"|(?:replication|upgrade)-[a-f0-9]+)",
            "",
            text,
        )
        if bucket in other and (bucket != "odometrix" or re.search(r"[/=]odometrix[/ ]", other)):
            sys.exit("The text names the bucket.")
        if not text or any(value in text for value in private):
            sys.exit("The text names the destination, or there was none to check.")
        return
    destination = Destination()
    s3, bucket, folder = destination._s3, destination._bucket, destination._folder
    if not folder.startswith(OURS):
        sys.exit("This prefix does not belong to a rehearsal.")
    with _asking():
        if command == "make":
            place = {"LocationConstraint": os.environ["AWS_DEFAULT_REGION"]}
            s3.create_bucket(Bucket=bucket, CreateBucketConfiguration=place)
            return
        uploads = [
            upload
            for upload in s3.list_multipart_uploads(Bucket=bucket, Prefix=folder).get("Uploads", ())
            if upload["Key"].startswith(folder)
        ]
        if command == "parts":
            names = [(one["Key"].removeprefix(folder), one["UploadId"]) for one in uploads]
            print(sum(len(destination.parts(*one)) for one in names))
        elif command == "clear":
            for upload in uploads:
                s3.abort_multipart_upload(
                    Bucket=bucket, Key=upload["Key"], UploadId=upload["UploadId"]
                )
            for page in s3.get_paginator("list_objects_v2").paginate(Bucket=bucket, Prefix=folder):
                for entry in page.get("Contents", ()):
                    s3.delete_object(Bucket=bucket, Key=entry["Key"])
            left = len(destination.archives())
            print(f"Backups left under the rehearsal's prefix: {left}")
            sys.exit(1 if left else 0)


main(sys.argv[1])
