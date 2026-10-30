part of '../../main.dart';

class CustomReportBuilderPage extends StatefulWidget {
  const CustomReportBuilderPage({super.key});
  @override
  State<CustomReportBuilderPage> createState() =>
      _CustomReportBuilderPageState();
}

class _CustomReportBuilderPageState extends State<CustomReportBuilderPage> {
  String dataset = 'students';
  final selected = <String>{};
  final groups = <String>{};
  final aggregates = <Map<String, dynamic>>[];
  final sorts = <Map<String, dynamic>>[];
  Map<String, dynamic>? filters, result;
  bool busy = false;
  String? failure;
  Map<String, dynamic> definition([String format = 'preview']) => {
    'dataset': dataset,
    'columns': selected.toList(),
    'query': {if (filters != null) 'filters': filters, 'sorts': sorts},
    'group_by': groups.toList(),
    'aggregates': aggregates,
    'format': format,
  };
  Future<void> run([String format = 'preview']) async {
    setState(() {
      busy = true;
      failure = null;
    });
    try {
      final data = await api.request(
        '/v1/custom-reports/run',
        method: 'POST',
        data: definition(format),
        responseType: format == 'preview' ? null : ResponseType.bytes,
      );
      if (format == 'preview') {
        if (mounted) setState(() => result = Map<String, dynamic>.from(data));
      } else {
        await saveDownload(List<int>.from(data), 'placement-report.$format');
      }
    } catch (e) {
      if (mounted) setState(() => failure = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Remote(
    path: '/v1/custom-reports/catalog',
    builder: (catalog, _) {
      final fields =
          ((catalog['items'] as List).firstWhere(
                (r) => r['id'] == dataset,
              )['columns']
              as List);
      final columns = [
        for (final f in fields)
          GridColumnDefinition<Map<String, dynamic>>(
            field: f['field'],
            title: gridFieldLabel(f['field']),
            type: f['type'],
            value: (r) => r[f['field']],
          ),
      ];
      return PageContent(
        children: [
          Heading(
            'Custom report builder',
            'Authorized columns, validated filters and approved aggregates.',
          ),
          DropdownButtonFormField<String>(
            initialValue: dataset,
            decoration: const InputDecoration(labelText: 'Dataset'),
            items: [
              for (final d in catalog['items'])
                DropdownMenuItem(
                  value: d['id'] as String,
                  child: Text(fieldLabel(d['id'])),
                ),
            ],
            onChanged: (v) => setState(() {
              dataset = v!;
              selected.clear();
              groups.clear();
              aggregates.clear();
              sorts.clear();
              filters = null;
              result = null;
            }),
          ),
          const SizedBox(height: 16),
          Panel(
            'Columns',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final f in fields.where(
                  (f) => ![
                    'id',
                    'student_id',
                    'record_version',
                  ].contains(f['field']),
                ))
                  FilterChip(
                    label: Text(gridFieldLabel(f['field'])),
                    selected: selected.contains(f['field']),
                    onSelected: (v) => setState(() {
                      v
                          ? selected.add(f['field'])
                          : selected.remove(f['field']);
                      result = null;
                    }),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              OutlinedButton(
                onPressed: () async {
                  final value = await showDialog<Map<String, dynamic>>(
                    context: context,
                    builder: (_) =>
                        GridAdvancedFilterDialog<Map<String, dynamic>>(
                          columns: columns,
                          expression: filters ?? {'op': 'and', 'children': []},
                        ),
                  );
                  if (value != null) {
                    setState(() {
                      filters = value;
                      result = null;
                    });
                  }
                },
                child: Text(filters == null ? 'Add filters' : 'Edit filters'),
              ),
              if (filters != null)
                TextButton(
                  onPressed: () => setState(() => filters = null),
                  child: const Text('Clear filters'),
                ),
              OutlinedButton(
                onPressed: () => grouping(fields),
                child: Text('Group (${groups.length})'),
              ),
              OutlinedButton(
                onPressed: () => aggregate(fields),
                child: Text('Aggregates (${aggregates.length})'),
              ),
              if (aggregates.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() {
                    aggregates.clear();
                    result = null;
                  }),
                  child: const Text('Clear aggregates'),
                ),
              OutlinedButton(
                onPressed: () => sorting(fields),
                child: Text('Sort (${sorts.length})'),
              ),
              if (sorts.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() {
                    sorts.clear();
                    result = null;
                  }),
                  child: const Text('Clear sorts'),
                ),
              OutlinedButton(
                onPressed: selected.isEmpty ? null : schedule,
                child: const Text('Schedule report'),
              ),
              OutlinedButton(
                onPressed: manageSchedules,
                child: const Text('Scheduled reports'),
              ),
              OutlinedButton(
                onPressed: save,
                child: const Text('Save template'),
              ),
              OutlinedButton(
                onPressed: load,
                child: const Text('Load template'),
              ),
            ],
          ),
          if (groups.isNotEmpty || aggregates.isNotEmpty || sorts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Groups: ${groups.join(', ')} · Aggregates: ${aggregates.map((a) => '${a['function']} ${a['field']}').join(', ')} · Sort: ${sorts.map((s) => '${s['field']} ${s['direction']}').join(', ')}',
              ),
            ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton(
                onPressed: busy || selected.isEmpty ? null : () => run(),
                child: const Text('Preview report'),
              ),
              for (final format in ['csv', 'xlsx', 'pdf'])
                OutlinedButton(
                  onPressed: busy || selected.isEmpty
                      ? null
                      : () => run(format),
                  child: Text('Export ${format.toUpperCase()}'),
                ),
            ],
          ),
          if (busy)
            const Padding(
              padding: EdgeInsets.all(16),
              child: LinearProgressIndicator(),
            ),
          if (failure != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                failure!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (result != null)
            Panel(
              '${result!['rows']} report rows · ${result!['source_rows']} source records · first 100 shown',
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: [
                    for (final c in result!['columns'])
                      DataColumn(label: Text(gridFieldLabel(c))),
                  ],
                  rows: [
                    for (final row in result!['items'])
                      DataRow(
                        cells: [
                          for (final c in result!['columns'])
                            DataCell(Text('${row[c] ?? '—'}')),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 16),
          const Text(
            'Limits: 50,000 source rows; PDF 1,000 rows / 10 columns. Monetary aggregates must be grouped by currency. Missing numeric data stays missing.',
          ),
        ],
      );
    },
  );
  Future<void> grouping(List fields) async {
    final value = await showDialog<Set<String>>(
      context: context,
      builder: (dialog) {
        final chosen = {...groups};
        return StatefulBuilder(
          builder: (c, update) => AlertDialog(
            title: const Text('Group by up to three fields'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final f in fields)
                      CheckboxListTile(
                        title: Text(gridFieldLabel(f['field'])),
                        value: chosen.contains(f['field']),
                        onChanged: (v) => update(() {
                          if (v == true && chosen.length < 3) {
                            chosen.add(f['field']);
                          } else {
                            chosen.remove(f['field']);
                          }
                        }),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, chosen),
                child: const Text('Apply'),
              ),
            ],
          ),
        );
      },
    );
    if (value != null) {
      setState(() {
        groups
          ..clear()
          ..addAll(value);
        result = null;
      });
    }
  }

