# Open the last account's copies without the server, for a limited time

An owner at the workshop needs their history while the server is unreachable, but the session cookie is invisible to the app and only the server can judge it. So the server says at every contact how long this device may open its own copies. The app keeps that moment in local storage with the account's ID, name and sign-in options, and never a password, cookie or token. It then opens that account's database when no answer comes within 2.5 seconds. A shared device or recovery session gets no such time. The lock is a rule the app follows, not encryption, so someone who can read the browser's files can read the copies.

Copies live in the account's own database from [ADR 16](0016-browser-storage.md), and installations are apart because browsers separate storage by origin. The garage, vehicles and summary are stored as the server answered them, so a field added later needs no migration. Losing a copy costs a download. Records that wait for the server are never treated as copies.

Active history is complete on the device. Archived history loads when somebody asks. To show what is missing, the server counts records by vehicle and month, and the app compares those counts with what it holds. A missing copy is therefore never shown as an empty garage or a complete month.
