part of '../../main.dart';

final gridSessionViews = <String, Map<String, dynamic>>{};

class PlacementDataGrid<T> extends StatefulWidget {
  final GridDataSourceAdapter<T> adapter;
  final List<GridColumnDefinition<T>>? columns;
  final List<GridActionDefinition<T>> actions;
  final Map<String, dynamic> initialQuery;
  final Widget Function(T row)? rowActionsBuilder;
  final double actionsWidth;
  final double maxEmbeddedHeight;
  final bool embedded;
  final bool showColumnGroups;
  final bool reportPresentation;
  final GridPermissionPolicy? permissions;
  final GridExportConfiguration? exportConfiguration;
  final GridSelectionController? selectionController;
  final GridViewPreset? defaultView;
  final GridFilterDefinition? initialFilters;
  final List<GridSortDefinition> initialSorts;
  // Controlled presentation for workspaces that already own query and selection.
  final GridPage<T>? controlledPage;
  final void Function(String field, String direction)? onControlledSort;
  final void Function(T row)? onPreview;
  final VoidCallback? onControlledReload;
  final void Function(GridColumnDefinition<T>)? onControlledFilter;
  const PlacementDataGrid({
    super.key,
    required this.adapter,
    this.columns,
    this.actions = const [],
    this.initialQuery = const {},
    this.rowActionsBuilder,
    this.actionsWidth = 80,
    this.maxEmbeddedHeight = 420,
    this.embedded = false,
    this.showColumnGroups = true,
    this.reportPresentation = false,
    this.permissions,
    this.exportConfiguration,
    this.selectionController,
    this.defaultView,
    this.initialFilters,
    this.initialSorts = const [],
    this.controlledPage,
    this.onControlledSort,
    this.onPreview,
    this.onControlledReload,
    this.onControlledFilter,
  });
  @override
  State<PlacementDataGrid<T>> createState() => _PlacementDataGridState<T>();
}

class _PlacementDataGridState<T> extends State<PlacementDataGrid<T>> {
  late final GridSelectionController selection;
  final search = TextEditingController();
  final searchFocus = FocusNode();
  final query = <String, dynamic>{'page': 1, 'size': 50, 'sorts': <dynamic>[]};
  final edits = <String, Map<String, dynamic>>{};
  final widths = <String, double>{}, pins = <String, String>{};
  final hidden = <String>{};
  final order = <String>[];
  final recent = <String>[];
  final cache = <String, (DateTime, GridPage<T>)>{};
  Timer? debounce;
  CancelToken? cancellation;
  GridPage<T>? data;
  String? error;
  String density = 'compact';
  bool loading = true;
  int ticket = 0, revision = 0;
  dynamic views;
  TrinaGridStateManager? manager;
  String get sessionKey =>
      '${api.user?['id'] ?? 'anonymous'}:${widget.adapter.scopeKey}:${jsonEncode(widget.initialQuery)}';
  List<GridColumnDefinition<T>> get columns =>
      widget.columns ?? data?.columns ?? [];
  @override
  void initState() {
    super.initState();
    workspaceDrafts[this] = (dirty: () => edits.isNotEmpty, busy: () => false);
    selection = widget.selectionController ?? GridSelectionController();
    query.addAll(widget.initialQuery);
    if (widget.initialFilters != null) {
      query['filters'] = widget.initialFilters!.toJson();
    }
    if (widget.initialSorts.isNotEmpty) {
      query['sorts'] = widget.initialSorts.map((s) => s.toJson()).toList();
    }
    if (widget.defaultView != null) {
      restore(widget.defaultView!.layout, load: false);
    }
    selection.addListener(selectionChanged);
    if (widget.controlledPage != null) {
      data = widget.controlledPage;
      query['sorts'] = widget.initialSorts
          .map((sort) => sort.toJson())
          .toList();
      loading = false;
      order.addAll(columns.map((c) => c.field));
      final saved = gridSessionViews[sessionKey];
      if (saved != null) {
        restore({...saved}..remove('query'), load: false);
      }
    } else {
      initialize();
    }
  }

