# Owner scope audit

Accepted scope for the [delivery milestones](product-direction.md) and [domain decisions](domain-decisions.md).

The product should reward occasional logging as well as consistent tracking. A person who records only workshop visits should see useful history and next service dates without empty fuel charts or prompts to complete a profile.

## First useful release

Deliver one complete ownership loop on mobile web. Sign in locally or through Pocket ID v3, add a vehicle or import history, record a visit or energy purchase offline, find it again, and see what changed in costs, efficiency and upcoming work. Include receipts, readings, standalone expenses, recurring reminders and export. Test real imports before inviting existing owners to switch.

Show due work and relevant trends first. Reveal optional detail on demand. Every chart should answer a question and expose its underlying entries. Label incomplete periods and distinguish missing data from zero.

## Scope decisions

| Decision | Owner benefit and limit |
|---|---|
| Keep data quality | Partial fills, missing readings and odometer changes affect trust in trends even when logging is sparse. |
| Simplify components | Answer “how far since I changed the tires?” from tagged maintenance and readings. Avoid requiring part registration. |
| Simplify planning | Use upcoming work and reminders. Avoid a dedicated project board. |
| Simplify maintenance | One visit, description, total and optional receipt. Expand for itemization only when needed. |
| Simplify sharing | Start with a personal garage. Defer household access until after 1.0. Exclude external collaborators and granular role administration. |
| Outside committed scope | Stock management, component transfers, lifespan predictions, structured inspection workflows, cross-garage transfers, advanced currency conversion, template libraries and kiosk mode. |
| Preserve long-term commitments | Keep native apps on the roadmap. Preserve legacy data even where specialized editing is deferred. Flag unsupported data in migration reports before cutover. |
| Exclude business scope | No fleet operations, customer management, invoicing, accounting ledgers or hosted subscription infrastructure. |

## Acceptance scenarios

- An owner records only two annual services. Both appear in the timeline, the next due date is visible and missing energy data causes no warnings.
- A rider logs a partial fill offline. Reconnection produces one entry and the app waits for sufficient data before reporting efficiency.
- An owner imports a car with a replacement odometer and itemized service invoices. History stays chronological and totals reconcile without adding supplies twice.

## Feature admission rule

During the 1.0 freeze, apply the [scope rules](specification.md) first. Add a feature only when it solves a recurring owner problem, imposes no extra work on people who skip it and cannot be handled by a smaller improvement to an existing feature.
