# Odometrix

A self-hosted vehicle tracker for car and motorcycle owners. Record activity offline, understand costs and efficiency, and keep up with maintenance.

Under construction. So far you can run the app locally, create an administrator, sign in with a password or Pocket ID, manage your sessions and vehicles, administer accounts and installation settings, install the app and move around it in English or Indonesian, and back up and restore the database. Records come next.

## Run it

Follow the [local setup guide](docs/local-setup.md). It covers Docker Compose, the first administrator, sign-in modes, backups and the local checks.

## Design guide

The 1.0 scope is frozen. Start with the [implementation specification](docs/specification.md), [migration plan](docs/migration.md) and [second scope audit](docs/scope-review.md).

- [Product direction](docs/product-direction.md), [scope](docs/owner-scope.md) and [glossary](GLOSSARY.md)
- [Mobile experience](docs/mobile-experience.md) and interactive Signal orange mockups of the [dashboard](docs/design/odometrix-signal.html) and [app shell](docs/design/app-shell.html)
- [Domain decisions](docs/domain-decisions.md), [record creation](docs/record-creation.md), [analytics](docs/analytics.md) and [Care](docs/care.md)
- [Architecture](docs/architecture.md), [decision records](docs/adr/), [access](docs/access.md), [offline behavior](docs/offline.md), [deployment](docs/deployment.md) and [upgrades](docs/upgrade.md)

## Origins

Odometrix is an independent rewrite of [LubeLogger](https://github.com/hargata/lubelog), originally developed by Hargata Softworks. The original application and its history are preserved on the legacy-lubelogger branch for migration and reference. See the [MIT license](LICENSE).
