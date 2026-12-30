# Check pending work again before deleting it

An owner can lose a session, sign out deliberately or clear space. Only deliberate sign-out with explicit discard can delete pending work. Use the account database directly even when the garage profile is unavailable. Include refused records and files, files blocked behind records, drafts and proposed corrections. Only known cache keys may be reclaimed automatically. New metadata is protected by default.

Show the owner counts from a snapshot. Recheck that snapshot before requesting logout and again inside the deletion transaction after the server confirms logout. If it changed meanwhile, keep the work. A refused logout keeps everything. If storage fails, still let the owner end the server session, forget offline access and warn that data may remain for the same account. A later sign-in can inspect it. Export starts a private download and never grants permission to discard. The browser cannot confirm that the download finished.

Clear history, attachment metadata, profiles, photos, summaries and cursors together. A failed transaction leaves the previous cursor valid. Confirmed attachment bytes may go first because the server can supply them again. Pending bytes may go only after committing explicit discard of their references. A crash in that gap can leave an orphan for the [attachment sweep](0020-private-attachments.md). Clearing is logical removal from app storage, with no guarantee of secure erasure by the browser.

Keep the [server-issued deadline](0018-offline-garage-copies.md) active while the app is open and check it on resume. Use bounded timers because a single 30-day interval exceeds a browser timer's range. Session expiry never authorizes discard.
