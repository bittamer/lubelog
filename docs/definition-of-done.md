# Definition of done for Odometrix 1.0

Apply each relevant check to the ticket that introduces the behavior. Record evidence and outstanding limitations in the review. The release rehearsal repeats critical flows.

- Demonstrate the acceptance criteria, including sparse data and a failure case. Use the [frozen specification](specification.md) and [glossary](../GLOSSARY.md).
- Review major screens before coding. Check owner screens against Signal orange in both themes, including mobile keyboards, browser Back, legibility and reduced motion. Review the restricted Django Admin layout separately.
- Run local behavior tests and relevant formatting, lint, type, database migration, OpenAPI and generated-client checks. Use shared Dart and Python examples for calculations.
- Verify garage isolation, unauthorized requests and private file access. Keep secrets and deployment identifiers out of public evidence.
- Check offline restart, pending work, interruptions, retries and recovery where relevant. Confirm failures never report a successful save or duplicate a charge.
- Exercise affected workflows in mobile browsers and installed PWAs. Validate device-dependent behavior on real Android and iOS devices during the milestone. Identify any untested targets explicitly.
- Update affected documentation, glossary and decision records. Keep builds local. No CI, image publishing or automatic deployment.
