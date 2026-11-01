part of '../../main.dart';

String reportMoney(dynamic raw, [String currency = 'INR']) {
  final value = num.tryParse('$raw');
  if (value == null) return '—';
  return currency == 'INR'
      ? '₹ ${(value / 100000).toStringAsFixed(1)} LPA'
      : '$currency ${value.toStringAsFixed(0)}';
}

String reportNumber(dynamic raw, {int digits = 0}) => raw is num
    ? raw.toStringAsFixed(digits)
    : num.tryParse('$raw')?.toStringAsFixed(digits) ?? '—';

extension _ReportReference on _OperationalReportsPageState {
  Map<String, dynamic> get reportScope => Uri.splitQueryString(parameters)
    ..remove('page')
    ..removeWhere((k, v) => v.isEmpty);
  Map<String, String> get reportYears {
    final now = DateTime.now();
    return {
      '': 'All Years',
      for (var i = 0; i < 5; i++)
        '${now.year - i}-${((now.year - i + 1) % 100).toString().padLeft(2, '0')}':
            '${now.year - i}-${((now.year - i + 1) % 100).toString().padLeft(2, '0')}',
      if (year.isNotEmpty) year: year,
    };
  }

  Future<void> reportViews() async {
    try {
      final result = await api.request('/v1/grids/report_$report/views');
      if (!mounted) return;
      final selected = await showDialog<Map>(
        context: context,
        builder: (c) => SimpleDialog(
          title: const Text('Saved Report Views'),
          children: [
            if ((result['items'] as List).isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text(
                  'No saved views yet. Use Save view above the table.',
                ),
              ),
            for (final view in result['items'])
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, view),
                child: Text('${view['name']}'),
              ),
          ],
        ),
      );
      if (selected != null) {
        final layout = Map<String, dynamic>.from(selected['layout']);
        final scope = Map<String, dynamic>.from(
          layout['query']?['report_filters'] ?? {},
        );
        updateReport(() {
          company = '${scope['company_id'] ?? ''}';
          department = '${scope['department_id'] ?? ''}';
          batch = '${scope['batch_id'] ?? ''}';
          year = '${scope['academic_year'] ?? ''}';
          from = '${scope['date_from'] ?? ''}';
          to = '${scope['date_to'] ?? ''}';
          reportLoadedLayout = layout;
          generation++;
          page = 1;
          presentation = 0;
        });
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> reportDateRange() async {
    final now = DateTime.now();
    final dates = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year + 3),
      initialDateRange: from.isNotEmpty && to.isNotEmpty
          ? DateTimeRange(
              start: DateTime.parse(from).toLocal(),
              end: DateTime.parse(to).toLocal(),
            )
          : null,
    );
    if (dates != null) {
      updateReport(() {
        from = dates.start.toUtc().toIso8601String();
        to = dates.end
            .add(const Duration(days: 1))
            .subtract(const Duration(microseconds: 1))
            .toUtc()
            .toIso8601String();
        page = 1;
      });
    }
  }

  Widget reportHeader() => Wrap(
    alignment: WrapAlignment.spaceBetween,
    runSpacing: 14,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      SizedBox(
        width: math.min(650, MediaQuery.sizeOf(context).width - 72),
        child: Row(
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: const Color(0xFFE1EDFF),
                borderRadius: BorderRadius.circular(15),
              ),
              child: const Icon(
                Icons.description_outlined,
                color: crmAccent,
                size: 29,
              ),
            ),
            const SizedBox(width: 18),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Placement Reports',
                    style: TextStyle(fontSize: 31, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    'Operational reports from persisted applications, attendance, results and offers.',
                    style: TextStyle(fontSize: 13, color: crmMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          poolReportButton('Saved Views', Icons.bookmark_outline, reportViews),
          poolReportButton(
            'Schedule Report',
            Icons.calendar_month_outlined,
            () => context.go('/custom-reports'),
          ),
          PopupMenuButton<String>(
            tooltip: 'Export placement report',
            onSelected: download,
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'csv', child: Text('Export CSV')),
              PopupMenuItem(value: 'xlsx', child: Text('Export Excel')),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: workspaceLine),
                borderRadius: BorderRadius.circular(7),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.upload_outlined, color: crmAccent, size: 18),
                  SizedBox(width: 10),
                  Text(
                    'Export',
                    style: TextStyle(color: crmAccent, fontSize: 13),
                  ),
                  SizedBox(width: 14),
                  Icon(Icons.expand_more, color: crmAccent, size: 17),
                ],
              ),
            ),
          ),
          poolReportButton(
            'Generate Report',
            Icons.add,
            () => updateReport(() {
              generation++;
              page = 1;
            }),
            primary: true,
          ),
        ],
      ),
    ],
  );
  Widget poolReportButton(
    String label,
    IconData icon,
    VoidCallback callback, {
    bool primary = false,
  }) => OutlinedButton.icon(
    style: primary ? CampusButtons.primary() : CampusButtons.secondary(),
    onPressed: callback,
    icon: Icon(icon, size: 17),
    label: Text(label, style: const TextStyle(fontSize: 13)),
  );
  Widget reportMetricCards(Map insights) {
    final metrics = Map<String, dynamic>.from(insights['metrics'] ?? {});
    final packages = List<Map>.from(insights['packages'] ?? []);
    final trend = List<Map>.from(insights['trend'] ?? []);
    final entries = [
      (
        'Total Applicants',
        reportNumber(metrics['total_applicants']),
        Icons.groups_outlined,
        crmAccent,
        'applicants',
      ),
      (
        'Placed Students',
        reportNumber(metrics['placed_students']),
        Icons.school_outlined,
        const Color(0xFF00BE86),
        'placed',
      ),
      (
        'Placement Rate',
        metrics['placement_rate'] == null
            ? '—'
            : '${reportNumber(metrics['placement_rate'], digits: 1)}%',
        Icons.percent,
        const Color(0xFF8C42FF),
        'placed',
      ),
      (
        'Average Package',
        packages.length == 1
            ? reportMoney(
                packages.first['average_package'],
                '${packages.first['currency']}',
              )
            : packages.isEmpty
            ? '—'
            : 'Multiple currencies',
        Icons.toll,
        const Color(0xFFFFAD16),
        'average_package',
      ),
      (
        'Offers Released',
        reportNumber(metrics['offers_released']),
        Icons.description_outlined,
        crmAccent,
        'offers',
      ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth >= 1100
            ? (box.maxWidth - 48) / 5
            : box.maxWidth >= 650
            ? (box.maxWidth - 24) / 3
            : box.maxWidth >= 430
            ? (box.maxWidth - 12) / 2
            : box.maxWidth;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final entry in entries)
              SizedBox(
                width: width,
                child: referenceCard(
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 45,
                        height: 45,
                        decoration: BoxDecoration(
                          color: entry.$4.withValues(alpha: .1),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Icon(entry.$3, size: 26, color: entry.$4),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.$1,
                              style: const TextStyle(
                                fontSize: 12,
                                color: crmMuted,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              entry.$2,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 25,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Across selected filters',
                              style: TextStyle(fontSize: 10, color: crmMuted),
                            ),
                          ],
                        ),
                      ),
                      if (box.maxWidth >= 1100)
                        Padding(
                          padding: const EdgeInsets.only(top: 28),
                          child: SizedBox(
                            width: 60,
                            height: 40,
                            child: CustomPaint(
                              painter: _ReportSpark(
                                values: trend
                                    .map(
                                      (row) =>
                                          num.tryParse('${row[entry.$5]}')
                                              ?.toDouble() ??
                                          0,
                                    )
                                    .toList(),
                                color: entry.$4,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  padding: const EdgeInsets.all(14),
                  minHeight: 104,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget reportFilterField(String label, Widget child) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(fontSize: 11, color: crmMuted)),
      const SizedBox(height: 6),
      child,
    ],
  );
  Widget reportSelect(
    String key,
    String value,
    Map<String, String> values,
    ValueChanged<String> change,
  ) => DropdownButtonFormField<String>(
    key: ValueKey('report-$key-$value'),
    initialValue: values.containsKey(value) ? value : '',
    isExpanded: true,
    decoration: const InputDecoration(
      contentPadding: EdgeInsets.symmetric(horizontal: 11, vertical: 11),
    ),
    items: values.entries
        .map(
          (e) => DropdownMenuItem(
            value: e.key,
            child: Text(
              e.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        )
        .toList(),
    onChanged: (v) {
      if (v != null) {
        updateReport(() {
          change(v);
          page = 1;
          reportLoadedLayout = null;
        });
      }
    },
  );
  Widget reportFilters(Map catalog, Map operations) => referenceCard(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Row(
          children: [
            Icon(Icons.filter_alt_outlined, color: crmAccent, size: 28),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Report Builder & Filters',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  SizedBox(height: 3),
                  Text(
                    'Customize your report with filters to get precise insights',
                    style: TextStyle(fontSize: 12, color: crmMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, box) {
            final fields = [
              reportFilterField(
                'Report Type',
                reportSelect('type', report, reports, (v) => report = v),
              ),
              reportFilterField(
                'Company',
                reportSelect('company', company, {
                  '': 'All Companies',
                  for (final row in operations['companies'] ?? [])
                    '${row['id']}': '${row['name']}',
                }, (v) => company = v),
              ),
              reportFilterField(
                'Department',
                reportSelect('department', department, {
                  '': 'All Departments',
                  for (final row in catalog['departments'] ?? [])
                    '${row['id']}': '${row['name']}',
                }, (v) => department = v),
              ),
              reportFilterField(
                'Batch',
                reportSelect('batch', batch, {
                  '': 'All Batches',
                  for (final row in catalog['batches'] ?? [])
                    '${row['id']}': '${row['name']}',
                }, (v) => batch = v),
              ),
              reportFilterField(
                'Academic Year',
                reportSelect('year', year, reportYears, (v) => year = v),
              ),
              reportFilterField(
                'Date Range',
                OutlinedButton(
                  onPressed: reportDateRange,
                  style: CampusButtons.secondary().copyWith(
                    padding: const WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 10),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.calendar_month_outlined, size: 16),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          from.isEmpty
                              ? 'Select range'
                              : '${poolReportDate(from)} → ${poolReportDate(to)}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 10),
                        ),
                      ),
                      const Icon(Icons.arrow_forward, size: 13),
                    ],
                  ),
                ),
              ),
            ];
            return box.maxWidth >= 850
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < fields.length; i++) ...[
                        if (i > 0) const SizedBox(width: 12),
                        Expanded(
                          flex: [16, 13, 13, 10, 10, 14][i],
                          child: fields[i],
                        ),
                      ],
                    ],
                  )
                : Wrap(
                    spacing: 12,
                    runSpacing: 14,
                    children: [
                      for (final field in fields)
                        SizedBox(
                          width: box.maxWidth >= 530
                              ? (box.maxWidth - 12) / 2
                              : box.maxWidth,
                          child: field,
                        ),
                    ],
                  );
          },
        ),
        if (company.isNotEmpty ||
            department.isNotEmpty ||
            batch.isNotEmpty ||
            year.isNotEmpty ||
            from.isNotEmpty ||
            to.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: () => updateReport(() {
                company = '';
                department = '';
                batch = '';
                year = '';
                from = '';
                to = '';
                reportLoadedLayout = null;
                page = 1;
              }),
              icon: const Icon(Icons.restart_alt, size: 15),
              label: const Text('Reset Filters'),
            ),
          ),
      ],
    ),
  );
  String poolReportDate(String raw) {
    final date = DateTime.tryParse(raw)?.toLocal();
    if (date == null) return '—';
    return '${date.day.toString().padLeft(2, '0')} ${['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][date.month - 1]} ${date.year}';
  }

  List<GridColumnDefinition<Map<String, dynamic>>> reportCompanyColumns(
    Map data,
  ) {
    final fields = Set<String>.from(
      data['columns'] ??
          ((data['items'] as List? ?? []).isEmpty
              ? []
              : (data['items'][0] as Map).keys),
    );
    return [
      if (fields.contains('group'))
        GridColumnDefinition(
          field: 'group',
          title: 'Company',
          width: 215,
          value: (r) => r['group'],
          cellBuilder: (context, row) {
            final words = '${row['group']}'
                .split(' ')
                .where((s) => s.isNotEmpty && s != 'SYNTHETIC')
                .toList();
            final initial = words.take(2).map((w) => w[0]).join();
            return Row(
              children: [
                Container(
                  width: 29,
                  height: 29,
                  decoration: BoxDecoration(
                    color: [
                      crmAccent,
                      const Color(0xFF7251CE),
                      const Color(0xFF00AA8B),
                    ][initial.hashCode.abs() % 3],
                    borderRadius: BorderRadius.circular(8),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    initial,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${row['group']}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'CampusForm',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${row['industry'] ?? 'Recruitment partner'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'CampusForm',
                          fontSize: 10,
                          color: crmMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      if (fields.contains('applicants'))
        GridColumnDefinition(
          field: 'applicants',
          title: 'Applicants',
          type: 'number',
          width: 85,
          value: (r) => r['applicants'],
        ),
      if (fields.contains('placed_students'))
        GridColumnDefinition(
          field: 'placed_students',
          title: 'Placed',
          type: 'number',
          width: 75,
          value: (r) => r['placed_students'],
        ),
      if (fields.contains('placement_rate'))
        GridColumnDefinition(
          field: 'placement_rate',
          title: 'Placement Rate',
          type: 'number',
          width: 120,
          value: (r) => r['placement_rate'],
          cellBuilder: (context, row) {
            final rate = num.tryParse('${row['placement_rate']}');
            return Row(
              children: [
                Text(
                  rate == null ? '—' : '${rate.toStringAsFixed(1)}%',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: LinearProgressIndicator(
                    value: ((rate ?? 0) / 100).clamp(0, 1).toDouble(),
                    minHeight: 7,
                    borderRadius: BorderRadius.circular(4),
                    color: crmAccent,
                    backgroundColor: const Color(0xFFE4EDFF),
                  ),
                ),
              ],
            );
          },
        ),
      if (fields.contains('average_package'))
        GridColumnDefinition(
          field: 'average_package',
          title: 'Average Package',
          type: 'number',
          width: 120,
          value: (r) => r['average_package'],
          cellBuilder: (context, row) => Text(
            reportMoney(row['average_package'], '${row['currency'] ?? 'INR'}'),
            style: const TextStyle(fontSize: 11),
          ),
        ),
      if (fields.contains('drive_date'))
        GridColumnDefinition(
          field: 'drive_date',
          title: 'Drive Date',
          type: 'date',
          width: 110,
          value: (r) => r['drive_date'],
          cellBuilder: (context, row) => Text(
            poolReportDate('${row['drive_date']}'),
            style: const TextStyle(fontSize: 11),
          ),
        ),
      if (fields.contains('status'))
        GridColumnDefinition(
          field: 'status',
          title: 'Status',
          width: 90,
          value: (r) => r['status'],
          cellBuilder: (context, row) => crmBadge(
            '${row['status'] ?? 'No drives'}',
            color: row['status'] == 'Completed'
                ? const Color(0xFF00AA77)
                : row['status'] == 'Ongoing'
                ? crmAccent
                : const Color(0xFFE49A17),
          ),
        ),
    ];
  }

  Future<void> reportPreview(Map row) async {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('${row['group'] ?? 'Report record'}'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final e in row.entries.where(
                  (e) => ![
                    'company_id',
                    'id',
                    'record_version',
                    'updated_at',
                  ].contains(e.key),
                ))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      '${fieldLabel(e.key)}: ${e.value ?? '—'}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget reportResults(Map data) => referenceCard(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final item in [
                (Icons.table_chart_outlined, 'Table View'),
                (Icons.bar_chart, 'Analytics'),
                (Icons.insights_outlined, 'Charts'),
                (Icons.pivot_table_chart_outlined, 'Pivot View'),
              ].asMap().entries)
                Container(
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: presentation == item.key
                            ? crmAccent
                            : Colors.transparent,
                        width: 3,
                      ),
                    ),
                  ),
                  child: TextButton.icon(
                    onPressed: () =>
                        updateReport(() => presentation = item.key),
                    style: TextButton.styleFrom(
                      foregroundColor: presentation == item.key
                          ? crmAccent
                          : crmMuted,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                    ),
                    icon: Icon(item.value.$1, size: 18),
                    label: Text(
                      item.value.$2,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const Divider(height: 1, color: workspaceLine),
        const SizedBox(height: 12),
        if (presentation != 0)
          ReferenceReportInsight(
            rows: List<Map<String, dynamic>>.from(
              (data['items'] as List? ?? []).map(
                (r) => Map<String, dynamic>.from(r),
              ),
            ),
            mode: presentation,
          )
        else
          PlacementDataGrid<Map<String, dynamic>>(
            key: reportGridKey,
            embedded: true,
            reportPresentation: true,
            showColumnGroups: false,
            columns: report == 'company' ? reportCompanyColumns(data) : null,
            onPreview: reportPreview,
            initialQuery: {'report_filters': reportScope},
            defaultView: GridViewPreset(
              'Placement report',
              reportLoadedLayout ??
                  {
                    'query': {
                      'size': 10,
                      'report_filters': reportScope,
                      if (report == 'company')
                        'sorts': [
                          {'field': 'applicants', 'direction': 'desc'},
                          {'field': 'placed_students', 'direction': 'desc'},
                        ],
                    },
                  },
            ),
            adapter: HttpGridDataSourceAdapter(
              'report_$report',
              scope: {'report_filters': reportScope},
            ),
          ),
      ],
    ),
    padding: const EdgeInsets.all(12),
  );
  Widget reportReference(
    BuildContext context,
    Map catalog,
    Map operations,
    Map data,
    Map insights,
  ) => ReferenceWorkspaceFrame(
    child: LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 1180;
        final left = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            reportFilters(catalog, operations),
            const SizedBox(height: 14),
            reportResults(data),
          ],
        );
        final right = reportInsightPanel(insights);
        return SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              reportHeader(),
              const SizedBox(height: 18),
              reportMetricCards(insights),
              const SizedBox(height: 14),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: left),
                    const SizedBox(width: 14),
                    SizedBox(width: 370, child: right),
                  ],
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [left, const SizedBox(height: 14), right],
                ),
            ],
          ),
        );
      },
    ),
  );
  Future<void> reportInsightDetails(Map insights) async {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Placement Report Insights'),
        content: SizedBox(
          width: 540,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${insights['definition'] ?? 'Insights reflect the selected report filters.'}',
                  style: const TextStyle(fontSize: 13, color: crmMuted),
                ),
                const SizedBox(height: 20),
                for (final e in (insights['metrics'] as Map? ?? {}).entries)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(fieldLabel('${e.key}')),
                    trailing: Text(
                      reportNumber(e.value),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget reportInsightPanel(Map insights) {
    final metrics = Map<String, dynamic>.from(insights['metrics'] ?? {});
    final total = (metrics['total_applicants'] ?? 0) as num;
    final groups = [
      (
        'Placed Students',
        (metrics['placed_students'] ?? 0) as num,
        const Color(0xFF00C791),
      ),
      (
        'In Progress',
        (metrics['in_progress'] ?? 0) as num,
        const Color(0xFF4A91FF),
      ),
      (
        'Not Placed',
        (metrics['not_placed'] ?? 0) as num,
        const Color(0xFFFFCC63),
      ),
    ];
    return referenceCard(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFFE9F1FF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(Icons.bar_chart, color: crmAccent, size: 24),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Report Insights',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Key highlights and analysis',
                      style: TextStyle(fontSize: 10, color: crmMuted),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 95,
                child: reportSelect(
                  'insights-year',
                  year,
                  reportYears,
                  (value) => year = value,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          referenceCard(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Placement Status Overview',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => reportInsightDetails(insights),
                      style: TextButton.styleFrom(
                        minimumSize: const Size(0, 24),
                        padding: EdgeInsets.zero,
                      ),
                      child: const Text(
                        'View Details →',
                        style: TextStyle(fontSize: 10),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    SizedBox(
                      width: 145,
                      height: 140,
                      child: CustomPaint(
                        painter: _ApplicationRing(
                          values: groups.map((g) => g.$2.toDouble()).toList(),
                          colors: groups.map((g) => g.$3).toList(),
                        ),
                        child: Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                '$total',
                                style: const TextStyle(
                                  fontSize: 23,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const Text(
                                'Total Applicants',
                                style: TextStyle(fontSize: 10, color: crmMuted),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final group in groups)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 18),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(Icons.circle, size: 12, color: group.$3),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          group.$1,
                                          style: const TextStyle(
                                            fontSize: 10,
                                            color: crmMuted,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${group.$2} (${total == 0 ? '0' : (group.$2 * 100 / total).toStringAsFixed(1)}%)',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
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
                    ),
                  ],
                ),
              ],
            ),
            padding: const EdgeInsets.all(12),
          ),
          const SizedBox(height: 12),
          reportTrendPanel(insights),
          const SizedBox(height: 12),
          reportQuickInsights(insights),
        ],
      ),
      padding: const EdgeInsets.all(10),
    );
  }

  Widget reportTrendPanel(Map insights) {
    final packages = List<Map>.from(insights['packages'] ?? []);
    return referenceCard(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Placement Trend',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Monthly placements and average package',
                      style: TextStyle(fontSize: 9, color: crmMuted),
                    ),
                  ],
                ),
              ),
              PopupMenuButton<int>(
                tooltip: 'Placement trend period',
                onSelected: (value) =>
                    updateReport(() => reportTrendMonths = value),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 6, child: Text('Last 6 Months')),
                  PopupMenuItem(value: 12, child: Text('Last 12 Months')),
                ],
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Text(
                    'Last $reportTrendMonths Months ⌄',
                    style: const TextStyle(fontSize: 9),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 115,
            child: CustomPaint(
              painter: _ReportTrendPainter(
                trend: List<Map>.from(insights['trend'] ?? []),
                months: reportTrendMonths,
                showPackage: packages.length == 1,
                currency: packages.isEmpty ? '' : packages.first['currency'],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 18,
            runSpacing: 8,
            children: [
              const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 9, color: crmAccent),
                  SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      'Placed Students',
                      style: TextStyle(fontSize: 10, color: crmMuted),
                    ),
                  ),
                ],
              ),
              if (packages.length == 1)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.circle, size: 9, color: Color(0xFF8C42FF)),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        packages.first['currency'] == 'INR'
                            ? 'Average Package (LPA)'
                            : 'Average Package (${packages.first['currency']})',
                        style: const TextStyle(fontSize: 10, color: crmMuted),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
      padding: const EdgeInsets.all(12),
    );
  }

  Widget reportQuickInsights(Map insights) {
    final quick = Map<String, dynamic>.from(insights['quick'] ?? {});
    return referenceCard(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.lightbulb_outline, color: crmAccent, size: 18),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Quick Insights',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
              TextButton(
                onPressed: () => reportInsightDetails(insights),
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, 24),
                  padding: EdgeInsets.zero,
                ),
                child: const Text('View All →', style: TextStyle(fontSize: 10)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, box) {
              final entries = [
                (
                  'Top Performing Company',
                  quick['top_company']?['company'],
                  '${reportNumber(quick['top_company']?['placement_rate'], digits: 1)}%',
                  'placement rate',
                  Icons.emoji_events_outlined,
                ),
                (
                  'Highest Package',
                  quick['highest_package']?['company'],
                  reportMoney(
                    quick['highest_package']?['package'],
                    '${quick['highest_package']?['currency'] ?? 'INR'}',
                  ),
                  'highest placed offer',
                  Icons.star_outline,
                ),
                (
                  'Most Offers Released',
                  quick['most_offers']?['company'],
                  '${reportNumber(quick['most_offers']?['count'])} offers',
                  'in selected filters',
                  Icons.groups_outlined,
                ),
              ];
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in entries)
                    SizedBox(
                      width: box.maxWidth >= 270
                          ? (box.maxWidth - 16) / 3
                          : box.maxWidth,
                      child: referenceCard(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              entry.$5,
                              size: 17,
                              color: const Color(0xFFFFAF20),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              entry.$1,
                              style: const TextStyle(
                                fontSize: 9,
                                color: crmMuted,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '${entry.$2 ?? 'No data'}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              entry.$2 == null ? '—' : entry.$3,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              entry.$4,
                              style: const TextStyle(
                                fontSize: 9,
                                color: crmMuted,
                              ),
                            ),
                          ],
                        ),
                        padding: const EdgeInsets.all(8),
                        minHeight: 155,
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
      padding: const EdgeInsets.all(10),
    );
  }
}