  @override
  void didUpdateWidget(covariant PlacementDataGrid<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.controlledPage != null) {
      if (jsonEncode(
            oldWidget.controlledPage?.rows.map(widget.adapter.rowId).toList(),
          ) !=
          jsonEncode(
            widget.controlledPage!.rows.map(widget.adapter.rowId).toList(),
          )) {
        selection.anchor = null;
      }
      data = widget.controlledPage;
      query['sorts'] = widget.initialSorts
          .map((sort) => sort.toJson())
          .toList();
      revision++;
      if (jsonEncode(oldWidget.defaultView?.layout) !=
              jsonEncode(widget.defaultView?.layout) &&
          widget.defaultView != null) {
        restore(widget.defaultView!.layout, load: false);
        query['sorts'] = widget.initialSorts
            .map((sort) => sort.toJson())
            .toList();
      }
    }
  }

  void selectionChanged() {
    final native = manager;
    if (native != null) {
      for (int i = 0; i < native.rows.length; i++) {
        final row = native.rows[i];
        final id = widget.adapter.rowId(row.data as T);
        native.setRowChecked(
          row,
          (selection.allMatching && !selection.excluded.contains(id)) ||
              selection.ids.contains(id),
          notify: i == native.rows.length - 1,
        );
      }
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    workspaceDrafts.remove(this);
    debounce?.cancel();
    cancellation?.cancel();
    selection.removeListener(selectionChanged);
    if (widget.selectionController == null) selection.dispose();
    search.dispose();
    searchFocus.dispose();
    super.dispose();
  }

  bool get supportsAcademicFilters =>
      widget.adapter is HttpGridDataSourceAdapter &&
      [
        'students',
        'academics',
        'backlogs',
        'skills',
        'certifications',
        'applications',
        'interviews',
        'attendance',
        'results',
        'offers',
        'joining',
        'reports',
        'eligible',
      ].contains(widget.adapter.module);
  Future<void> academicRules() async {
    final result = await showAcademicFilters(
      context,
      query['academic_filters'],
      count: (expression, token) async => (await widget.adapter.fetch({
        ...query,
        'academic_filters': expression,
        'page': 1,
        'size': 1,
      }, token)).total,
    );
    if (result != null) change(() => query['academic_filters'] = result);
  }

  Future<void> initialize() async {
    try {
      views = await widget.adapter.loadViews();
      final personal = (views['items'] as List).where(
        (v) => v['name'] == 'Default layout' && v['user_id'] == api.user?['id'],
      );
      if (!mounted) return;
      if (personal.isNotEmpty) {
        restore(
          Map<String, dynamic>.from(personal.first['layout']),
          load: false,
        );
      }
    } catch (_) {}
    if (mounted && gridSessionViews[sessionKey] != null) {
      restore(gridSessionViews[sessionKey]!, load: false);
    }
    if (mounted) await fetch();
  }

  void restore(Map<String, dynamic> layout, {bool load = true}) {
    order
      ..clear()
      ..addAll(List<String>.from(layout['columns'] ?? []));
    hidden
      ..clear()
      ..addAll(List<String>.from(layout['hidden'] ?? []));
    widths
      ..clear()
      ..addAll(
        (layout['widths'] as Map? ?? {}).map(
          (k, v) => MapEntry('$k', (v as num).toDouble()),
        ),
      );
    pins
      ..clear()
      ..addAll(Map<String, String>.from(layout['pins'] ?? {}));
    density = layout['density'] ?? 'compact';
    recent
      ..clear()
      ..addAll(List<String>.from(layout['recent_searches'] ?? []));
    query
      ..clear()
      ..addAll({
        'page': 1,
        'size': 50,
        'sorts': [],
        ...Map<String, dynamic>.from(layout['query'] ?? {}),
        ...widget.initialQuery,
      });
    search.text = query['q'] ?? '';
    if (load) fetch();
  }

  Map<String, dynamic> get specification => {...query}..remove('page');
  Future<void> fetch({bool force = false}) async {
    cancellation?.cancel();
    cancellation = CancelToken();
    final current = ++ticket;
    final key = jsonEncode(query);
    selection.bind(jsonEncode({...specification}..remove('sorts')));
    selection.anchor = null;
    if (mounted) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      final hit = cache[key];
      final page = !force && hit != null && hit.$1.isAfter(DateTime.now())
          ? hit.$2
          : await widget.adapter.fetch(
              Map<String, dynamic>.from(query),
              cancellation!,
            );
      if (!mounted || current != ticket) return;
      cache[key] = (DateTime.now().add(const Duration(seconds: 15)), page);
      if (cache.length > 8) cache.remove(cache.keys.first);
      setState(() {
        data = page;
        loading = false;
        revision++;
        for (final col in columns) {
          if (col.hidden) hidden.add(col.field);
        }
        if (order.isEmpty) order.addAll(columns.map((c) => c.field));
      });
    } catch (e) {
      if (!mounted ||
          current != ticket ||
          e is DioException && CancelToken.isCancel(e)) {
        return;
      }
      setState(() {
        error = errorText(e);
        loading = false;
      });
    }
  }

  Future<bool> guard() async {
    if (edits.isEmpty) return true;
    final discard = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Unsaved grid changes'),
        content: Text(
          '${edits.length} rows have uncommitted changes. Review them before leaving, or discard them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Discard changes'),
          ),
        ],
      ),
    );
    if (discard == true) {
      edits.clear();
      return true;
    }
    return false;
  }

  Future<void> change(void Function() action, {bool resetPage = true}) async {
    if (!await guard()) return;
    if (!mounted) return;
    captureLayout();
    setState(() {
      action();
      if (resetPage) query['page'] = 1;
    });
    gridSessionViews[sessionKey] = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(layout())),
    );
    await fetch();
  }

  void captureLayout() {
    final m = manager;
    if (m == null) return;
    final cols = m.refColumns.originalList.where(
      (c) => !c.field.startsWith('__'),
    );
    order
      ..clear()
      ..addAll(cols.map((c) => c.field));
    for (final c in cols) {
      widths[c.field] = c.width;
      c.hide ? hidden.add(c.field) : hidden.remove(c.field);
      pins[c.field] = c.frozen == TrinaColumnFrozen.start
          ? 'left'
          : c.frozen == TrinaColumnFrozen.end
          ? 'right'
          : 'none';
    }
  }

  Map<String, dynamic> layout() => {
    'columns': order,
    'widths': widths,
    'pins': pins,
    'hidden': hidden.toList(),
    'density': density,
    'query': query,
    'recent_searches': recent,
  };
  Future<void> saveView({bool named = false}) async {
    captureLayout();
    if (widget.controlledPage != null) {
      // These records are loaded by their page, not a registered grid API.
      // Keep presentation preferences without sending unsupported grid commands.
      gridSessionViews[sessionKey] = Map<String, dynamic>.from(
        jsonDecode(jsonEncode(layout())),
      );
      if (mounted) toast(context, 'Layout saved for this session.');
      return;
    }
    String name = 'Default layout';
    bool shared = false;
    if (named) {
      final values = await gridViewName(context);
      if (values == null) return;
      name = values.$1;
      shared = values.$2;
    }
    try {
      views = await widget.adapter.loadViews();
      final matches = (views['items'] as List).where(
        (v) => v['name'] == name && v['user_id'] == api.user?['id'],
      );
      final existing = matches.isEmpty ? null : matches.first;
      await widget.adapter.command('views', {
        'name': name,
        'shared': shared,
        'layout': {
          ...layout(),
          'query': name == 'Default layout'
              ? ({...query}
                  ..remove('student_id')
                  ..remove('drive_id')
                  ..remove('round_id')
                  ..remove('rule_version_id'))
              : query,
        },
        if (existing != null) 'expected_version': existing['record_version'],
      });
      views = await widget.adapter.loadViews();
      if (mounted) {
        setState(() {});
        toast(context, 'View saved.');
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<String> selectionToken() async {
    if (selection.token != null) return selection.token!;
    final result = await widget.adapter.command('selection', {
      'query': specification,
      'ids': selection.ids.toList(),
    });
    return result['token'];
  }

  Future<void> selectAllMatching() async {
    try {
      final result = await widget.adapter.command('selection', {
        'query': specification,
      });
      selection.token = result['token'];
      selection.matchingCount = result['count'];
      selection.ids.clear();
      selection.excluded.clear();
      selection.changed();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> exportSelection(String format) async {
    if (selection.count == 0) {
      toast(context, 'Select rows or select all matching results first.');
      return;
    }
    try {
      captureLayout();
      final token = await selectionToken();
      if (!mounted) return;
      final confirm = await gridConfirm(
        context,
        'Export ${selection.count} selected records?',
        'The file uses the selected database snapshot and visible, authorized columns.',
      );
      if (!confirm) return;
      final fields = order
          .where(
            (f) =>
                !hidden.contains(f) &&
                ![
                  'id',
                  'student_id',
                  'record_version',
                  'updated_at',
                  'drive_id',
                  'interview_id',
                  'rule_version_id',
                ].contains(f),
          )
          .toList();
      final job = await widget.adapter.command('export', {
        'token': token,
        'exclude_ids': selection.excluded.toList(),
        'format': format,
        'columns': widget.exportConfiguration?.columns ?? fields,
      });
      if (!mounted) return;
      await showGridExport(context, job);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> review({dynamic proposal}) async {
    try {
      proposal ??= await widget.adapter.command('edits/preview', {
        'edits': edits.entries
            .map(
              (e) => {
                'id': e.key,
                'expected_version': e.value['version'],
                'values': e.value['values'],
              },
            )
            .toList(),
      });
      if (!mounted) return;
      final result = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Review ${proposal['changes'].length} row changes'),
          content: SizedBox(
            width: 650,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final item in proposal['changes'])
                    ListTile(
                      title: Text('${item['before']} → ${item['after']}'),
                      subtitle: const Text(
                        'Permissions, versions and lifecycle rules validated.',
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Confirm & save'),
            ),
          ],
        ),
      );
      if (result != true) return;
      await widget.adapter.command('edits/${proposal['token']}/confirm', {});
      edits.clear();
      selection.clear();
      cache.clear();
      if (widget.controlledPage != null) {
        widget.onControlledReload?.call();
      } else {
        await fetch(force: true);
      }
      if (mounted) toast(context, 'Changes saved.');
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> bulkStatus() async {
    final field = columns.where((c) => c.field == 'status' && c.editable);
    if (field.isEmpty) return;
    final status = await gridChoose(
      context,
      'New status',
      List<String>.from(field.first.options ?? []),
    );
    if (status == null) return;
    try {
      final token = await selectionToken();
      final proposal = await widget.adapter.command('bulk-status/preview', {
        'token': token,
        'exclude_ids': selection.excluded.toList(),
        'status': status,
      });
      await review(proposal: proposal);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> shortlist() async {
    try {
      final token = await selectionToken();
      if (!mounted) return;
      if (await showEditor(
            context,
            'Create shortlist from selected snapshot',
            const [FieldSpec('name', 'Shortlist name', required: true)],
            {},
            (v) => widget.adapter.command('shortlist', {
              'token': token,
              'exclude_ids': selection.excluded.toList(),
              'name': v['name'],
            }),
          ) &&
          mounted) {
        toast(context, 'Draft shortlist created.');
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> communicate() async {
    try {
      final token = await selectionToken();
      if (!mounted) return;
      await showEditor(
        context,
        'Prepare notification draft (no delivery)',
        const [
          FieldSpec('subject', 'Subject', required: true),
          FieldSpec('body', 'Message', required: true),
        ],
        {},
        (v) => widget.adapter.command('communication', {
          'token': token,
          'exclude_ids': selection.excluded.toList(),
          ...v,
        }),
      );
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  void sorted(String field, String direction) {
    change(() {
      final keep =
          HardwareKeyboard.instance.isControlPressed ||
          HardwareKeyboard.instance.isShiftPressed;
      final sorts = List<Map<String, dynamic>>.from(query['sorts'] ?? []);
      if (!keep) sorts.clear();
      sorts.removeWhere((s) => s['field'] == field);
      if (direction != 'none') {
        sorts.add({'field': field, 'direction': direction});
      }
      query['sorts'] = sorts.take(5).toList();
    });
  }

  Future<void> filter(GridColumnDefinition<T> column) async {
    List<dynamic> choices = column.options ?? [];
    if (column.type == 'enum') {
      try {
        final response = await widget.adapter.command(
          'facets/${column.field}',
          {'query': specification},
        );
        choices = [
          for (final row in response['items'])
            if (row['value'] != null) row['value'],
        ];
      } catch (e) {
        if (mounted) toast(context, errorText(e));
      }
    }
    if (!mounted) return;
    final value = await gridFilterPopover(context, column, choices: choices);
    if (value == null) return;
    await change(() {
      if (value['operator'] == 'top_n') {
        query['top'] = {
          'field': column.field,
          'n': int.tryParse('${value['value']}') ?? 10,
        };
        return;
      }
      final previous = query['filters'];
      query['filters'] = previous == null
          ? value
          : {
              'op': 'and',
              'children': [previous, value],
            };
    });
  }

  List<GridColumnDefinition<T>> get orderedColumns {
    final map = {for (final c in columns) c.field: c};
    return [
      for (final field in {...order, ...map.keys})
        if (map[field] != null) map[field]!,
    ];
  }

  Widget table(bool mobile, {double? mobileHeight}) {
    final page = data!;
    final tokens =
        Theme.of(context).extension<PlacementDesignTokens>() ??
        const PlacementDesignTokens();
    final visible = orderedColumns
        .where((c) => !hidden.contains(c.field))
        .toList();
    final ids = page.rows.map(widget.adapter.rowId).toList();
    if (mobile) {
      return SizedBox(
        height: mobileHeight ?? (widget.embedded ? 440 : 520),
        child: ListView.separated(
          itemCount: page.rows.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final row = page.rows[index];
            final values = widget.adapter.values(row);
            return Card(
              shape: premiumRecruitment
                  ? RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: profileBorder),
                    )
                  : null,
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Checkbox(
                          semanticLabel:
                              'Select ${values['name'] ?? values['full_name'] ?? values['title'] ?? ids[index]}',
                          value:
                              (selection.allMatching &&
                                  !selection.excluded.contains(ids[index])) ||
                              selection.ids.contains(ids[index]),
                          onChanged: (v) => selection.toggle(
                            ids[index],
                            v == true,
                            index,
                            ids,
                          ),
                        ),
                        Expanded(
                          child: TextButton(
                            style: premiumRecruitment
                                ? TextButton.styleFrom(
                                    foregroundColor: profileInk,
                                    alignment: Alignment.centerLeft,
                                    textStyle: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  )
                                : null,
                            onPressed: () => previewRow(row),
                            child: Text(
                              premiumRecruitment
                                  ? [
                                          values['company_name'] ??
                                              values['company'] ??
                                              values['name'] ??
                                              page.title,
                                          values['job_title'] ??
                                              values['job_role'] ??
                                              values['round_name'],
                                        ]
                                        .where(
                                          (value) =>
                                              value != null &&
                                              '$value'.isNotEmpty,
                                        )
                                        .join(' · ')
                                  : '${values['name'] ?? values['full_name'] ?? values['title'] ?? values['skill'] ?? page.title}',
                              maxLines: 2,
                            ),
                          ),
                        ),
                        PopupMenuButton<String>(
                          tooltip: 'Record actions',
                          onSelected: (value) {
                            if (value == 'view') {
                              previewRow(row);
                            } else if (value == 'edit') {
                              editMobile(row);
                            } else {
                              widget.actions[int.parse(value)].execute(row);
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'view',
                              child: Text('View details'),
                            ),
                            if (visible.any((c) => c.editable))
                              const PopupMenuItem(
                                value: 'edit',
                                child: Text('Edit authorized fields'),
                              ),
                            for (var i = 0; i < widget.actions.length; i++)
                              if (widget.actions[i].allowed?.call(row) ?? true)
                                PopupMenuItem(
                                  value: '$i',
                                  child: Text(widget.actions[i].label),
                                ),
                          ],
                        ),
                      ],
                    ),
                    if (premiumRecruitment && values['name'] != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          '${values['name']}',
                          style: const TextStyle(
                            color: profileMuted,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    if (premiumRecruitment)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Wrap(
                          spacing: 14,
                          runSpacing: 7,
                          children: [
                            for (final field in switch (widget.adapter.module) {
                              'interviews' => ['scheduled_at', 'venue'],
                              'offers' || 'joining' => [
                                'annual_ctc',
                                'deadline',
                                'joining_date',
                              ],
                              _ => ['applied_at'],
                            })
                              if (values[field] != null)
                                Text(
                                  '${fieldLabel(field)}: ${field == 'annual_ctc'
                                      ? '${values['currency'] ?? ''} ${money(values[field])}'
                                      : ['scheduled_at', 'applied_at', 'deadline'].contains(field)
                                      ? localTime(values[field])
                                      : values[field]}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: profileInk,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                          ],
                        ),
                      ),
                    Wrap(
                      spacing: 20,
                      runSpacing: 8,
                      children: [
                        if (values['status'] != null)
                          Status('${values['status']}'),
                        for (final col
                            in visible
                                .where(
                                  (c) => ![
                                    'name',
                                    'status',
                                    'title',
                                  ].contains(c.field),
                                )
                                .where((c) => c.field != 'full_name')
                                .take(3))
                          Text(
                            '${col.title}: ${col.value(row) ?? '—'}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12, color: muted),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
    }
    final nativeColumns = <TrinaColumn>[
      TrinaColumn(
        title: 'Select',
        field: '__select',
        type: TrinaColumnType.text(),
        readOnly: true,
        width: 54,
        minWidth: 54,
        frozen: TrinaColumnFrozen.start,
        enableSorting: false,
        enableFilterMenuItem: false,
        enableContextMenu: false,
        titleRenderer: (_) => Checkbox(
          semanticLabel: 'Select all records on this page',
          value:
              ids.isNotEmpty &&
              ids.every(
                (id) => selection.allMatching
                    ? !selection.excluded.contains(id)
                    : selection.ids.contains(id),
              ),
          onChanged: (value) {
            for (var i = 0; i < ids.length; i++) {
              selection.toggle(ids[i], value == true, i, ids);
            }
          },
        ),
        renderer: (cell) {
          final row = cell.row.data as T;
          final id = widget.adapter.rowId(row);
          return Checkbox(
            semanticLabel:
                'Select ${widget.adapter.values(row)['name'] ?? widget.adapter.values(row)['title'] ?? id}',
            value: selection.allMatching
                ? !selection.excluded.contains(id)
                : selection.ids.contains(id),
            onChanged: (value) => selection.toggle(
              id,
              value == true,
              ids.indexOf(id),
              ids,
              range: HardwareKeyboard.instance.isShiftPressed,
            ),
          );
        },
      ),
      for (final c in orderedColumns)
        TrinaColumn(
          title: c.title,
          textAlign: c.type == 'number'
              ? TrinaColumnTextAlign.end
              : TrinaColumnTextAlign.start,
          field: c.field,
          type: c.options != null
              ? TrinaColumnType.select(c.options!)
              : c.type == 'number'
              ? TrinaColumnType.number(
                  format: '#,##0.########',
                  applyFormatOnInit: false,
                )
              : TrinaColumnType.text(),
          readOnly:
              !c.editable ||
              !(widget.permissions?.editableFields.contains(c.field) ?? true),
          hide: hidden.contains(c.field),
          width: widths[c.field] ?? c.width,
          minWidth: 70,
          frozen: pins[c.field] == 'right'
              ? TrinaColumnFrozen.end
              : pins[c.field] == 'left' ||
                    pins[c.field] == null && c.field == 'name'
              ? TrinaColumnFrozen.start
              : TrinaColumnFrozen.none,
          enableSorting: c.sortable,
          enableRowChecked: false,
          enableFilterMenuItem: false,
          sort:
              (query['sorts'] as List? ?? []).any((s) => s['field'] == c.field)
              ? ((query['sorts'] as List).firstWhere(
                          (s) => s['field'] == c.field,
                        )['direction'] ==
                        'desc'
                    ? TrinaColumnSort.descending
                    : TrinaColumnSort.ascending)
              : TrinaColumnSort.none,
          titleRenderer: (ctx) {
            final sorts = query['sorts'] as List? ?? [];
            final index = sorts.indexWhere((s) => s['field'] == c.field);
            return Row(
              children: [
                Expanded(
                  child: Tooltip(
                    message:
                        c.tooltip ??
                        (c.sortable
                            ? '${c.title} · sort entire result set'
                            : c.title),
                    child:
                        c.headerBuilder?.call(context) ??
                        Text(
                          '${c.title}${index >= 0 ? ' ${index + 1}' : ''}',
                          overflow: TextOverflow.ellipsis,
                        ),
                  ),
                ),
                if (widget.controlledPage == null ||
                    widget.onControlledFilter != null)
                  IconButton(
                    tooltip: 'Filter ${c.title}',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 28,
                      minHeight: 28,
                    ),
                    onPressed: () => widget.onControlledFilter != null
                        ? widget.onControlledFilter!(c)
                        : filter(c),
                    icon: const Icon(Icons.filter_alt_outlined, size: 15),
                  ),
              ],
            );
          },
          renderer: (ctx) {
            final row = ctx.row.data as T;
            final value =
                edits[widget.adapter.rowId(row)]?['values']?[c.field] ??
                c.value(row);
            if (c.cellBuilder != null) return c.cellBuilder!(context, row);
            if (['status', 'verification', 'result'].contains(c.field)) {
              return Align(
                alignment: Alignment.centerLeft,
                child: Status(
                  widget.adapter.module == 'eligible' && value == 'pending'
                      ? 'Incomplete'
                      : '$value',
                ),
              );
            }
            if (c.field == 'name' || c.field == 'title') {
              return InkWell(
                onTap: () => previewRow(row),
                child: gridHighlighted('$value', query['q'] ?? ''),
              );
            }
            final display = value == null
                ? '—'
                : [
                    'annual_ctc',
                    'fixed_compensation',
                    'average_package',
                  ].contains(c.field)
                ? money(value)
                : c.type == 'date'
                ? localTime(value)
                : '$value';
            return Tooltip(
              message: '${value ?? 'Not recorded'}',
              child: Align(
                alignment: c.type == 'number'
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: gridHighlighted(display, query['q'] ?? ''),
              ),
            );
          },
        ),
      TrinaColumn(
        title: 'Actions',
        field: '__actions',
        type: TrinaColumnType.text(),
        readOnly: true,
        width: widget.actionsWidth,
        minWidth: 70,
        frozen: TrinaColumnFrozen.end,
        enableSorting: false,
        enableFilterMenuItem: false,
        renderer: (ctx) {
          final row = ctx.row.data as T;
          return Semantics(
            label: 'Record actions',
            explicitChildNodes: true,
            child:
                widget.rowActionsBuilder?.call(row) ??
                PopupMenuButton<String>(
                  tooltip: 'Row actions',
                  onSelected: (value) {
                    if (value == 'preview') {
                      previewRow(row);
                    } else if (value == 'company') {
                      context.go(
                        '/companies/${widget.adapter.values(row)['company_id']}',
                      );
                    } else if (value == 'workflow' &&
                        data!.workflow.isNotEmpty) {
                      context.go(data!.workflow);
                    } else {
                      for (final action in widget.actions) {
                        if (action.label == value) action.execute(row);
                      }
                    }
                  },
                  itemBuilder: (_) => [
                    if (widget.adapter.values(row)['company_id'] != null &&
                        api.can('companies.read'))
                      const PopupMenuItem(
                        value: 'company',
                        child: ListTile(
                          dense: true,
                          leading: Icon(Icons.business_outlined),
                          title: Text('Open Company 360'),
                        ),
                      ),
                    const PopupMenuItem(
                      value: 'preview',
                      child: ListTile(
                        dense: true,
                        leading: Icon(Icons.visibility_outlined),
                        title: Text('Quick preview'),
                      ),
                    ),
                    if (page.workflow.isNotEmpty)
                      const PopupMenuItem(
                        value: 'workflow',
                        child: ListTile(
                          dense: true,
                          leading: Icon(Icons.account_tree_outlined),
                          title: Text('Open workflow'),
                        ),
                      ),
                    for (final action in widget.actions)
                      if (action.allowed?.call(row) ?? true)
                        PopupMenuItem(
                          value: action.label,
                          child: ListTile(
                            dense: true,
                            leading: Icon(action.icon),
                            title: Text(action.label),
                          ),
                        ),
                  ],
                ),
          );
        },
      ),
    ];
    final nativeRows = [
      for (final row in page.rows)
        TrinaRow<T>(
          key: ValueKey(widget.adapter.rowId(row)),
          data: row,
          checked:
              (selection.allMatching &&
                  !selection.excluded.contains(widget.adapter.rowId(row))) ||
              selection.ids.contains(widget.adapter.rowId(row)),
          cells: {
            for (final c in orderedColumns)
              c.field: TrinaCell(
                value:
                    edits[widget.adapter.rowId(row)]?['values']?[c.field] ??
                    c.value(row) ??
                    '',
              ),
            '__actions': TrinaCell(value: ''),
            '__select': TrinaCell(value: ''),
          },
        ),
    ];
    return SizedBox(
      height:
          (page.rows.length *
                      (density == 'compact'
                          ? tokens.compactRow
                          : density == 'comfortable'
                          ? tokens.comfortableRow
                          : tokens.spaciousRow) +
                  96)
              .clamp(180, widget.embedded ? widget.maxEmbeddedHeight : 560)
              .toDouble(),
      child: TrinaGrid(
        key: ValueKey('$revision:$density:${hidden.join(',')}'),
        columns: nativeColumns,
        rows: nativeRows,
        columnGroups: !widget.showColumnGroups
            ? null
            : [
                for (final group in columns.map((c) => c.group).toSet())
                  TrinaColumnGroup(
                    title: group,
                    fields: [
                      for (final c in columns.where((c) => c.group == group))
                        c.field,
                    ],
                  ),
              ],
        onLoaded: (e) {
          manager = e.stateManager;
          manager!.setSortOnlyEvent(true);
        },
        onSorted: (e) => (widget.onControlledSort ?? sorted)(
          e.column.field,
          e.column.sort == TrinaColumnSort.ascending
              ? 'asc'
              : e.column.sort == TrinaColumnSort.descending
              ? 'desc'
              : 'none',
        ),
        onRowDoubleTap: (e) => previewRow(e.row.data as T),
        onRowChecked: (e) {
          if (e.isAll) {
            for (int i = 0; i < ids.length; i++) {
              selection.toggle(ids[i], e.isChecked == true, i, ids);
            }
          } else if (e.rowIdx != null) {
            selection.toggle(
              widget.adapter.rowId(e.row!.data as T),
              e.isChecked == true,
              e.rowIdx!,
              ids,
              range: HardwareKeyboard.instance.isShiftPressed,
            );
          }
        },
        onChanged: (e) {
          final row = e.row.data as T;
          final id = widget.adapter.rowId(row);
          setState(() {
            final changes = edits.putIfAbsent(
              id,
              () => {
                'version': widget.adapter.values(row)['record_version'],
                'values': <String, dynamic>{},
              },
            );
            changes['values'][e.column.field] = e.value;
          });
        },
        configuration: TrinaGridConfiguration(
          shortcut: PlacementGridShortcuts(
            actions: {
              ...TrinaGridShortcut.defaultActions,
              const SingleActivator(
                LogicalKeyboardKey.keyF,
                control: true,
              ): PlacementGridCallbackShortcut(
                () => searchFocus.requestFocus(),
              ),
              const SingleActivator(
                LogicalKeyboardKey.keyF,
                meta: true,
              ): PlacementGridCallbackShortcut(
                () => searchFocus.requestFocus(),
              ),
              const SingleActivator(
                LogicalKeyboardKey.keyS,
                control: true,
              ): PlacementGridCallbackShortcut(
                () => edits.isEmpty ? saveView() : review(),
              ),
              const SingleActivator(
                LogicalKeyboardKey.keyS,
                meta: true,
              ): PlacementGridCallbackShortcut(
                () => edits.isEmpty ? saveView() : review(),
              ),
              const SingleActivator(
                LogicalKeyboardKey.keyK,
                control: true,
              ): PlacementGridCallbackShortcut(
                () => openWorkspaceCommands(
                  context,
                  context
                          .findAncestorStateOfType<_AppShellState>()
                          ?.destinations ??
                      [],
                ),
              ),
              const SingleActivator(
                LogicalKeyboardKey.keyK,
                meta: true,
              ): PlacementGridCallbackShortcut(
                () => openWorkspaceCommands(
                  context,
                  context
                          .findAncestorStateOfType<_AppShellState>()
                          ?.destinations ??
                      [],
                ),
              ),
            },
          ),
          style: TrinaGridStyleConfig(
            rowHeight:
                (density == 'compact'
                    ? tokens.compactRow
                    : density == 'comfortable'
                    ? tokens.comfortableRow
                    : tokens.spaciousRow) *
                MediaQuery.textScalerOf(context).scale(1).clamp(1, 2.0),
            columnHeight: 44,
            enableCellBorderVertical: false,
            enableRowHoverColor: true,
            gridBorderColor: const Color(0xFFE1E7F0),
            borderColor: const Color(0xFFEDF0F5),
            gridBackgroundColor: Colors.white,
            oddRowColor: const Color(0xFFFAFBFE),
            evenRowColor: Colors.white,
            activatedColor: const Color(0xFFEAF0FF),
            rowHoveredColor: const Color(0xFFF4F7FF),
            activatedBorderColor: blue,
            columnTextStyle: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: navy,
            ),
            cellTextStyle: const TextStyle(fontSize: 13, color: navy),
            cellColorInReadOnlyState: Colors.transparent,
          ),
        ),
      ),
    );
  }

  void previewRow(T row) {
    if (widget.onPreview != null) {
      widget.onPreview!(row);
      return;
    }
    final values = widget.adapter.values(row);
    if (values['student_id'] != null) {
      workspaceNavigation.remember(
        '/students/${values['student_id']}',
        values['name'] ?? 'Student record',
      );
      showStudentGridPreview(context, '${values['student_id']}');
    } else {
      showGridRecordPreview(
        context,
        data!.title,
        values,
        widget.adapter.module,
      );
    }
  }

  Future<void> editMobile(T row) async {
    final editable = columns.where((c) => c.editable).toList();
    final values = await gridMobileEdit(context, editable, row);
    if (values == null) return;
    setState(
      () => edits[widget.adapter.rowId(row)] = {
        'version': widget.adapter.values(row)['record_version'],
        'values': values,
      },
    );
  }

  Future<void> mobileGridCommand(String value) async {
    if (value == 'filters') {
      final result = await gridAdvancedFilters(
        context,
        columns,
        query['filters'],
        count: (expression, cancellation) async => (await widget.adapter.fetch({
          ...query,
          'filters': expression,
          'page': 1,
          'size': 1,
        }, cancellation)).total,
      );
      if (result != null) await change(() => query['filters'] = result);
    } else if (value == 'sort') {
      final sorts = await gridSortBuilder(
        context,
        columns,
        List<dynamic>.from(query['sorts'] ?? []),
      );
      if (sorts != null) await change(() => query['sorts'] = sorts);
    } else if (value == 'columns') {
      final changed = await gridColumnSettings(
        context,
        columns,
        hidden,
        widths,
        pins,
        order,
      );
      if (changed == true && mounted) setState(() => revision++);
    } else if (value == 'save') {
      await saveView(named: true);
    } else if (value == 'layout') {
      await saveView();
    } else if (value == 'all') {
      await selectAllMatching();
    } else if (value == 'clear') {
      selection.clear();
    } else if (value == 'csv' || value == 'xlsx') {
      await exportSelection(value);
    } else if (value == 'status') {
      await bulkStatus();
    } else if (value == 'shortlist') {
      await shortlist();
    } else if (value == 'communicate') {
      await communicate();
    } else if (value.startsWith('view:')) {
      restore(
        Map<String, dynamic>.from(
          views['items'][int.parse(value.substring(5))]['layout'],
        ),
      );
    } else if (value.startsWith('size:')) {
      await change(() => query['size'] = int.parse(value.substring(5)));
    } else if (value.startsWith('group:')) {
      await change(() {
        query['group'] = value.substring(6).isEmpty ? null : value.substring(6);
        query.remove('group_value');
      });
    }
  }

  bool get premiumRecruitment =>
      !widget.embedded &&
      [
        'applications',
        'interviews',
        'offers',
        'joining',
      ].contains(widget.adapter.module);

  String get recruitmentTitle => switch (widget.adapter.module) {
    'interviews' => 'Scheduled Interviews',
    'offers' || 'joining' => 'Offers & joining',
    _ => 'Applications',
  };

  IconData get recruitmentIcon => switch (widget.adapter.module) {
    'interviews' => Icons.event_available_outlined,
    'offers' || 'joining' => Icons.handshake_outlined,
    _ => Icons.assignment_outlined,
  };

  Widget workspaceHeading(String title, String subtitle, {Widget? action}) =>
      premiumRecruitment
      ? RecruitmentHeading(
          recruitmentTitle,
          switch (widget.adapter.module) {
            'interviews' => 'Stay prepared for every interview. Track appointments, attendance and results.',
            'offers' || 'joining' => 'Your next chapter starts here. Track offers, decisions and joining milestones.',
            _ => 'Follow every opportunity from application to selection.',
          },
          icon: recruitmentIcon,
          action: action,
        )
      : Heading(title, subtitle, action: action);

  Widget mobileRecruitmentHeader(Widget child) => premiumRecruitment
      ? Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFFEAF1FF), Color(0xFFF3EEFF)],
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: profileBorder),
          ),
          child: child,
        )
      : child;

  Widget mobileManagementGrid() => Padding(
    padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (edits.isNotEmpty)
          MaterialBanner(
            content: Text('${edits.length} rows with unsaved changes'),
            actions: [
              TextButton(
                onPressed: () => setState(() => edits.clear()),
                child: const Text('Discard'),
              ),
              FilledButton(
                onPressed: review,
                child: const Text('Review & save'),
              ),
            ],
          ),
        mobileRecruitmentHeader(
          Row(
            children: [
              Expanded(
                child: Text(
                  premiumRecruitment
                      ? recruitmentTitle
                      : data?.title ?? fieldLabel(widget.adapter.module),
                  style: premiumRecruitment
                      ? const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          color: profileInk,
                        )
                      : Theme.of(context).textTheme.headlineSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (data?.workflow.isNotEmpty ?? false)
                IconButton(
                  tooltip: 'Manage records',
                  onPressed: () => context.go(data!.workflow),
                  icon: const Icon(Icons.open_in_new),
                ),
              PopupMenuButton<String>(
                tooltip: 'List tools',
                onSelected: mobileGridCommand,
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'sort', child: Text('Sort')),
                  const PopupMenuItem(
                    value: 'columns',
                    child: Text('Columns / layout'),
                  ),
                  const PopupMenuItem(value: 'save', child: Text('Save view')),
                  const PopupMenuItem(
                    value: 'layout',
                    child: Text('Save layout'),
                  ),
                  for (
                    var i = 0;
                    i < (views?['items'] as List? ?? []).length;
                    i++
                  )
                    PopupMenuItem(
                      value: 'view:$i',
                      child: Text('View: ${views['items'][i]['name']}'),
                    ),
                  for (final size in [25, 50, 100])
                    PopupMenuItem(
                      value: 'size:$size',
                      child: Text('$size records per page'),
                    ),
                  const PopupMenuItem(
                    value: 'group:',
                    child: Text('No grouping'),
                  ),
                  for (final c in columns.where(
                    (c) => [
                      'department',
                      'batch',
                      'company',
                      'currency',
                      'drive',
                      'status',
                      'verification',
                      'result',
                    ].contains(c.field),
                  ))
                    PopupMenuItem(
                      value: 'group:${c.field}',
                      child: Text('Group by ${c.title}'),
                    ),
                  const PopupMenuItem(
                    value: 'all',
                    child: Text('Select all matching'),
                  ),
                  if (selection.count > 0)
                    const PopupMenuItem(
                      value: 'clear',
                      child: Text('Clear selection'),
                    ),
                  if ((data?.exportAllowed ?? false) &&
                      (widget.permissions?.canExport ?? true)) ...const [
                    PopupMenuItem(value: 'csv', child: Text('Export CSV')),
                    PopupMenuItem(value: 'xlsx', child: Text('Export Excel')),
                  ],
                  if (selection.count > 0 &&
                      columns.any((c) => c.field == 'status' && c.editable))
                    const PopupMenuItem(
                      value: 'status',
                      child: Text('Change selected status'),
                    ),
                  if (selection.count > 0 &&
                      widget.adapter.module == 'eligible')
                    const PopupMenuItem(
                      value: 'shortlist',
                      child: Text('Shortlist selected'),
                    ),
                  if (selection.count > 0 &&
                      columns.any((c) => c.field == 'drive_id') &&
                      api.can('companies.write'))
                    const PopupMenuItem(
                      value: 'communicate',
                      child: Text('Communicate with selected'),
                    ),
                ],
              ),
            ],
          ),
        ),
        if (premiumRecruitment && data != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                profileTag('${data!.total} matching records'),
                profileTag(
                  '${data!.rows.length} on this page',
                  color: const Color(0xFF7444F4),
                ),
              ],
            ),
          ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: search,
                decoration: const InputDecoration(
                  labelText: 'Search records',
                  prefixIcon: Icon(Icons.search, size: 20),
                ),
                onChanged: (value) {
                  debounce?.cancel();
                  cancellation?.cancel();
                  debounce = Timer(
                    const Duration(milliseconds: 350),
                    () => change(() => query['q'] = value),
                  );
                },
              ),
            ),
            IconButton(
              tooltip: 'Filters',
              onPressed: () => mobileGridCommand('filters'),
              icon: Badge(
                isLabelVisible: query['filters'] != null,
                child: const Icon(Icons.tune),
              ),
            ),
            IconButton(
              tooltip: 'Refresh',
              onPressed: () => fetch(force: true),
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (query['filters'] != null)
          gridActiveFilterChips(
            query['filters'],
            (value) => change(() {
              if (value == null) {
                query.remove('filters');
              } else {
                query['filters'] = value;
              }
            }),
          ),
        if (selection.count > 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              '${selection.count} records selected',
              style: const TextStyle(fontSize: 12, color: blue),
            ),
          ),
        if (loading) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: error != null
              ? Center(child: Text(error!))
              : data == null
              ? const ContentSkeleton()
              : data!.rows.isEmpty
              ? const Empty(
                  'No matching records',
                  'Try another search or filter.',
                )
              : LayoutBuilder(
                  builder: (_, box) => table(true, mobileHeight: box.maxHeight),
                ),
        ),
        SafeArea(
          top: false,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${data?.total ?? 0} records · Page ${query['page']}',
                  style: const TextStyle(fontSize: 12, color: muted),
                ),
              ),
              IconButton(
                tooltip: 'Previous page',
                onPressed: query['page'] > 1
                    ? () => change(() => query['page']--, resetPage: false)
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: 'Next page',
                onPressed:
                    data != null && query['page'] * query['size'] < data!.total
                    ? () => change(() => query['page']++, resetPage: false)
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget reportToolbar(bool mobile) => Wrap(
    alignment: WrapAlignment.end,
    spacing: 8,
    runSpacing: 8,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      SizedBox(
        width: mobile ? double.infinity : 260,
        child: TextField(
          controller: search,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search, size: 17),
            hintText: 'Search company or group...',
            isDense: true,
          ),
          onChanged: (value) {
            debounce?.cancel();
            cancellation?.cancel();
            debounce = Timer(
              const Duration(milliseconds: 350),
              () => change(() => query['q'] = value),
            );
          },
        ),
      ),
      if (supportsAcademicFilters)
        OutlinedButton.icon(
          onPressed: academicRules,
          icon: const Icon(Icons.school_outlined, size: 16),
          label: const Text('Academic rules'),
        ),
      OutlinedButton.icon(
        onPressed: () async {
          final value = await gridAdvancedFilters(
            context,
            columns,
            query['filters'],
            count: (expression, cancellation) async =>
                (await widget.adapter.fetch({
                  ...query,
                  'filters': expression,
                  'page': 1,
                  'size': 1,
                }, cancellation)).total,
          );
          if (value != null) change(() => query['filters'] = value);
        },
        icon: const Icon(Icons.filter_alt_outlined, size: 16),
        label: Text(query['filters'] == null ? 'Filters' : 'Filters •'),
      ),
      OutlinedButton.icon(
        onPressed: () =>
            gridColumnSettings(
              context,
              columns,
              hidden,
              widths,
              pins,
              order,
            ).then((changed) {
              if (changed == true) setState(() => revision++);
            }),
        icon: const Icon(Icons.view_column_outlined, size: 16),
        label: const Text('Columns'),
      ),
      OutlinedButton.icon(
        onPressed: () => saveView(named: true),
        icon: const Icon(Icons.bookmark_outline, size: 16),
        label: const Text('Save view'),
      ),
    ],
  );
  Widget reportFooter() {
    final current = query['page'] as int,
        size = query['size'] as int,
        total = data!.total;
    final pages = math.max(1, (total / size).ceil());
    final start = math.max(1, math.min(current - 2, pages - 4));
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Showing ${total == 0 ? 0 : (current - 1) * size + 1}–${math.min(current * size, total)} of $total records',
            style: const TextStyle(fontSize: 12, color: muted),
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            children: [
              SizedBox(
                width: 116,
                child: DropdownButtonFormField<int>(
                  initialValue: size,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                  ),
                  items: [
                    for (final value in [10, 25, 50])
                      DropdownMenuItem(
                        value: value,
                        child: Text(
                          '$value per page',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) change(() => query['size'] = value);
                  },
                ),
              ),
              IconButton(
                tooltip: 'Previous page',
                onPressed: current > 1
                    ? () => change(() => query['page']--, resetPage: false)
                    : null,
                icon: const Icon(Icons.chevron_left, size: 18),
              ),
              for (var p = start; p <= math.min(start + 4, pages); p++)
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(30, 32),
                    padding: EdgeInsets.zero,
                    backgroundColor: p == current
                        ? const Color(0xFFE8F0FF)
                        : null,
                  ),
                  onPressed: () =>
                      change(() => query['page'] = p, resetPage: false),
                  child: Text('$p'),
                ),
              if (start + 4 < pages) ...[
                const Text('…'),
                TextButton(
                  onPressed: () =>
                      change(() => query['page'] = pages, resetPage: false),
                  child: Text('$pages'),
                ),
              ],
              IconButton(
                tooltip: 'Next page',
                onPressed: current < pages
                    ? () => change(() => query['page']++, resetPage: false)
                    : null,
                icon: const Icon(Icons.chevron_right, size: 18),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mobile =
        MediaQuery.sizeOf(context).width < 700 ||
        MediaQuery.textScalerOf(context).scale(1) >= 1.3;
    if (widget.controlledPage != null) {
      return Column(
        children: [
          if (edits.isNotEmpty)
            MaterialBanner(
              content: Text('${edits.length} rows with unsaved changes'),
              actions: [
                TextButton(
                  onPressed: () => setState(() => edits.clear()),
                  child: const Text('Discard'),
                ),
                FilledButton(
                  onPressed: review,
                  child: const Text('Review & save'),
                ),
              ],
            ),
          table(mobile),
        ],
      );
    }
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!widget.embedded)
          workspaceHeading(
            data?.title ?? fieldLabel(widget.adapter.module),
            'Search, filter and act on the complete authorized result set.',
            action: Wrap(
              spacing: 6,
              children: [
                IconButton(
                  tooltip: 'Refresh records',
                  onPressed: () => change(() => cache.clear()),
                  icon: const Icon(Icons.refresh),
                ),
                if (data?.workflow.isNotEmpty ?? false)
                  OutlinedButton.icon(
                    onPressed: () => context.go(data!.workflow),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('Manage / workflow'),
                  ),
              ],
            ),
          ),
        if (premiumRecruitment && data != null)
          RecruitmentSummary(
            kind: widget.adapter.module == 'joining'
                ? 'offers'
                : widget.adapter.module,
            data: {
              'total': data!.total,
              'items': data!.rows.map(widget.adapter.values).toList(),
            },
          ),
        Card(
          shape: premiumRecruitment
              ? RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: profileBorder),
                )
              : null,
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.reportPresentation)
                  reportToolbar(mobile)
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: mobile ? double.infinity : 300,
                        child: TextField(
                          controller: search,
                          decoration: InputDecoration(
                            labelText: 'Search records',
                            isDense: true,
                            hintText:
                                'Search ${data?.title.toLowerCase() ?? 'records'}',
                            prefixIcon: const Icon(Icons.search, size: 18),
                            suffixIcon: IconButton(
                              tooltip: 'Clear search',
                              onPressed: () {
                                search.clear();
                                change(() => query.remove('q'));
                              },
                              icon: const Icon(Icons.close, size: 16),
                            ),
                          ),
                          onChanged: (value) {
                            debounce?.cancel();
                            cancellation?.cancel();
                            debounce = Timer(
                              const Duration(milliseconds: 350),
                              () {
                                change(() {
                                  query['q'] = value;
                                  if (value.isNotEmpty) {
                                    recent.remove(value);
                                    recent.insert(0, value);
                                    if (recent.length > 8) recent.removeLast();
                                  }
                                });
                              },
                            );
                          },
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () =>
                            gridSortBuilder(
                              context,
                              columns,
                              List<dynamic>.from(query['sorts'] ?? []),
                            ).then((sorts) {
                              if (sorts != null) {
                                change(() => query['sorts'] = sorts);
                              }
                            }),
                        icon: const Icon(Icons.sort, size: 16),
                        label: const Text('Sort'),
                      ),
                      if (supportsAcademicFilters)
                        OutlinedButton.icon(
                          onPressed: academicRules,
                          icon: const Icon(Icons.school_outlined, size: 16),
                          label: const Text('Academic rules'),
                        ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final value = await gridAdvancedFilters(
                            context,
                            columns,
                            query['filters'],
                            count: (expression, cancellation) async =>
                                (await widget.adapter.fetch({
                                  ...query,
                                  'filters': expression,
                                  'page': 1,
                                  'size': 1,
                                }, cancellation)).total,
                          );
                          if (value != null) {
                            change(() => query['filters'] = value);
                          }
                        },
                        icon: const Icon(Icons.filter_alt_outlined, size: 16),
                        label: const Text('Filters'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () =>
                            gridColumnSettings(
                              context,
                              columns,
                              hidden,
                              widths,
                              pins,
                              order,
                            ).then((changed) {
                              if (changed == true) setState(() => revision++);
                            }),
                        icon: const Icon(Icons.view_column_outlined, size: 16),
                        label: const Text('Columns'),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Row density',
                        onSelected: (v) => setState(() => density = v),
                        itemBuilder: (_) => [
                          for (final d in [
                            'compact',
                            'comfortable',
                            'spacious',
                          ])
                            PopupMenuItem(value: d, child: Text(fieldLabel(d))),
                        ],
                        child: const Padding(
                          padding: EdgeInsets.all(10),
                          child: Icon(Icons.density_small, size: 18),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Approved aggregate',
                        icon: const Icon(Icons.functions, size: 18),
                        onPressed: () async {
                          await showEditor(
                            context,
                            'Add aggregate',
                            [
                              FieldSpec(
                                'field',
                                'Field',
                                required: true,
                                options: {
                                  for (final c in columns) c.field: c.title,
                                },
                              ),
                              const FieldSpec(
                                'function',
                                'Function',
                                required: true,
                                options: {
                                  'count': 'Recorded count',
                                  'distinct': 'Distinct count',
                                  'sum': 'Sum',
                                  'average': 'Average',
                                  'minimum': 'Minimum',
                                  'maximum': 'Maximum',
                                },
                              ),
                            ],
                            {'function': 'count'},
                            (values) async {
                              change(() {
                                query['aggregates'] = [
                                  ...List<Map<String, dynamic>>.from(
                                    query['aggregates'] ?? [],
                                  ),
                                  values,
                                ];
                              });
                              return {};
                            },
                          );
                        },
                      ),
                      if ((query['aggregates'] as List? ?? []).isNotEmpty)
                        TextButton(
                          onPressed: () =>
                              change(() => query.remove('aggregates')),
                          child: const Text('Clear aggregates'),
                        ),
                      PopupMenuButton<String>(
                        tooltip: 'Group entire result set',
                        onSelected: (v) => change(() {
                          query['group'] = v.isEmpty ? null : v;
                          query.remove('group_value');
                        }),
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: '',
                            child: Text('No grouping'),
                          ),
                          for (final c in columns.where(
                            (c) => [
                              'department',
                              'batch',
                              'company',
                              'currency',
                              'drive',
                              'status',
                              'verification',
                              'result',
                            ].contains(c.field),
                          ))
                            PopupMenuItem(
                              value: c.field,
                              child: Text('Group by ${c.title}'),
                            ),
                        ],
                        child: const Padding(
                          padding: EdgeInsets.all(10),
                          child: Icon(Icons.account_tree_outlined, size: 18),
                        ),
                      ),
                      PopupMenuButton<dynamic>(
                        tooltip: 'Saved views and recent searches',
                        onSelected: (value) {
                          if (value is Map) {
                            restore(Map<String, dynamic>.from(value['layout']));
                          } else {
                            search.text = '$value';
                            change(() => query['q'] = '$value');
                          }
                        },
                        itemBuilder: (_) => [
                          for (final v in views?['items'] ?? [])
                            PopupMenuItem(
                              value: v,
                              child: Text(
                                '${v['name']}${v['shared'] == true ? ' · shared' : ''}',
                              ),
                            ),
                          for (final s in recent)
                            PopupMenuItem(value: s, child: Text('Search: $s')),
                        ],
                        child: const Padding(
                          padding: EdgeInsets.all(10),
                          child: Icon(Icons.bookmarks_outlined, size: 18),
                        ),
                      ),
                      TextButton(
                        onPressed: () => saveView(),
                        child: const Text('Save layout'),
                      ),
                      TextButton(
                        onPressed: () => saveView(named: true),
                        child: const Text('Save view'),
                      ),
                      IconButton(
                        tooltip: 'Restore defaults',
                        onPressed: () => setState(() {
                          manager = null;
                          order.clear();
                          widths.clear();
                          pins.clear();
                          hidden
                            ..clear()
                            ..addAll(
                              columns
                                  .where((c) => c.hidden)
                                  .map((c) => c.field),
                            );
                          density = 'compact';
                          revision++;
                        }),
                        icon: const Icon(Icons.restart_alt, size: 18),
                      ),
                    ],
                  ),
                if (query['filters'] != null ||
                    query['top'] != null ||
                    query['q'] != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (query['q'] != null)
                          InputChip(
                            label: Text('Search: ${query['q']}'),
                            onDeleted: () => change(() {
                              query.remove('q');
                              search.clear();
                            }),
                          ),
                        if (query['filters'] != null)
                          gridActiveFilterChips(
                            query['filters'],
                            (value) => change(() {
                              if (value == null) {
                                query.remove('filters');
                              } else {
                                query['filters'] = value;
                              }
                            }),
                          ),
                        if (query['top'] != null)
                          InputChip(
                            label: Text(
                              'Top ${query['top']['n']} · ${query['top']['field']}',
                            ),
                            onDeleted: () => change(() => query.remove('top')),
                          ),
                        TextButton(
                          onPressed: () => change(() {
                            query.remove('q');
                            query.remove('filters');
                            query.remove('top');
                            search.clear();
                          }),
                          child: const Text('Clear all'),
                        ),
                      ],
                    ),
                  ),
                if (selection.count > 0)
                  Container(
                    margin: const EdgeInsets.symmetric(vertical: 10),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEDF2FF),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${selection.count} records selected',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        if ((data?.exportAllowed ?? false) &&
                            (widget.permissions?.canExport ?? true)) ...[
                          TextButton(
                            onPressed: () => exportSelection('xlsx'),
                            child: const Text('Excel'),
                          ),
                          TextButton(
                            onPressed: () => exportSelection('csv'),
                            child: const Text('CSV'),
                          ),
                        ],
                        if (columns.any(
                          (c) => c.field == 'status' && c.editable,
                        ))
                          TextButton(
                            onPressed: bulkStatus,
                            child: const Text('Change status'),
                          ),
                        if (widget.adapter.module == 'eligible')
                          TextButton(
                            onPressed: shortlist,
                            child: const Text('Shortlist'),
                          ),
                        if (columns.any((c) => c.field == 'drive_id') &&
                            api.can('companies.write'))
                          TextButton(
                            onPressed: communicate,
                            child: const Text('Prepare notification'),
                          ),
                        TextButton(
                          onPressed: selection.clear,
                          child: const Text('Clear selection'),
                        ),
                      ],
                    ),
                  ),
                if (edits.isNotEmpty)
                  MaterialBanner(
                    content: Text('${edits.length} rows with unsaved changes'),
                    actions: [
                      TextButton(
                        onPressed: () {
                          edits.clear();
                          fetch(force: true);
                        },
                        child: const Text('Discard'),
                      ),
                      FilledButton(
                        onPressed: () => review(),
                        child: const Text('Review & save'),
                      ),
                    ],
                  ),
                if (loading) const LinearProgressIndicator(minHeight: 2),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        Text(error!),
                        TextButton(
                          onPressed: () => fetch(force: true),
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                if (data != null) ...[
                  if (!widget.reportPresentation)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Wrap(
                        spacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${data!.total} matching records${query['group_value'] != null ? ' · selected group' : ''}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 12,
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              final ids = data!.rows
                                  .map(widget.adapter.rowId)
                                  .toList();
                              for (int i = 0; i < ids.length; i++) {
                                selection.toggle(ids[i], true, i, ids);
                              }
                            },
                            child: const Text('Select visible page'),
                          ),
                          TextButton(
                            onPressed: selectAllMatching,
                            child: Text('Select all ${data!.total} matching'),
                          ),
                          if ((query['sorts'] as List? ?? []).isNotEmpty)
                            Text(
                              (query['sorts'] as List)
                                  .map((s) => '${s['field']} ${s['direction']}')
                                  .join(' · '),
                              style: const TextStyle(
                                fontSize: 11,
                                color: muted,
                              ),
                            ),
                        ],
                      ),
                    ),
                  if (data!.groups.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final group in data!.groups)
                          FilterChip(
                            label: Text(
                              '${group['value'] ?? 'Unassigned'} · ${group['count']}${group.entries.where((e) => !['value', 'count'].contains(e.key)).map((e) => ' · ${fieldLabel(e.key)}: ${e.value ?? '—'}').join()}',
                            ),
                            selected:
                                query['group_value'] ==
                                '${group['value'] ?? '__null__'}',
                            onSelected: query['group'] == null
                                ? null
                                : (v) => change(() {
                                    v
                                        ? query['group_value'] =
                                              '${group['value'] ?? '__null__'}'
                                        : query.remove('group_value');
                                  }),
                          ),
                      ],
                    ),
                  if (data!.rows.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Empty(
                        'No matching records',
                        'Clear filters or use the management workflow to create records.',
                      ),
                    )
                  else
                    IgnorePointer(ignoring: loading, child: table(mobile)),
                  if (widget.reportPresentation)
                    reportFooter()
                  else
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Page ${query['page']} · ${data!.total} records',
                            style: const TextStyle(fontSize: 12, color: muted),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Previous page',
                          onPressed: query['page'] > 1
                              ? () => change(
                                  () => query['page']--,
                                  resetPage: false,
                                )
                              : null,
                          icon: const Icon(Icons.chevron_left),
                        ),
                        IconButton(
                          tooltip: 'Next page',
                          onPressed: query['page'] * query['size'] < data!.total
                              ? () => change(
                                  () => query['page']++,
                                  resetPage: false,
                                )
                              : null,
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
    if (mobile && !widget.embedded) return mobileManagementGrid();
    return widget.embedded
        ? content
        : ListView(
            padding: EdgeInsets.all(mobile ? 14 : 24),
            children: [content],
          );
  }
}

class EnterpriseModulePage extends StatelessWidget {
  final String module;
  final Map<String, dynamic> initialQuery;
  const EnterpriseModulePage({
    super.key,
    required this.module,
    this.initialQuery = const {},
  });
  @override
  Widget build(BuildContext context) => PlacementDataGrid<Map<String, dynamic>>(
    key: ValueKey('$module:$initialQuery'),
    adapter: HttpGridDataSourceAdapter(module),
    initialQuery: initialQuery,
  );
}