  Future<void> aggregate(List fields) async {
    await showEditor(
      context,
      'Add aggregate',
      [
        FieldSpec(
          'field',
          'Field',
          required: true,
          options: {
            for (final f in fields) f['field']: gridFieldLabel(f['field']),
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
            'median': 'Median',
            'minimum': 'Minimum',
            'maximum': 'Maximum',
          },
        ),
      ],
      {'function': 'count'},
      (values) async {
        setState(() {
          aggregates.add(values);
          result = null;
        });
        return {};
      },
    );
  }

  Future<void> sorting(List fields) async {
    await showEditor(
      context,
      'Add sort (up to five)',
      [
        FieldSpec(
          'field',
          'Field',
          required: true,
          options: {
            for (final f in fields) f['field']: gridFieldLabel(f['field']),
          },
        ),
        const FieldSpec(
          'direction',
          'Direction',
          required: true,
          options: {'asc': 'Ascending', 'desc': 'Descending'},
        ),
      ],
      {'direction': 'asc'},
      (values) async {
        if (sorts.length >= 5) throw Exception('At most five sort columns');
        setState(() {
          sorts.removeWhere((s) => s['field'] == values['field']);
          sorts.add(values);
          result = null;
        });
        return {};
      },
    );
  }

  Future<void> schedule() async {
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ReportScheduleDialog(report: definition()),
    );
  }

  Future<void> manageSchedules() async {
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Scheduled reports'),
        content: SizedBox(
          width: 600,
          height: 480,
          child: Remote(
            path: '/v1/report-schedules',
            builder: (data, reload) => ListView(
              children: [
                for (final row in data['items'])
                  ListTile(
                    title: Text(row['name']),
                    subtitle: Text(
                      '${row['enabled'] == true ? 'Active' : 'Disabled'} · ${row['next_run']}',
                    ),
                    trailing: PopupMenuButton<String>(
                      tooltip: 'Schedule actions',
                      onSelected: (action) async {
                        try {
                          if (action == 'edit') {
                            await showDialog<bool>(
                              context: c,
                              barrierDismissible: false,
                              builder: (_) => ReportScheduleDialog(
                                report: Map<String, dynamic>.from(
                                  row['report'],
                                ),
                                initial: Map<String, dynamic>.from(row),
                              ),
                            );
                          } else if (action == 'run') {
                            await api.request(
                              '/v1/report-schedules/${row['id']}/run-now',
                              method: 'POST',
                              data: {'expected_version': row['record_version']},
                            );
                            if (c.mounted) {
                              toast(c, 'Report queued for processing');
                            }
                          } else {
                            await api.request(
                              '/v1/report-schedules/${row['id']}',
                              method: 'PATCH',
                              data: {
                                'expected_version': row['record_version'],
                                'enabled': row['enabled'] != true,
                              },
                            );
                          }
                          reload();
                        } catch (e) {
                          if (c.mounted) toast(c, errorText(e));
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: Text('Edit schedule'),
                        ),
                        PopupMenuItem(
                          value: 'toggle',
                          child: Text(
                            row['enabled'] == true
                                ? 'Pause schedule'
                                : 'Resume schedule',
                          ),
                        ),
                        if (row['enabled'] == true)
                          const PopupMenuItem(
                            value: 'run',
                            child: Text('Run now'),
                          ),
                      ],
                    ),
                  ),
                for (final row in data['runs'])
                  ListTile(
                    title: Text('${row['format']} · ${row['status']}'),
                    subtitle: Text('${row['created_at']}'),
                    trailing: IconButton(
                      tooltip: 'Download report',
                      icon: const Icon(Icons.download),
                      onPressed: () async {
                        try {
                          final bytes = await api.request(
                            '/v1/report-schedules/runs/${row['id']}/download',
                            responseType: ResponseType.bytes,
                          );
                          await saveDownload(
                            List<int>.from(bytes),
                            'placement-report.${row['format']}',
                          );
                        } catch (e) {
                          if (c.mounted) toast(c, errorText(e));
                        }
                      },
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

  Future<void> save() async {
    await showEditor(
      context,
      'Save report template',
      const [FieldSpec('name', 'Name', required: true)],
      {},
      (values) => api.request(
        '/v1/custom-reports/templates',
        method: 'POST',
        data: {'name': values['name'], 'report': definition()},
      ),
    );
  }

  Future<void> load() async {
    try {
      final data = await api.request('/v1/custom-reports/templates');
      if (!mounted) return;
      await showEditor(
        context,
        'Load template',
        [
          FieldSpec(
            'id',
            'Saved report',
            required: true,
            options: {for (final r in data['items']) r['id']: r['name']},
          ),
        ],
        {},
        (values) async {
          final report = (data['items'] as List).firstWhere(
            (r) => r['id'] == values['id'],
          )['layout'];
          setState(() {
            dataset = report['dataset'];
            selected
              ..clear()
              ..addAll(List<String>.from(report['columns']));
            groups
              ..clear()
              ..addAll(List<String>.from(report['group_by']));
            aggregates
              ..clear()
              ..addAll(List<Map<String, dynamic>>.from(report['aggregates']));
            sorts
              ..clear()
              ..addAll(
                List<Map<String, dynamic>>.from(report['query']['sorts']),
              );
            filters = report['query']['filters'];
            result = null;
          });
          return {};
        },
      );
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }
}

class PlacementAnalyticsPage extends StatefulWidget {
  const PlacementAnalyticsPage({super.key});
  @override
  State<PlacementAnalyticsPage> createState() => _PlacementAnalyticsPageState();
}

class _PlacementAnalyticsPageState extends State<PlacementAnalyticsPage> {
  String from = '', to = '', department = '', batch = '';
  int revision = 0;
  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey('$from:$to:$department:$batch:$revision'),
    path:
        '/v1/analytics?${Uri(queryParameters: {if (from.isNotEmpty) 'date_from': from, if (to.isNotEmpty) 'date_to': to, if (department.isNotEmpty) 'department_id': department, if (batch.isNotEmpty) 'batch_id': batch}).query}',
    builder: (data, _) => PageContent(
      children: [
        Heading(
          'Placement analytics',
          'Real database records · ${from.isEmpty ? 'All time' : from} — ${to.isEmpty ? 'present' : to}',
          action: OutlinedButton(
            onPressed: period,
            child: const Text('Reporting period'),
          ),
        ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            OutlinedButton(
              onPressed: cohort,
              child: const Text('Department / batch filters'),
            ),
            if (department.isNotEmpty || batch.isNotEmpty)
              TextButton(
                onPressed: () => setState(() {
                  department = '';
                  batch = '';
                }),
                child: const Text('Clear cohort filters'),
              ),
            for (final e in (data['metrics'] as Map).entries)
              SizedBox(
                width: 190,
                child: Panel(
                  fieldLabel(e.key),
                  child: Text(
                    '${e.value ?? '—'}',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Panel(
          'Salary by currency · highest live offer per student',
          child: Column(
            children: [
              for (final row in data['packages'])
                ListTile(
                  title: Text(
                    '${row['currency']} · ${row['students']} students',
                  ),
                  subtitle: Text(
                    'Average ${money(row['average_ctc'])} · Median ${money(row['median_ctc'])} · Highest ${money(row['highest_ctc'])}',
                  ),
                ),
              if ((data['packages'] as List).isEmpty)
                const Text('No released offers in this period.'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        for (final entry in (data['breakdowns'] as Map).entries)
          Panel(
            fieldLabel(entry.key),
            child: Column(
              children: [
                for (final row in entry.value)
                  ListTile(
                    onTap: row['id'] == null
                        ? null
                        : () => setState(() {
                            if (entry.key == 'department') {
                              department = row['id'];
                            }
                            if (entry.key == 'batch') batch = row['id'];
                          }),
                    title: Text(
                      '${row['name'] ?? row['band'] ?? row['year'] ?? 'Unassigned'}',
                    ),
                    subtitle: Text(
                      (row as Map).entries
                          .where(
                            (e) =>
                                !['id', 'name', 'band', 'year'].contains(e.key),
                          )
                          .map((e) => '${fieldLabel(e.key)}: ${e.value ?? '—'}')
                          .join(' · '),
                    ),
                  ),
                if ((entry.value as List).isEmpty)
                  const Text('No matching records.'),
              ],
            ),
          ),
        Panel(
          'Coverage and definitions',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Generated ${data['generated_at']}'),
              Text(
                'Multiple-offer students: ${data['multiple_offer_students']} · Policy exceptions: ${data['policy_exceptions']}',
              ),
              for (final e in (data['coverage'] as Map).entries)
                Text('${fieldLabel(e.key)}: ${e.value}'),
              Text(data['period']['scope']),
              for (final e in (data['definitions'] as Map).entries)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('${fieldLabel(e.key)}: ${e.value}'),
                ),
            ],
          ),
        ),
      ],
    ),
  );
  Future<void> cohort() async {
    final catalog = await api.request('/catalog');
    if (!mounted) return;
    await showEditor(
      context,
      'Analytics cohort',
      [
        FieldSpec(
          'department',
          'Department',
          options: {
            '': 'All departments',
            for (final r in catalog['departments']) r['id']: r['name'],
          },
        ),
        FieldSpec(
          'batch',
          'Batch',
          options: {
            '': 'All batches',
            for (final r in catalog['batches']) r['id']: r['name'],
          },
        ),
      ],
      {'department': department, 'batch': batch},
      (values) async {
        setState(() {
          department = '${values['department'] ?? ''}';
          batch = '${values['batch'] ?? ''}';
        });
        return {};
      },
    );
  }

  Future<void> period() async {
    await showEditor(
      context,
      'Reporting period (UTC)',
      const [
        FieldSpec('from', 'From YYYY-MM-DD'),
        FieldSpec('to', 'To YYYY-MM-DD'),
      ],
      {'from': from, 'to': to},
      (values) async {
        for (final k in ['from', 'to']) {
          final v = '${values[k] ?? ''}';
          if (v.isNotEmpty &&
              (DateTime.tryParse(v) == null ||
                  !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v))) {
            throw Exception('Use YYYY-MM-DD');
          }
        }
        setState(() {
          from = '${values['from'] ?? ''}';
          to = '${values['to'] ?? ''}';
          revision++;
        });
        return {};
      },
    );
  }
}

class ReportScheduleDialog extends StatefulWidget {
  final Map<String, dynamic> report;
  final Map<String, dynamic>? initial;
  const ReportScheduleDialog({super.key, required this.report, this.initial});
  @override
  State<ReportScheduleDialog> createState() => _ReportScheduleDialogState();
}

class _ReportScheduleDialogState extends State<ReportScheduleDialog> {
  final name = TextEditingController();
  final form = GlobalKey<FormState>();
  DateTime due = DateTime.now().add(const Duration(days: 1));
  int interval = 1440;
  String format = 'xlsx';
  String? error, zone;
  bool busy = true, email = false, closing = false;
  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    if (initial != null) {
      name.text = initial['name'];
      interval = initial['interval_minutes'];
      format = initial['report']['format'];
      email = initial['email_owner'] == true;
      due = DateTime.parse(
        initial['local_times']?['next_run'] ?? initial['next_run'],
      );
    }
    loadClock();
  }

  Future<void> loadClock() async {
    try {
      final clock = await api.request('/v1/report-schedules/clock');
      if (mounted) {
        setState(() {
          if (widget.initial == null) {
            due = DateTime.parse(clock['local_now'])
                .add(const Duration(days: 1));
          }
          zone = clock['timezone'];
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate() || zone == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final resolved = await api.request(
        '/v1/report-schedules/resolve-time',
        method: 'POST',
        data: {'local': due.toIso8601String().substring(0, 16)},
      );
      await api.request(
        '/v1/report-schedules${widget.initial == null ? '' : '/${widget.initial!['id']}'}',
        method: widget.initial == null ? 'POST' : 'PATCH',
        data: {
          if (widget.initial != null)
            'expected_version': widget.initial!['record_version'],
          'name': name.text.trim(),
          'report': {...widget.report, 'format': format},
          'interval_minutes': interval,
          'next_run': resolved['utc'],
          'email_owner': email,
        },
      );
      if (mounted) {
        setState(() => closing = true);
        await WidgetsBinding.instance.endOfFrame;
        if (mounted) Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: closing || !busy,
    child: AlertDialog(
      title: const Text('Schedule report'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: name,
                  enabled: !busy,
                  decoration: const InputDecoration(labelText: 'Schedule name'),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? 'Required' : null,
                ),
                const SizedBox(height: 16),
                CRMDateField(
                  label: 'First run${zone == null ? '' : ' ($zone)'}',
                  value: due,
                  onChanged: (v) => setState(() => due = v),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<int>(
                  initialValue: interval,
                  decoration: const InputDecoration(labelText: 'Repeat'),
                  items: const [
                    DropdownMenuItem(
                      value: 1440,
                      child: Text('Every 24 hours'),
                    ),
                    DropdownMenuItem(value: 10080, child: Text('Every 7 days')),
                    DropdownMenuItem(
                      value: 43200,
                      child: Text('Every 30 days'),
                    ),
                  ],
                  onChanged: busy ? null : (v) => interval = v!,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: format,
                  decoration: const InputDecoration(labelText: 'Format'),
                  items: const [
                    DropdownMenuItem(value: 'csv', child: Text('CSV')),
                    DropdownMenuItem(value: 'xlsx', child: Text('Excel')),
                    DropdownMenuItem(value: 'pdf', child: Text('PDF')),
                  ],
                  onChanged: busy ? null : (v) => format = v!,
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: email,
                  title: const Text('Email an attachment to my account'),
                  subtitle: const Text(
                    'Requires a configured email provider. Reports are also available here for seven days.',
                  ),
                  onChanged: busy ? null : (v) => setState(() => email = v!),
                ),
                if (error != null)
                  Text(error!, style: const TextStyle(color: Colors.red)),
                if (busy) const LinearProgressIndicator(),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: busy || zone == null ? null : save,
          child: Text(
            widget.initial == null ? 'Create schedule' : 'Save schedule',
          ),
        ),
      ],
    ),
  );
}