class _ReportSpark extends CustomPainter {
  final List<double> values;
  final Color color;
  _ReportSpark({required this.values, required this.color});
  @override
  void paint(Canvas canvas, Size size) {
    final count = math.max(6, math.min(10, values.length));
    final data = values.length > count
        ? values.sublist(values.length - count)
        : [...List<double>.filled(count - values.length, 0), ...values];
    final maxValue = data.fold<double>(0, math.max);
    final width = size.width / count;
    for (var i = 0; i < count; i++) {
      final height = maxValue <= 0
          ? 3.0
          : math.max(3, size.height * data[i] / maxValue).toDouble();
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * width, size.height - height, width * .58, height),
          const Radius.circular(1.5),
        ),
        Paint()..color = color.withValues(alpha: .18 + .6 * (i + 1) / count),
      );
    }
  }

  @override
  bool shouldRepaint(_ReportSpark old) =>
      old.values.toString() != values.toString() || old.color != color;
}

class _ReportTrendPainter extends CustomPainter {
  final List<Map> trend;
  final int months;
  final bool showPackage;
  final String currency;
  _ReportTrendPainter({
    required this.trend,
    required this.months,
    required this.showPackage,
    required this.currency,
  });
  @override
  void paint(Canvas canvas, Size size) {
    final available =
        trend
            .map((row) => DateTime.tryParse('${row['month']}-01'))
            .whereType<DateTime>()
            .toList()
          ..sort();
    final anchor = available.isEmpty ? DateTime.now() : available.last;
    final dates = [
      for (var i = months - 1; i >= 0; i--)
        DateTime(anchor.year, anchor.month - i),
    ];
    final data = [
      for (final date in dates)
        trend.firstWhere(
          (r) =>
              r['month'] ==
              '${date.year}-${date.month.toString().padLeft(2, '0')}',
          orElse: () => {},
        ),
    ];
    final counts = [
      for (final row in data) (row['placed'] as num? ?? 0).toDouble(),
    ];
    final packages = [
      for (final row in data)
        num.tryParse('${row['average_package']}')?.toDouble(),
    ];
    final divisor = currency == 'INR' ? 100000.0 : 1.0;
    final maxCount = math.max(5, counts.fold<double>(0, math.max));
    final maxPackage = math.max(
      1,
      packages.whereType<double>().fold<double>(0, math.max) / divisor * 1.15,
    );
    final left = 26.0,
        right = size.width - (showPackage ? 25 : 4),
        top = 8.0,
        bottom = size.height - 24;
    final spacing = (right - left) / months;
    void text(String value, Offset point) {
      final painter = TextPainter(
        text: TextSpan(
          text: value,
          style: const TextStyle(
            fontFamily: 'CampusForm',
            fontSize: 9,
            color: crmMuted,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(canvas, point);
    }

    final grid = Paint()
      ..color = const Color(0xFFECF0F8)
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = bottom - (bottom - top) * i / 3;
      canvas.drawLine(Offset(left, y), Offset(right, y), grid);
      text((maxCount * i / 3).round().toString(), Offset(0, y - 5));
      if (showPackage) {
        text((maxPackage * i / 3).toStringAsFixed(0), Offset(right + 6, y - 5));
      }
    }
    final path = Path();
    var connected = false;
    for (var i = 0; i < months; i++) {
      final x = left + spacing * (i + .5),
          height = (bottom - top) * counts[i] / maxCount;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            x - spacing * .25,
            bottom - height,
            spacing * .5,
            height,
          ),
          const Radius.circular(3),
        ),
        Paint()
          ..shader =
              const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0xFF78B5FF), Color(0xFF2874FF)],
              ).createShader(
                Rect.fromLTWH(
                  x - spacing * .25,
                  top,
                  spacing * .5,
                  bottom - top,
                ),
              ),
      );
      if (months <= 6 || i % 2 == 0) {
        text(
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
          ][dates[i].month - 1],
          Offset(x - 9, bottom + 7),
        );
      }
      if (showPackage && packages[i] != null) {
        final y =
            bottom - (bottom - top) * (packages[i]! / divisor) / maxPackage;
        if (connected) {
          path.lineTo(x, y);
        } else {
          path.moveTo(x, y);
          connected = true;
        }
        canvas.drawCircle(
          Offset(x, y),
          3.5,
          Paint()..color = const Color(0xFF8C42FF),
        );
      } else {
        connected = false;
      }
    }
    if (showPackage) {
      canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFF8C42FF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_ReportTrendPainter old) =>
      old.trend.toString() != trend.toString() ||
      old.months != months ||
      old.showPackage != showPackage;
}
