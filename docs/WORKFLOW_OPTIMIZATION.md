# Workflow refinement and measured interactions

- **Reuse a single available template:** before, open Saved templates then choose the template (**2 taps**); after, Reuse template (**1 tap**). The widget test executes both paths and compares their resulting preview expression. The shortcut changes a draft only; it does not finalize or dispatch anything.
- **Review eligibility at 1280 pixels:** matching summary now remains above the fold beside criteria. The regression asserts its top is below 720 pixels. Previously the stacked panel required scrolling past the editor.
- **Search/open student:** browser acceptance entered a name in the 20,000-student directory, waited for the one-result response, and opened the preview with one result click. Search is debounced; no separate search submission or confirmation is required.
- **Understand existing rules:** wizard AND wrappers no longer hide editable thresholds. Advanced conditions remain visible and logical OR precedence is retained.
- **Recover from concurrent edits:** users receive a specific retry message rather than a mixed eligibility result or silent overwrite.

The existing guided drive wizard, reviewed shortlist/export flows, bulk scheduling, attendance and results were exercised by the simulation. Company+HR remain two existing forms; no single atomic combined onboarding flow was introduced. All ten requested common workflows have not been independently timed or click-counted, so no fabricated before/after totals are supplied for the remaining flows.

Consequential actions retain their existing review/version controls. Harmless template preview reuse does not introduce an extra confirmation.
