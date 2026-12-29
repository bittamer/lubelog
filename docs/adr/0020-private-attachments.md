# Store attachments as private files that only one ID can name

The device that adds a file chooses its ID, and the server knows the file by nothing else. An upload is a PUT to that ID, so repeating one after a lost answer stores nothing twice. Removing a file deletes its contents but leaves the ID behind, because an upload may still be on its way when its owner changes their mind. An ID that was never used can be removed too. Devices learn which copies to drop from the same list of removed IDs. A file the server simply does not mention stays on its device, since that could also mean a restored older backup.

PDFs are kept byte for byte. Photos are encoded again, because that is the reliable way to remove their location. They are limited by area rather than by their longest edge, which would shrink a long receipt until nobody can read it.

On a device each file is a file of its own beside the database, written by a worker because older versions of Safari offer nothing else. A file is written before the row that names it and deleted after that row, so a crash leaves at most a file nobody names, which a later sync removes. Files the server has are replaceable copies within 100 MB. Files it does not have are never deleted to make room.

PDF.js draws PDFs inside the app. Installed apps on phones cannot be relied on to open a file from memory in another tab. Its Apache 2.0 notice stays in the files. It adds about 2 MB to what the app keeps for offline use. The library parses untrusted files in the browser's sandbox, and the server never parses them at all.
