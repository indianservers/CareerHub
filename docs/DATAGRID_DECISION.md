# DataGrid library decision

Evaluated 29 October 2026 against the repository's Flutter 3.47.8 / Dart 3.13.7 SDK. Selected **TrinaGrid 2.3.0 (MIT)**; the dependency resolves, analyzes, tests and builds with this SDK.

## Candidates

- **Syncfusion SfDataGrid:** vendor-supported sorting, filtering, column resizing/reordering, frozen columns, grouping, selection, editing, virtualization and export integrations. Commercial licensing or an issued Community License is required. The [Community License page](https://www.syncfusion.com/products/communitylicense) lists revenue below $1m, at most five developers, at most ten employees and external capital never above $3m, subject to vendor validation. The [package license](https://pub.dev/packages/syncfusion_flutter_datagrid/license) uses “less than 5 developers”, a wording discrepancy that requires vendor clarification. This repository supplies no evidence of organizational eligibility or an issued license. Eligibility is **unverified**; no license was accepted. See [official grid overview](https://help.syncfusion.com/flutter/datagrid/overview).
- **PlutoGrid:** MIT, keyboard-oriented editable Flutter grid with sorting, filters, resizing/reordering, frozen columns, grouping and selection. It is the mature original implementation. Server-wide multi-sort/filtering, selection tokens, policy enforcement, saved layouts and asynchronous exports still need an application layer. See [official package](https://pub.dev/packages/pluto_grid).
- **TrinaGrid:** MIT continuation of PlutoGrid with the same keyboard/column/editing foundations and maintained extensions. Version 2.3.0 requires Dart 3.9 or later. Chosen as the authorized open-source fallback because licensing is explicit and the resolved SDK is compatible. See [package](https://pub.dev/packages/trina_grid) and [versions](https://pub.dev/packages/trina_grid/versions).

## Application responsibilities

PlacementDataGrid wraps TrinaGrid rather than exposing library-specific models to modules. Full-result multi-sort, nested filters, distinct facets, grouping counts, pagination, exports, saved views, role policies, reviewed edits and student previews belong to this framework/backend. Native page sorting is disabled in favor of SQL queries. Only bounded pages enter the client grid.

Accessibility uses Flutter semantics, text alongside status colors, tooltips, keyboard focus and mobile cards. Widget tests cover keyboard navigation and phone/tablet/desktop sizes; screen-reader/device certification remains outstanding. Android/iOS packaging is not certified. No performance claim against Kendo/Telerik, Syncfusion or another vendor is made. Browser timings and known limits are recorded in PHASE_2B_COMPLETION.md.
