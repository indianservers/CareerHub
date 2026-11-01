part of '../../main.dart';

const poolRoot = '/v1/pool';

class PoolGridAdapter extends GridDataSourceAdapter<Map<String, dynamic>> {
  @override
  final String module;
  PoolGridAdapter(this.module);
  @override
  String rowId(Map<String, dynamic> row) => '${row['id']}';
  @override
  Map<String, dynamic> values(Map<String, dynamic> row) => row;
  @override
  Future<GridPage<Map<String, dynamic>>> fetch(
    Map<String, dynamic> query,
    CancelToken cancellation,
  ) => throw StateError('Pool workspace owns server pagination');
  @override
  Future<dynamic> loadViews() async => <dynamic>[];
  @override
  Future<dynamic> command(String path, Map<String, dynamic> data) =>
      throw StateError('Use the scoped pool workspace actions');
}

class PoolWorkspace extends StatefulWidget {
  final String mode;
  const PoolWorkspace({super.key, this.mode = 'drives'});
  @override
  State<PoolWorkspace> createState() => _PoolWorkspaceState();
}

class _PoolWorkspaceState extends State<PoolWorkspace> {
  void updatePool(VoidCallback change) => setState(change);
  Map<String, dynamic>? data;
  Map<String, dynamic> catalog = {};
  String? error;
  String search = '', view = 'list';
  final externalSearchController = TextEditingController();
  final applicationSearchController = TextEditingController();
  String applicationView = 'cards';
  int applicationTrendMonths = 6;
  String externalGroup = 'college';
  final externalCollapsed = <String>{};
  bool externalTip = true;
  final externalSelection = <String>{};
  bool poolDescending = false;
  bool poolCompact = true;
  String poolSort = 'scheduled_at';
  final poolSelection = <String>{};
  final poolColumns = <String>{
    'company',
    'applications',
    'placed',
    'package',
    'status',
    'date',
  };
  int page = 1, generation = 0;
  Timer? debounce;
  bool busy = false;
  final filters = <String, dynamic>{};
  Map<String, dynamic>? metrics;
  String get endpoint => switch (widget.mode) {
    'external' => 'external-candidates',
    'applications' || 'pipeline' => 'applications',
    'analytics' => 'analytics',
    'form-analytics' => 'form-analytics',
    'campaigns' => 'campaigns',
    'forms' || 'templates' || 'published' || 'responses' => 'forms',
    _ => 'drives',
  };
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(PoolWorkspace old) {
    super.didUpdateWidget(old);
    if (old.mode != widget.mode) {
      page = 1;
      search = '';
      externalSearchController.clear();
      applicationSearchController.clear();
      filters.clear();
      metrics = null;
      data = null;
      load();
    }
  }

  @override
  void dispose() {
    debounce?.cancel();
    externalSearchController.dispose();
    applicationSearchController.dispose();
    generation++;
    super.dispose();
  }

  Future<void> load() async {
    final ticket = ++generation;
    try {
      final results = await Future.wait([
        api.request(
          '$poolRoot/$endpoint',
          query: endpoint.endsWith('analytics')
              ? null
              : {
                  'page': page,
                  'size': 25,
                  ...filters,
                  if (widget.mode == 'published') 'published': true,
                  if (search.isNotEmpty &&
                      [
                        'drives',
                        'external-candidates',
                        'applications',
                      ].contains(endpoint))
                    'q': search,
                },
        ),
        api.request('$poolRoot/catalog'),
        if (api.can('reports.read') && widget.mode == 'forms')
          api.request('$poolRoot/form-analytics'),
        if (api.can('reports.read') && widget.mode == 'drives')
          api.request('$poolRoot/analytics'),
      ]);
      if (!mounted || ticket != generation) return;
      setState(() {
        data = results[0] is List
            ? {'items': results[0], 'total': (results[0] as List).length}
            : Map<String, dynamic>.from(results[0]);
        catalog = Map<String, dynamic>.from(results[1]);
        if (results.length > 2) metrics = Map<String, dynamic>.from(results[2]);
        error = null;
      });
    } catch (e) {
      if (mounted && ticket == generation) {
        setState(
          () => error = e is DioException && e.response?.statusCode == 403
              ? 'You do not have permission to view this workspace.'
              : errorText(e),
        );
      }
    }
  }

  Future<void> action(Future<void> Function() task) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await task();
      await load();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String get title => switch (widget.mode) {
    'external' => 'External Students',
    'applications' => 'Drive Applications',
    'pipeline' => 'Selection Pipeline',
    'analytics' => 'Pool Recruitment Analytics',
    'forms' => 'Forms Dashboard',
    'templates' => 'Form Templates',
    'published' => 'Published Forms',
    'responses' => 'Form Responses',
    'campaigns' => 'Registration Campaigns',
    'form-analytics' => 'Forms Analytics',
    _ => 'Pool Campus Drives',
  };

