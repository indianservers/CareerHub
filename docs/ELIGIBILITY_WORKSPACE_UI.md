# Eligibility workspace reference redesign

The `/criteria` and `/criteria/:id` routes now use the supplied two-panel CampusHub design: white navigation, role banner, basic/advanced criteria, live match summaries, paged student results, selection, export and shortlist actions. At narrow widths the navigation becomes a drawer and panels stack.

Production content comes from existing rule sets, versions, catalogs, authenticated users and preview evaluations. Example names and the 248/1,284 figures exist only in the widget test fixture. An institution without criteria receives an explicit empty state.

The existing preview endpoint now accepts bounded `page`, `size`, `q` and `outcome` fields. It returns a safe, paged student projection alongside the existing full-population three-state counts. Previewing does not persist evaluations. Missing/unverified data remains `pending`; users can review it separately.

Criteria edits invalidate obsolete responses and clear selection. Saving creates a finalized new version. Shortlisting and export require saved criteria; they use existing evaluation, shortlist and reviewed export APIs. Version restore/comparison, draft saves, template archive/restore and advanced legacy actions remain available through Version history. Template creation/management remains accessible through Saved templates.

Validation: 90 Flutter tests passed, including the new 390/768/1586 layout tests; analyzer clean; seven selection tests passed in isolated PostgreSQL; focused preview tests verify paging/search/safe projection and non-persistence. Release web build passed. Evidence is under `.runtime/eligibility-*.log`.
