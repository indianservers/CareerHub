part of '../../main.dart';

const _applicationColors = [
  Color(0xFF1760FF),
  Color(0xFFFF901F),
  Color(0xFF2474FF),
  Color(0xFFFF405D),
  Color(0xFF8E46FF),
  Color(0xFF00B994),
  Color(0xFF6878B5),
];
const _applicationStages = [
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
];

extension _ApplicationsReference on _PoolWorkspaceState {
  void applicationFilter(String key, dynamic value) {
    updatePool(() {
      if (value == null || value == '') {
        filters.remove(key);
      } else {
        filters[key] = value;
      }
      page = 1;
    });
    load();
  }

  List<Map> get applicationDrives =>
      List<Map>.from(data?['options']?['drives'] ?? []);
  Future<void> applicationAdd() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ApplicationAddDialog(drives: applicationDrives),
    );
    if (saved == true) load();
  }

  Future<void> applicationImport() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'csv'],
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (bytes.length > 2000000) {
      if (mounted) toast(context, 'Choose a file no larger than 2 MB.');
      return;
    }
    await action(() async {
      final result = await api.request(
        '$poolRoot/application-import',
        method: 'POST',
        data: FormData.fromMap({
          'file': MultipartFile.fromBytes(bytes, filename: file.name),
        }),
      );
      if (mounted) {
        toast(context, 'Imported ${result['created']} applications.');
      }
    });
  }

  Future<void> applicationDownload([String format = 'csv']) async {
    await action(() async {
      final bytes = await api.request(
        '$poolRoot/applications',
        query: {
          ...filters,
          if (search.isNotEmpty) 'q': search,
          'format': format,
        },
        responseType: ResponseType.bytes,
      );
      await saveDownload(List<int>.from(bytes), 'drive-applications.$format');
    });
  }

  Future<void> applicationTemplate() async {
    await action(() async {
      final bytes = await api.request(
        '$poolRoot/application-template',
        responseType: ResponseType.bytes,
      );
      await saveDownload(
        List<int>.from(bytes),
        'drive-applications-template.xlsx',
      );
    });
  }

  Future<void> applicationInvite() async {
    String? selected;
    final drive = await showDialog<Map>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Invite colleges to a drive'),
        content: SizedBox(
          width: 460,
          child: DropdownButtonFormField<String>(
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Choose drive'),
            items: [
              for (final d in applicationDrives)
                DropdownMenuItem(
                  value: '${d['id']}',
                  child: Text(
                    '${d['title']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (v) => selected = v,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (selected != null) {
                Navigator.pop(
                  c,
                  applicationDrives.firstWhere((d) => d['id'] == selected),
                );
              }
            },
            child: const Text('Next'),
          ),
        ],
      ),
    );
    if (drive != null) await collegeApproval(drive);
  }

  Future<void> applicationMoreFilters() async {
    String eligibility = '${filters['eligibility'] ?? ''}';
    final apply = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('More application filters'),
        content: SizedBox(
          width: 420,
          child: DropdownButtonFormField<String>(
            initialValue: eligibility,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Eligibility outcome'),
            items: const [
              DropdownMenuItem(value: '', child: Text('All outcomes')),
              DropdownMenuItem(value: 'eligible', child: Text('Eligible')),
              DropdownMenuItem(
                value: 'ineligible',
                child: Text('Not eligible'),
              ),
            ],
            onChanged: (v) => eligibility = v!,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Apply Filters'),
          ),
        ],
      ),
    );
    if (apply == true) applicationFilter('eligibility', eligibility);
  }

  Widget applicationSelect(
    String label,
    String key,
    Map<String, String> values,
  ) => SizedBox(
    width: label == 'Company'
        ? 145
        : label == 'College'
        ? 165
        : label == 'Status'
        ? 126
        : label == 'Drive'
        ? 134
        : 140,
    child: DropdownButtonFormField<String>(
      key: ValueKey('application-$key-${filters[key]}'),
      initialValue: values.containsKey('${filters[key] ?? ''}')
          ? '${filters[key] ?? ''}'
          : '',
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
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
      onChanged: (v) => applicationFilter(key, v),
    ),
  );
  Widget applicationHeader(double width) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    runSpacing: 14,
    children: [
      SizedBox(
        width: math.min(600, width - 36),
        child: Row(
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: const Color(0xFFE7EEFF),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(Icons.groups, color: crmAccent, size: 34),
            ),
            const SizedBox(width: 18),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Drive Applications',
                    style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800),
                  ),
                  SizedBox(height: 4),
                  Text(
                    'Multi-college recruitment with a clear source for every candidate.',
                    style: TextStyle(fontSize: 13, color: crmMuted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      Wrap(
        spacing: 9,
        runSpacing: 9,
        children: [
          PopupMenuButton<String>(
            tooltip: 'Saved application views',
            onSelected: (v) => savedView(v == 'save'),
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'load', child: Text('Load saved view')),
              PopupMenuItem(value: 'save', child: Text('Save current view')),
            ],
            child: const Padding(
              padding: EdgeInsets.all(10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.bookmark_outline, size: 17, color: crmInk),
                  SizedBox(width: 8),
                  Text('Saved Views', style: TextStyle(fontSize: 12)),
                  Icon(Icons.expand_more, size: 16),
                ],
              ),
            ),
          ),
          if (api.can('companies.write'))
            poolButton('Import', Icons.upload_outlined, applicationImport),
          if (api.can('reports.read'))
            poolButton(
              'Download Report',
              Icons.download_outlined,
              () => applicationDownload(),
            ),
          if (api.can('reports.read'))
            PopupMenuButton<String>(
              tooltip: 'Export applications',
              onSelected: applicationDownload,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'csv', child: Text('Export CSV')),
                PopupMenuItem(value: 'xlsx', child: Text('Export Excel')),
              ],
              child: const Padding(
                padding: EdgeInsets.all(10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.description_outlined, size: 17),
                    SizedBox(width: 8),
                    Text('Export', style: TextStyle(fontSize: 12)),
                    Icon(Icons.expand_more, size: 16),
                  ],
                ),
              ),
            ),
          if (api.can('companies.write'))
            poolButton(
              'Add Application',
              Icons.add,
              applicationAdd,
              primary: true,
            ),
        ],
      ),
    ],
  );
  Widget applicationMetrics(Map summary) => LayoutBuilder(
    builder: (context, area) {
      final width = area.maxWidth >= 1150
          ? (area.maxWidth - 60) / 7
          : area.maxWidth >= 700
          ? (area.maxWidth - 20) / 3
          : area.maxWidth >= 430
          ? (area.maxWidth - 10) / 2
          : area.maxWidth;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final entry in [
            (
              'Total Applications',
              'total',
              Icons.description_outlined,
              'All drive applications',
            ),
            (
              'Pending Review',
              'pending',
              Icons.schedule_outlined,
              'Awaiting evaluation',
            ),
            (
              'Shortlisted',
              'shortlisted',
              Icons.person_outline,
              'Moved to next round',
            ),
            ('Rejected', 'rejected', Icons.cancel_outlined, 'Not selected'),
            (
              'Interview Scheduled',
              'interview',
              Icons.calendar_month_outlined,
              'Interviews planned',
            ),
            (
              'Selected',
              'selected',
              Icons.emoji_events_outlined,
              'Selected or offered',
            ),
            (
              'Colleges Participating',
              'colleges',
              Icons.business_outlined,
              'Across college network',
            ),
          ].asMap().entries)
            SizedBox(
              width: width,
              child: referenceCard(
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 42,
                      height: 44,
                      decoration: BoxDecoration(
                        color: _applicationColors[entry.key].withValues(
                          alpha: .09,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        entry.value.$3,
                        size: 23,
                        color: _applicationColors[entry.key],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${summary[entry.value.$2] ?? 0}',
                            style: const TextStyle(
                              fontSize: 23,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            entry.value.$1,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: crmMuted,
                            ),
                          ),
                          const SizedBox(height: 7),
                          Text(
                            entry.value.$4,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10,
                              color: crmMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(14),
                minHeight: 124,
              ),
            ),
        ],
      );
    },
  );
  Widget referenceApplications(
    BuildContext context,
    List<Map> rows,
  ) => ReferenceWorkspaceFrame(
    child: LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 1100;
        final summary = Map<String, dynamic>.from(data?['summary'] ?? {});
        final total = (summary['total'] ?? data?['total'] ?? 0) as num;
        final stages = Map<String, dynamic>.from(
          data?['application_stages'] ?? {},
        );
        final sources = Map<String, dynamic>.from(data?['sources'] ?? {});
        final main = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            applicationFilters(box.maxWidth),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, area) {
                final width = area.maxWidth >= 980
                    ? (area.maxWidth - 36) / 4
                    : area.maxWidth >= 560
                    ? (area.maxWidth - 12) / 2
                    : area.maxWidth;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: width,
                      child: applicationStatusChart(summary, total),
                    ),
                    SizedBox(width: width, child: applicationMonthlyChart()),
                    SizedBox(
                      width: width,
                      child: applicationFunnel(stages, total),
                    ),
                    SizedBox(
                      width: width,
                      child: applicationSourceChart(sources, total),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            if (error != null)
              referenceCard(
                Text(error!, style: const TextStyle(color: Colors.red)),
              ),
            if (busy) const LinearProgressIndicator(),
            if (data == null && error == null)
              const Padding(
                padding: EdgeInsets.all(30),
                child: LinearProgressIndicator(),
              )
            else if (rows.isEmpty)
              applicationEmpty(total)
            else
              applicationResults(rows),
          ],
        );
        final side = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            referenceCard(
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final v in [
                      ('cards', Icons.dashboard_outlined, 'Cards'),
                      ('table', Icons.table_chart_outlined, 'Table'),
                      ('kanban', Icons.view_kanban_outlined, 'Kanban'),
                    ])
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: applicationView == v.$1
                              ? Colors.white
                              : crmInk,
                          backgroundColor: applicationView == v.$1
                              ? crmAccent
                              : Colors.transparent,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        onPressed: () =>
                            updatePool(() => applicationView = v.$1),
                        icon: Icon(v.$2, size: 16),
                        label: Text(v.$3, style: const TextStyle(fontSize: 12)),
                      ),
                  ],
                ),
              ),
              padding: const EdgeInsets.all(8),
            ),
            const SizedBox(height: 14),
            applicationQuickActions(),
            const SizedBox(height: 14),
            applicationTips(),
          ],
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              applicationHeader(box.maxWidth),
              const SizedBox(height: 16),
              applicationMetrics(summary),
              const SizedBox(height: 14),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: main),
                    const SizedBox(width: 14),
                    SizedBox(width: 290, child: side),
                  ],
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [side, const SizedBox(height: 14), main],
                ),
            ],
          ),
        );
      },
    ),
  );

  Widget applicationFilters(double width) => referenceCard(
    Wrap(
      spacing: 12,
      runSpacing: 14,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: math.min(400, width >= 1100 ? width - 370 : width - 72),
          child: TextField(
            controller: applicationSearchController,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search, size: 19),
              hintText:
                  'Search applications by student name, email, roll no...',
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
        applicationSelect('Status', 'stage', {
          '': 'All Statuses',
          for (final stage in _applicationStages) stage: fieldLabel(stage),
        }),
        applicationSelect('Drive', 'drive_id', {
          '': 'All Drives',
          for (final d in applicationDrives) '${d['id']}': '${d['title']}',
        }),
        applicationSelect('Company', 'company_id', {
          '': 'All Companies',
          for (final c in catalog['companies'] ?? [])
            '${c['id']}': '${c['name']}',
        }),
        applicationSelect('College', 'college_id', {
          '': 'All Colleges',
          for (final c in catalog['colleges'] ?? [])
            '${c['id']}': '${c['name']}',
        }),
        applicationSelect('Department', 'department_id', {
          '': 'All Departments',
          for (final c in data?['options']?['departments'] ?? [])
            '${c['id']}': '${c['name']}',
        }),
        applicationSelect('Batch', 'batch_id', {
          '': 'All Batches',
          for (final c in data?['options']?['batches'] ?? [])
            '${c['id']}': '${c['name']}',
        }),
        OutlinedButton.icon(
          onPressed: () async {
            final now = DateTime.now();
            final dates = await showDateRangePicker(
              context: context,
              firstDate: DateTime(2020),
              lastDate: DateTime(now.year + 3),
              initialDateRange:
                  filters['date_from'] != null && filters['date_to'] != null
                  ? DateTimeRange(
                      start: DateTime.parse(filters['date_from']),
                      end: DateTime.parse(filters['date_to']),
                    )
                  : null,
            );
            if (dates != null) {
              updatePool(() {
                filters['date_from'] = dates.start.toIso8601String().substring(
                  0,
                  10,
                );
                filters['date_to'] = dates.end.toIso8601String().substring(
                  0,
                  10,
                );
                page = 1;
              });
              load();
            }
          },
          icon: const Icon(Icons.date_range_outlined, size: 17),
          label: Text(
            filters['date_from'] == null
                ? 'Select date range'
                : '${filters['date_from']} – ${filters['date_to']}',
          ),
        ),
        applicationSelect('Source', 'source', {
          '': 'All Sources',
          'internal': 'Campus Portal',
          'external': 'External Candidates',
        }),
        OutlinedButton.icon(
          onPressed: academicRules,
          icon: const Icon(Icons.school_outlined, size: 17),
          label: const Text('Academic rules · AND / OR'),
        ),
        OutlinedButton.icon(
          onPressed: applicationMoreFilters,
          icon: const Icon(Icons.filter_alt_outlined, size: 17),
          label: const Text('More Filters'),
        ),
        if (filters.isNotEmpty || search.isNotEmpty)
          TextButton.icon(
            onPressed: () {
              updatePool(() {
                filters.clear();
                search = '';
                applicationSearchController.clear();
                page = 1;
              });
              load();
            },
            icon: const Icon(Icons.restart_alt, size: 17),
            label: const Text('Reset'),
          ),
      ],
    ),
  );
  Widget applicationLegend(String title, num count, Color color) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        Icon(Icons.circle, size: 8, color: color),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10, color: crmMuted),
          ),
        ),
        const SizedBox(width: 3),
        Text(
          '$count',
          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );
  Widget applicationStatusChart(Map summary, num total) => referenceCard(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Applications by Status',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 24),
        LayoutBuilder(
          builder: (context, box) {
            final groups = [
              (
                'Pending Review',
                (summary['pending'] ?? 0) as num,
                _applicationColors[1],
              ),
              ('Shortlisted', (summary['shortlisted'] ?? 0) as num, crmAccent),
              (
                'Rejected',
                (summary['rejected'] ?? 0) as num,
                _applicationColors[3],
              ),
              (
                'Interview Scheduled',
                (summary['interview'] ?? 0) as num,
                _applicationColors[4],
              ),
              (
                'Selected',
                (summary['selected'] ?? 0) as num,
                _applicationColors[5],
              ),
            ];
            return Row(
              children: [
                SizedBox(
                  width: math.min(100, box.maxWidth * .45),
                  height: 130,
                  child: CustomPaint(
                    painter: _ApplicationRing(
                      values: [
                        ...groups.map((g) => g.$2.toDouble()),
                        math
                            .max(
                              0,
                              total - groups.fold<num>(0, (s, g) => s + g.$2),
                            )
                            .toDouble(),
                      ],
                      colors: [
                        ...groups.map((g) => g.$3),
                        const Color(0xFFB8C5E6),
                      ],
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$total',
                            style: const TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Text(
                            'Total',
                            style: TextStyle(fontSize: 11, color: crmMuted),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    children: [
                      for (final g in groups)
                        applicationLegend(g.$1, g.$2, g.$3),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ],
    ),
    padding: const EdgeInsets.all(14),
    minHeight: 240,
  );
  Widget applicationMonthlyChart() => referenceCard(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'Monthly Applications',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            PopupMenuButton<int>(
              tooltip: 'Application chart period',
              onSelected: (v) => updatePool(() => applicationTrendMonths = v),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 6, child: Text('Last 6 Months')),
                PopupMenuItem(value: 12, child: Text('Last 12 Months')),
              ],
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Text(
                  'Last $applicationTrendMonths Months ⌄',
                  style: const TextStyle(fontSize: 10, color: crmMuted),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SizedBox(
          height: 160,
          child: CustomPaint(
            painter: _ApplicationBars(
              trend: List<Map>.from(data?['trend'] ?? []),
              months: applicationTrendMonths,
            ),
            child: (data?['trend'] as List? ?? []).isEmpty
                ? const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.bar_chart,
                          color: Color(0xFFB7C5F6),
                          size: 28,
                        ),
                        SizedBox(height: 6),
                        Text(
                          'No data yet',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  )
                : null,
          ),
        ),
      ],
    ),
    padding: const EdgeInsets.all(14),
    minHeight: 240,
  );
  Widget applicationFunnel(Map stages, num total) {
    num count(List<String> keys) =>
        keys.fold<num>(0, (s, k) => s + ((stages[k] ?? 0) as num));
    final values = [
      total,
      count([
        'shortlisted',
        'assessment',
        'interview',
        'selected',
        'offered',
        'joined',
      ]),
      count(['interview', 'selected', 'offered', 'joined']),
      count(['selected', 'offered', 'joined']),
    ];
    return referenceCard(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Application Funnel',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 18),
          Tooltip(
            message: 'Reached stages inferred from the current positive pipeline state.',
            child: Row(
              children: [
                const Expanded(
                  child: SizedBox(
                    height: 165,
                    child: CustomPaint(painter: _ApplicationFunnel()),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final entry in [
                        'Applied',
                        'Shortlisted',
                        'Interviewed',
                        'Selected',
                      ].asMap().entries)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '●  ${values[entry.key]}  ${entry.value}',
                                style: TextStyle(
                                  fontSize: 10,
                                  color:
                                      _applicationColors[[
                                        0,
                                        4,
                                        1,
                                        5,
                                      ][entry.key]],
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                total == 0
                                    ? '0%'
                                    : '${(values[entry.key] * 100 / total).toStringAsFixed(0)}%',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: crmMuted,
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
      padding: const EdgeInsets.all(14),
      minHeight: 240,
    );
  }

  Widget applicationSourceChart(Map sources, num total) => referenceCard(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Applications by Source',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 28),
        Row(
          children: [
            SizedBox(
              width: 82,
              height: 130,
              child: CustomPaint(
                painter: _ApplicationRing(
                  values: [
                    (sources['internal'] ?? 0).toDouble(),
                    (sources['external'] ?? 0).toDouble(),
                  ],
                  colors: [crmAccent, _applicationColors[4]],
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$total',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Text(
                        'Total',
                        style: TextStyle(fontSize: 10, color: crmMuted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                children: [
                  applicationLegend(
                    'Campus Portal',
                    (sources['internal'] ?? 0) as num,
                    crmAccent,
                  ),
                  applicationLegend(
                    'External Candidates',
                    (sources['external'] ?? 0) as num,
                    _applicationColors[4],
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    ),
    padding: const EdgeInsets.all(14),
    minHeight: 240,
  );
  Widget applicationQuickActions() => referenceCard(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.auto_awesome, color: crmAccent),
          title: Text(
            'Quick Actions',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            'Get started with drive applications',
            style: TextStyle(fontSize: 11, color: crmMuted),
          ),
        ),
        if (api.can('companies.write'))
          for (final item in [
            (
              'Create New Drive',
              'Set up a new recruitment drive',
              Icons.add_circle_outline,
              poolCreate,
            ),
            (
              'Import Applications',
              'Bulk import from CSV/Excel',
              Icons.upload_outlined,
              applicationImport,
            ),
            (
              'Invite Colleges',
              'Add partner college participation',
              Icons.groups_outlined,
              applicationInvite,
            ),
            (
              'View Templates',
              'Download application import template',
              Icons.description_outlined,
              applicationTemplate,
            ),
            (
              'Sync from Other Sources',
              'Import records from an existing system',
              Icons.sync,
              applicationImport,
            ),
          ])
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFFF0F3FF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(item.$3, color: crmAccent, size: 21),
              ),
              title: Text(
                item.$1,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              subtitle: Text(
                item.$2,
                style: const TextStyle(fontSize: 10, color: crmMuted),
              ),
              trailing: const Icon(Icons.chevron_right, size: 17),
              onTap: item.$4,
            ),
      ],
    ),
  );
  Widget applicationTips() => referenceCard(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Row(
          children: [
            Icon(Icons.lightbulb_outline, color: Color(0xFFFFA329), size: 21),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Tips & Best Practices',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        for (final tip in [
          'Create a drive before importing applications',
          'Use templates for bulk import',
          'Keep candidate data updated',
          'Invite more colleges for better reach',
          'Track application progress regularly',
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.check_circle,
                  color: Color(0xFF99A8C8),
                  size: 15,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tip,
                    style: const TextStyle(fontSize: 11, color: crmMuted),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );

  Widget applicationEmpty(num total) => referenceCard(
    LayoutBuilder(
      builder: (context, box) {
        final content = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFFEDF3FF),
                borderRadius: BorderRadius.circular(7),
              ),
              child: Text(
                total == 0 && filters.isEmpty && search.isEmpty
                    ? 'No drive applications yet'
                    : 'No matching applications',
                style: const TextStyle(fontSize: 11, color: crmAccent),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              filters.isEmpty && search.isEmpty
                  ? 'Ready to start receiving applications?'
                  : 'No applications match your filters',
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            const Text(
              'Drive applications will appear here as your recruitment workflow grows.\nYou can import applications, create a new drive, or invite colleges to participate.',
              style: TextStyle(fontSize: 13, color: crmMuted, height: 1.5),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (api.can('companies.write')) ...[
                  poolButton(
                    'Import Applications',
                    Icons.upload_outlined,
                    applicationImport,
                    primary: true,
                  ),
                  poolButton(
                    'Create Drive',
                    Icons.add_circle_outline,
                    poolCreate,
                  ),
                  poolButton(
                    'Invite Colleges',
                    Icons.groups_outlined,
                    applicationInvite,
                  ),
                  poolButton(
                    'View Templates',
                    Icons.description_outlined,
                    applicationTemplate,
                  ),
                ],
                poolButton('Sync Data', Icons.sync, load),
              ],
            ),
          ],
        );
        return box.maxWidth >= 700
            ? Row(
                children: [
                  const SizedBox(
                    width: 300,
                    height: 220,
                    child: CustomPaint(painter: _ApplicationIllustration()),
                  ),
                  const SizedBox(width: 20),
                  Expanded(child: content),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(
                    height: 180,
                    child: CustomPaint(painter: _ApplicationIllustration()),
                  ),
                  content,
                ],
              );
      },
    ),
    padding: const EdgeInsets.all(22),
  );
  Widget applicationRecord(Map row) => referenceCard(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const CircleAvatar(
              backgroundColor: Color(0xFFEAF1FF),
              child: Icon(Icons.person_outline, color: crmAccent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${row['full_name']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    '${row['college_name']}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: crmMuted),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Application actions',
              onSelected: (v) =>
                  v == 'stage' ? advance(row) : applicationHistory(row),
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'history',
                  child: Text('View application history'),
                ),
                if (api.can('companies.write'))
                  const PopupMenuItem(
                    value: 'stage',
                    child: Text('Change stage'),
                  ),
              ],
            ),
          ],
        ),
        ListContactDetails(row),
        const SizedBox(height: 14),
        Text(
          '${row['drive_title'] ?? 'Pool Drive'}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 5),
        Text(
          '${row['company_name'] ?? ''}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, color: crmMuted),
        ),
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 5,
          children: [
            crmBadge(
              fieldLabel('${row['stage']}'),
              color: row['stage'] == 'ineligible' || row['stage'] == 'rejected'
                  ? _applicationColors[3]
                  : crmAccent,
            ),
            crmBadge(
              row['source'] == 'external' ? 'External' : 'Campus Portal',
              color: _applicationColors[4],
            ),
          ],
        ),
      ],
    ),
    padding: const EdgeInsets.all(14),
  );
  Future<void> applicationHistory(Map row) async {
    await action(() async {
      final events = await api.request(
        '$poolRoot/applications/${row['id']}/history',
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('${row['full_name']} · History'),
          content: SizedBox(
            width: 540,
            height: 360,
            child: (events as List).isEmpty
                ? const Center(
                    child: Text('No application activity recorded yet.'),
                  )
                : ListView(
                    children: [
                      for (final e in events)
                        ListTile(
                          leading: const Icon(Icons.history, size: 18),
                          title: Text(fieldLabel('${e['event']}')),
                          subtitle: Text('${e['created_at']}\n${e['detail']}'),
                        ),
                    ],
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
    });
  }

  Widget applicationResults(List<Map> rows) => referenceCard(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${data?['total'] ?? 0} applications',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: load,
              icon: const Icon(Icons.refresh, size: 17),
              label: const Text('Refresh'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (applicationView == 'cards')
          LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth >= 800
                  ? (box.maxWidth - 24) / 3
                  : box.maxWidth >= 520
                  ? (box.maxWidth - 12) / 2
                  : box.maxWidth;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final row in rows)
                    SizedBox(width: width, child: applicationRecord(row)),
                ],
              );
            },
          )
        else if (applicationView == 'kanban')
          applicationKanban(rows)
        else
          applicationTable(rows),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'Showing ${(page - 1) * 25 + 1}–${math.min(page * 25, data?['total'] ?? 0)} of ${data?['total'] ?? 0}',
              style: const TextStyle(fontSize: 12, color: crmMuted),
            ),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Previous applications',
                  onPressed: page > 1
                      ? () {
                          updatePool(() => page--);
                          load();
                        }
                      : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Text('$page'),
                IconButton(
                  tooltip: 'Next applications',
                  onPressed: page * 25 < (data?['total'] ?? 0)
                      ? () {
                          updatePool(() => page++);
                          load();
                        }
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  );
  Widget applicationKanban(List<Map> rows) => SizedBox(
    height: 530,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final stage in _applicationStages)
            SizedBox(
              width: 285,
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Column(
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5FF),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '${fieldLabel(stage)} (${rows.where((r) => r['stage'] == stage).length})',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: ListView(
                        children: [
                          for (final row in rows.where(
                            (r) => r['stage'] == stage,
                          ))
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: applicationRecord(row),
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
  );
  Widget applicationTable(List<Map> rows) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: DataTable(
      columnSpacing: 22,
      headingRowColor: const WidgetStatePropertyAll(Color(0xFFF2F5FF)),
      columns: [
        for (final c in [
          'Student',
          'Email',
          'Mobile',
          'Drive / Company',
          'College',
          'Source',
          'Status',
          'Actions',
        ])
          DataColumn(
            label: Text(
              c,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
      ],
      rows: [
        for (final row in rows)
          DataRow(
            cells: [
              DataCell(
                SizedBox(
                  width: 200,
                  child: Text(
                    '${row['full_name']}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              DataCell(SelectableText('${row['email'] ?? '—'}')),
              DataCell(
                SelectableText('${row['phone'] ?? row['mobile'] ?? '—'}'),
              ),
              DataCell(
                SizedBox(
                  width: 220,
                  child: Text(
                    '${row['drive_title']}\n${row['company_name']}',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ),
              DataCell(
                SizedBox(
                  width: 180,
                  child: Text(
                    '${row['college_name']}',
                    style: const TextStyle(fontSize: 11),
                  ),
                ),
              ),
              DataCell(
                Text(
                  fieldLabel('${row['source']}'),
                  style: const TextStyle(fontSize: 11),
                ),
              ),
              DataCell(
                crmBadge(fieldLabel('${row['stage']}'), color: crmAccent),
              ),
              DataCell(
                IconButton(
                  tooltip: 'Application history',
                  onPressed: () => applicationHistory(row),
                  icon: const Icon(Icons.history, size: 17),
                ),
              ),
            ],
          ),
      ],
    ),
  );
}

class _ApplicationRing extends CustomPainter {
  final List<double> values;
  final List<Color> colors;
  _ApplicationRing({required this.values, required this.colors});
  @override
  void paint(Canvas c, Size size) {
    final side = math.min(size.width, size.height) - 16;
    final rect = Rect.fromCenter(
      center: Offset(size.width / 2, size.height / 2),
      width: side,
      height: side,
    );
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 11
      ..color = const Color(0xFFE3E8F2);
    c.drawOval(rect, p);
    final total = values.fold<double>(0, (a, b) => a + b);
    if (total <= 0) return;
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      p.color = colors[i % colors.length];
      final angle = 2 * math.pi * values[i] / total;
      c.drawArc(rect, start, angle, false, p);
      start += angle;
    }
  }

  @override
  bool shouldRepaint(_ApplicationRing old) =>
      old.values.toString() != values.toString();
}

class _ApplicationFunnel extends CustomPainter {
  const _ApplicationFunnel();
  @override
  void paint(Canvas c, Size size) {
    for (var i = 0; i < 4; i++) {
      final top = size.width * (1 - i * .16),
          bottom = size.width * (.84 - i * .16),
          y = i * (size.height / 4);
      final path = Path()
        ..moveTo((size.width - top) / 2, y)
        ..lineTo((size.width + top) / 2, y)
        ..lineTo((size.width + bottom) / 2, y + size.height / 4 - 7)
        ..lineTo((size.width - bottom) / 2, y + size.height / 4 - 7)
        ..close();
      c.drawPath(
        path,
        Paint()
          ..color = [
            const Color(0xFFBDD2FF),
            const Color(0xFFD7C5FF),
            const Color(0xFFFFDEBD),
            const Color(0xFFBAEEDF),
          ][i],
      );
    }
  }

  @override
  bool shouldRepaint(_ApplicationFunnel old) => false;
}

class _ApplicationBars extends CustomPainter {
  final List<Map> trend;
  final int months;
  _ApplicationBars({required this.trend, required this.months});
  @override
  void paint(Canvas c, Size size) {
    final now = DateTime.now();
    final dates = [
      for (var i = months - 1; i >= 0; i--) DateTime(now.year, now.month - i),
    ];
    final counts = [
      for (final d in dates)
        trend
            .where(
              (r) => '${r['date']}'.startsWith(
                '${d.year}-${d.month.toString().padLeft(2, '0')}',
              ),
            )
            .fold<num>(0, (s, r) => s + ((r['count'] ?? 0) as num))
            .toDouble(),
    ];
    final maxCount = math.max(10, counts.fold<double>(0, math.max));
    final top = 6.0,
        bottom = size.height - 24,
        left = 24.0,
        right = size.width - 5;
    final paint = Paint()
      ..color = const Color(0xFFEBEFF7)
      ..strokeWidth = 1;
    void text(String value, Offset point) {
      final t = TextPainter(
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
      t.paint(c, point);
    }

    for (var i = 0; i <= 4; i++) {
      final y = bottom - (bottom - top) * i / 4;
      c.drawLine(Offset(left, y), Offset(right, y), paint);
      text((maxCount * i / 4).round().toString(), Offset(0, y - 5));
    }
    final gap = (right - left) / months;
    for (var i = 0; i < months; i++) {
      final height = (bottom - top) * counts[i] / maxCount;
      final x = left + i * gap + gap * .2;
      c.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, bottom - height, gap * .6, height),
          const Radius.circular(3),
        ),
        Paint()..color = crmAccent.withValues(alpha: .7),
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
          Offset(x, bottom + 7),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ApplicationBars old) =>
      old.months != months || old.trend.toString() != trend.toString();
}

class _ApplicationIllustration extends CustomPainter {
  const _ApplicationIllustration();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 320, size.height / 240);
    void oval(Rect r, Color color) =>
        canvas.drawOval(r, Paint()..color = color);
    void box(Rect r, Color color, double radius) => canvas.drawRRect(
      RRect.fromRectAndRadius(r, Radius.circular(radius)),
      Paint()..color = color,
    );
    oval(const Rect.fromLTWH(2, 12, 315, 225), const Color(0xFFF2F0FF));
    oval(const Rect.fromLTWH(18, 208, 282, 18), const Color(0xFFDCE5FF));
    box(const Rect.fromLTWH(140, 12, 142, 154), Colors.white, 18);
    oval(const Rect.fromLTWH(160, 30, 34, 34), const Color(0xFF99A6FF));
    oval(const Rect.fromLTWH(170, 36, 14, 14), Colors.white);
    box(const Rect.fromLTWH(166, 50, 22, 10), Colors.white, 6);
    for (var i = 0; i < 4; i++) {
      box(
        Rect.fromLTWH(i == 0 ? 207 : 160, 38 + i * 27, i == 0 ? 52 : 102, 6),
        const Color(0xFFE0E5FF),
        4,
      );
    }
    final plane = Path()
      ..moveTo(276, 20)
      ..lineTo(313, 8)
      ..lineTo(296, 40)
      ..lineTo(290, 27)
      ..close();
    canvas.drawPath(plane, Paint()..color = crmAccent);
    canvas.drawLine(
      const Offset(290, 27),
      const Offset(313, 8),
      Paint()
        ..color = const Color(0xFFA3B8FF)
        ..strokeWidth = 2,
    );
    box(const Rect.fromLTWH(58, 96, 46, 64), const Color(0xFF172349), 22);
    oval(const Rect.fromLTWH(73, 98, 29, 40), const Color(0xFFF1B7A6));
    oval(const Rect.fromLTWH(66, 88, 35, 27), const Color(0xFF172349));
    final body = Path()
      ..moveTo(65, 134)
      ..quadraticBezierTo(89, 125, 111, 150)
      ..lineTo(136, 190)
      ..lineTo(58, 193)
      ..close();
    canvas.drawPath(body, Paint()..color = const Color(0xFF3566FF));
    oval(const Rect.fromLTWH(42, 185, 123, 30), const Color(0xFF1E2A50));
    box(const Rect.fromLTWH(100, 149, 70, 46), const Color(0xFF9EB5FF), 5);
    canvas.drawLine(
      const Offset(94, 195),
      const Offset(174, 195),
      Paint()
        ..color = const Color(0xFF6D88DF)
        ..strokeWidth = 5,
    );
    oval(const Rect.fromLTWH(127, 166, 8, 7), Colors.white);
    canvas.drawLine(
      const Offset(64, 158),
      const Offset(109, 179),
      Paint()
        ..color = const Color(0xFFEDB49E)
        ..strokeWidth = 10,
    );
    box(const Rect.fromLTWH(255, 192, 32, 28), const Color(0xFFD8E3FF), 4);
    for (var i = 0; i < 3; i++) {
      final leaf = Path()
        ..moveTo(270, 197)
        ..quadraticBezierTo(
          235 + i * 14,
          154 - i * 7,
          259 + i * 15,
          158 - i * 5,
        )
        ..quadraticBezierTo(282 + i * 4, 177, 270, 197);
      canvas.drawPath(
        leaf,
        Paint()
          ..color = [
            const Color(0xFF65C3A3),
            const Color(0xFF92D9BD),
            const Color(0xFF46B696),
          ][i],
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ApplicationIllustration old) => false;
}

class _ApplicationAddDialog extends StatefulWidget {
  final List<Map> drives;
  const _ApplicationAddDialog({required this.drives});
  @override
  State<_ApplicationAddDialog> createState() => _ApplicationAddDialogState();
}

class _ApplicationAddDialogState extends State<_ApplicationAddDialog> {
  String source = 'external';
  String? drive, candidate, error;
  bool busy = false, loading = false;
  List<Map> people = [];
  Timer? debounce;
  int generation = 0;
  @override
  void initState() {
    super.initState();
    loadPeople('');
  }

  @override
  void dispose() {
    debounce?.cancel();
    generation++;
    super.dispose();
  }

  Future<void> loadPeople(String search) async {
    final ticket = ++generation;
    setState(() => loading = true);
    try {
      final value = await api.request(
        source == 'external' ? '$poolRoot/external-candidates' : '/v1/students',
        query: {
          'q': search,
          'size': 25,
          if (source == 'external') 'verified': true,
        },
      );
      if (mounted && ticket == generation) {
        setState(() => people = List<Map>.from(value['items'] ?? []));
      }
    } catch (e) {
      if (mounted && ticket == generation) setState(() => error = errorText(e));
    } finally {
      if (mounted && ticket == generation) setState(() => loading = false);
    }
  }

  Future<void> save() async {
    if (drive == null || candidate == null) {
      setState(() => error = 'Choose a drive and candidate.');
      return;
    }
    setState(() => busy = true);
    try {
      await api.request(
        '$poolRoot/applications',
        method: 'POST',
        data: {
          'drive_id': drive,
          source == 'external' ? 'external_id' : 'student_id': candidate,
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add Application'),
    content: SizedBox(
      width: 560,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Choose a candidate from the registry. New applications start in Pending Review.',
              style: TextStyle(fontSize: 13, color: crmMuted),
            ),
            const SizedBox(height: 20),
            DropdownButtonFormField<String>(
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Pool Drive *'),
              items: [
                for (final d in widget.drives)
                  DropdownMenuItem(
                    value: '${d['id']}',
                    child: Text(
                      '${d['title']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: busy ? null : (v) => drive = v,
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: source,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Candidate source'),
              items: const [
                DropdownMenuItem(
                  value: 'external',
                  child: Text('External candidates — verified email'),
                ),
                DropdownMenuItem(
                  value: 'internal',
                  child: Text('College students'),
                ),
              ],
              onChanged: busy
                  ? null
                  : (v) {
                      setState(() {
                        source = v!;
                        candidate = null;
                        people = [];
                      });
                      loadPeople('');
                    },
            ),
            const SizedBox(height: 16),
            TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Search candidate',
              ),
              onChanged: (v) {
                debounce?.cancel();
                debounce = Timer(
                  const Duration(milliseconds: 300),
                  () => loadPeople(v),
                );
              },
            ),
            const SizedBox(height: 12),
            if (loading) const LinearProgressIndicator(),
            SizedBox(
              height: 260,
              child: ListView(
                children: [
                  if (!loading && people.isEmpty)
                    const ListTile(title: Text('No candidates found')),
                  for (final p in people)
                    ListTile(
                      selected: candidate == p['id'],
                      leading: Icon(
                        candidate == p['id']
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: crmAccent,
                      ),
                      onTap: busy
                          ? null
                          : () => setState(() => candidate = '${p['id']}'),
                      title: Text(
                        '${p['full_name']}',
                        style: const TextStyle(fontSize: 13),
                      ),
                      subtitle: Text(
                        '${p['email'] ?? p['roll_number'] ?? ''}',
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                ],
              ),
            ),
            if (error != null)
              Text(
                error!,
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: busy ? null : save,
        child: Text(busy ? 'Adding...' : 'Add Application'),
      ),
    ],
  );
}
