# Restrict Django Admin to the installation, and never let it act as a person

Django Admin serves `/admin/` from its own site object with two models, user accounts and one row of installation settings. Nothing registers itself. Garages, vehicles, records and files have no page there, and filters accept only the names a page offers, because Django otherwise lets an address probe related tables and password hashes. The generic pages that open any object, look up related ones or list what a deletion would take are off.

The site has no sign-in form. Visitors go through the app's own sign-in, so the sign-in mode, session limits and recovery links apply unchanged. Opening a form or saving one needs recent proof.

An administrator can create an account and turn one off, but cannot set a password or link an identity on an existing account. Either would let them sign in as its owner and read the garage, so both stay commands on the server, where the operator can read the database anyway. Accounts are never deleted here, because their garages would have to go with them.

Settings an administrator may change live in the database and take effect at once. Secrets stay in the environment, so no backup, form or change log contains one.