  bool get formMode =>
      ['forms', 'templates', 'published', 'responses'].contains(widget.mode);
  Future<void> openRecord(Map row) async {
    if (widget.mode == 'external') {
      await showProfile(row);
      return;
    }
    if (widget.mode == 'campaigns') {
      await poolShare(context, '${row['public_path']}');
      return;
    }
    if (formMode) {
      if (widget.mode == 'responses') {
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) =>
                PoolResponses(formId: '${row['id']}', title: '${row['title']}'),
          ),
        );
        return;
      }
      final detail = await api.request('$poolRoot/forms/${row['id']}');
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => PoolFormBuilder(
            catalog: catalog,
            existing: Map<String, dynamic>.from(detail),
          ),
        ),
      );
      await load();
    }
  }

  Widget formAnalytics() {
    final values = data!;
    final byForm = Map<String, dynamic>.from(
      values['responses_by_form'] as Map? ?? {},
    );
    final seconds = values['average_completion_seconds'] as num?;
    return ListView(
      padding: UiLayout.pagePadding(context),
      children: [
        ResponsiveKpiGrid(
          children: [
            for (final key in [
              'total_forms',
              'published_forms',
              'draft_forms',
              'responses',
            ])
              CompactKpiCard(
                label: fieldLabel(key),
                value: '${values[key] ?? 0}',
              ),
          ],
        ),
        const SizedBox(height: 12),
        Panel(
          'Completion',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                seconds == null
                    ? 'No timed responses yet'
                    : 'Average completion: ${seconds.round()} seconds',
              ),
              const SizedBox(height: 8),
              const Text(
                'Completion rate is unavailable until form starts are measured.',
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Panel(
          'Responses by form',
          child: Column(
            children: [
              if (byForm.isEmpty) const Text('No responses yet.'),
              for (final entry in byForm.entries)
                ListTile(
                  title: Text(
                    'Form ${entry.key}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Text('${entry.value}'),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> mobileRecordAction(String value, Map row) async {
    if (value == 'stage') {
      await advance(row);
      return;
    }
    if (value == 'open' && widget.mode == 'external') {
      await showProfile(row);
      return;
    }
    await action(() async {
      if (value == 'open') {
        await openRecord(row);
      } else if (value == 'stage') {
        await advance(row);
      } else if (value == 'share') {
        await poolShare(
          context,
          formMode
              ? '/public/forms/${row['public_token']}'
              : '/public/pool/${row['registration_token']}',
        );
      } else if (value == 'edit') {
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => PoolDriveWizard(catalog: catalog, existing: row),
          ),
        );
      } else if (value == 'colleges') {
        await collegeApproval(row);
      } else if (value == 'responses') {
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) =>
                PoolResponses(formId: '${row['id']}', title: '${row['title']}'),
          ),
        );
      } else {
        final result = await api.request(
          '$poolRoot/${formMode ? 'forms' : 'drives'}/${row['id']}/$value',
          method: 'POST',
        );
        if (mounted && result['public_path'] != null) {
          await poolShare(context, '${result['public_path']}');
        }
      }
    });
  }

  Widget mobileRecord(Map row) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      contentPadding: const EdgeInsets.fromLTRB(12, 4, 0, 4),
      title: Text(
        '${row['title'] ?? row['full_name'] ?? row['name'] ?? row['id']}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        formMode
            ? '${(row['draft'] as List? ?? []).length} questions · ${row['published_version'] == null ? 'Draft' : 'Published v${row['published_version']}'}'
            : '${row['source'] ?? row['code'] ?? ''} · ${fieldLabel('${row['stage'] ?? row['status'] ?? row['review_status'] ?? ''}')}\n${row['college_name'] ?? row['email'] ?? row['job_title'] ?? ''}',
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => widget.mode == 'external'
          ? showProfile(row)
          : action(() => openRecord(row)),
      trailing: PopupMenuButton<String>(
        tooltip: 'Record actions',
        onSelected: (v) => mobileRecordAction(v, row),
        itemBuilder: (_) => [
          if (formMode) ...[
            const PopupMenuItem(value: 'open', child: Text('Edit / view form')),
            const PopupMenuItem(value: 'responses', child: Text('Responses')),
            const PopupMenuItem(value: 'share', child: Text('Share / QR')),
            if (api.can('companies.write'))
              const PopupMenuItem(value: 'duplicate', child: Text('Duplicate')),
            if (api.can('admin.write'))
              const PopupMenuItem(
                value: 'publish',
                child: Text('Publish new version'),
              ),
          ] else if (widget.mode == 'drives') ...[
            const PopupMenuItem(
              value: 'share',
              child: Text('Registration / QR'),
            ),
            if (api.can('companies.write'))
              const PopupMenuItem(value: 'edit', child: Text('Edit drive')),
            if (api.can('admin.write'))
              const PopupMenuItem(
                value: 'colleges',
                child: Text('College participation'),
              ),
            if (api.can('admin.write') && row['status'] == 'draft')
              const PopupMenuItem(value: 'publish', child: Text('Publish')),
          ] else if (['applications', 'pipeline'].contains(widget.mode) &&
              api.can('companies.write'))
            const PopupMenuItem(value: 'stage', child: Text('Change stage'))
          else
            const PopupMenuItem(value: 'open', child: Text('View details')),
        ],
      ),
    ),
  );
  Widget mobileWorkspace(List<Map> items) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            if (api.can('companies.write') &&
                (formMode || widget.mode == 'drives'))
              IconButton(
                tooltip: formMode ? 'Create form' : 'Create pool drive',
                onPressed: catalog.isEmpty
                    ? null
                    : () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => formMode
                                ? PoolFormBuilder(catalog: catalog)
                                : PoolDriveWizard(catalog: catalog),
                          ),
                        );
                        load();
                      },
                icon: const Icon(Icons.add_circle_outline),
              ),
            PopupMenuButton<String>(
              tooltip: 'Workspace actions',
              onSelected: (v) async {
                if (v == 'saved') {
                  await savedView(false);
                } else if (v == 'save') {
                  await savedView(true);
                } else {
                  await action(() async {
                    if (v == 'refresh') {
                      await load();
                    } else {
                      await createRegistryItem(v == 'campaign');
                    }
                  });
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'refresh', child: Text('Refresh')),
                if (widget.mode == 'external') ...const [
                  PopupMenuItem(value: 'saved', child: Text('Saved filters')),
                  PopupMenuItem(
                    value: 'save',
                    child: Text('Save current filters'),
                  ),
                ],
                if (widget.mode == 'drives' && api.can('companies.write'))
                  const PopupMenuItem(
                    value: 'college',
                    child: Text('Add college'),
                  ),
                if (widget.mode == 'campaigns' && api.can('companies.write'))
                  const PopupMenuItem(
                    value: 'campaign',
                    child: Text('Create campaign'),
                  ),
              ],
            ),
          ],
        ),
      ),
      if (metrics != null && widget.mode == 'forms')
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: ResponsiveKpiGrid(
            children: [
              for (final key in [
                'total_forms',
                'published_forms',
                'draft_forms',
                'responses',
              ])
                CompactKpiCard(
                  label: fieldLabel(key),
                  value: '${metrics![key]}',
                ),
            ],
          ),
        ),
      if (['drives', 'external-candidates', 'applications'].contains(endpoint))
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search, size: 20),
                    hintText: 'Search records',
                  ),
                  onChanged: (v) {
                    debounce?.cancel();
                    debounce = Timer(const Duration(milliseconds: 350), () {
                      search = v;
                      page = 1;
                      load();
                    });
                  },
                ),
              ),
              if (widget.mode == 'external')
                IconButton(
                  tooltip: 'Filters (${filters.length})',
                  onPressed: advancedFilters,
                  icon: Badge(
                    isLabelVisible: filters.isNotEmpty,
                    label: Text('${filters.length}'),
                    child: const Icon(Icons.tune),
                  ),
                ),
            ],
          ),
        ),
      if (filters.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final e in filters.entries)
                InputChip(
                  label: Text(
                    e.key == 'academic_filters'
                        ? academicRuleSummary(e.value)
                        : '${fieldLabel(e.key)}: ${e.value}',
                  ),
                  onDeleted: () {
                    filters.remove(e.key);
                    page = 1;
                    load();
                  },
                ),
            ],
          ),
        ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '${data?['total'] ?? 0} records',
                style: const TextStyle(fontSize: 12, color: muted),
              ),
            ),
            if (busy)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            IconButton(
              tooltip: 'Refresh records',
              onPressed: load,
              icon: const Icon(Icons.refresh, size: 20),
            ),
          ],
        ),
      ),
      Expanded(
        child: error != null
            ? Center(child: Text(error!))
            : data == null
            ? const ContentSkeleton()
            : widget.mode == 'templates'
            ? ListView(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final t in catalog['templates'] ?? [])
                    Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text('${t['title']}'),
                        leading: const Icon(Icons.description_outlined),
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => PoolFormBuilder(
                                catalog: catalog,
                                template: t,
                              ),
                            ),
                          );
                          load();
                        },
                      ),
                    ),
                ],
              )
            : items.isEmpty
            ? const Empty(
                'No records',
                'Try another search or create your first record.',
              )
            : ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount: items.length,
                itemBuilder: (_, i) => mobileRecord(items[i]),
              ),
      ),
      SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text('Page $page', style: const TextStyle(fontSize: 12)),
              IconButton(
                tooltip: 'Previous page',
                onPressed: page > 1
                    ? () {
                        page--;
                        load();
                      }
                    : null,
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: 'Next page',
                onPressed: page * 25 < (data?['total'] ?? 0)
                    ? () {
                        page++;
                        load();
                      }
                    : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
      ),
    ],
  );

  Widget table(List<Map> rows) {
    final names = switch (widget.mode) {
      'external' => ['full_name', 'email', 'mobile', 'source', 'review_status'],
      'applications' || 'pipeline' => [
        'full_name',
        'email',
        'phone',
        'source',
        'college_name',
        'stage',
        'id',
      ],
      'forms' || 'published' => [
        'title',
        'published_version',
        'record_version',
        'updated_at',
      ],
      _ => ['title', 'code', 'job_title', 'status', 'scheduled_at'],
    };
    return PlacementDataGrid<Map<String, dynamic>>(
      key: ValueKey('pool-${widget.mode}'),
      adapter: PoolGridAdapter('pool-${widget.mode}'),
      controlledPage: GridPage(
        rows: rows.map((r) => Map<String, dynamic>.from(r)).toList(),
        columns: [
          for (final name in names)
            GridColumnDefinition(
              field: name,
              title: name == 'phone' ? 'Mobile' : fieldLabel(name),
              value: (r) => r[name],
              sortable: false,
              width: name == 'full_name' || name == 'title' ? 230 : 180,
            ),
        ],
        total: data?['total'] ?? 0,
        population: data?['total'] ?? 0,
        title: title,
      ),
      onPreview: widget.mode == 'external' ? (r) => showProfile(r) : null,
      actions: [
        if (['applications', 'pipeline'].contains(widget.mode) &&
            api.can('companies.write'))
          GridActionDefinition(
            'Change stage',
            Icons.alt_route,
            (r) => advance(r),
          ),
      ],
    );
  }

  Future<void> academicRules() async {
    final result = await showAcademicFilters(
      context,
      filters['academic_filters'],
      external: true,
      count: (expression, token) async {
        final response = await api.request(
          '$poolRoot/$endpoint',
          query: {
            ...filters,
            'q': search,
            'size': 1,
            'page': 1,
            'academic_filters': jsonEncode(expression),
          },
          cancelToken: token,
        );
        return response['total'];
      },
    );
    if (result != null) {
      updatePool(() {
        filters['academic_filters'] = jsonEncode(result);
        page = 1;
      });
      await load();
    }
  }

  Future<void> advancedFilters() async {
    final pending = Map<String, dynamic>.from(filters);
    const groups = {
      'Academic': [
        'degree',
        'branch',
        'graduation_year',
        'min_tenth',
        'min_twelfth',
        'min_cgpa',
        'max_active_backlogs',
        'max_historical_backlogs',
      ],
      'College': ['college_id', 'city', 'state'],
      'Placement': ['drive_id', 'stage', 'eligibility'],
      'Registration': [
        'registered_after',
        'registered_before',
        'review_status',
      ],
      'Other': ['roll_number', 'email', 'mobile', 'name', 'reference'],
    };
    final apply = await showResponsivePanel<bool>(
      context: context,
      title: 'Candidate filters',
      body: (panel) => ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          OutlinedButton.icon(
            onPressed: () async {
              Navigator.pop(panel);
              await academicRules();
            },
            icon: const Icon(Icons.school_outlined),
            label: const Text('Academic rules · AND / OR'),
          ),
          for (final group in groups.entries)
            ExpansionTile(
              initiallyExpanded: group.key == 'Academic',
              maintainState: true,
              title: Text(group.key),
              children: [
                for (final key in group.value)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: TextFormField(
                      initialValue: '${pending[key] ?? ''}',
                      keyboardType:
                          key.startsWith('min_') ||
                              key.startsWith('max_') ||
                              key == 'graduation_year'
                          ? TextInputType.number
                          : TextInputType.text,
                      decoration: InputDecoration(labelText: fieldLabel(key)),
                      onChanged: (v) {
                        if (v.trim().isEmpty) {
                          pending.remove(key);
                        } else {
                          pending[key] = v.trim();
                        }
                      },
                    ),
                  ),
              ],
            ),
        ],
      ),
      actions: (panel) => [
        TextButton(
          onPressed: () {
            pending.clear();
            Navigator.pop(panel, true);
          },
          child: const Text('Clear'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(panel, true),
          child: const Text('Apply filters'),
        ),
      ],
    );
    if (apply == true) {
      filters
        ..clear()
        ..addAll(pending);
      page = 1;
      await load();
    }
  }

  Future<void> collegeApproval(Map drive) async {
    String? college;
    String status = 'invited';
    final coordinator = TextEditingController(),
        capacity = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('College participation'),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                decoration: const InputDecoration(labelText: 'College'),
                items: [
                  for (final c in catalog['colleges'] ?? [])
                    DropdownMenuItem(
                      value: '${c['id']}',
                      child: Text('${c['name']}'),
                    ),
                ],
                onChanged: (v) => college = v,
              ),
              DropdownButtonFormField<String>(
                initialValue: status,
                decoration: const InputDecoration(labelText: 'Approval status'),
                items: [
                  for (final s in ['invited', 'approved', 'rejected'])
                    DropdownMenuItem(value: s, child: Text(fieldLabel(s))),
                ],
                onChanged: (v) => status = v!,
              ),
              TextField(
                controller: coordinator,
                decoration: const InputDecoration(
                  labelText: 'College coordinator contact',
                ),
              ),
              TextField(
                controller: capacity,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Participation limit (optional)',
                ),
              ),
              const Text(
                'Approvals and participation limits are validated for every candidate application.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save participation'),
          ),
        ],
      ),
    );
    final payload = {
      'college_id': college,
      'status': status,
      'coordinator': coordinator.text,
      'capacity': int.tryParse(capacity.text),
    };
    coordinator.dispose();
    capacity.dispose();
    if (confirmed == true) {
      await api.request(
        '$poolRoot/drives/${drive['id']}/colleges',
        method: 'PUT',
        data: payload,
      );
    }
  }

  Future<void> createRegistryItem(bool campaign) async {
    final name = TextEditingController(), code = TextEditingController();
    String? formId;
    final forms = campaign
        ? await api.request('$poolRoot/forms', query: {'size': 100})
        : null;
    if (!mounted) {
      name.dispose();
      code.dispose();
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          campaign
              ? 'Create registration campaign'
              : 'Add participating college',
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: InputDecoration(
                  labelText: campaign ? 'Campaign name' : 'College name',
                ),
              ),
              if (campaign)
                DropdownButtonFormField<String>(
                  decoration: const InputDecoration(labelText: 'Form'),
                  items: [
                    for (final f in forms['items'])
                      DropdownMenuItem(
                        value: '${f['id']}',
                        child: Text('${f['title']}'),
                      ),
                  ],
                  onChanged: (v) => formId = v,
                )
              else
                TextField(
                  controller: code,
                  decoration: const InputDecoration(labelText: 'College code'),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    final payload = campaign
        ? {'name': name.text, 'form_id': formId}
        : {'name': name.text, 'code': code.text};
    name.dispose();
    code.dispose();
    if (confirmed == true) {
      await api.request(
        '$poolRoot/${campaign ? 'campaigns' : 'colleges'}',
        method: 'POST',
        data: payload,
      );
    }
  }

  Future<void> savedView(bool save) async {
    if (save) {
      final controller = TextEditingController();
      final name = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Save current filters'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(labelText: 'View name'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('Save'),
            ),
          ],
        ),
      );
      controller.dispose();
      if (name != null && name.trim().isNotEmpty) {
        await action(() async {
          await api.request(
            '$poolRoot/views',
            method: 'POST',
            data: {
              'module': widget.mode == 'drives'
                  ? 'drives'
                  : widget.mode == 'applications'
                  ? 'applications'
                  : 'external',
              'name': name.trim(),
              'filters': {...filters, if (search.isNotEmpty) 'q': search},
            },
          );
        });
      }
    } else {
      await action(() async {
        final views = await api.request(
          '$poolRoot/views',
          query: {
            'module': widget.mode == 'drives'
                ? 'drives'
                : widget.mode == 'applications'
                ? 'applications'
                : 'external',
          },
        ) as List;
        if (!mounted) return;
        final chosen = await showDialog<Map>(
          context: context,
          builder: (context) => SimpleDialog(
            title: Text(
              widget.mode == 'drives'
                  ? 'Saved drive views'
                  : widget.mode == 'applications'
                  ? 'Saved application views'
                  : 'Saved external student views',
            ),
            children: [
              if (views.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text('No saved views yet.'),
                ),
              for (final v in views)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(context, v),
                  child: Text('${v['name']}'),
                ),
            ],
          ),
        );
        if (chosen != null) {
          filters
            ..clear()
            ..addAll(Map<String, dynamic>.from(chosen['filters']));
          search = '${filters.remove('q') ?? ''}';
          if (widget.mode == 'applications') {
            applicationSearchController.text = search;
          }
          if (widget.mode == 'external') {
            externalSearchController.text = search;
          }
          page = 1;
        }
      });
    }
  }

  Widget pipeline(List<Map> rows) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Padding(
        padding: EdgeInsets.all(16),
        child: Text(
          'Showing the current server page. Use pagination to inspect further applications.',
        ),
      ),
      Expanded(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final stage in [
                'verification_pending',
                'eligible',
                'shortlisted',
                'assessment',
                'interview',
                'selected',
                'offered',
                'joined',
                'ineligible',
                'rejected',
                'withdrawn',
                'no_show',
              ])
                SizedBox(
                  width: 285,
                  child: Card(
                    color: workspaceSurface,
                    child: Column(
                      children: [
                        ListTile(
                          title: Text(
                            fieldLabel(stage),
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          trailing: Chip(
                            label: Text(
                              '${rows.where((r) => r['stage'] == stage).length}',
                            ),
                          ),
                        ),
                        Expanded(
                          child: ListView(
                            children: [
                              for (final row in rows.where(
                                (r) => r['stage'] == stage,
                              ))
                                Card(
                                  color: Colors.white,
                                  child: ListTile(
                                    title: Text('${row['full_name']}'),
                                    subtitle: Text(
                                      '${row['source']} · ${row['college_name']}',
                                    ),
                                    trailing: api.can('companies.write')
                                        ? IconButton(
                                            tooltip: 'Change stage',
                                            onPressed: () => advance(row),
                                            icon: const Icon(Icons.alt_route),
                                          )
                                        : null,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ],
  );
  Future<void> showProfile(Map row) async {
    await action(() async {
      final detail = await api.request(
        '$poolRoot/external-candidates/${row['id']}',
      );
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => SizedBox(
          height: MediaQuery.sizeOf(context).height * .85,
          child: DefaultTabController(
            length: 4,
            child: Column(
              children: [
                ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.person_outline),
                  ),
                  title: Text('${detail['full_name']}'),
                  subtitle: Text(
                    '${detail['college']['name']} · External candidate',
                  ),
                ),
                const TabBar(
                  isScrollable: true,
                  tabs: [
                    Tab(text: 'Personal'),
                    Tab(text: 'College & academics'),
                    Tab(text: 'Professional'),
                    Tab(text: 'Applications'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      poolDetails({
                        'Email': detail['email'],
                        'Mobile': detail['mobile'],
                        'Reference': detail['id'],
                        'Verification': detail['verified_at'] == null
                            ? 'Pending'
                            : 'Email verified',
                      }),
                      poolDetails({
                        ...Map<String, dynamic>.from(detail['college']),
                        ...Map<String, dynamic>.from(detail['profile']),
                      }),
                      poolDetails({
                        'Skills': detail['profile']['skills'],
                        'Certifications': detail['profile']['certifications'],
                      }),
                      ListView(
                        children: [
                          for (final a in detail['applications'])
                            ListTile(
                              title: Text('Application ${a['id']}'),
                              subtitle: Text(fieldLabel('${a['stage']}')),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }

  Future<void> advance(Map row) async {
    final reason = TextEditingController();
    String stage = 'eligible';
    final selected = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Update recruitment stage'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Current stage: ${fieldLabel('${row['stage']}')}'),
              DropdownButtonFormField<String>(
                initialValue: stage,
                items: [
                  for (final s in [
                    'eligible',
                    'shortlisted',
                    'assessment',
                    'interview',
                    'selected',
                    'offered',
                    'joined',
                    'ineligible',
                    'rejected',
                    'withdrawn',
                    'no_show',
                  ])
                    DropdownMenuItem(value: s, child: Text(fieldLabel(s))),
                ],
                onChanged: (v) => stage = v!,
                decoration: const InputDecoration(labelText: 'Next stage'),
              ),
              TextField(
                controller: reason,
                decoration: const InputDecoration(
                  labelText: 'Reason (required)',
                ),
                maxLines: 3,
              ),
              const Text(
                'Only the configured next stage or a permitted exit is accepted. Every change is audited.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Update'),
          ),
        ],
      ),
    );
    final text = reason.text;
    reason.dispose();
    if (selected == true) {
      await action(() async {
        await api.request(
          '$poolRoot/applications/${row['id']}/stage',
          method: 'POST',
          data: {
            'stage': stage,
            'reason': text,
            'expected_version': row['record_version'],
          },
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    var items = (data?['items'] as List? ?? []).cast<Map>();
    if (widget.mode == 'published') {
      items = items.where((r) => r['published_version'] != null).toList();
    }
    if (widget.mode == 'external') return referenceExternal(context, items);
    if (widget.mode == 'applications') {
      return referenceApplications(context, items);
    }
    if (widget.mode == 'drives' && MediaQuery.sizeOf(context).width >= 1050) {
      return referencePool(context, items);
    }
    final forms = [
      'forms',
      'templates',
      'published',
      'responses',
    ].contains(widget.mode);
    if (UiLayout.mobile(context) && !endpoint.endsWith('analytics')) {
      return ColoredBox(color: workspaceSurface, child: mobileWorkspace(items));
    }
    return ColoredBox(
      color: workspaceSurface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(24),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              runSpacing: 14,
              spacing: 20,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      forms
                          ? 'Design once. Publish a version. Keep every response intact.'
                          : 'Multi-college recruitment with a clear source for every candidate.',
                      style: const TextStyle(color: muted),
                    ),
                  ],
                ),
                if (api.can('companies.write') &&
                    ['drives', 'campaigns'].contains(widget.mode))
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => action(
                            () =>
                                createRegistryItem(widget.mode == 'campaigns'),
                          ),
                    icon: Icon(
                      widget.mode == 'campaigns'
                          ? Icons.campaign_outlined
                          : Icons.school_outlined,
                    ),
                    label: Text(
                      widget.mode == 'campaigns'
                          ? 'Create campaign'
                          : 'Add college',
                    ),
                  ),
                if (api.can('companies.write') &&
                    (forms || widget.mode == 'drives'))
                  FilledButton.icon(
                    onPressed: busy
                        ? null
                        : () async {
                            if (forms) {
                              await Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      PoolFormBuilder(catalog: catalog),
                                ),
                              );
                            } else {
                              await Navigator.push(
                                context,
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      PoolDriveWizard(catalog: catalog),
                                ),
                              );
                            }
                            load();
                          },
                    icon: const Icon(Icons.add),
                    label: Text(forms ? 'Create Form' : 'Create Pool Drive'),
                  ),
              ],
            ),
          ),
          if (metrics != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  if (widget.mode == 'forms')
                    for (final key in [
                      'total_forms',
                      'published_forms',
                      'draft_forms',
                      'responses',
                    ])
                      SizedBox(
                        width: 180,
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  fieldLabel(key),
                                  style: const TextStyle(color: muted),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '${metrics![key]}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  if (widget.mode == 'drives')
                    for (final entry
                        in (metrics!['drive_statuses'] as Map).entries)
                      SizedBox(
                        width: 180,
                        child: Card(
                          child: ListTile(
                            title: Text('${entry.value}'),
                            subtitle: Text(fieldLabel('${entry.key}')),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          if (widget.mode == 'external')
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24),
              child: Card(
                child: ListTile(
                  leading: Icon(Icons.shield_outlined),
                  title: Text('A separate candidate registry'),
                  subtitle: Text(
                    'These candidates are excluded from College Students and institutional placement totals.',
                  ),
                ),
              ),
            ),
          if (!endpoint.endsWith('analytics'))
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
              child: Wrap(
                spacing: 16,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if ([
                    'drives',
                    'external-candidates',
                    'applications',
                  ].contains(endpoint))
                    SizedBox(
                      width: 320,
                      child: TextField(
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search),
                          hintText: widget.mode == 'external'
                              ? 'Name, email, phone or college'
                              : 'Search drive name or code',
                        ),
                        onChanged: (value) {
                          debounce?.cancel();
                          debounce = Timer(
                            const Duration(milliseconds: 350),
                            () {
                              search = value;
                              page = 1;
                              load();
                            },
                          );
                        },
                      ),
                    ),
                  if (widget.mode == 'external') ...[
                    OutlinedButton.icon(
                      onPressed: advancedFilters,
                      icon: const Icon(Icons.filter_alt_outlined),
                      label: Text('Filters (${filters.length})'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => savedView(false),
                      icon: const Icon(Icons.bookmarks_outlined),
                      label: const Text('Saved views'),
                    ),
                    IconButton(
                      tooltip: 'Save filters',
                      onPressed: () => savedView(true),
                      icon: const Icon(Icons.bookmark_add_outlined),
                    ),
                  ],
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'cards',
                        icon: Icon(Icons.grid_view_outlined),
                        label: Text('Cards'),
                      ),
                      ButtonSegment(
                        value: 'table',
                        icon: Icon(Icons.table_rows_outlined),
                        label: Text('Table'),
                      ),
                    ],
                    selected: {view},
                    onSelectionChanged: (v) => setState(() => view = v.first),
                  ),
                  Text('${data?['total'] ?? 0} records'),
                  IconButton(
                    tooltip: 'Refresh',
                    onPressed: load,
                    icon: const Icon(Icons.refresh),
                  ),
                ],
              ),
            ),
          if (busy) const LinearProgressIndicator(),
          Expanded(
            child: error != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_outlined, size: 40),
                        Text(error!),
                        TextButton(
                          onPressed: load,
                          child: const Text('Try again'),
                        ),
                      ],
                    ),
                  )
                : data == null
                ? const Center(child: CircularProgressIndicator())
                : widget.mode == 'form-analytics'
                ? formAnalytics()
                : endpoint == 'analytics'
                ? ListView(
                    padding: const EdgeInsets.all(24),
                    children: [
                      Text('${data!['report_scope']}'),
                      for (final key in [
                        'college_registrations',
                        'company_registrations',
                        'registration_trend',
                      ]) ...[
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            fieldLabel(key),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        for (final row in data![key] as List? ?? [])
                          Card(
                            child: ListTile(
                              title: Text('${row['name'] ?? row['date']}'),
                              subtitle: LinearProgressIndicator(
                                value:
                                    (row['count'] as num).toDouble() /
                                    math.max(
                                      1,
                                      ((data![key] as List)
                                          .map(
                                            (r) =>
                                                (r['count'] as num).toDouble(),
                                          )
                                          .fold<double>(0, math.max)),
                                    ),
                              ),
                              trailing: Text('${row['count']}'),
                            ),
                          ),
                      ],
                      const SizedBox(height: 20),
                      poolDetails({
                        'Placement conversion': '${data!['conversion_rate']}%',
                        ...Map<String, dynamic>.from(data!['sources']),
                      }),
                      for (final group in [
                        'drive_statuses',
                        'application_stages',
                      ]) ...[
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            fieldLabel(group),
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                        for (final entry in (data![group] as Map).entries)
                          Card(
                            child: ListTile(
                              title: Text(fieldLabel('${entry.key}')),
                              trailing: Text('${entry.value}'),
                            ),
                          ),
                      ],
                    ],
                  )
                : widget.mode == 'templates'
                ? ListView.builder(
                    padding: const EdgeInsets.all(24),
                    itemCount: (catalog['templates'] as List? ?? []).length,
                    itemBuilder: (context, index) {
                      final template = catalog['templates'][index] as Map;
                      return Card(
                        child: ListTile(
                          leading: const Icon(Icons.description_outlined),
                          title: Text('${template['title']}'),
                          subtitle: const Text(
                            'Customizable, two-page starting point',
                          ),
                          trailing: const Icon(Icons.arrow_forward),
                          onTap: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => PoolFormBuilder(
                                  catalog: catalog,
                                  template: template,
                                ),
                              ),
                            );
                            load();
                          },
                        ),
                      );
                    },
                  )
                : items.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          forms
                              ? Icons.dynamic_form_outlined
                              : Icons.groups_outlined,
                          size: 56,
                          color: muted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No ${title.toLowerCase()} yet',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const Text(
                          'Records will appear here as your recruitment workflow grows.',
                        ),
                      ],
                    ),
                  )
                : widget.mode == 'pipeline'
                ? pipeline(items)
                : view == 'table'
                ? table(items)
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final row = items[index];
                      final name =
                          '${row['title'] ?? row['full_name'] ?? row['name'] ?? row['id']}';
                      return Card(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          contentPadding: EdgeInsets.all(
                            view == 'table' ? 8 : 16,
                          ),
                          leading: CircleAvatar(
                            backgroundColor: const Color(0xFFEAF0FF),
                            child: Icon(
                              forms
                                  ? Icons.dynamic_form_outlined
                                  : widget.mode == 'external'
                                  ? Icons.person_outline
                                  : Icons.work_outline,
                            ),
                          ),
                          title: Text(
                            name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            forms
                                ? '${(row['draft'] as List? ?? []).length} fields · ${row['published_version'] == null ? 'Draft' : 'Published v${row['published_version']}'}'
                                : '${row['source'] ?? row['code'] ?? ''} · ${fieldLabel('${row['stage'] ?? row['status'] ?? row['review_status'] ?? ''}')}\n${row['email'] ?? row['college_name'] ?? row['job_title'] ?? ''}',
                          ),
                          isThreeLine: !forms,
                          onTap: widget.mode == 'campaigns'
                              ? () =>
                                    poolShare(context, '${row['public_path']}')
                              : widget.mode == 'external'
                              ? () => showProfile(row)
                              : forms
                              ? () async {
                                  final detail = await api.request(
                                    '$poolRoot/forms/${row['id']}',
                                  );
                                  if (!context.mounted) return;
                                  if (widget.mode == 'responses') {
                                    await Navigator.push(
                                      context,
                                      MaterialPageRoute<void>(
                                        builder: (_) => PoolResponses(
                                          formId: '${row['id']}',
                                          title: name,
                                        ),
                                      ),
                                    );
                                    return;
                                  }
                                  await Navigator.push(
                                    context,
                                    MaterialPageRoute<void>(
                                      builder: (_) => PoolFormBuilder(
                                        catalog: catalog,
                                        existing: Map<String, dynamic>.from(
                                          detail,
                                        ),
                                      ),
                                    ),
                                  );
                                  load();
                                }
                              : null,
                          trailing: forms
                              ? PopupMenuButton<String>(
                                  onSelected: (value) => action(() async {
                                    if (value == 'responses') {
                                      if (mounted) {
                                        await Navigator.push(
                                          context,
                                          MaterialPageRoute<void>(
                                            builder: (_) => PoolResponses(
                                              formId: '${row['id']}',
                                              title: name,
                                            ),
                                          ),
                                        );
                                      }
                                    } else {
                                      final result = await api.request(
                                        '$poolRoot/forms/${row['id']}/$value',
                                        method: 'POST',
                                      );
                                      if (context.mounted &&
                                          result['public_path'] != null) {
                                        await poolShare(
                                          context,
                                          '${result['public_path']}',
                                        );
                                      }
                                    }
                                  }),
                                  itemBuilder: (_) => [
                                    const PopupMenuItem(
                                      value: 'responses',
                                      child: Text('View responses'),
                                    ),
                                    if (api.can('companies.write'))
                                      const PopupMenuItem(
                                        value: 'duplicate',
                                        child: Text('Duplicate'),
                                      ),
                                    if (api.can('admin.write'))
                                      const PopupMenuItem(
                                        value: 'publish',
                                        child: Text('Publish new version'),
                                      ),
                                  ],
                                )
                              : [
                                      'applications',
                                      'pipeline',
                                    ].contains(widget.mode) &&
                                    api.can('companies.write')
                              ? IconButton(
                                  tooltip: 'Change stage',
                                  onPressed: () => advance(row),
                                  icon: const Icon(Icons.alt_route),
                                )
                              : widget.mode == 'drives'
                              ? PopupMenuButton<String>(
                                  onSelected: (value) => action(() async {
                                    if (value == 'edit') {
                                      await Navigator.push(
                                        context,
                                        MaterialPageRoute<void>(
                                          builder: (_) => PoolDriveWizard(
                                            catalog: catalog,
                                            existing: row,
                                          ),
                                        ),
                                      );
                                    } else if (value == 'colleges') {
                                      await collegeApproval(row);
                                    } else if (value == 'share') {
                                      await poolShare(
                                        context,
                                        '/public/pool/${row['registration_token']}',
                                      );
                                    } else {
                                      final result = await api.request(
                                        '$poolRoot/drives/${row['id']}/publish',
                                        method: 'POST',
                                      );
                                      if (context.mounted) {
                                        await poolShare(
                                          context,
                                          '${result['public_path']}',
                                        );
                                      }
                                    }
                                  }),
                                  itemBuilder: (_) => [
                                    if (api.can('companies.write'))
                                      const PopupMenuItem(
                                        value: 'edit',
                                        child: Text('Edit drive'),
                                      ),
                                    if (api.can('admin.write'))
                                      const PopupMenuItem(
                                        value: 'colleges',
                                        child: Text('College participation'),
                                      ),
                                    const PopupMenuItem(
                                      value: 'share',
                                      child: Text('Registration link'),
                                    ),
                                    if (api.can('admin.write') &&
                                        row['status'] == 'draft')
                                      const PopupMenuItem(
                                        value: 'publish',
                                        child: Text('Publish drive'),
                                      ),
                                  ],
                                )
                              : null,
                        ),
                      );
                    },
                  ),
          ),
          if (!endpoint.endsWith('analytics'))
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text('Page $page'),
                  IconButton(
                    tooltip: 'Previous page',
                    onPressed: page > 1
                        ? () {
                            page--;
                            load();
                          }
                        : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    tooltip: 'Next page',
                    onPressed: page * 25 < (data?['total'] ?? 0)
                        ? () {
                            page++;
                            load();
                          }
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

Widget poolDetails(Map values) => ListView(
  shrinkWrap: true,
  physics: const ClampingScrollPhysics(),
  padding: const EdgeInsets.all(16),
  children: [
    for (final e in values.entries)
      ListTile(
        dense: true,
        title: Text(fieldLabel('${e.key}')),
        subtitle: Text(
          e.value is List
              ? (e.value as List).join(', ')
              : '${e.value ?? 'Not provided'}',
        ),
      ),
  ],
);

Future<void> poolShare(BuildContext context, String path) async {
  final url = Uri.base.resolve(path).replace(fragment: '').toString();
  final qr = api.request(
    '$poolRoot/qr',
    query: {'path': path},
    responseType: ResponseType.bytes,
  );
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Share registration'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FutureBuilder<dynamic>(
              future: qr,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'QR unavailable. You can still copy the registration link.',
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const SizedBox(
                    height: 180,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                return Image.memory(
                  Uint8List.fromList(List<int>.from(snapshot.data)),
                  width: 220,
                  height: 220,
                );
              },
            ),
            const SizedBox(height: 12),
            SelectableText(url),
            const SizedBox(height: 8),
            const Text(
              'The QR code uses the configured public frontend origin.',
            ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: url));
            toast(context, 'Link copied');
          },
          icon: const Icon(Icons.copy),
          label: const Text('Copy link'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}

class CareerPreparationPage extends StatelessWidget {
  final String module;
  const CareerPreparationPage({super.key, required this.module});
  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(32),
    children: [
      const Align(
        alignment: Alignment.centerLeft,
        child: Chip(
          avatar: Icon(Icons.auto_awesome_outlined, size: 18),
          label: Text('COMING SOON'),
        ),
      ),
      const SizedBox(height: 24),
      Text(
        fieldLabel(module.replaceAll('-', '_')),
        style: Theme.of(context).textTheme.headlineLarge,
      ),
      const SizedBox(height: 12),
      const Text(
        'A dedicated space to prepare for your next opportunity. This module is planned and is not available yet.',
      ),
      const SizedBox(height: 24),
      for (final feature in [
        'Guided preparation paths',
        'Candidate-linked progress',
        'Recruitment workflow integration',
      ])
        Card(
          child: ListTile(
            leading: const Icon(Icons.checklist_outlined),
            title: Text(feature),
            subtitle: const Text('Planned capability'),
          ),
        ),
    ],
  );
}
