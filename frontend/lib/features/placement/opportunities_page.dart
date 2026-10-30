part of '../../main.dart';

class OpportunitiesPage extends StatefulWidget {
  const OpportunitiesPage({super.key});
  @override
  State<OpportunitiesPage> createState() => _OpportunitiesPageState();
}

class _OpportunitiesPageState extends State<OpportunitiesPage> {
  int page = 1;
  String view = 'all', query = '';
  final submitting = <String>{};
  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey('$page:$view:$query'),
    path:
        '$operationsRoot/opportunities?${Uri(queryParameters: {'page': '$page', 'view': view, 'q': query}).query}',
    builder: (data, reload) => PageContent(
      children: [
        const Heading(
          'Campus opportunities',
          'Explore companies, job roles, eligibility and application deadlines.',
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final key in ['all', 'eligible', 'applied', 'incomplete'])
              ChoiceChip(
                label: Text(
                  '${fieldLabel(key)} (${data['counts']?[key] ?? '—'})',
                ),
                selected: view == key,
                onSelected: (_) => setState(() {
                  view = key;
                  page = 1;
                }),
              ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          decoration: const InputDecoration(
            labelText: 'Search company or job role',
            prefixIcon: Icon(Icons.search),
          ),
          onSubmitted: (value) => setState(() {
            query = value;
            page = 1;
          }),
        ),
        const SizedBox(height: 20),
        if ((data['items'] as List).isEmpty)
          Panel(
            'Recruitment opportunities',
            child: Column(
              children: [
                Empty(
                  query.isNotEmpty || view != 'all'
                      ? 'No matching opportunities'
                      : 'No published opportunities yet',
                  query.isNotEmpty || view != 'all'
                      ? 'Try another search or reset your filters.'
                      : 'Published drives will appear here with your eligibility explanation.',
                ),
                if (query.isNotEmpty || view != 'all')
                  OutlinedButton.icon(
                    onPressed: () => setState(() {
                      query = '';
                      view = 'all';
                      page = 1;
                    }),
                    icon: const Icon(Icons.filter_alt_off_outlined),
                    label: const Text('Reset filters'),
                  ),
              ],
            ),
          ),
        for (final item in data['items'])
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: Panel(
              '${item['company']['name']} · ${item['job_role']['title']}',
              trailing: Status(item['eligibility']['outcome']),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 20,
                    runSpacing: 16,
                    children: [
                      Info(
                        'Annual fixed compensation',
                        '${item['opening']['currency']} ${item['opening']['fixed_compensation']}',
                      ),
                      Info(
                        'Annual variable compensation',
                        '${item['opening']['variable_compensation']}',
                      ),
                      Info(
                        'Application deadline',
                        '${DateTime.parse(item['drive']['application_end']).toLocal()}',
                      ),
                      Info(
                        'Work arrangement',
                        fieldLabel(item['opening']['work_arrangement']),
                      ),
                      Info(
                        'Drive mode',
                        fieldLabel(item['drive']['mode'] ?? 'on_campus'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Work locations: ${(item['locations'] as List? ?? []).join(', ')}',
                  ),
                  const SizedBox(height: 18),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Company, role & eligibility details'),
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${item['company']['industry']} · ${item['company']['headquarters'] ?? 'Location not recorded'}',
                              style: const TextStyle(color: muted),
                            ),
                            const SizedBox(height: 12),
                            Text(item['opening']['description']),
                            const SizedBox(height: 12),
                            Text(
                              'Service agreement: ${item['opening']['service_agreement'] ?? 'None recorded'}',
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Recruitment process: ${item['opening']['recruitment_process']}',
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'Eligibility criteria',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              describeRule(item['criteria']),
                              style: const TextStyle(fontSize: 12, height: 1.7),
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'Your evaluation',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            for (final reason in item['eligibility']['reasons'])
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  reason['explanation'],
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            const SizedBox(height: 14),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed:
                        !submitting.contains(item['job_role']['id']) &&
                            item['eligibility']['outcome'] == 'eligible' &&
                            item['application_status'] == null &&
                            [
                              'published',
                              'applications_open',
                            ].contains(item['drive']['status']) &&
                            DateTime.now().isAfter(
                              DateTime.parse(
                                item['drive']['application_start'],
                              ),
                            ) &&
                            DateTime.now().isBefore(
                              DateTime.parse(item['drive']['application_end']),
                            )
                        ? () async {
                            final roleId = '${item['job_role']['id']}';
                            if (submitting.contains(roleId)) return;
                            setState(() => submitting.add(roleId));
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (c) => AlertDialog(
                                title: const Text('Submit application?'),
                                content: Text(
                                  'Apply to ${item['company']['name']} for ${item['job_role']['title']}. Eligibility and the deadline will be checked again.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(c, false),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.pop(c, true),
                                    child: const Text('Submit application'),
                                  ),
                                ],
                              ),
                            );
                            if (confirm == true && context.mounted) {
                              try {
                                await api.request(
                                  '$operationsRoot/job-roles/${item['job_role']['id']}/apply',
                                  method: 'POST',
                                  data: {
                                    'idempotency_key':
                                        'apply:${item['job_role']['id']}:${api.user?['id']}',
                                  },
                                );
                                if (context.mounted) {
                                  toast(context, 'Application submitted.');
                                  context.go('/applications');
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  toast(context, errorText(e));
                                }
                              }
                            }
                            if (mounted) {
                              setState(() => submitting.remove(roleId));
                            }
                          }
                        : null,
                    icon: const Icon(Icons.send_outlined),
                    label: Text(
                      submitting.contains(item['job_role']['id'])
                          ? 'Submitting…'
                          : item['application_status'] != null
                          ? 'Applied · ${fieldLabel(item['application_status'])}'
                          : 'Apply for this role',
                    ),
                  ),
                ],
              ),
            ),
          ),
        lifecyclePager(
          page,
          data['total'] ?? 0,
          (value) => setState(() => page = value),
        ),
      ],
    ),
  );
}

