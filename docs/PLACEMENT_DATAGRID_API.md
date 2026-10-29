# PlacementDataGrid framework API

## Components

`frontend/lib/shared/grid/grid_types.dart` exposes GridColumnDefinition<T>, GridFilterDefinition, GridSortDefinition, GridViewPreset, GridSelectionController, GridExportConfiguration, GridPermissionPolicy, GridActionDefinition<T>, GridPage<T> and GridDataSourceAdapter<T>. PlacementDataGrid<T> renders these using a bounded TrinaGrid on desktop/tablet and cards below 700 logical pixels. Use a new widget key when changing adapter scope.

```dart
PlacementDataGrid<Candidate>(
  key: ValueKey(scopeId),
  adapter: candidateAdapter,
  columns: [
    GridColumnDefinition<Candidate>(
      field: 'name', title: 'Name', type: 'text',
      value: (candidate) => candidate.name,
    ),
  ],
)
```

Use the actual constructor signatures in grid_types.dart when adding modules. HttpGridDataSourceAdapter supplies authenticated fetch, view storage and commands; a typed adapter can implement the same contract. Columns support custom cells/headers, groups, tooltips, widths, pinning, options and permitted editing. Policies may further restrict the server-provided schema; backend authorization is authoritative.

## Query and integration

POST `/api/v1/grids/{module}/query` accepts `q`, `page`, `size`, `sorts`, `filters`, `group`, `group_value`, `top`, and supported student/drive/round/rule/report scopes. Example:

```json
{"q":"BENCH","page":1,"size":50,"sorts":[{"field":"cgpa","direction":"desc"}],"filters":{"op":"and","children":[{"field":"department","operator":"in","value":["CSE"]},{"field":"cgpa","operator":"gte","value":8}]}}
```

See generated OpenAPI and router.py for canonical validated contracts. Filters have an eight-level/100-node ceiling; page size is at most 100. SQL uses explicit registered columns and bound parameters, stable ID tie-breaks, institution scope and role policy projection. Unknown/hidden columns cannot be sorted, filtered or exported. Group counts cover the complete result set, capped at 1,000 groups. Search debounces 350 ms; obsolete requests are cancelled/rejected; eight cached pages expire after 15 seconds.

Primary modules: students, academics, backlogs, skills, certifications, companies, contacts, jobs, drives, applications, interviews, attendance, results, offers, joining, reports, shortlists, eligible, audit and users. All thirteen existing report datasets also use embedded report grids with their cohort scope. Specialized record forms and lifecycle workflow cards remain accessible through Manage / workflow.

## Persistence and actions

- GET/POST `/{module}/views`: personal or officer-shared layouts, version checked. Column order, widths, visibility, pinning, density and query configuration persist in PostgreSQL. Route scopes remain authoritative. Search/filter state also persists during the current user session.
- POST `/{module}/selection`: explicit IDs or all matching query, scoped to actor/institution, with a ten-minute token and full projected-row fingerprint. Pagination selection survives page changes; exclusions are honored. Changed data invalidates the review. Limit: 50,000 rows.
- POST `/{module}/export`: selected visible/authorized columns, CSV/XLSX, existing private ExportJob progress/download flow, 24-hour expiry. CSV cells are formula escaped. Snapshot generation and file writing run through the local resumable worker; production needs a durable worker deployment.
- POST `/{module}/edits/preview`, then `/{module}/edits/{token}/confirm`: at most 500 rows, savepoint dry run, before/after review, five-minute expiry, row versions, atomic confirmation and idempotent replay. Existing state machines handle applications, attendance and offers. Academic grades and arbitrary protected fields cannot be changed through grids.
- Student row preview: `/students/{id}/preview`, authorized identity/academic/professional/placement sections, limited recent entries plus totals. Private document keys and staff-only comments are excluded.
- Bulk status, shortlist and communication commands reuse selection tokens and existing services. Communication creates a local draft; it does not send messages.

## Interaction

Column menus provide resize/autofit/reorder/freeze/hide. Toolbar dialogs provide multi-sort priority, per-column filters, nested AND/OR filters with live counts, grouping, density, saved views, selection and exports. Numeric rendering preserves decimals and nulls. Enter/Tab/arrows/Escape use grid navigation/editing; Ctrl/Cmd+F focuses search, Ctrl/Cmd+S reviews pending edits, Ctrl/Cmd+K opens global commands where browser shortcut interception permits. Palette button is always available. Mobile touch targets are at least 48 logical pixels.

`/grid-performance` shows up to 600 actual Flutter frame samples and exports measurements. Frame cost is not display FPS; empty callbacks explicitly report zero samples. See completion notes for measured browser results.

