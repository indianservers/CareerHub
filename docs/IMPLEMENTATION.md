# PlacementOfficer implementation

The supplied enterprise scope is the product roadmap. Phases 1.A, 1.B and 2 are implemented locally. Current measured results and limits are in [the Phase 2 completion report](PHASE_2_COMPLETION.md).

## Design

The three supplied PNG montages establish navy navigation, royal blue primary actions, pale blue surfaces, compact white cards, tabbed student records, and separate mobile cards. Metrics come from persisted records, never mockup statistics.

## Sequence

1. Async PostgreSQL schema, migrations, scoped permissions and rotating sessions.
2. Institution configuration, users, student identity and academic sections.
3. Company directory, contacts and relationship notes.
4. Responsive Flutter officer/student dashboards and connected editing workflows.
5. Authorization, isolation, refresh replay and import transaction tests; Flutter analysis/build.

## Phase boundaries

Drives, eligibility, applications, company CRM, shortlists, exports and recruitment calendar are implemented. Phase 2 adds interview assessments, attendance, offers/joining, policies, timelines and operational reports. External communication delivery remains Phase 3. Synthetic QA records are labelled and isolated from the initial institution.

Production rollout requires an email provider for password resets, institutional grading policies, backup/restore drills, file malware scanning, retention policies, and institution acceptance testing. Native builds require platform signing and macOS for iOS.