class ApplicationsPage extends StatelessWidget {
  const ApplicationsPage({super.key});
  @override
  Widget build(BuildContext context) => Remote(
    path: '$operationsRoot/applications',
    builder: (data, reload) => PageContent(
      children: [
        const Heading(
          'Applications',
          'Persisted recruitment applications and current selection status.',
        ),
        Panel(
          'Application history',
          child: Column(
            children: [
              if ((data['items'] as List).isEmpty)
                const Empty(
                  'No applications yet',
                  'Eligible students can apply from Campus opportunities.',
                ),
              for (final row in data['items'])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${row['job_title'] ?? 'Job role'} · ${row['company_name'] ?? row['id']}',
                  ),
                  subtitle: Text(
                    'Applied ${DateTime.parse(row['applied_at']).toLocal()}${row['student_name'] != null ? ' · ${row['student_name']}' : ''}',
                  ),
                  trailing: api.can('companies.write')
                      ? PopupMenuButton<String>(
                          tooltip: 'Update authorized status',
                          itemBuilder: (_) =>
                              [
                                    'under_review',
                                    'shortlisted',
                                    'interviewing',
                                    'selected',
                                    'rejected',
                                    'withdrawn',
                                  ]
                                  .map(
                                    (s) => PopupMenuItem(
                                      value: s,
                                      child: Text(fieldLabel(s)),
                                    ),
                                  )
                                  .toList(),
                          onSelected: (status) => operationAction(
                            context,
                            '/applications/${row['id']}/status',
                            data: {'status': status},
                            reload: reload,
                          ),
                          child: Status(row['status']),
                        )
                      : Status(row['status']),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class OperationsExportPage extends StatefulWidget {
  final String? ruleId, shortlistId;
  final List<String> studentIds;
  final Map<String, dynamic> filters;
  const OperationsExportPage({
    super.key,
    this.ruleId,
    this.shortlistId,
    this.studentIds = const [],
    this.filters = const {},
  });
  @override
  State<OperationsExportPage> createState() => _OperationsExportPageState();
}

class _OperationsExportPageState extends State<OperationsExportPage> {
  String? rule, shortlist;
  String format = 'xlsx';
  final fields = <String>{
    'name',
    'roll_number',
    'department',
    'degree_cgpa',
    'active_backlogs',
  };
  int revision = 0;
  dynamic preview;
  Map<String, dynamic>? preparedRequest;
  @override
  void initState() {
    super.initState();
    rule = widget.ruleId;
    shortlist = widget.shortlistId;
  }

  @override
  Widget build(BuildContext context) => Remote(
    path: '$operationsRoot/export-sources',
    builder: (sources, _) => Remote(
      path: '$operationsRoot/export-templates',
      builder: (templates, _) => PageContent(
        children: [
          const Heading(
            'Eligible-student export builder',
            'Select authorized columns and create a private, expiring export.',
          ),
          Panel(
            'Export source & columns',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  children: [
                    SizedBox(
                      width: 320,
                      child: DropdownButtonFormField<String>(
                        initialValue: rule,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Eligibility rule version',
                        ),
                        items: [
                          const DropdownMenuItem<String>(
                            value: null,
                            child: Text('Choose criteria version'),
                          ),
                          ...(sources['rules'] as List).map(
                            (r) => DropdownMenuItem(
                              value: r['id'] as String,
                              child: Text('${r['name']} · v${r['version']}'),
                            ),
                          ),
                        ],
                        onChanged: (v) => setState(() {
                          rule = v;
                          shortlist = null;
                        }),
                      ),
                    ),
                    SizedBox(
                      width: 280,
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(shortlist),
                        initialValue: shortlist,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Or frozen shortlist',
                        ),
                        items: [
                          const DropdownMenuItem<String>(
                            value: null,
                            child: Text('No shortlist'),
                          ),
                          ...(sources['shortlists'] as List).map(
                            (r) => DropdownMenuItem(
                              value: r['id'] as String,
                              child: Text(r['name']),
                            ),
                          ),
                        ],
                        onChanged: (v) => setState(() => shortlist = v),
                      ),
                    ),
                    SizedBox(
                      width: 150,
                      child: DropdownButtonFormField<String>(
                        initialValue: format,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Format'),
                        items: const [
                          DropdownMenuItem(value: 'xlsx', child: Text('Excel')),
                          DropdownMenuItem(value: 'csv', child: Text('CSV')),
                        ],
                        onChanged: (v) => setState(() => format = v!),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: (templates['columns'] as List)
                      .where(
                        (key) =>
                            api.can('admin.write') ||
                            !['college_email', 'contact_number'].contains(key),
                      )
                      .map<Widget>(
                        (key) => FilterChip(
                          label: Text(fieldLabel(key)),
                          selected: fields.contains(key),
                          onSelected: (v) => setState(() {
                            v ? fields.add(key) : fields.remove(key);
                          }),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: fields.length * 44.0,
                  child: ReorderableListView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    onReorderItem: (from, to) => setState(() {
                      final ordered = fields.toList();
                      final item = ordered.removeAt(from);
                      ordered.insert(to, item);
                      fields
                        ..clear()
                        ..addAll(ordered);
                    }),
                    children: [
                      for (final field in fields)
                        ListTile(
                          key: ValueKey(field),
                          dense: true,
                          title: Text(fieldLabel(field)),
                          trailing: const Icon(Icons.drag_handle),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    FilledButton.icon(
                      onPressed:
                          fields.isEmpty || (rule == null && shortlist == null)
                          ? null
                          : queue,
                      icon: const Icon(Icons.download),
                      label: const Text('Preview export'),
                    ),
                    TextButton(
                      onPressed: () => saveTemplate(sources),
                      child: const Text('Save company export template'),
                    ),
                    for (final template in templates['items'])
                      ActionChip(
                        label: Text(template['name']),
                        onPressed: () => setState(() {
                          fields.clear();
                          fields.addAll(List<String>.from(template['fields']));
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  'Exports exclude government identifiers, parent contacts, private addresses and certificate files. Jobs use saved evaluation snapshots and expire after 24 hours.',
                  style: TextStyle(color: muted, height: 1.6),
                ),
                if (preview != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${preview['row_count']} students · ${preview['filename']}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        if (preview['status'] == 'preview')
                          FilledButton(
                            onPressed: () => queue(generate: true),
                            child: const Text(
                              'Confirm & generate private file',
                            ),
                          ),
                        const SizedBox(height: 12),
                        for (final row in preview['preview'])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Wrap(
                              spacing: 18,
                              runSpacing: 10,
                              children: (row as Map).entries
                                  .map<Widget>(
                                    (e) => Info(
                                      fieldLabel(e.key),
                                      '${e.value ?? ''}',
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Remote(
            key: ValueKey(revision),
            path: '$operationsRoot/exports',
            builder: (data, reload) => Panel(
              'Export jobs',
              trailing: TextButton.icon(
                onPressed: reload,
                icon: const Icon(Icons.refresh),
                label: const Text('Refresh status'),
              ),
              child: Column(
                children: [
                  if ((data['items'] as List).isEmpty)
                    const Empty(
                      'No exports generated',
                      'Choose a rule version or shortlist to start.',
                    ),
                  for (final job in data['items'])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(job['filename']),
                      subtitle: Text(
                        '${job['row_count']} rows · ${job['status']} · ${job['progress_count'] ?? 0} processed · expires ${job['expires_at']}${job['error'] != null ? '\n${job['error']}' : ''}',
                      ),
                      trailing: job['status'] == 'ready'
                          ? IconButton(
                              tooltip: 'Download secured export',
                              onPressed: () async {
                                try {
                                  final bytes = await api.request(
                                    '$operationsRoot/exports/${job['id']}/download',
                                    responseType: ResponseType.bytes,
                                  );
                                  await saveDownload(
                                    List<int>.from(bytes),
                                    job['filename'],
                                  );
                                } catch (e) {
                                  if (context.mounted) {
                                    toast(context, errorText(e));
                                  }
                                }
                              },
                              icon: const Icon(Icons.download_outlined),
                            )
                          : Status(job['status']),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
  Future<void> queue({bool generate = false}) async {
    try {
      final payload = generate && preparedRequest != null
          ? {
              ...preparedRequest!,
              'preview_only': false,
              'expected_fingerprint': preview['fingerprint'],
            }
          : <String, dynamic>{
              'preview_only': true,
              'rule_version_id': rule,
              'shortlist_id': shortlist,
              if (shortlist == null && rule == widget.ruleId)
                'student_ids': widget.studentIds,
              if (shortlist == null && rule == widget.ruleId)
                'filters': widget.filters,
              'fields': fields.toList(),
              'format': format,
            };
      final data = await api.request(
        '$operationsRoot/exports',
        method: 'POST',
        data: payload,
      );
      if (mounted) {
        setState(() {
          if (!generate) {
            preparedRequest = Map<String, dynamic>.from(
              jsonDecode(jsonEncode(payload)),
            );
          }
          preview = data;
          revision++;
        });
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> saveTemplate(dynamic sources) async {
    String? companyId;
    for (final r in sources['rules']) {
      if (r['id'] == rule) {
        companyId = r['company_id'];
      }
    }
    if (companyId == null) {
      toast(context, 'Choose a company rule version before saving a template.');
      return;
    }
    await showEditor(
      context,
      'Save company export columns',
      const [FieldSpec('name', 'Template name', required: true)],
      {},
      (values) => api.request(
        '$operationsRoot/export-templates',
        method: 'POST',
        data: {
          'company_id': companyId,
          'name': values['name'],
          'fields': fields.toList(),
        },
      ),
    );
    if (mounted) {
      setState(() => revision++);
    }
  }
}
