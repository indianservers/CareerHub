part of '../../main.dart';

extension _OutreachReference on _OutreachPageState {
  void changeOutreach(String key, String value) => action(() async {
    if (value.isEmpty) {
      filters.remove(key);
    } else {
      filters[key] = value;
    }
    page = 1;
    await load();
  });

  Future<void> outreachViews(bool save) async {
    final adapter = HttpGridDataSourceAdapter('navigation');
    if (save) {
      final name = await gridViewName(context);
      if (name == null) return;
      final saved = await adapter.loadViews();
      final existing = (saved['items'] as List).where(
        (row) =>
            row['name'] == 'Outreach: ${name.$1}' &&
            row['user_id'] == api.user?['id'],
      );
      await adapter.command('views', {
        if (existing.isNotEmpty)
          'expected_version': existing.first['record_version'],
        'name': 'Outreach: ${name.$1}',
        'shared': name.$2,
        'layout': {
          'query': {
            'outreach_filters': filters,
            'outreach_search': search.text,
          },
        },
      });
      if (mounted) toast(context, 'Outreach view saved');
    } else {
      final views = await adapter.loadViews();
      if (!mounted) return;
      final selected = await showDialog<Map>(
        context: context,
        builder: (c) => SimpleDialog(
          title: const Text('Saved outreach views'),
          children: [
            if (!(views['items'] as List).any(
              (row) => '${row['name']}'.startsWith('Outreach: '),
            ))
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text('No saved views yet.'),
              ),
            for (final row in (views['items'] as List).where(
              (row) => '${row['name']}'.startsWith('Outreach: '),
            ))
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, row),
                child: Text('${row['name']}'.replaceFirst('Outreach: ', '')),
              ),
          ],
        ),
      );
      if (selected != null) {
        final query = selected['layout']['query'] ?? {};
        filters = Map<String, dynamic>.from(query['outreach_filters'] ?? {});
        search.text = '${query['outreach_search'] ?? ''}';
        page = 1;
        await load();
      }
    }
  }

  Future<void> exportOutreach() async {
    final rows = <Map>[];
    for (var current = 1; ; current++) {
      final response = await api.request(
        '$outreachRoot/opportunities',
        query: {
          ...widget.query,
          ...filters,
          'q': search.text,
          'page': current,
          'size': 100,
        },
      );
      rows.addAll((response['items'] as List).map((r) => Map.from(r)));
      if (rows.length >= (response['total'] as num) ||
          (response['items'] as List).isEmpty) {
        break;
      }
    }
    String cell(dynamic value) => '"${'$value'.replaceAll('"', '""')}"';
    final csv = [
      ['Company', 'Opportunity', 'Stage', 'Owner', 'Next action', 'Due'],
      for (final row in rows)
        [
          row['company_name'],
          row['title'],
          row['stage'],
          row['owner_name'],
          row['next_action'],
          row['due_at'] ?? '',
        ],
    ].map((row) => row.map(cell).join(',')).join('\r\n');
    await saveDownload(utf8.encode('\uFEFF$csv'), 'outreach-opportunities.csv');
  }

  Future<void> importOutreach() async {
    final c = await getCatalog();
    if (!mounted) return;
    String? companyId;
    String titles = '';
    await showEditor(
      context,
      'Import Opportunities',
      [
        FieldSpec(
          'company_id',
          'Company',
          required: true,
          options: outreachOptions(c['companies']),
        ),
        const FieldSpec(
          'titles',
          'Paste opportunity titles from Excel (one per line)',
          required: true,
          type: 'multiline',
        ),
      ],
      {},
      (values) async {
        companyId = values['company_id'];
        titles = values['titles'];
        return {};
      },
    );
    final lines = titles
        .split('\n')
        .map((v) => v.trim())
        .where((v) => v.isNotEmpty)
        .toSet()
        .toList();
    if (companyId == null || lines.isEmpty || !mounted) return;
    if (lines.length > 100 || lines.any((title) => title.length > 200)) {
      toast(
        context,
        'Import up to 100 titles, each no longer than 200 characters.',
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Import ${lines.length} opportunities?'),
        content: SingleChildScrollView(
          child: Text(
            'Each title creates a separate opportunity, including when this company already has active outreach.\n\n${lines.join('\n')}',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Import reviewed opportunities'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    var count = 0;
    try {
      for (final title in lines) {
        await api.request(
          '$outreachRoot/opportunities',
          method: 'POST',
          data: {
            'company_id': companyId,
            'title': title,
            'owner_id': api.user?['id'],
            'acknowledge_duplicate': true,
          },
        );
        count++;
      }
    } finally {
      await load();
      if (mounted) {
        toast(context, 'Imported $count of ${lines.length} opportunities');
      }
    }
  }

  Widget outreachReference(BuildContext context) {
    final metrics = Map<String, dynamic>.from(data?['metrics'] ?? {});
    final options = Map<String, dynamic>.from(data?['filter_options'] ?? {});
    final rows = (data?['items'] as List? ?? []);
    void prepare() => prepareOutreach(
      context,
      companyId: widget.query['company_id'],
      contactId: widget.query['contact_id'],
      meeting: widget.query['meeting'] == 'true',
    );
    Widget button(
      String label,
      IconData icon,
      VoidCallback? onTap, {
      bool primary = false,
    }) => primary
        ? FilledButton.icon(
            onPressed: onTap,
            style: CampusButtons.primary(),
            icon: Icon(icon, size: 18),
            label: Text(label),
          )
        : OutlinedButton.icon(
            onPressed: onTap,
            style: CampusButtons.secondary(),
            icon: Icon(icon, size: 17),
            label: Text(label),
          );
    Widget filter(
      String label,
      String key,
      String all,
      Map<String, String> choices, {
      String? hint,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12, color: crmMuted)),
        const SizedBox(height: 6),
        Tooltip(
          message: hint ?? label,
          child: DropdownButtonFormField<String>(
            key: ValueKey('$key:${filters[key] ?? ''}'),
            initialValue: choices.containsKey('${filters[key]}')
                ? '${filters[key]}'
                : '',
            isExpanded: true,
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 13,
                vertical: 13,
              ),
            ),
            items: [
              DropdownMenuItem(value: '', child: Text(all)),
              for (final entry in choices.entries)
                DropdownMenuItem(
                  value: entry.key,
                  child: Text(entry.value, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (value) => changeOutreach(key, value ?? ''),
            style: const TextStyle(
              fontFamily: 'CampusForm',
              fontSize: 13,
              color: crmInk,
            ),
          ),
        ),
      ],
    );
    final fields = <Widget>[
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Search', style: TextStyle(fontSize: 12, color: crmMuted)),
          const SizedBox(height: 6),
          TextField(
            controller: search,
            onSubmitted: (_) => action(() async {
              page = 1;
              await load();
            }),
            decoration: InputDecoration(
              hintText: 'Search companies or opportunities...',
              isDense: true,
              prefixIcon: const Icon(Icons.search, size: 19),
              suffixIcon: IconButton(
                tooltip: 'Search',
                onPressed: () => action(() async {
                  page = 1;
                  await load();
                }),
                icon: const Icon(Icons.arrow_forward, size: 16),
              ),
            ),
          ),
        ],
      ),
      filter('Industry', 'industry', 'All Industries', {
        for (final v in options['industry'] ?? []) '$v': '$v',
      }),
      filter('Company Type', 'company_type', 'All Types', {
        for (final v in options['company_type'] ?? []) '$v': '$v',
      }),
      filter('Opportunity Status', 'stage', 'All Status', {
        for (final v in data?['stages'] ?? catalog?['stages'] ?? [])
          '$v': fieldLabel('$v'),
      }),
      filter('Location', 'location', 'All Locations', {
        for (final v in options['location'] ?? []) '$v': '$v',
      }),
      filter('Expected Hiring Year', 'hiring_year', 'All Years', {
        for (final v in options['hiring_year'] ?? []) '$v': '$v',
      }, hint: 'Filter by the opportunity due year'),
      filter(
        'Engagement Owner',
        'owner_id',
        'All Team Members',
        outreachOptions(catalog?['users'] ?? []),
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Sort By',
            style: TextStyle(fontSize: 12, color: crmMuted),
          ),
          const SizedBox(height: 6),
          DropdownButtonFormField<String>(
            key: ValueKey('sort:${filters['sort']}'),
            initialValue:
                ['title', 'company_name', 'due_at'].contains(filters['sort'])
                ? filters['sort']
                : 'updated_at',
            isExpanded: true,
            decoration: const InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.symmetric(
                horizontal: 13,
                vertical: 13,
              ),
            ),
            items: const [
              DropdownMenuItem(
                value: 'updated_at',
                child: Text('Recently Updated'),
              ),
              DropdownMenuItem(value: 'title', child: Text('Opportunity Name')),
              DropdownMenuItem(
                value: 'company_name',
                child: Text('Company Name'),
              ),
              DropdownMenuItem(value: 'due_at', child: Text('Due Date')),
            ],
            onChanged: (v) => action(() async {
              filters['sort'] = v;
              filters['direction'] = v == 'updated_at' ? 'desc' : 'asc';
              page = 1;
              await load();
            }),
          ),
        ],
      ),
    ];
    return ReferenceWorkspaceFrame(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: LayoutBuilder(
          builder: (context, box) {
            final columns = box.maxWidth >= 1050
                ? 4
                : box.maxWidth >= 620
                ? 2
                : 1;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 20,
                  runSpacing: 16,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.apartment_rounded,
                          color: blue,
                          size: 35,
                        ),
                        const SizedBox(width: 20),
                        Flexible(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Outreach Workspace',
                                style: TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.w800,
                                  color: crmInk,
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                'Connect with companies, manage follow-ups and track placement opportunities.',
                                style: TextStyle(fontSize: 13, color: crmMuted),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        if (api.can('companies.write'))
                          button(
                            'Import Opportunities',
                            Icons.upload_outlined,
                            () => action(importOutreach),
                          ),
                        button(
                          'Export',
                          Icons.ios_share_outlined,
                          () => action(exportOutreach),
                        ),
                        if (api.can('companies.write'))
                          button(
                            'Prepare Outreach',
                            Icons.add,
                            prepare,
                            primary: true,
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Wrap(
                  spacing: 14,
                  runSpacing: 14,
                  children: [
                    for (final metric in [
                      (
                        'Total Opportunities',
                        'total',
                        Icons.apartment_rounded,
                        blue,
                        'From outreach activities',
                      ),
                      (
                        'Active Outreach',
                        'active',
                        Icons.send_outlined,
                        const Color(0xFF0DB98C),
                        'Ongoing conversations',
                      ),
                      (
                        'Interested Companies',
                        'interested',
                        Icons.people_outline,
                        const Color(0xFF913EFF),
                        'Showed hiring interest',
                      ),
                      (
                        'Expected Placements',
                        'expected',
                        Icons.calendar_month_outlined,
                        const Color(0xFFFF9200),
                        'From active opportunities',
                      ),
                    ])
                      SizedBox(
                        width: (box.maxWidth - (columns - 1) * 14) / columns,
                        child: referenceCard(
                          Row(
                            children: [
                              Container(
                                width: 64,
                                height: 64,
                                decoration: BoxDecoration(
                                  color: metric.$4.withValues(alpha: .09),
                                  borderRadius: BorderRadius.circular(17),
                                ),
                                child: Icon(
                                  metric.$3,
                                  color: metric.$4,
                                  size: 33,
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      metric.$1,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: crmInk,
                                      ),
                                    ),
                                    const SizedBox(height: 7),
                                    Text(
                                      '${metrics[metric.$2] ?? 0}',
                                      style: const TextStyle(
                                        fontSize: 27,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 5),
                                    Text(
                                      metric.$5,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: crmMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              SizedBox(
                                width: 42,
                                height: 48,
                                child: CustomPaint(
                                  painter: _ReportSpark(
                                    values: [1, 1, 2, 3, 4],
                                    color: metric.$4.withValues(alpha: .2),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          padding: const EdgeInsets.all(16),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                referenceCard(
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final entry in [
                          (
                            'Opportunities',
                            '/placement/outreach',
                            Icons.business_center_outlined,
                          ),
                          (
                            'Follow-ups',
                            '/placement/follow-ups',
                            Icons.handshake_outlined,
                          ),
                          (
                            'Watchlists & Alerts',
                            '/companies/watchlists',
                            Icons.star_outline,
                          ),
                          if (api.can('reports.read'))
                            (
                              'Placement Analytics',
                              '/placement/analytics',
                              Icons.bar_chart,
                            ),
                          if (api.can('admin.write'))
                            (
                              'Communication Integrations',
                              '/settings/integrations/communications',
                              Icons.hub_outlined,
                            ),
                        ])
                          Container(
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: entry.$2 == '/placement/outreach'
                                      ? blue
                                      : Colors.transparent,
                                  width: 3,
                                ),
                              ),
                            ),
                            child: TextButton.icon(
                              onPressed: () => context.go(entry.$2),
                              icon: Icon(entry.$3, size: 17),
                              label: Text(entry.$1),
                              style: TextButton.styleFrom(
                                foregroundColor:
                                    entry.$2 == '/placement/outreach'
                                    ? blue
                                    : crmMuted,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 18,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  padding: EdgeInsets.zero,
                ),
                referenceCard(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.filter_alt_outlined,
                                color: crmInk,
                                size: 25,
                              ),
                              SizedBox(width: 14),
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Filters',
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    Text(
                                      'Find and manage placement opportunities created through outreach.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: crmMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 10,
                            children: [
                              button(
                                'Reset Filters',
                                Icons.restart_alt,
                                () => action(() async {
                                  filters = {};
                                  search.clear();
                                  page = 1;
                                  await load();
                                }),
                              ),
                              PopupMenuButton<String>(
                                tooltip: 'Save View',
                                onSelected: (value) => action(
                                  () => outreachViews(value == 'save'),
                                ),
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    value: 'save',
                                    child: Text('Save current view'),
                                  ),
                                  PopupMenuItem(
                                    value: 'load',
                                    child: Text('Open saved view'),
                                  ),
                                ],
                                child: IgnorePointer(
                                  child: button(
                                    'Save View',
                                    Icons.bookmark_border,
                                    () {},
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 16,
                        runSpacing: 16,
                        children: [
                          for (final field in fields)
                            SizedBox(
                              width:
                                  (box.maxWidth - 38 - (columns - 1) * 16) /
                                  columns,
                              child: field,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      error!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                if (busy || data == null && error == null)
                  const LinearProgressIndicator(),
                if (data != null && rows.isEmpty)
                  outreachEmpty(context, prepare, button),
                if (rows.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final mode in ['table', 'kanban'])
                        ChoiceChip(
                          label: Text(fieldLabel(mode)),
                          selected: view == mode,
                          onSelected: (_) => action(() async {
                            view = mode;
                            page = 1;
                            await load();
                          }),
                        ),
                    ],
                  ),
                if (rows.isNotEmpty && view == 'kanban') outreachBoard(rows),
                if (rows.isNotEmpty && view != 'kanban')
                  referenceCard(
                    PlacementDataGrid<Map<String, dynamic>>(
                      adapter: HttpGridDataSourceAdapter('outreach-workspace'),
                      embedded: true,
                      columns: outreachColumns,
                      onControlledSort: (field, direction) {
                        filters = {
                          ...filters,
                          'sort': field,
                          'direction': direction,
                        };
                        page = 1;
                        load();
                      },
                      onControlledReload: load,
                      controlledPage: GridPage(
                        rows: [
                          for (final r in rows) Map<String, dynamic>.from(r),
                        ],
                        columns: outreachColumns,
                        total: data!['total'],
                        population: data!['total'],
                        title: 'Placement outreach',
                        exportAllowed: false,
                      ),
                      permissions: const GridPermissionPolicy(),
                      onPreview: (r) async =>
                          context.go('/placement/outreach/${r['id']}'),
                    ),
                  ),
                if (rows.isNotEmpty)
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text('${data!['total']} opportunities · page $page'),
                      IconButton(
                        tooltip: 'Previous page',
                        onPressed: page > 1
                            ? () => action(() async {
                                page--;
                                await load();
                              })
                            : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      IconButton(
                        tooltip: 'Next page',
                        onPressed:
                            page * (view == 'kanban' ? 100 : 20) <
                                (data!['total'] as num)
                            ? () => action(() async {
                                page++;
                                await load();
                              })
                            : null,
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget outreachEmpty(
    BuildContext context,
    VoidCallback prepare,
    Widget Function(String, IconData, VoidCallback?, {bool primary}) button,
  ) => referenceCard(
    Column(
      children: [
        const SizedBox(height: 6),
        Container(
          width: 90,
          height: 80,
          decoration: BoxDecoration(
            color: blue.withValues(alpha: .05),
            borderRadius: BorderRadius.circular(24),
          ),
          child: const Icon(
            Icons.markunread_mailbox_outlined,
            size: 64,
            color: Color(0xFF91AEFF),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          search.text.isNotEmpty || filters.isNotEmpty
              ? 'No matching opportunities'
              : 'No outreach opportunities yet',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 6),
        const Text(
          'Start connecting with companies to create placement opportunities.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: crmMuted),
        ),
        const SizedBox(height: 26),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 55,
          runSpacing: 15,
          children: [
            if (api.can('companies.write'))
              outreachQuick(
                'Add Opportunity',
                'Manually add a company or opportunity',
                Icons.add,
                blue,
                prepare,
              ),
            if (api.can('companies.write'))
              outreachQuick(
                'Import from Excel',
                'Paste opportunity titles from your sheet',
                Icons.upload_outlined,
                const Color(0xFF00B88C),
                () => action(importOutreach),
              ),
            outreachQuick(
              'Discover Companies',
              'Find new companies to reach out',
              Icons.explore_outlined,
              const Color(0xFF913EFF),
              () => context.go('/companies/discover'),
            ),
          ],
        ),
        const SizedBox(height: 22),
        if (api.can('companies.write'))
          button('Prepare for Outreach', Icons.add, prepare, primary: true),
        const SizedBox(height: 4),
      ],
    ),
    padding: const EdgeInsets.all(24),
  );

  Widget outreachBoard(List rows) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final stage in data?['stages'] ?? [])
          SizedBox(
            width: 275,
            child: Padding(
              padding: const EdgeInsets.only(right: 12),
              child: referenceCard(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      fieldLabel('$stage'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 12),
                    for (final row in rows.where((r) => r['stage'] == stage))
                      Card(
                        child: ListTile(
                          title: Text('${row['title']}'),
                          subtitle: Text(
                            '${row['company_name']}\n${row['next_action'] ?? ''}',
                          ),
                          onTap: () =>
                              context.go('/placement/outreach/${row['id']}'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget outreachQuick(
    String title,
    String subtitle,
    IconData icon,
    Color color,
    VoidCallback onTap,
  ) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(12),
    child: SizedBox(
      width: 290,
      child: Row(
        children: [
          CircleAvatar(
            radius: 25,
            backgroundColor: color.withValues(alpha: .12),
            child: Icon(icon, color: color, size: 27),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(fontSize: 12, color: crmMuted),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
