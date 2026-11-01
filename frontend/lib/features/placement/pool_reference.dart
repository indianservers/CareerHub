part of '../../main.dart';

const _poolInk = Color(0xFF122451);
const _poolBlue = Color(0xFF165BFF);
const _poolLine = Color(0xFFE6EDFC);
const _poolMuted = Color(0xFF6C7EA8);
const _poolColors = [
  Color(0xFF5473FF),
  Color(0xFF00C997),
  Color(0xFF9B4DF7),
  Color(0xFFFF991E),
];

extension _PoolReference on _PoolWorkspaceState {
  Widget poolBox(
    Widget child, {
    EdgeInsets padding = const EdgeInsets.all(16),
  }) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .94),
      borderRadius: BorderRadius.circular(15),
      border: Border.all(color: const Color(0xFFF0F4FF)),
    ),
    child: child,
  );
  Widget poolButton(
    String label,
    IconData icon,
    VoidCallback? onTap, {
    bool primary = false,
  }) => SizedBox(
    height: 38,
    child: OutlinedButton.icon(
      style: primary ? CampusButtons.primary() : CampusButtons.secondary(),
      onPressed: onTap,
      icon: Icon(icon, size: 16),
      label: Text(label),
    ),
  );
  Future<void> poolCreate() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PoolDriveWizard(catalog: catalog),
      ),
    );
    await load();
  }

  Future<void> poolEdit(Map row) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PoolDriveWizard(catalog: catalog, existing: row),
      ),
    );
    await load();
  }

  Widget poolSelect(
    String label,
    String key,
    String all,
    List<(String, String)> choices,
  ) => SizedBox(
    height: 47,
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: _poolMuted, fontSize: 12),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: Color(0xFFDDE6F8)),
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          value: choices.any((e) => e.$1 == filters[key])
              ? '${filters[key]}'
              : '',
          style: const TextStyle(
            fontSize: 12,
            color: _poolInk,
            fontFamily: 'CampusCondensed',
          ),
          icon: const Icon(
            Icons.keyboard_arrow_down,
            size: 18,
            color: _poolInk,
          ),
          items: [
            DropdownMenuItem(value: '', child: Text(all)),
            for (final c in choices)
              DropdownMenuItem(
                value: c.$1,
                child: Text(c.$2, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (value) => updatePool(() {
            if (value == null || value.isEmpty) {
              filters.remove(key);
            } else {
              filters[key] = value;
            }
          }),
        ),
      ),
    ),
  );
  Future<void> poolDates() async {
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2040),
      initialDateRange: filters['date_from'] == null
          ? null
          : DateTimeRange(
              start: DateTime.parse(filters['date_from']),
              end: DateTime.parse(filters['date_to']),
            ),
    );
    if (range != null) {
      updatePool(() {
        filters['date_from'] = range.start.toIso8601String().split('T').first;
        filters['date_to'] = range.end.toIso8601String().split('T').first;
      });
    }
  }

  Future<void> poolExport(List<Map> rows) async {
    String cell(dynamic value) {
      var text = '$value';
      if (RegExp(r'^[=+@\-\t\r]').hasMatch(text)) text = "'$text";
      return '"${text.replaceAll('"', '""')}"';
    }

    final text = [
      [
        'Drive',
        'Code',
        'Company',
        'Applications',
        'Placed',
        'Status',
        'Drive Date',
      ],
      for (final r in rows)
        [
          r['title'],
          r['code'],
          poolCompany(r)['name'] ?? '',
          r['applications'] ?? 0,
          r['placed'] ?? 0,
          r['status'],
          r['scheduled_at'] ?? '',
        ],
    ].map((r) => r.map(cell).join(',')).join('\r\n');
    await saveDownload(utf8.encode(text), 'pool-drives-page-$page.csv');
  }

  Map poolCompany(Map row) =>
      (catalog['companies'] as List? ?? []).cast<Map>().firstWhere(
        (c) => '${c['id']}' == '${row['company_id']}',
        orElse: () => {},
      );
  String poolDate(dynamic raw) {
    final d = DateTime.tryParse('$raw')?.toLocal();
    if (d == null) return 'Not scheduled';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${d.day.toString().padLeft(2, '0')} ${months[d.month - 1]} ${d.year}';
  }

  String poolStatus(dynamic raw) => switch ('$raw') {
    'published' => 'Published',
    'in_progress' => 'Ongoing',
    'scheduled' => 'Upcoming',
    'completed' => 'Completed',
    'draft' => 'Draft',
    _ => fieldLabel('$raw'),
  };
  Color poolStatusColor(dynamic raw) => switch ('$raw') {
    'published' => const Color(0xFF00B978),
    'in_progress' => _poolBlue,
    'scheduled' => const Color(0xFF8A36FF),
    'completed' || 'draft' => const Color(0xFF667896),
    _ => _poolMuted,
  };
  Widget poolBadge(dynamic status) {
    final color = poolStatusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            poolStatus(status),
            style: TextStyle(fontSize: 11, color: color),
          ),
        ],
      ),
    );
  }

  Widget poolIcon(int index, {double size = 40}) {
    const icons = [
      Icons.business_center_outlined,
      Icons.code,
      Icons.stacked_line_chart,
      Icons.campaign_outlined,
      Icons.bar_chart,
      Icons.memory,
      Icons.account_balance,
      Icons.star,
    ];
    final color = _poolColors[index % 4];
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(icons[index % icons.length], color: color, size: size * .56),
    );
  }

  Widget poolTitle(String text, {String? action, VoidCallback? onTap}) =>
      SizedBox(
        height: 24,
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: _poolInk,
                ),
              ),
            ),
            if (action != null)
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: Size.zero,
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: onTap,
                child: Text(
                  action,
                  style: const TextStyle(fontSize: 12, color: _poolBlue),
                ),
              ),
          ],
        ),
      );
  Widget poolMetric(String title, dynamic value, String caption, int index) {
    final c = _poolColors[index];
    return poolBox(
      Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: c.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(15),
            ),
            child: Icon(
              [
                Icons.apartment,
                Icons.verified_user_outlined,
                Icons.work,
                Icons.business_center_outlined,
              ][index],
              color: c,
              size: 30,
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: _poolInk,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  '$value',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 28,
                    height: 1,
                    fontWeight: FontWeight.w700,
                    color: _poolInk,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  caption,
                  style: const TextStyle(fontSize: 11, color: _poolMuted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          SizedBox(
            width: 45,
            height: 40,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final height in [8.0, 14.0, 22.0, 28.0, 23.0, 27.0])
                    Padding(
                      padding: const EdgeInsets.only(right: 2),
                      child: Container(
                        width: 5,
                        height: height,
                        decoration: BoxDecoration(
                          color: c.withValues(alpha: .45),
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(2),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      padding: const EdgeInsets.all(14),
    );
  }

  Widget poolToolbar(Widget child) => LayoutBuilder(
    builder: (context, box) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: box.maxWidth),
        child: IntrinsicWidth(child: child),
      ),
    ),
  );
  Widget poolFilters(BuildContext context, Map statuses) => poolBox(
    Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              flex: 23,
              child: SizedBox(
                height: 44,
                child: TextFormField(
                  key: ValueKey('pool-search-$generation-${search.isEmpty}'),
                  initialValue: search,
                  style: const TextStyle(fontSize: 13),
                  onChanged: (v) => search = v,
                  onFieldSubmitted: (_) {
                    page = 1;
                    load();
                  },
                  decoration: InputDecoration(
                    hintText: 'Search drive name, company, location, type...',
                    hintStyle: const TextStyle(fontSize: 12, color: _poolMuted),
                    prefixIcon: const Icon(Icons.search, size: 19),
                    suffixIcon: IconButton(
                      tooltip: 'Search drives',
                      onPressed: () {
                        page = 1;
                        load();
                      },
                      icon: const Icon(Icons.tune, size: 17),
                    ),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFF),
                    contentPadding: EdgeInsets.zero,
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Color(0xFFDDE6F8)),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              flex: 10,
              child: poolSelect('College', 'college_id', 'All Colleges', [
                for (final c in catalog['colleges'] as List? ?? [])
                  ('${c['id']}', '${c['name']}'),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              flex: 10,
              child: poolSelect('Company', 'company_id', 'All Companies', [
                for (final c in catalog['companies'] as List? ?? [])
                  ('${c['id']}', '${c['name']}'),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              flex: 10,
              child: poolSelect('Department', 'department', 'All Departments', [
                for (final c in data?['departments'] as List? ?? [])
                  ('$c', '$c'),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              flex: 10,
              child: poolSelect('Batch', 'batch', 'All Batches', [
                for (final c in data?['batches'] as List? ?? []) ('$c', '$c'),
              ]),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: poolSelect('Drive Type', 'type', 'All Types', [
                ('multi', 'Multi-College'),
                ('single', 'Single College'),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: poolSelect('Status', 'status', 'All Status', [
                for (final s in [
                  'published',
                  'scheduled',
                  'in_progress',
                  'completed',
                  'draft',
                ])
                  (s, poolStatus(s)),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: poolSelect('Academic Year', 'academic_year', 'All Years', [
                for (final y in [2025, 2026, 2027])
                  ('$y-${y + 1}', '$y-${(y + 1) % 100}'),
              ]),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: SizedBox(
                height: 38,
                child: OutlinedButton.icon(
                  onPressed: poolDates,
                  icon: const Icon(Icons.calendar_month, size: 16),
                  label: Text(
                    filters['date_from'] == null
                        ? 'From date    →    To date'
                        : '${filters['date_from']} → ${filters['date_to']}',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 14),
            poolButton(
              'More Filters',
              Icons.filter_alt_outlined,
              () => showDialog<void>(
                context: context,
                builder: (_) => AlertDialog(
                  title: const Text('Additional drive filters'),
                  content: SizedBox(
                    width: 400,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        poolSelect('Status', 'status', 'All Status', [
                          for (final s in [
                            'published',
                            'scheduled',
                            'in_progress',
                            'completed',
                            'draft',
                          ])
                            (s, poolStatus(s)),
                        ]),
                        const SizedBox(height: 16),
                        poolSelect('Drive Type', 'type', 'All Types', [
                          ('multi', 'Multi-College'),
                          ('single', 'Single College'),
                        ]),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Done'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        poolToolbar(
          Row(
            children: [
              for (final status in [
                '',
                'published',
                'scheduled',
                'in_progress',
                'completed',
                'draft',
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 9),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(13),
                    onTap: () {
                      updatePool(() {
                        status.isEmpty
                            ? filters.remove('status')
                            : filters['status'] = status;
                        page = 1;
                      });
                      load();
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color:
                            filters['status'] == status ||
                                (status.isEmpty && filters['status'] == null)
                            ? const Color(0xFFEDF2FF)
                            : const Color(0xFFF6F8FE),
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color:
                              filters['status'] == status ||
                                  (status.isEmpty && filters['status'] == null)
                              ? const Color(0xFF7193FF)
                              : const Color(0xFFEDF2FC),
                        ),
                      ),
                      child: Row(
                        children: [
                          Text(
                            status.isEmpty
                                ? 'All'
                                : status == 'draft'
                                ? 'Drafts'
                                : poolStatus(status),
                            style: const TextStyle(
                              fontSize: 12,
                              color: _poolInk,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '${status.isEmpty ? statuses.values.fold<int>(0, (sum, v) => sum + (v as num).toInt()) : statuses[status] ?? 0}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _poolInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              const Spacer(),
              poolButton(
                'Save View',
                Icons.save_outlined,
                () => savedView(true),
              ),
              const SizedBox(width: 10),
              poolButton('Reset', Icons.restart_alt, () {
                updatePool(() {
                  search = '';
                  filters.clear();
                  page = 1;
                });
                load();
              }),
              const SizedBox(width: 10),
              poolButton('Search', Icons.search, () {
                page = 1;
                load();
              }, primary: true),
            ],
          ),
        ),
      ],
    ),
  );
  Widget poolCell(Widget child, int flex) => Expanded(
    flex: flex,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 7),
      child: child,
    ),
  );
  Widget poolText(String value, {bool bold = false, Color? color}) => Text(
    value,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: 13,
      color: color ?? _poolInk,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
    ),
  );
  Widget poolRows(List<Map> rows) => Column(
    children: [
      Container(
        height: 39,
        decoration: BoxDecoration(
          color: const Color(0xFFF0F4FF),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 42,
              child: Checkbox(
                value:
                    rows.isNotEmpty &&
                    rows.every((r) => poolSelection.contains('${r['id']}')),
                onChanged: (v) => updatePool(() {
                  v == true
                      ? poolSelection.addAll(rows.map((r) => '${r['id']}'))
                      : poolSelection.clear();
                }),
              ),
            ),
            poolCell(poolText('Drive Details'), 29),
            if (poolColumns.contains('company'))
              poolCell(poolText('Company'), 18),
            if (poolColumns.contains('applications'))
              poolCell(poolText('Applications'), 10),
            if (poolColumns.contains('placed')) poolCell(poolText('Placed'), 7),
            if (poolColumns.contains('package'))
              poolCell(poolText('Package (CTC)'), 11),
            if (poolColumns.contains('status'))
              poolCell(poolText('Status'), 11),
            if (poolColumns.contains('date'))
              poolCell(poolText('Drive Date'), 11),
            const SizedBox(
              width: 32,
              child: Text('Actions', style: TextStyle(fontSize: 10)),
            ),
          ],
        ),
      ),
      if (rows.isEmpty)
        const SizedBox(
          height: 230,
          child: Center(
            child: Text(
              'No pool drives match these filters.',
              style: TextStyle(color: _poolMuted),
            ),
          ),
        ),
      for (int i = 0; i < rows.length; i++)
        Container(
          height: poolCompact ? 49 : 65,
          decoration: BoxDecoration(
            color: poolSelection.contains('${rows[i]['id']}')
                ? const Color(0xFFF3F7FF)
                : null,
            border: const Border(bottom: BorderSide(color: Color(0xFFECF1FB))),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 42,
                child: Checkbox(
                  value: poolSelection.contains('${rows[i]['id']}'),
                  onChanged: (v) => updatePool(() {
                    v == true
                        ? poolSelection.add('${rows[i]['id']}')
                        : poolSelection.remove('${rows[i]['id']}');
                  }),
                ),
              ),
              poolCell(
                InkWell(
                  onTap: () => poolEdit(rows[i]),
                  child: Row(
                    children: [
                      poolIcon(i, size: 34),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            poolText('${rows[i]['title']}', bold: true),
                            const SizedBox(height: 3),
                            poolText(
                              '${rows[i]['code']} · ${rows[i]['job_title']}',
                              color: _poolMuted,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                29,
              ),
              if (poolColumns.contains('company'))
                poolCell(
                  Row(
                    children: [
                      Container(
                        width: 33,
                        height: 33,
                        decoration: BoxDecoration(
                          border: Border.all(color: _poolLine),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Icon(
                          Icons.business,
                          color: _poolColors[i % 4],
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            poolText('${poolCompany(rows[i])['name'] ?? '—'}'),
                            poolText(
                              '${poolCompany(rows[i])['industry'] ?? ''}',
                              color: _poolMuted,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  18,
                ),
              if (poolColumns.contains('applications'))
                poolCell(
                  Center(child: poolText('${rows[i]['applications'] ?? 0}')),
                  10,
                ),
              if (poolColumns.contains('placed'))
                poolCell(
                  Center(child: poolText('${rows[i]['placed'] ?? 0}')),
                  7,
                ),
              if (poolColumns.contains('package'))
                poolCell(
                  poolText(
                    rows[i]['annual_ctc'] == null
                        ? '—'
                        : '₹ ${(num.tryParse('${rows[i]['annual_ctc']}') ?? 0) / 100000} LPA',
                  ),
                  11,
                ),
              if (poolColumns.contains('status'))
                poolCell(
                  Align(
                    alignment: Alignment.centerLeft,
                    child: poolBadge(rows[i]['status']),
                  ),
                  11,
                ),
              if (poolColumns.contains('date'))
                poolCell(
                  Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      poolText(poolDate(rows[i]['scheduled_at'])),
                      poolText(
                        rows[i]['scheduled_at'] == null
                            ? 'Not scheduled'
                            : '${DateTime.tryParse('${rows[i]['scheduled_at']}')?.difference(DateTime.now()).inDays ?? 0} days from today',
                        color: _poolMuted,
                      ),
                    ],
                  ),
                  11,
                ),
              SizedBox(
                width: 32,
                child: PopupMenuButton<String>(
                  tooltip: 'Drive actions',
                  padding: EdgeInsets.zero,
                  icon: const Icon(Icons.more_vert, size: 19),
                  onSelected: (v) => action(() async {
                    if (v == 'edit') {
                      await poolEdit(rows[i]);
                    } else if (v == 'colleges') {
                      await collegeApproval(rows[i]);
                    } else if (v == 'share') {
                      await poolShare(
                        context,
                        '/public/pool/${rows[i]['registration_token']}',
                      );
                    } else {
                      await api.request(
                        '$poolRoot/drives/${rows[i]['id']}/publish',
                        method: 'POST',
                      );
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
                    if (api.can('admin.write') && rows[i]['status'] == 'draft')
                      const PopupMenuItem(
                        value: 'publish',
                        child: Text('Publish drive'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
    ],
  );
  Widget poolTable(List<Map> rows) => poolBox(
    ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 500),
      child: Column(
        children: [
          poolToolbar(
            Row(
              children: [
                for (final tab in [
                  ('list', 'Drive List', Icons.business_center_outlined),
                  ('calendar', 'Calendar View', Icons.calendar_month),
                  ('kanban', 'Kanban View', Icons.view_kanban_outlined),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: view == tab.$1 ? _poolBlue : _poolInk,
                        backgroundColor: view == tab.$1
                            ? const Color(0xFFF1F5FF)
                            : null,
                      ),
                      onPressed: () => updatePool(() => view = tab.$1),
                      icon: Icon(tab.$3, size: 16),
                      label: Text(tab.$2, style: const TextStyle(fontSize: 12)),
                    ),
                  ),
                const Spacer(),
                PopupMenuButton<String>(
                  tooltip: 'Export',
                  onSelected: (_) => poolExport(
                    poolSelection.isEmpty
                        ? rows
                        : rows
                              .where(
                                (r) => poolSelection.contains('${r['id']}'),
                              )
                              .toList(),
                  ),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'csv',
                      child: Text(
                        poolSelection.isEmpty
                            ? 'Export current page (CSV)'
                            : 'Export selected drives (CSV)',
                      ),
                    ),
                  ],
                  child: poolToolLabel('Export'),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<String>(
                  tooltip: 'Columns',
                  onSelected: (v) => updatePool(() {
                    poolColumns.contains(v)
                        ? poolColumns.remove(v)
                        : poolColumns.add(v);
                  }),
                  itemBuilder: (_) => [
                    for (final key in [
                      'company',
                      'applications',
                      'placed',
                      'package',
                      'status',
                      'date',
                    ])
                      CheckedPopupMenuItem(
                        value: key,
                        checked: poolColumns.contains(key),
                        child: Text(fieldLabel(key)),
                      ),
                  ],
                  child: poolToolLabel('Columns', Icons.view_column_outlined),
                ),
                const SizedBox(width: 8),
                PopupMenuButton<String>(
                  tooltip: 'Sort drives',
                  onSelected: (v) => updatePool(() {
                    poolDescending = poolSort == v ? !poolDescending : false;
                    poolSort = v;
                  }),
                  itemBuilder: (_) => [
                    for (final key in ['title', 'scheduled_at', 'status'])
                      PopupMenuItem(value: key, child: Text(fieldLabel(key))),
                  ],
                  child: poolToolLabel('Sort', Icons.sort),
                ),
                IconButton(
                  tooltip: 'Compact list',
                  onPressed: () => updatePool(() => poolCompact = !poolCompact),
                  icon: const Icon(Icons.view_list, color: _poolBlue, size: 20),
                ),
                IconButton(
                  tooltip: 'Card view',
                  onPressed: () => updatePool(
                    () => view = view == 'cards' ? 'list' : 'cards',
                  ),
                  icon: const Icon(Icons.grid_view, size: 18),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (view == 'list')
            poolRows(rows)
          else if (view == 'kanban')
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final status in [
                    'draft',
                    'published',
                    'scheduled',
                    'in_progress',
                    'completed',
                  ])
                    SizedBox(
                      width: 225,
                      child: Column(
                        children: [
                          poolBadge(status),
                          for (final r in rows.where(
                            (r) => r['status'] == status,
                          ))
                            Card(
                              child: ListTile(
                                title: poolText('${r['title']}', bold: true),
                                subtitle: poolText(poolDate(r['scheduled_at'])),
                                onTap: () => poolEdit(r),
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            )
          else if (view == 'calendar')
            Column(
              children: [
                for (final r in rows)
                  ListTile(
                    leading: const Icon(Icons.calendar_month, color: _poolBlue),
                    title: poolText(poolDate(r['scheduled_at']), bold: true),
                    subtitle: poolText('${r['title']}'),
                    onTap: () => poolEdit(r),
                  ),
              ],
            )
          else
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (int i = 0; i < rows.length; i++)
                  SizedBox(
                    width: 270,
                    child: Card(
                      child: ListTile(
                        leading: poolIcon(i),
                        title: poolText('${rows[i]['title']}', bold: true),
                        subtitle: poolText(poolDate(rows[i]['scheduled_at'])),
                        onTap: () => poolEdit(rows[i]),
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 12),
          Row(
            children: [
              Text(
                '${data?['total'] ?? 0} drives · Page $page',
                style: const TextStyle(fontSize: 12, color: _poolMuted),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () => savedView(false),
                icon: const Icon(Icons.bookmark_outline, size: 16),
                label: const Text(
                  'Saved views',
                  style: TextStyle(fontSize: 12),
                ),
              ),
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
        ],
      ),
    ),
    padding: const EdgeInsets.all(12),
  );
  Widget poolToolLabel(String label, [IconData? icon]) => Container(
    height: 34,
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      color: const Color(0xFFF8FAFF),
      borderRadius: BorderRadius.circular(7),
      border: Border.all(color: const Color(0xFFDDE6F8)),
    ),
    child: Row(
      children: [
        if (icon != null) ...[
          Icon(icon, size: 15, color: _poolInk),
          const SizedBox(width: 6),
        ],
        Text(label, style: const TextStyle(fontSize: 12, color: _poolInk)),
        const SizedBox(width: 6),
        const Icon(Icons.keyboard_arrow_down, size: 15, color: _poolInk),
      ],
    ),
  );
  Widget poolSide(List<Map> rows, Map stages) {
    final placed =
        (stages['joined'] as num? ?? 0) + (stages['offered'] as num? ?? 0);
    final total = stages.values.fold<num>(0, (a, b) => a + (b as num));
    final rejected =
        (stages['rejected'] as num? ?? 0) + (stages['ineligible'] as num? ?? 0);
    final withdrawn = stages['withdrawn'] as num? ?? 0;
    final progress = math.max(0, total - placed - rejected - withdrawn);
    final values = [placed, progress, rejected, withdrawn];
    const shades = [
      Color(0xFF00C987),
      Color(0xFF388AFF),
      Color(0xFFFFA221),
      Color(0xFFFF4F63),
    ];
    return Column(
      children: [
        poolBox(
          Column(
            children: [
              poolTitle(
                'Placement Overview',
                action: 'View Analytics →',
                onTap: () => context.go('/pool-analytics'),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  SizedBox(
                    width: 126,
                    height: 126,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: const Size(126, 126),
                          painter: _PoolDonut(
                            values.map((v) => v.toDouble()).toList(),
                            shades,
                          ),
                        ),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '$placed',
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w700,
                                color: _poolInk,
                              ),
                            ),
                            const Text(
                              'Placed',
                              style: TextStyle(fontSize: 12, color: _poolMuted),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      children: [
                        for (int i = 0; i < 4; i++)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                Container(
                                  width: 9,
                                  height: 9,
                                  decoration: BoxDecoration(
                                    color: shades[i],
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    [
                                      'Placed',
                                      'In Progress',
                                      'Not Selected',
                                      'Withdrawn',
                                    ][i],
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: _poolInk,
                                    ),
                                  ),
                                ),
                                Text(
                                  '${values[i]} (${total == 0 ? '0.0' : (100 * values[i] / total).toStringAsFixed(1)}%)',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: _poolInk,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 13),
              const Divider(height: 12, color: _poolLine),
              const SizedBox(height: 4),
              poolTitle('Monthly Drive Activity'),
              const SizedBox(height: 12),
              SizedBox(
                height: 106,
                child: CustomPaint(
                  size: const Size(double.infinity, 106),
                  painter: _PoolActivity(rows),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        poolBox(
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 265),
            child: Column(
              children: [
                poolTitle(
                  'Recent Drives',
                  action: 'View all →',
                  onTap: () {
                    updatePool(() {
                      filters.clear();
                      search = '';
                      page = 1;
                    });
                    load();
                  },
                ),
                const SizedBox(height: 4),
                for (int i = 0; i < math.min(5, rows.length); i++)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: poolIcon(i),
                    title: poolText('${rows[i]['title']}', bold: true),
                    subtitle: poolText(
                      '${poolCompany(rows[i])['name'] ?? ''}',
                      color: _poolMuted,
                    ),
                    trailing: poolBadge(rows[i]['status']),
                    onTap: () => poolEdit(rows[i]),
                  ),
                if (rows.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(20),
                    child: Text(
                      'No pool drives yet.',
                      style: TextStyle(color: _poolMuted),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        poolQuickActions(),
      ],
    );
  }

  Widget poolQuickActions() => poolBox(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        poolTitle('Quick Actions'),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final a in [
              ('Create\nPool Drive', Icons.add_circle, 0),
              ('Add\nCollege', Icons.account_balance, 1),
              ('Invite\nCompanies', Icons.groups, 2),
              ('Generate\nReport', Icons.description, 3),
            ])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: InkWell(
                    onTap: () {
                      switch (a.$3) {
                        case 0:
                          poolCreate();
                        case 1:
                          action(() => createRegistryItem(false));
                        case 2:
                          context.go('/companies');
                        default:
                          context.go('/pool-analytics');
                      }
                    },
                    child: Container(
                      height: 92,
                      decoration: BoxDecoration(
                        color: _poolColors[const [1, 2, 0, 3][a.$3]].withValues(
                          alpha: .06,
                        ),
                        border: Border.all(
                          color: _poolColors[const [1, 2, 0, 3][a.$3]]
                              .withValues(alpha: .12),
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            a.$2,
                            color: _poolColors[const [1, 2, 0, 3][a.$3]],
                            size: 25,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            a.$1,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 11,
                              height: 1.1,
                              color: _poolInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );

  Widget referencePool(BuildContext context, List<Map> original) =>
      LayoutBuilder(
        builder: (context, box) => box.maxWidth < 1250
            ? SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: 1434,
                  height: box.maxHeight,
                  child: referencePoolCanvas(context, original),
                ),
              )
            : referencePoolCanvas(context, original),
      );
  Widget referencePoolCanvas(BuildContext context, List<Map> original) {
    final rows = [...original]
      ..sort((a, b) {
        final result = '${a[poolSort] ?? ''}'.compareTo('${b[poolSort] ?? ''}');
        return poolDescending ? -result : result;
      });
    final statuses = Map<String, dynamic>.from(
      metrics?['drive_statuses'] ?? {},
    );
    final stages = Map<String, dynamic>.from(
      metrics?['application_stages'] ?? {},
    );
    final driveTotal = statuses.values.fold<num>(0, (a, b) => a + (b as num));
    final applications = stages.values.fold<num>(0, (a, b) => a + (b as num));
    final placed =
        (stages['joined'] as num? ?? 0) + (stages['offered'] as num? ?? 0);
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF4F7FF), Color(0xFFEDF5FF), Color(0xFFF7FAFF)],
        ),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final aside = box.maxWidth >= 1250 ? 350.0 : 300.0;
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 14, 20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 53,
                            height: 53,
                            decoration: BoxDecoration(
                              color: const Color(0xFFDFEAFF),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(
                              Icons.account_balance,
                              color: _poolBlue,
                              size: 31,
                            ),
                          ),
                          const SizedBox(width: 18),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Pool Campus Drives',
                                  style: TextStyle(
                                    fontSize: 24,
                                    fontWeight: FontWeight.w700,
                                    color: _poolInk,
                                  ),
                                ),
                                SizedBox(height: 5),
                                Text(
                                  'Multi-college recruitment with a clear source for every candidate.',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: _poolMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (api.can('companies.write')) ...[
                            poolButton(
                              'Add College',
                              Icons.school_outlined,
                              busy
                                  ? null
                                  : () =>
                                        action(() => createRegistryItem(false)),
                            ),
                            const SizedBox(width: 14),
                            poolButton(
                              'Create Pool Drive',
                              Icons.add,
                              busy ? null : poolCreate,
                              primary: true,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 100,
                        child: Row(
                          children: [
                            Expanded(
                              child: poolMetric(
                                'Total Drives',
                                driveTotal,
                                '${statuses['in_progress'] ?? 0} active drives',
                                0,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: poolMetric(
                                'Total Applicants',
                                applications,
                                'Across all drives',
                                1,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: poolMetric(
                                'Placed Students',
                                placed,
                                '${applications == 0 ? '0.0' : (100 * placed / applications).toStringAsFixed(1)}% success rate',
                                2,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: poolMetric(
                                'Partner Companies',
                                data?['partner_companies'] ??
                                    rows
                                        .map((r) => r['company_id'])
                                        .toSet()
                                        .length,
                                'Active recruiters',
                                3,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      poolFilters(context, statuses),
                      const SizedBox(height: 10),
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            error!,
                            style: const TextStyle(color: Colors.red),
                          ),
                        ),
                      if (data == null && error == null)
                        const SizedBox(
                          height: 200,
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else
                        poolTable(rows),
                    ],
                  ),
                ),
                const SizedBox(width: 18),
                SizedBox(width: aside, child: poolSide(rows, stages)),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _PoolDonut extends CustomPainter {
  final List<double> values;
  final List<Color> colors;
  _PoolDonut(this.values, this.colors);
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final total = values.fold<double>(0, (a, b) => a + b);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 20;
    double start = -math.pi / 2;
    canvas.drawCircle(
      rect.center,
      size.width / 2 - 11,
      paint..color = const Color(0xFFEDF2FC),
    );
    if (total == 0) return;
    for (int i = 0; i < values.length; i++) {
      final sweep = values[i] / total * math.pi * 2;
      canvas.drawArc(
        rect.deflate(11),
        start,
        sweep > .02 ? sweep - .02 : sweep,
        false,
        paint..color = colors[i],
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _PoolDonut old) => true;
}

class _PoolActivity extends CustomPainter {
  final List<Map> drives;
  _PoolActivity(this.drives);
  @override
  void paint(Canvas canvas, Size size) {
    final now = DateTime.now();
    final months = List.generate(
      6,
      (i) => DateTime(now.year, now.month - 5 + i),
    );
    final counts = [
      for (final month in months)
        drives.where((r) {
          final date = DateTime.tryParse('${r['scheduled_at']}');
          return date != null &&
              date.year == month.year &&
              date.month == month.month;
        }).length,
    ];
    final maxCount = math.max(9, counts.fold<int>(0, math.max));
    final width = (size.width - 26) / 6;
    for (int i = 0; i <= 3; i++) {
      final y = 10 + (size.height - 35) * i / 3;
      canvas.drawLine(
        Offset(23, y),
        Offset(size.width, y),
        Paint()..color = _poolLine,
      );
      _label(
        canvas,
        '${(maxCount * (3 - i) / 3).round()}',
        Offset(5, y - 5),
        10,
      );
    }
    for (int i = 0; i < 6; i++) {
      final height = (size.height - 35) * counts[i] / maxCount;
      final rect = Rect.fromLTWH(
        30 + i * width,
        size.height - 25 - height,
        width * .62,
        height,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF3B72FF), Color(0xFF74C4FF)],
          ).createShader(rect),
      );
      _label(
        canvas,
        [
          'Jan',
          'Feb',
          'Mar',
          'Apr',
          'May',
          'Jun',
          'Jul',
          'Aug',
          'Sep',
          'Oct',
          'Nov',
          'Dec',
        ][months[i].month - 1],
        Offset(30 + i * width, size.height - 17),
        11,
      );
    }
  }

  void _label(Canvas c, String text, Offset at, double font) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: font,
          color: _poolMuted,
          fontFamily: 'CampusCondensed',
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(c, at);
  }

  @override
  bool shouldRepaint(covariant _PoolActivity old) => true;
}
