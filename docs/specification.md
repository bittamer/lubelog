# Odometrix 1.0 implementation specification

**Scope frozen.** M0–M5 define 1.0. New ideas go to the backlog unless they address correctness, security, data loss or a fundamental usability defect. The [final scope decisions](scope-review.md) take precedence over earlier plans and illustrative mockups.

Odometrix serves owners who want to learn from whatever they choose to log about their cars and motorcycles. An owner who logs two services a year must have a useful experience without entering fuel, costs or a full vehicle profile.

## Product contract

| Owner goal | Acceptance example | Detailed rules |
| --- | --- | --- |
| Start quickly | Sign in, create a vehicle with class, name and powertrain, open its dashboard. A second active vehicle unlocks the garage overview. | [Access](access.md), [domain](domain-decisions.md), [mobile](mobile-experience.md) |
| Capture | Log a fuel purchase with cost alone offline, close the app, reopen and reconnect. Exactly one expense contribution survives a retry. | [Capture](record-creation.md), [offline recovery](offline.md) |
| Understand | Find a visit from History, open its receipt and trace spending back to the saved total. Missing measurements never appear as zero. | [Analytics](analytics.md), [terminology](../GLOSSARY.md) |
| Maintain | Completing one oil change advances the linked occurrence once. Missing mileage leaves its distance baseline pending. | [Care](care.md) |
| Retain ownership | Import past activity, export it, then recover the database and originals from a verified backup. | [Migration](migration.md), [operations](deployment.md) |

Use the [architecture](architecture.md), [ADRs](adr/) and [scope decisions](owner-scope.md) together.

## Build order

Deliver each workflow through UI, local storage, API and tests. Start deployment scaffolding and representative migration fixtures in M1. Milestones describe build order, not prerequisites for every owner to use the app.

| Milestone | Deliverable and check |
| --- | --- |
| M0 | Disposable feasibility prototype. Measure Flutter startup and rendering, reload Drift after restart, replay a queued entry offline then online, exercise Pocket ID v3, camera and offline files, and render both Signal themes. Record results and revise technology choices where needed. |
| M1 | Foundation, authentication, personal garage, vehicles, design system, local Compose deployment and backup scaffolding. Verify first-run setup, operator settings, isolation and ownership permissions. |
| M2 | Daily logging for fuel, charging, readings, maintenance, expenses, notes and attachments. Verify owner settings, offline restart, retry, conflict resolution and recovery without duplicate saves. |
| M3 | Overview, vehicle dashboard, searchable History and interactive Stats. Verify sparse and complete histories, vehicle comparisons and shared Dart/Python fixtures. |
| M4 | Care, recurring schedules, reminders, planned work and in-app plus optional ntfy notifications. Verify early service, stale readings and duplicate completion. |
| M5 | Reconcile both legacy imports, export CSV, verify automatic backups and restore from IDrive e2. Rehearse upgrades with pending submissions and verify deployment on the application host. This completes 1.0. |

Start M0 with [offline persistence](https://github.com/bittamer/lubelog/issues/3), [the Flutter dashboard](https://github.com/bittamer/lubelog/issues/2) and [Pocket ID](https://github.com/bittamer/lubelog/issues/4) independently. Review all three results before settling M1 architecture. The approved Signal orange study satisfies the initial dashboard review.

Before implementing each major screen, review a high-fidelity mockup against the [approved dashboard](design/odometrix-signal.html). Cover authentication and onboarding, capture, History, Care, detailed Stats, conflicts, settings and administration.

## Development and verification

Apply the [shared definition of done](definition-of-done.md) to each ticket. The [parent issue](https://github.com/bittamer/lubelog/issues/1) tracks the plan. Claim only unblocked implementation children.

Use short-lived branches and reviewed pull requests into main. Include relevant tests and documentation. Tag releases. Keep legacy-lubelogger frozen. Run checks locally on demand. No CI, registry publishing or automatic production deployment.

- Use test-driven development for domain rules, backend operations, synchronization and calculations. Run Python and Dart unit tests, PostgreSQL integration and migration tests, API authorization and contract checks, and shared analytics fixtures.
- Use Flutter widget tests, focused visual goldens, interactive reviews and browser end-to-end tests. Check failed writes, concurrent completion, session expiry, migration and restore. Validate schema generation, client consistency, linting, formatting, types and the local image build as relevant.
- Prioritize Android Chrome and iOS Safari in browser and installed PWA modes. Check desktop Chromium, Firefox, Safari and tablets secondarily. Verify keyboards, camera, storage, installation and notification behavior on real phones.
- Use deterministic synthetic data for the Avanza, XSR 155, Vario 160, an EV and an archived vehicle. Include several years, missing readings, partial fills, overdue work, sync conflicts and a separate sparse fixture. Keep private owner data out of test fixtures.
