# Give each vehicle one owning garage

A new user receives a personal garage and can join others, so households can share vehicles while keeping personal vehicles separate. Each vehicle belongs to exactly one garage. Sharing is limited to households.

The personal garage and its owner are created together the first time an account signs in or is bootstrapped, whatever the login method. PostgreSQL enforces at most one personal garage per account and at most one owner per garage, so simultaneous sign-ins cannot create a second. Access comes only from membership. A garage the requester does not belong to is reported as not found, including to administrators.
