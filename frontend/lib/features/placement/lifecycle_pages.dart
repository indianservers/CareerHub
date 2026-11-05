part of '../../main.dart';

const lifecycleRoot = '/v1/lifecycle';

Future<void> editRegistrationWindow(
  BuildContext context,
  dynamic drive,
  VoidCallback reload,
) async {
  if (await showEditor(
    context,
    'Change registration deadline',
    const [
      FieldSpec(
        'application_end',
        'New deadline with UTC offset',
        required: true,
      ),
      FieldSpec(
        'reason',
        'Authorized change reason',
        required: true,
        type: 'multiline',
      ),
    ],
    {'application_end': drive['application_end']},
    (v) => api.request(
      '$operationsRoot/drives/${drive['id']}/registration-window',
      method: 'POST',
      data: {...v, 'expected_version': drive['record_version']},
    ),
  )) {
    reload();
  }
}

Future<void> duplicateRecruitmentDrive(
  BuildContext context,
  dynamic source,
) async {
  final catalog = await api.request('$operationsRoot/catalog');
  if (!context.mounted) return;
  final start = DateTime.now().toUtc().add(const Duration(days: 1));
  await showEditor(
    context,
    'Duplicate drive as a draft for review',
    [
      const FieldSpec('title', 'New drive title', required: true),
      FieldSpec(
        'company_id',
        'Company',
        required: true,
        options: {for (final c in catalog['companies']) c['id']: c['name']},
      ),
      FieldSpec(
        'hr_contact_id',
        'Primary recruiter association',
        required: true,
        options: {
          for (final r in catalog['contacts'] ?? [])
            r['id']:
                '${r['full_name']} · ${(catalog['companies'] as List).where((c) => c['id'] == r['company_id']).firstOrNull?['name'] ?? 'Company'}',
        },
      ),
      const FieldSpec(
        'application_start',
        'Registration opens with UTC offset',
        required: true,
      ),
      const FieldSpec(
        'application_end',
        'Registration closes with UTC offset',
        required: true,
      ),
      const FieldSpec(
        'scheduled_at',
        'New drive time with UTC offset',
        required: true,
      ),
      const FieldSpec(
        'mode',
        'Drive mode',
        options: {
          'on_campus': 'On campus',
          'online': 'Online',
          'hybrid': 'Hybrid',
          'off_campus': 'Off campus',
        },
      ),
      const FieldSpec('venue', 'Venue'),
      const FieldSpec('meeting_url', 'Online meeting URL (HTTPS)'),
      const FieldSpec(
        'reason',
        'Template reuse and company criteria review notes',
        required: true,
        type: 'multiline',
      ),
    ],
    {
      'title': '${source['title']} · new drive',
      'company_id': source['company_id'],
      'hr_contact_id': source['hr_contact_id'],
      'application_start': start.toIso8601String(),
      'application_end': start.add(const Duration(days: 10)).toIso8601String(),
      'scheduled_at': start.add(const Duration(days: 12)).toIso8601String(),
      'mode': source['mode'] ?? 'on_campus',
      'venue': source['venue'] ?? '',
      'meeting_url': source['meeting_url'] ?? '',
    },
    (v) async {
      final reason = v.remove('reason');
      final result = await api.request(
        '$operationsRoot/drives/${source['id']}/clone',
        method: 'POST',
        data: {
          'expected_version': source['record_version'],
          'reason': reason,
          'drive': {
            'description': source['description'] ?? '',
            'academic_year': source['academic_year'] ?? '',
            'eligible_batch_ids': source['eligible_batch_ids'] ?? [],
            'coordinator_id': source['coordinator_id'],
            'relationship_owner_id': source['relationship_owner_id'],
            'internal_notes': 'Review copied role criteria and rounds before approval. No registrations or bookings were copied.',
            ...v,
            if (v['meeting_url'] == null || v['meeting_url'] == '')
              'meeting_url': null,
          },
        },
      );
      if (context.mounted) {
        toast(
          context,
          'Draft copied. Review company requirements, rounds and schedule before approval and publication.',
        );
        context.go('/drives/${result['id']}');
      }
    },
  );
}

String money(dynamic value) {
  final parsed = num.tryParse('$value');
  if (parsed == null) return 'Not recorded';
  final parts = parsed.toStringAsFixed(2).split('.');
  return '${parts.first.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (match) => '${match[1]},')}.${parts.last}';
}

class CommunicationDraftsPage extends StatefulWidget {
  const CommunicationDraftsPage({super.key});
  @override
  State<CommunicationDraftsPage> createState() =>
      _CommunicationDraftsPageState();
}

class _CommunicationDraftsPageState extends State<CommunicationDraftsPage> {
  int page = 1, revision = 0;
  @override
  Widget build(BuildContext context) => Remote(
    path: '$lifecycleRoot/catalog',
    builder: (catalog, _) => Remote(
      key: ValueKey('$page:$revision'),
      path: '$lifecycleRoot/communications?page=$page',
      builder: (data, _) => PageContent(
        children: [
          Heading(
            'Communication preparation',
            'Prepare drive-specific drafts and queue approved messages in the local outbox.',
            action: FilledButton.icon(
              onPressed: () => prepare(catalog),
              icon: const Icon(Icons.edit_note),
              label: const Text('Prepare draft'),
            ),
          ),
          const Panel(
            'Local dispatch',
            child: Text(
              'Drafts retain the exact selected audience. After officer approval, queue local processing. Consent is checked by the worker. No external email or WhatsApp delivery is enabled.',
            ),
          ),
          const SizedBox(height: 20),
          Panel(
            'Prepared communications',
            child: Column(
              children: [
                for (final row in data['items'])
                  ExpansionTile(
                    title: Text(row['subject']),
                    subtitle: Text(
                      '${row['channel']} · ${row['recipient_count']} recipients · ${row['status']}',
                    ),
                    childrenPadding: const EdgeInsets.all(16),
                    children: [
                      SelectableText(row['body']),
                      if (api.can('admin.write') && row['status'] == 'draft')
                        TextButton(
                          onPressed: () async {
                            try {
                              await api.request(
                                '$lifecycleRoot/communications/${row['id']}/prepare',
                                method: 'POST',
                              );
                              setState(() => revision++);
                            } catch (e) {
                              if (context.mounted) toast(context, errorText(e));
                            }
                          },
                          child: const Text('Approve for local dispatch'),
                        ),
                      if (row['status'] == 'ready')
                        TextButton(
                          onPressed: () => queueDraft(row),
                          child: const Text('Queue local dispatch'),
                        ),
                    ],
                  ),
                if ((data['items'] as List).isEmpty)
                  const Empty(
                    'No communication drafts',
                    'Prepare a draft for candidates in a selected recruitment drive.',
                  ),
                lifecyclePager(
                  page,
                  data['total'],
                  (value) => setState(() => page = value),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
  Future<void> queueDraft(dynamic row) async {
    try {
      final payload = <String, dynamic>{};
      if (row['channel'] == 'whatsapp') {
        final data = await api.request('$communicationRoot/templates');
        final templates = (data['items'] as List)
            .where(
              (t) =>
                  t['channel'] == 'whatsapp' &&
                  t['approved'] == true &&
                  t['provider_template'] != null,
            )
            .toList();
        if (!mounted) return;
        if (templates.isEmpty) {
          toast(
            context,
            'Record an approved WhatsApp provider template in Communication center first.',
          );
          return;
        }
        final saved = await showEditor(
          context,
          'Choose approved WhatsApp template',
          [
            FieldSpec(
              'template_id',
              'Template',
              required: true,
              options: {for (final t in templates) t['id']: t['name']},
            ),
          ],
          {},
          (values) async {
            payload.addAll(values);
            return {};
          },
        );
        if (!saved) return;
      }
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text('Queue ${row['recipient_count']} local messages?'),
          content: SingleChildScrollView(
            child: Text(
              '${row['subject']}\n\n${row['body']}\n\nNo external delivery is enabled. The worker will honor consent and opt-outs.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Queue locally'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
      await api.request(
        '$communicationRoot/from-draft/${row['id']}/queue-local',
        method: 'POST',
        data: payload,
      );
      if (mounted) setState(() => revision++);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> prepare(dynamic catalog) async {
    if (await showEditor(
      context,
      'Prepare communication draft',
      [
        FieldSpec(
          'drive_id',
          'Recruitment drive',
          required: true,
          options: {
            for (final row in catalog['drives']) row['id']: row['title'],
          },
        ),
        const FieldSpec(
          'channel',
          'Channel',
          required: true,
          options: {'email': 'Email draft', 'whatsapp': 'WhatsApp draft'},
        ),
        const FieldSpec('subject', 'Subject', required: true),
        const FieldSpec('body', 'Message', required: true, type: 'multiline'),
        const FieldSpec(
          'application_statuses',
          'Audience statuses, comma separated (blank = all drive applicants)',
        ),
      ],
      {'channel': 'email'},
      (values) {
        values['application_statuses'] =
            '${values['application_statuses'] ?? ''}'
                .split(',')
                .map((value) => value.trim())
                .where((value) => value.isNotEmpty)
                .toList();
        return api.request(
          '$lifecycleRoot/communications',
          method: 'POST',
          data: values,
        );
      },
    )) {
      setState(() => revision++);
    }
  }
}

Future<String?> selectCalendarStudent(BuildContext context) async {
  String query = '';
  int page = 1;
  return showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, change) => AlertDialog(
        title: const Text('Find a student'),
        content: SizedBox(
          width: 550,
          height: 450,
          child: Column(
            children: [
              TextField(
                decoration: const InputDecoration(
                  labelText: 'Name or roll number',
                ),
                onSubmitted: (value) => change(() {
                  query = value;
                  page = 1;
                }),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Remote(
                  key: ValueKey('$query:$page'),
                  path:
                      '/v1/students?${Uri(queryParameters: {'q': query, 'page': '$page'}).query}',
                  builder: (data, _) => Column(
                    children: [
                      Expanded(
                        child: ListView(
                          children: [
                            for (final row in data['items'])
                              ListTile(
                                title: Text(row['full_name']),
                                subtitle: Text(row['roll_number']),
                                onTap: () => Navigator.pop(c, row['id']),
                              ),
                          ],
                        ),
                      ),
                      lifecyclePager(
                        page,
                        data['total'],
                        (value) => change(() => page = value),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
        ],
      ),
    ),
  );
}

class DriveDocuments extends StatefulWidget {
  final String driveId;
  const DriveDocuments({super.key, required this.driveId});
  @override
  State<DriveDocuments> createState() => _DriveDocumentsState();
}

class _DriveDocumentsState extends State<DriveDocuments> {
  int revision = 0, page = 1;
  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey('$revision:$page'),
    path: '$lifecycleRoot/drives/${widget.driveId}/attachments?page=$page',
    builder: (data, _) => Panel(
      'Drive documents',
      trailing: api.can('companies.write')
          ? TextButton.icon(
              onPressed: upload,
              icon: const Icon(Icons.upload_file),
              label: const Text('Attach PDF'),
            )
          : null,
      child: Column(
        children: [
          for (final row in data['items'])
            ListTile(
              title: Text(row['filename']),
              subtitle: Text(
                row['shared_with_students'] == true
                    ? 'Shared with students'
                    : 'Staff only',
              ),
              trailing: IconButton(
                tooltip: 'Download protected drive document',
                icon: const Icon(Icons.download),
                onPressed: () async {
                  try {
                    final bytes = await api.request(
                      '$lifecycleRoot/drive-attachments/${row['id']}',
                      responseType: ResponseType.bytes,
                    );
                    await saveDownload(List<int>.from(bytes), row['filename']);
                  } catch (e) {
                    if (context.mounted) toast(context, errorText(e));
                  }
                },
              ),
            ),
          if ((data['items'] as List).isEmpty)
            const Text('No drive documents attached.'),
          lifecyclePager(
            page,
            data['total'],
            (value) => setState(() => page = value),
          ),
        ],
      ),
    ),
  );
  Future<void> upload() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (file == null || !mounted) return;
    bool share = false;
    final approved = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, change) => AlertDialog(
          title: const Text('Attach drive document'),
          content: CheckboxListTile(
            value: share,
            onChanged: (value) => change(() => share = value!),
            title: const Text('Share with students after publication'),
            subtitle: Text(file.name),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Upload'),
            ),
          ],
        ),
      ),
    );
    if (approved != true) return;
    try {
      await api.request(
        '$lifecycleRoot/drives/${widget.driveId}/attachments',
        method: 'POST',
        data: FormData.fromMap({
          'shared_with_students': share,
          'file': MultipartFile.fromBytes(
            await file.readAsBytes(),
            filename: file.name,
            contentType: DioMediaType.parse('application/pdf'),
          ),
        }),
      );
      setState(() => revision++);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }
}

Future<void> editDriveDetails(
  BuildContext context,
  dynamic drive,
  VoidCallback reload,
) async {
  if (!['draft', 'scheduled', 'postponed'].contains(drive['status'])) {
    toast(
      context,
      'Approved drive details are locked. Use controlled calendar rescheduling.',
    );
    return;
  }
  if (await showEditor(
    context,
    'Edit recruitment draft',
    const [
      FieldSpec('title', 'Drive title', required: true),
      FieldSpec('description', 'Description', type: 'multiline'),
      FieldSpec('academic_year', 'Academic year'),
      FieldSpec('venue', 'Venue'),
      FieldSpec('meeting_url', 'Meeting URL (HTTPS)'),
      FieldSpec('internal_notes', 'Internal notes', type: 'multiline'),
      FieldSpec(
        'application_start',
        'Applications open (timestamp with timezone)',
        required: true,
      ),
      FieldSpec(
        'application_end',
        'Applications close (timestamp with timezone)',
        required: true,
      ),
      FieldSpec(
        'scheduled_at',
        'Drive date (timestamp with timezone)',
        required: true,
      ),
    ],
    Map<String, dynamic>.from(drive),
    (values) => api.request(
      '$operationsRoot/drives/${drive['id']}?expected_version=${drive['record_version']}',
      method: 'PATCH',
      data: {
        for (final key in [
          'company_id',
          'hr_contact_id',
          'backup_hr_contact_id',
          'relationship_owner_id',
          'coordinator_id',
          'assistant_id',
          'campus_id',
          'eligible_batch_ids',
          'mode',
        ])
          if (drive[key] != null) key: drive[key],
        ...values,
      },
    ),
  )) {
    reload();
  }
}

class LifecycleApplicationsPage extends StatefulWidget {
  final String initialStatus;
  const LifecycleApplicationsPage({super.key, this.initialStatus = ''});
  @override
  State<LifecycleApplicationsPage> createState() =>
      _LifecycleApplicationsPageState();
}

class _LifecycleApplicationsPageState extends State<LifecycleApplicationsPage> {
  @override
  void initState() {
    super.initState();
    status = widget.initialStatus;
  }

  String drive = '', status = '', query = '';
  int page = 1, revision = 0;
  final selected = <String>{};
  void reload() => setState(() {
    revision++;
    selected.clear();
  });
  @override
  Widget build(BuildContext context) => Remote(
    path: '$lifecycleRoot/catalog',
    builder: (catalog, _) => Remote(
      key: ValueKey('$drive:$status:$query:$page:$revision'),
      path:
          '$lifecycleRoot/applications?${Uri(queryParameters: {if (drive.isNotEmpty) 'drive_id': drive, 'status': status, 'q': query, 'page': '$page'}).query}',
      builder: (data, _) => PageContent(
        children: [
          RecruitmentHeading(
            api.can('companies.read')
                ? 'Application operations'
                : 'My applications',
            'Track each recruitment application and its complete status history.',
            icon: Icons.assignment_outlined,
          ),
          RecruitmentSummary(data: data, kind: 'applications'),
          ProfileSectionPanel(
            'Search & filter',
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                if (api.can('companies.read'))
                  SizedBox(
                    width: 300,
                    child: DropdownButtonFormField<String>(
                      initialValue: drive,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Drive'),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('All drives'),
                        ),
                        ...(catalog['drives'] as List).map(
                          (row) => DropdownMenuItem(
                            value: row['id'] as String,
                            child: Text(row['title']),
                          ),
                        ),
                      ],
                      onChanged: (value) => setState(() {
                        drive = value!;
                        page = 1;
                        selected.clear();
                      }),
                    ),
                  ),
                SizedBox(
                  width: 240,
                  child: TextField(
                    decoration: InputDecoration(
                      labelText: api.can('companies.read')
                          ? 'Name, roll number, company or role'
                          : 'Company, role or drive',
                    ),
                    onSubmitted: (value) => setState(() {
                      query = value;
                      page = 1;
                    }),
                  ),
                ),
                SizedBox(
                  width: 240,
                  child: DropdownButtonFormField<String>(
                    initialValue: status,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Application status',
                    ),
                    items:
                        [
                              '',
                              'submitted',
                              'under_review',
                              'shortlisted',
                              'assessment_scheduled',
                              'assessment_completed',
                              'interview_scheduled',
                              'interviewed',
                              'selected',
                              'rejected',
                              'offer_released',
                              'withdrawn',
                            ]
                            .map(
                              (value) => DropdownMenuItem(
                                value: value,
                                child: Text(
                                  value.isEmpty
                                      ? 'All statuses'
                                      : fieldLabel(value),
                                ),
                              ),
                            )
                            .toList(),
                    onChanged: (value) => setState(() {
                      status = value!;
                      page = 1;
                    }),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (selected.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  Text('${selected.length} selected'),
                  for (final target in [
                    'under_review',
                    'shortlisted',
                    'rejected',
                  ])
                    OutlinedButton(
                      onPressed: drive.isEmpty
                          ? null
                          : () => reviewBulk(
                              context,
                              'application_status',
                              drive,
                              {
                                'application_ids': selected.toList(),
                                'status': target,
                              },
                              reload,
                            ),
                      child: Text('Review ${fieldLabel(target)}'),
                    ),
                ],
              ),
            ),
          ProfileSectionPanel(
            'Applications · ${data['total']}',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if ((data['items'] as List).isEmpty)
                  const Empty(
                    'No matching applications',
                    'Choose another filter or explore campus opportunities.',
                  ),
                for (final row in data['items'])
                  RecruitmentRecord(
                    leading: api.can('companies.write')
                        ? Checkbox(
                            semanticLabel:
                                'Select application for ${row['student_name']} at ${row['company_name']}',
                            value: selected.contains(row['id']),
                            onChanged: (value) => setState(() {
                              value == true
                                  ? selected.add(row['id'])
                                  : selected.remove(row['id']);
                            }),
                          )
                        : const Icon(Icons.work_outline),
                    title: Text('${row['company_name']} · ${row['job_title']}'),
                    subtitle: Text(
                      '${row['student_name']} · ${row['roll_number']}\n${listContactText(row)}\nApplied ${localTime(row['applied_at'])}',
                    ),
                    trailing: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Status(row['status']),
                        PopupMenuButton<String>(
                          tooltip: 'Application actions',
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'history',
                              child: Text('Status history'),
                            ),
                            if (api.can('companies.write'))
                              for (final target
                                  in (catalog['application_states'][row['status']]
                                          as List? ??
                                      []))
                                PopupMenuItem(
                                  value: target,
                                  child: Text(fieldLabel(target)),
                                ),
                            if (!api.can('companies.write') &&
                                ![
                                  'withdrawn',
                                  'rejected',
                                  'offer_released',
                                ].contains(row['status']))
                              const PopupMenuItem(
                                value: 'withdraw',
                                child: Text('Withdraw application'),
                              ),
                          ],
                          onSelected: (value) => value == 'history'
                              ? history(row)
                              : update(row, value),
                        ),
                      ],
                    ),
                  ),
                lifecyclePager(
                  page,
                  data['total'],
                  (value) => setState(() => page = value),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
  Future<void> update(dynamic row, String target) async {
    if (await showEditor(
      context,
      target == 'withdraw'
          ? 'Withdraw application'
          : 'Confirm application status',
      [
        FieldSpec(
          'reason',
          'Reason / note',
          type: 'multiline',
          required: target == 'withdraw',
        ),
      ],
      {},
      (values) => api.request(
        '$lifecycleRoot/applications/${row['id']}/${target == 'withdraw' ? 'withdraw' : 'status'}',
        method: 'POST',
        data: {
          'status': target == 'withdraw' ? 'withdrawn' : target,
          'expected_version': row['record_version'],
          'reason': values['reason'] ?? '',
        },
      ),
    )) {
      reload();
    }
  }

  Future<void> history(dynamic row) async {
    final detail = await api.request(
      '$lifecycleRoot/applications/${row['id']}',
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Application history'),
        content: SizedBox(
          width: 550,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final item in detail['history'])
                  ListTile(
                    title: Text(fieldLabel(item['status'])),
                    subtitle: Text(
                      '${localTime(item['created_at'])}${item['reason'] == null ? '' : '\n${item['reason']}'}',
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
}

Widget lifecyclePager(int page, int total, ValueChanged<int> change) => Row(
  children: [
    Text('Page $page'),
    const Spacer(),
    IconButton(
      tooltip: 'Previous page',
      onPressed: page > 1 ? () => change(page - 1) : null,
      icon: const Icon(Icons.chevron_left),
    ),
    IconButton(
      tooltip: 'Next page',
      onPressed: page * 20 < total ? () => change(page + 1) : null,
      icon: const Icon(Icons.chevron_right),
    ),
  ],
);

class PlacementPoliciesPage extends StatefulWidget {
  const PlacementPoliciesPage({super.key});
  @override
  State<PlacementPoliciesPage> createState() => _PlacementPoliciesPageState();
}

class _PlacementPoliciesPageState extends State<PlacementPoliciesPage> {
  int page = 1, revision = 0;
  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey('$page:$revision'),
    path: '$lifecycleRoot/policies?page=$page',
    builder: (data, _) => PageContent(
      children: [
        Heading(
          'Institution placement policies',
          'Versioned application, offer, salary and company restrictions with authorized exceptions.',
          action: api.can('admin.write')
              ? FilledButton.icon(
                  onPressed: addPolicy,
                  icon: const Icon(Icons.add),
                  label: const Text('New policy version'),
                )
              : null,
        ),
        const Panel(
          'How policy versions work',
          child: Text(
            'The newest institutional version applies to new application and acceptance decisions. Exceptions are scoped to a student and optionally a job role, with a reason and expiry. Rules never alter academic eligibility.',
          ),
        ),
        const SizedBox(height: 20),
        Panel(
          'Policy history',
          child: Column(
            children: [
              if ((data['items'] as List).isEmpty)
                const Empty(
                  'No custom placement policy',
                  'Application and offer state checks remain active. Officers may configure institutional restrictions.',
                ),
              for (final row in data['items'])
                ExpansionTile(
                  title: Text('Version ${row['version']} · ${row['name']}'),
                  subtitle: Text(localTime(row['created_at'])),
                  childrenPadding: const EdgeInsets.all(16),
                  children: [
                    Wrap(
                      spacing: 20,
                      runSpacing: 16,
                      children: [
                        for (final entry in (row['rules'] as Map).entries)
                          if (entry.value != null)
                            Info(fieldLabel(entry.key), '${entry.value}'),
                      ],
                    ),
                    if (api.can('admin.write'))
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: OutlinedButton(
                          onPressed: () => exception(row),
                          child: const Text('Approve student exception'),
                        ),
                      ),
                  ],
                ),
              lifecyclePager(
                page,
                data['total'],
                (value) => setState(() => page = value),
              ),
            ],
          ),
        ),
        if (api.can('admin.write'))
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Remote(
              key: ValueKey('exceptions:$revision'),
              path: '$lifecycleRoot/policy-exceptions',
              builder: (data, _) => Panel(
                'Authorized exceptions',
                child: Column(
                  children: [
                    for (final row in data['items'])
                      ListTile(
                        title: Text(row['reason']),
                        subtitle: Text(
                          '${(row['rule_keys'] as List).map((key) => fieldLabel(key)).join(', ')}\nExpires ${localTime(row['expires_at'])}',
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
  Future<void> addPolicy() async {
    final catalog = await api.request('$operationsRoot/catalog');
    if (!mounted) return;
    final numeric = {
      'maximum_active_applications': 'Maximum active applications',
      'maximum_offers': 'Maximum released offers',
      'maximum_accepted_offers': 'Maximum accepted offers',
      'minimum_salary_multiplier': 'Salary upgrade multiplier',
      'dream_threshold': 'Dream-company package threshold',
      'super_dream_threshold': 'Super-dream package threshold',
      'reapplication_cooling_days': 'Company cooling period (days)',
    };
    final flags = {
      'block_applications_after_acceptance':
          'Restrict applications after acceptance',
      'allow_dream_after_offer': 'Allow dream roles after an offer',
      'allow_super_dream_after_offer': 'Allow super-dream roles after an offer',
    };
    if (await showEditor(
      context,
      'Create immutable policy version',
      [
        const FieldSpec('name', 'Policy name', required: true),
        for (final entry in numeric.entries)
          FieldSpec(entry.key, entry.value, type: 'number'),
        for (final entry in flags.entries)
          FieldSpec(
            entry.key,
            entry.value,
            options: const {'true': 'Yes', 'false': 'No'},
          ),
        FieldSpec(
          'restricted_company_ids',
          'Companies requiring officer approval',
          type: 'multiselect',
          options: {
            for (final row in catalog['companies']) row['id']: row['name'],
          },
        ),
      ],
      {
        'reapplication_cooling_days': 0,
        for (final key in flags.keys) key: 'false',
      },
      (values) {
        final rules = <String, dynamic>{};
        for (final key in numeric.keys) {
          final value = values[key];
          if (value != null && '$value'.isNotEmpty) rules[key] = value;
        }
        for (final key in flags.keys) {
          rules[key] = values[key] == 'true';
        }
        rules['restricted_company_ids'] =
            values['restricted_company_ids'] ?? [];
        return api.request(
          '$lifecycleRoot/policies',
          method: 'POST',
          data: {'name': values['name'], 'rules': rules},
        );
      },
    )) {
      setState(() => revision++);
    }
  }

  Future<void> exception(dynamic policy) async {
    String search = '';
    final entered = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Find student for exception'),
        content: TextField(
          decoration: const InputDecoration(
            labelText: 'Name, code or roll number',
          ),
          onChanged: (value) => search = value,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Find student'),
          ),
        ],
      ),
    );
    if (entered != true || !mounted) return;
    final students = await api.request(
      '/v1/students?${Uri(queryParameters: {'q': search, 'size': '100'}).query}',
    );
    final catalog = await api.request('$lifecycleRoot/catalog');
    if (!mounted) return;
    if (await showEditor(
      context,
      'Approve a policy exception',
      [
        FieldSpec(
          'student_id',
          'Student',
          required: true,
          options: {
            for (final row in students['items'])
              row['id']: '${row['full_name']} · ${row['roll_number']}',
          },
        ),
        FieldSpec(
          'rule',
          'Policy rule',
          required: true,
          options: {
            for (final key in (policy['rules'] as Map).keys)
              key: fieldLabel(key),
          },
        ),
        FieldSpec(
          'job_role_id',
          'Limit exception to a job role (optional)',
          options: {
            for (final row in catalog['job_roles'])
              row['id']: '${row['title']} · ${row['drive_title']}',
          },
        ),
        const FieldSpec(
          'reason',
          'Approval reason',
          required: true,
          type: 'multiline',
        ),
        const FieldSpec('expires_at', 'Expiry with timezone', required: true),
      ],
      {
        'expires_at': DateTime.now()
            .add(const Duration(days: 7))
            .toUtc()
            .toIso8601String(),
      },
      (values) => api.request(
        '$lifecycleRoot/policy-exceptions',
        method: 'POST',
        data: {
          'policy_id': policy['id'],
          'student_id': values['student_id'],
          'rule_keys': [values['rule']],
          'reason': values['reason'],
          'expires_at': values['expires_at'],
          if (values['job_role_id'] != null && values['job_role_id'] != '')
            'job_role_id': values['job_role_id'],
        },
      ),
    )) {
      setState(() => revision++);
    }
  }
}

class PlacementTimeline extends StatefulWidget {
  final String studentId;
  const PlacementTimeline({super.key, required this.studentId});
  @override
  State<PlacementTimeline> createState() => _PlacementTimelineState();
}

class _PlacementTimelineState extends State<PlacementTimeline> {
  int page = 1;
  String company = '', status = '', from = '', to = '';
  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey('$company:$status:$from:$to:$page'),
    path:
        '$lifecycleRoot/students/${widget.studentId}/timeline?${Uri(queryParameters: {'page': '$page', if (company.isNotEmpty) 'company_id': company, if (status.isNotEmpty) 'status': status, if (from.isNotEmpty) 'date_from': from, if (to.isNotEmpty) 'date_to': to}).query}',
    builder: (data, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ProfileSectionPanel(
          'Placement journey',
          child: ProfilePlacementMetrics(metrics: data['metrics'] as Map),
        ),
        const SizedBox(height: 20),
        ProfileSectionPanel(
          'Company history & timeline',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: 280,
                    child: DropdownButtonFormField<String>(
                      initialValue: company,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Company'),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('All companies'),
                        ),
                        ...(data['companies'] as List).map(
                          (row) => DropdownMenuItem(
                            value: row['id'] as String,
                            child: Text(row['name']),
                          ),
                        ),
                      ],
                      onChanged: (value) => setState(() {
                        company = value!;
                        page = 1;
                      }),
                    ),
                  ),
                  SizedBox(
                    width: 220,
                    child: TextFormField(
                      initialValue: status,
                      decoration: const InputDecoration(
                        labelText: 'Status filter',
                      ),
                      onFieldSubmitted: (value) => setState(() {
                        status = value;
                        page = 1;
                      }),
                    ),
                  ),
                  OutlinedButton(
                    onPressed: () async {
                      final date = await pickRecruitmentTime(
                        context,
                        DateTime.now().subtract(const Duration(days: 365)),
                      );
                      if (date != null) {
                        setState(() {
                          from = date.toUtc().toIso8601String();
                          page = 1;
                        });
                      }
                    },
                    child: Text(from.isEmpty ? 'From date' : localTime(from)),
                  ),
                  OutlinedButton(
                    onPressed: () async {
                      final date = await pickRecruitmentTime(
                        context,
                        DateTime.now(),
                      );
                      if (date != null) {
                        setState(() {
                          to = date.toUtc().toIso8601String();
                          page = 1;
                        });
                      }
                    },
                    child: Text(to.isEmpty ? 'To date' : localTime(to)),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      company = '';
                      status = '';
                      from = '';
                      to = '';
                      page = 1;
                    }),
                    child: const Text('Clear filters'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if ((data['items'] as List).isEmpty)
                const Empty(
                  'No placement events yet',
                  'Applications, tests, interviews, offers and joining will appear here.',
                ),
              for (final row in data['items']) ProfileJourneyEvent(row: row),
              lifecyclePager(
                page,
                data['total'],
                (value) => setState(() => page = value),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class OperationalReportsPage extends StatefulWidget {
  final String initialReport;
  const OperationalReportsPage({super.key, this.initialReport = 'company'});
  @override
  State<OperationalReportsPage> createState() => _OperationalReportsPageState();
}

class _OperationalReportsPageState extends State<OperationalReportsPage> {
  late String report;
  String company = '',
      department = '',
      batch = '',
      year = '',
      from = '',
      to = '';
  int page = 1;
  int presentation = 0;
  int generation = 0;
  int reportTrendMonths = 6;
  GlobalKey<_PlacementDataGridState<Map<String, dynamic>>> reportGridKey =
      GlobalKey();
  Map<String, dynamic>? reportLoadedLayout;
  void updateReport(VoidCallback change) {
    final before = '$report:$parameters:$generation';
    setState(() {
      change();
      if (before != '$report:$parameters:$generation') {
        reportGridKey = GlobalKey();
      }
    });
  }

  final reports = {
    'company': 'Company-wise recruitment',
    'department': 'Department-wise placement',
    'batch': 'Batch-wise placement',
    'eligible_applied': 'Eligible students',
    'conversion': 'Application conversion',
    'attendance': 'Interview attendance',
    'round_results': 'Round-wise results',
    'selection': 'Selected versus rejected',
    'offers_issued': 'Offers issued',
    'offers_accepted': 'Offers accepted',
    'placed': 'Students placed',
    'not_placed': 'Students not placed',
    'packages': 'Package distribution',
  };
  @override
  void initState() {
    super.initState();
    report = widget.initialReport;
  }

  String get parameters => Uri(
    queryParameters: {
      'academic_year': year,
      if (company.isNotEmpty) 'company_id': company,
      if (department.isNotEmpty) 'department_id': department,
      if (batch.isNotEmpty) 'batch_id': batch,
      if (from.isNotEmpty) 'date_from': from,
      if (to.isNotEmpty) 'date_to': to,
      'page': '$page',
    },
  ).query;
  @override
  Widget build(BuildContext context) => Remote(
    path: '/catalog',
    builder: (catalog, _) => Remote(
      path: '$operationsRoot/catalog',
      builder: (operations, _) => Remote(
        key: ValueKey('$report:$parameters:$generation'),
        path: '$lifecycleRoot/reports/$report?$parameters',
        builder: (data, _) => Remote(
          path: '$lifecycleRoot/report-insights?$parameters',
          builder: (insights, _) =>
              reportReference(context, catalog, operations, data, insights),
        ),
      ),
    ),
  );
  Future<void> download(String format) async {
    try {
      final bytes = await api.request(
        '$lifecycleRoot/reports/$report?$parameters&format=$format',
        responseType: ResponseType.bytes,
      );
      await saveDownload(List<int>.from(bytes), 'placement-$report.$format');
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }
}

class RecruitmentMetrics extends StatelessWidget {
  const RecruitmentMetrics({super.key});
  @override
  Widget build(BuildContext context) => Remote(
    path: '$lifecycleRoot/dashboard',
    builder: (data, _) {
      final metrics = Map<String, dynamic>.from(data['metrics'] ?? {});
      const links = {
        'registered_companies': '/companies',
        'eligible_students': '/criteria',
        'total_students': '/students',
        'active_drives': '/drives',
        'upcoming_interviews': '/interviews',
        'offers_released': '/offers',
        'offers_accepted': '/offers?status=accepted',
        'students_placed': '/reports?report=placed',
        'students_not_placed': '/reports?report=not_placed',
      };
      final keys = [
        for (final k in [
          'total_students',
          'active_drives',
          'students_placed',
          'offers_released',
        ])
          if (metrics.containsKey(k)) k,
        ...metrics.keys.where(
          (k) => ![
            'total_students',
            'active_drives',
            'students_placed',
            'offers_released',
          ].contains(k),
        ),
      ];
      final mobile = UiLayout.mobile(context);
      Widget card(String key) => CompactKpiCard(
        label: fieldLabel(key),
        value: '${metrics[key]}',
        onTap: () => context.go(links[key] ?? '/applications'),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ResponsiveKpiGrid(
            children: [
              for (final key in keys.take(mobile ? 4 : keys.length)) card(key),
            ],
          ),
          if (mobile && keys.length > 4)
            ExpansionTile(
              title: const Text('More recruitment metrics'),
              childrenPadding: const EdgeInsets.only(bottom: 12),
              children: [
                ResponsiveKpiGrid(
                  children: [for (final key in keys.skip(4)) card(key)],
                ),
              ],
            ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final entry in {
                '/students': 'Find student',
                '/criteria': 'Eligibility',
                '/drives/new': 'Create drive',
                '/applications': 'Applications',
              }.entries)
                if (canOpenWorkspace(entry.key))
                  OutlinedButton(
                    onPressed: () => context.go(entry.key),
                    child: Text(entry.value),
                  ),
            ],
          ),
          ExpansionTile(
            title: const Text('Operations & recruitment details'),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry in {
                    '/companies': 'Company / HR',
                    '/shortlists': 'Shortlists',
                    '/rounds': 'Rounds',
                    '/interviews': 'Interviews',
                    '/attendance': 'Attendance',
                    '/offers': 'Offers',
                    '/reports': 'Reports',
                  }.entries)
                    if (canOpenWorkspace(entry.key))
                      TextButton(
                        onPressed: () => context.go(entry.key),
                        child: Text(entry.value),
                      ),
                ],
              ),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  for (final row in data['packages'] ?? []) ...[
                    Info(
                      'Average · ${row['currency']}',
                      money(row['average_package']),
                    ),
                    Info(
                      'Highest · ${row['currency']}',
                      money(row['highest_package']),
                    ),
                  ],
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final entry
                      in (data['pending_actions'] as Map? ?? {}).entries)
                    Chip(
                      label: Text('${fieldLabel(entry.key)}: ${entry.value}'),
                    ),
                ],
              ),
              for (final row in data['recent_activity'] ?? [])
                ListTile(
                  title: Text(fieldLabel(row['action'])),
                  subtitle: Text(localTime(row['created_at'])),
                ),
            ],
          ),
        ],
      );
    },
  );
}

class OfferWorkspace extends StatefulWidget {
  final String initialStatus;
  const OfferWorkspace({super.key, this.initialStatus = ''});
  @override
  State<OfferWorkspace> createState() => _OfferWorkspaceState();
}

class _OfferWorkspaceState extends State<OfferWorkspace>
    with StudentLiveRefresh<OfferWorkspace> {
  final deciding = <String>{};
  @override
  void refreshStudentData() {
    if (mounted && deciding.isEmpty) reload();
  }

  bool expired(dynamic row) =>
      row['effective_status'] == 'expired' ||
      (DateTime.tryParse('${row['acceptance_deadline']}')
              ?.isBefore(DateTime.now()) ??
          false);
  @override
  void initState() {
    super.initState();
    status = widget.initialStatus;
    if (!api.can('companies.read')) startStudentRefresh();
  }

  String drive = '', status = '', query = '';
  int page = 1, revision = 0;
  void reload() => setState(() => revision++);
  @override
  Widget build(BuildContext context) => Remote(
    path: '$lifecycleRoot/catalog',
    builder: (catalog, _) => Remote(
      key: ValueKey('$drive:$status:$query:$page:$revision'),
      path:
          '$lifecycleRoot/offers?${Uri(queryParameters: {if (drive.isNotEmpty) 'drive_id': drive, 'status': status, 'q': query, 'page': '$page'}).query}',
      builder: (data, _) {
        scheduleStudentBoundary(
          (data['items'] as List? ?? [])
              .where((row) => ['released', 'viewed'].contains(row['status']))
              .map((row) => row['acceptance_deadline']),
        );
        return PageContent(
          children: [
            RecruitmentHeading(
              data['staff'] == true ? 'Offers & joining' : 'My offers',
              'Secure offer letters, decisions, deadlines and joining confirmations.',
              icon: Icons.handshake_outlined,
              action: data['staff'] == true
                  ? FilledButton.icon(
                      onPressed: drive.isEmpty ? null : () => prepare(),
                      icon: const Icon(Icons.add),
                      label: const Text('Prepare offers'),
                    )
                  : null,
            ),
            RecruitmentSummary(data: data, kind: 'offers'),
            ProfileSectionPanel(
              'Offer filters',
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  if (data['staff'] == true)
                    SizedBox(
                      width: 300,
                      child: DropdownButtonFormField<String>(
                        initialValue: drive,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Recruitment drive',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text('All drives'),
                          ),
                          ...(catalog['drives'] as List).map(
                            (row) => DropdownMenuItem(
                              value: row['id'] as String,
                              child: Text(row['title']),
                            ),
                          ),
                        ],
                        onChanged: (value) => setState(() {
                          drive = value!;
                          page = 1;
                        }),
                      ),
                    ),
                  SizedBox(
                    width: 200,
                    child: DropdownButtonFormField<String>(
                      initialValue: status,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Offer status',
                      ),
                      items:
                          [
                                '',
                                'draft',
                                'approved',
                                'released',
                                'viewed',
                                'accepted',
                                'declined',
                                'expired',
                                'withdrawn',
                                'joined',
                              ]
                              .map(
                                (value) => DropdownMenuItem(
                                  value: value,
                                  child: Text(
                                    value.isEmpty
                                        ? 'All statuses'
                                        : fieldLabel(value),
                                  ),
                                ),
                              )
                              .toList(),
                      onChanged: (value) => setState(() {
                        status = value!;
                        page = 1;
                      }),
                    ),
                  ),
                  if (data['staff'] == true)
                    SizedBox(
                      width: 240,
                      child: TextField(
                        decoration: const InputDecoration(
                          labelText: 'Name or roll number',
                        ),
                        onSubmitted: (value) => setState(() {
                          query = value;
                          page = 1;
                        }),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            ProfileSectionPanel(
              'Offers · ${data['total']}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if ((data['items'] as List).isEmpty)
                    const Empty(
                      'No matching offers',
                      'Official offers appear after authorized preparation and release.',
                    ),
                  for (final row in data['items'])
                    RecruitmentRecord(
                      leading: const Icon(
                        Icons.description_outlined,
                        color: profileBlue,
                      ),
                      title: Text(
                        '${row['company_name']} · ${row['job_title']}',
                      ),
                      subtitle: Text(
                        '${row['student_name']} · ${row['currency']} ${money(row['annual_ctc'])} / year',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Status(
                            ['released', 'viewed'].contains(row['status']) &&
                                    expired(row)
                                ? 'expired'
                                : row['effective_status'] ??
                                      row['status'] ??
                                      'draft',
                          ),
                          const SizedBox(width: 6),
                          const Icon(Icons.unfold_more, size: 18),
                        ],
                      ),
                      children: [
                        Wrap(
                          spacing: 20,
                          runSpacing: 16,
                          children: [
                            Info(
                              'Fixed compensation',
                              money(row['fixed_compensation']),
                            ),
                            Info(
                              'Variable compensation',
                              money(row['variable_compensation']),
                            ),
                            Info('Joining bonus', money(row['joining_bonus'])),
                            Info(
                              'Location',
                              row['offered_location'] ?? 'Not recorded',
                            ),
                            Info(
                              'Acceptance deadline',
                              localTime(row['acceptance_deadline']),
                            ),
                            Info(
                              'Joining date',
                              '${row['joining_date'] ?? 'Not recorded'}',
                            ),
                            if (row['benefits'] != null)
                              Info('Benefits', row['benefits']),
                            if (row['service_agreement'] != null)
                              Info(
                                'Service agreement',
                                row['service_agreement'],
                              ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            OutlinedButton(
                              onPressed: () => detail(row),
                              child: const Text('Timeline & letters'),
                            ),
                            if (data['officer'] == true) ...[
                              if (row['status'] == 'draft')
                                OutlinedButton(
                                  onPressed: () => uploadLetter(row),
                                  child: const Text('Upload official letter'),
                                ),
                              if (row['status'] == 'draft')
                                FilledButton.tonal(
                                  onPressed: () => transition(row, 'approved'),
                                  child: const Text('Approve'),
                                ),
                              if (row['status'] == 'approved')
                                OutlinedButton(
                                  onPressed: () => transition(row, 'draft'),
                                  child: const Text('Return to draft'),
                                ),
                              if (row['status'] == 'approved')
                                FilledButton(
                                  onPressed: () => transition(row, 'released'),
                                  child: const Text('Release offer'),
                                ),
                              if ([
                                'draft',
                                'approved',
                                'released',
                                'viewed',
                                'accepted',
                              ].contains(row['status']))
                                TextButton(
                                  onPressed: () => transition(row, 'withdrawn'),
                                  child: const Text('Withdraw offer'),
                                ),
                              if (row['status'] == 'accepted')
                                FilledButton.tonal(
                                  onPressed: () => joining(row),
                                  child: const Text('Confirm joining'),
                                ),
                            ],
                            if (data['staff'] != true &&
                                [
                                  'released',
                                  'viewed',
                                ].contains(row['status']) &&
                                !expired(row)) ...[
                              FilledButton(
                                onPressed:
                                    deciding.contains('${row['id']}') ||
                                        (row['acceptance_blockers'] as List? ??
                                                [])
                                            .isNotEmpty
                                    ? null
                                    : () => decide(row, 'accepted'),
                                child: Text(
                                  deciding.contains('${row['id']}')
                                      ? 'Submitting…'
                                      : 'Accept offer',
                                ),
                              ),
                              OutlinedButton(
                                onPressed: deciding.contains('${row['id']}')
                                    ? null
                                    : () => decide(row, 'declined'),
                                child: const Text('Decline offer'),
                              ),
                            ],
                          ],
                        ),
                        if (data['staff'] != true &&
                            ['released', 'viewed'].contains(row['status'])) ...[
                          if (expired(row))
                            const Text(
                              'The acceptance deadline has passed. Contact the placement office for help.',
                            ),
                          if (!expired(row))
                            for (final blocker
                                in row['acceptance_blockers'] ?? [])
                              Text(
                                '${blocker['message']}. Contact the placement office to request a policy exception. Declining remains available.',
                              ),
                        ],
                      ],
                    ),
                  lifecyclePager(
                    page,
                    data['total'],
                    (value) => setState(() => page = value),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
  Future<void> prepare() async {
    final ids = await selectApplications(context, drive, status: 'selected');
    if (ids == null || !mounted) return;
    await showEditor(
      context,
      'Prepare ${ids.length} offer drafts',
      const [
        FieldSpec('offered_location', 'Offered location', required: true),
        FieldSpec(
          'fixed_compensation',
          'Annual fixed compensation',
          required: true,
          type: 'number',
        ),
        FieldSpec(
          'variable_compensation',
          'Annual variable compensation',
          required: true,
          type: 'number',
        ),
        FieldSpec(
          'joining_bonus',
          'Joining bonus (separate)',
          required: true,
          type: 'number',
        ),
        FieldSpec('currency', 'Currency', required: true),
        FieldSpec('benefits', 'Other benefits', type: 'multiline'),
        FieldSpec(
          'service_agreement',
          'Bond / service agreement',
          type: 'multiline',
        ),
        FieldSpec('joining_date', 'Joining date (YYYY-MM-DD)', required: true),
        FieldSpec(
          'acceptance_deadline',
          'Acceptance deadline with timezone',
          required: true,
        ),
        FieldSpec(
          'authorized_notes',
          'Internal authorized notes',
          type: 'multiline',
        ),
      ],
      {
        'currency': 'INR',
        'variable_compensation': '0',
        'joining_bonus': '0',
        'joining_date': DateTime.now()
            .add(const Duration(days: 60))
            .toIso8601String()
            .split('T')
            .first,
        'acceptance_deadline': DateTime.now()
            .add(const Duration(days: 10))
            .toUtc()
            .toIso8601String(),
      },
      (values) async {
        final fixed = double.tryParse('${values['fixed_compensation']}'),
            variable = double.tryParse('${values['variable_compensation']}');
        if (fixed == null || variable == null) {
          throw Exception('Enter valid compensation amounts');
        }
        await reviewBulk(context, 'offers', drive, {
          'rows': [
            for (final id in ids)
              {
                ...values,
                'application_id': id,
                'annual_ctc': (fixed + variable).toStringAsFixed(2),
                'offered_at': DateTime.now().toIso8601String().split('T').first,
              },
          ],
        }, reload);
        return {};
      },
    );
  }

  Future<void> transition(dynamic row, String state) async {
    if (await showEditor(
      context,
      'Confirm ${fieldLabel(state)}',
      const [
        FieldSpec(
          'reason',
          'Reason / authorized note',
          required: true,
          type: 'multiline',
        ),
      ],
      {},
      (values) => api.request(
        '$lifecycleRoot/offers/${row['id']}/status',
        method: 'POST',
        data: {
          'status': state,
          'expected_version': row['record_version'],
          'reason': values['reason'],
        },
      ),
    )) {
      reload();
    }
  }

  Future<void> decide(dynamic row, String state) async {
    final id = '${row['id']}';
    if (deciding.contains(id)) return;
    setState(() => deciding.add(id));
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('${fieldLabel(state)} offer?'),
          content: Text(
            '${row['company_name']} · ${row['job_title']}\n${row['currency']} ${row['annual_ctc']} per year\nReview the official letter and terms before confirming.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Confirm decision'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      try {
        await api.request(
          '$lifecycleRoot/offers/${row['id']}/decision',
          method: 'POST',
          data: {'status': state, 'expected_version': row['record_version']},
        );
        reload();
      } catch (e) {
        if (mounted) toast(context, errorText(e));
      }
    } finally {
      if (mounted) setState(() => deciding.remove(id));
    }
  }

  Future<void> uploadLetter(dynamic row) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (file == null) return;
    try {
      await api.request(
        '$lifecycleRoot/offers/${row['id']}/letter',
        method: 'POST',
        data: FormData.fromMap({
          'expected_version': row['record_version'],
          'file': MultipartFile.fromBytes(
            await file.readAsBytes(),
            filename: file.name,
            contentType: DioMediaType.parse('application/pdf'),
          ),
        }),
      );
      reload();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> joining(dynamic row) async {
    if (await showEditor(
      context,
      'Record joining confirmation',
      const [
        FieldSpec(
          'status',
          'Joining outcome',
          required: true,
          options: {
            'joined': 'Joined',
            'deferred': 'Deferred',
            'not_joined': 'Not joined',
          },
        ),
        FieldSpec(
          'joining_date',
          'Actual joining / review date (YYYY-MM-DD)',
          required: true,
        ),
      ],
      {'status': 'joined', 'joining_date': row['joining_date']},
      (values) => api.request(
        '$lifecycleRoot/offers/${row['id']}/joining',
        method: 'POST',
        data: {...values, 'expected_version': row['record_version']},
      ),
    )) {
      reload();
    }
  }

  Future<void> detail(dynamic row) async {
    try {
      dynamic value = row;
      if (!api.can('companies.read')) {
        value = await api.request(
          '$lifecycleRoot/offers/${row['id']}/view',
          method: 'POST',
        );
      }
      final detail = await api.request('$lifecycleRoot/offers/${row['id']}');
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Offer timeline & letters'),
          content: SizedBox(
            width: 600,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final event in detail['history'])
                    ListTile(
                      title: Text(fieldLabel(event['status'])),
                      subtitle: Text(localTime(event['created_at'])),
                    ),
                  for (final letter in detail['letters'])
                    ListTile(
                      leading: detail['can_download_letter'] == true
                          ? IconButton(
                              tooltip: 'Preview private offer letter',
                              icon: const Icon(Icons.visibility_outlined),
                              onPressed: () => previewPrivateDocument(
                                c,
                                '$lifecycleRoot/offers/${row['id']}/letter?version=${letter['version']}',
                              ),
                            )
                          : null,
                      title: Text(
                        'Letter version ${letter['version']} · ${letter['filename']}',
                      ),
                      trailing: detail['can_download_letter'] == true
                          ? IconButton(
                              tooltip: 'Download private offer letter',
                              icon: const Icon(Icons.download),
                              onPressed: () async {
                                try {
                                  final bytes = await api.request(
                                    '$lifecycleRoot/offers/${row['id']}/letter?version=${letter['version']}',
                                    responseType: ResponseType.bytes,
                                  );
                                  await saveDownload(
                                    List<int>.from(bytes),
                                    letter['filename'],
                                  );
                                } catch (e) {
                                  if (c.mounted) toast(c, errorText(e));
                                }
                              },
                            )
                          : null,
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
      if (value['record_version'] != row['record_version']) reload();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }
}

String localTime(dynamic value) {
  final date = DateTime.tryParse('$value')?.toLocal();
  if (date == null) return 'Not recorded';
  return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
}

Future<void> reviewBulk(
  BuildContext context,
  String kind,
  String driveId,
  Map<String, dynamic> payload,
  VoidCallback reload,
) async {
  try {
    final preview = await api.request(
      '$lifecycleRoot/bulk/preview',
      method: 'POST',
      data: {
        'kind': kind,
        'drive_id': driveId,
        'payload': payload,
        'idempotency_key':
            '${DateTime.now().microsecondsSinceEpoch}-${kind.hashCode}',
      },
    );
    if (!context.mounted) return;
    await confirmBulkPreview(context, preview, reload);
  } catch (e) {
    if (context.mounted) toast(context, errorText(e));
  }
}

Future<void> confirmBulkPreview(
  BuildContext context,
  dynamic preview,
  VoidCallback reload,
) async {
  final accepted = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(
        'Confirm ${fieldLabel(preview['kind'])} · ${(preview['preview'] as List).length} records',
      ),
      content: SizedBox(
        width: 650,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Review the affected candidates. Confirmation applies the changes together and checks that records have not changed.',
              ),
              const SizedBox(height: 12),
              for (final row in preview['preview'])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${row['student_name'] ?? row['student_id']} · ${row['roll_number'] ?? ''}',
                  ),
                  subtitle: Text(
                    [
                      if (row['before'] is String)
                        '${row['before']} → ${row['after']}',
                      if (row['scheduled_at'] != null)
                        'Schedule: ${localTime(row['scheduled_at'])}',
                      if (row['starts_at'] != null)
                        'Reschedule: ${localTime(row['starts_at'])}',
                      if (row['attendance'] != null)
                        'Attendance: ${row['attendance']}',
                      if (row['score'] != null)
                        'Score: ${row['score']} · ${row['recommendation']}',
                      if (row['annual_ctc'] != null)
                        'Offer draft: ${row['annual_ctc']}',
                    ].join('\n'),
                  ),
                ),
              Text(
                'Preview expires ${localTime(preview['expires_at'])}',
                style: const TextStyle(color: muted, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: const Text('Confirm changes'),
        ),
      ],
    ),
  );
  if (accepted != true || !context.mounted) return;
  try {
    final result = await api.request(
      '$lifecycleRoot/bulk/${preview['id']}/confirm',
      method: 'POST',
    );
    reload();
    if (context.mounted) {
      toast(
        context,
        '${result['result']['successes']} updated · ${result['result']['failures']} failed',
      );
    }
  } catch (e) {
    if (context.mounted) toast(context, errorText(e));
  }
}

Future<List<String>?> selectApplications(
  BuildContext context,
  String driveId, {
  String? roleId,
  String status = 'shortlisted',
}) async {
  return showDialog<List<String>>(
    context: context,
    builder: (_) =>
        _CandidatePicker(driveId: driveId, roleId: roleId, status: status),
  );
}

class _CandidatePicker extends StatefulWidget {
  final String driveId, status;
  final String? roleId;
  const _CandidatePicker({
    required this.driveId,
    required this.status,
    this.roleId,
  });
  @override
  State<_CandidatePicker> createState() => _CandidatePickerState();
}

class _CandidatePickerState extends State<_CandidatePicker> {
  int page = 1;
  String q = '';
  final selected = <String>{};
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Select ${fieldLabel(widget.status)} candidates'),
    content: SizedBox(
      width: 650,
      height: 500,
      child: Column(
        children: [
          TextField(
            decoration: const InputDecoration(labelText: 'Name or roll number'),
            onSubmitted: (value) => setState(() {
              q = value;
              page = 1;
            }),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: Remote(
              key: ValueKey('$page:$q'),
              path:
                  '$lifecycleRoot/applications?${Uri(queryParameters: {'drive_id': widget.driveId, 'status': widget.status, if (widget.roleId != null) 'job_role_id': widget.roleId!, 'q': q, 'page': '$page', 'size': '50'}).query}',
              builder: (data, _) => Column(
                children: [
                  Expanded(
                    child: ListView(
                      children: [
                        for (final row in data['items'])
                          CheckboxListTile(
                            value: selected.contains(row['id']),
                            onChanged: (value) => setState(() {
                              value == true
                                  ? selected.add(row['id'])
                                  : selected.remove(row['id']);
                            }),
                            title: Text(row['student_name']),
                            subtitle: Text(
                              '${row['roll_number']} · ${row['job_title']}\n${listContactText(row)}',
                            ),
                          ),
                      ],
                    ),
                  ),
                  Row(
                    children: [
                      Text('${selected.length} selected'),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Previous page',
                        onPressed: page > 1
                            ? () => setState(() => page--)
                            : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text('Page $page'),
                      IconButton(
                        tooltip: 'Next page',
                        onPressed: page * 50 < data['total']
                            ? () => setState(() => page++)
                            : null,
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: selected.isEmpty
            ? null
            : () => Navigator.pop(context, selected.toList()),
        child: Text('Use ${selected.length} candidates'),
      ),
    ],
  );
}

class InterviewWorkspace extends StatefulWidget {
  final String mode;
  final String? initialDrive;
  final String? initialRound;
  const InterviewWorkspace({
    super.key,
    this.mode = 'interviews',
    this.initialDrive,
    this.initialRound,
  });
  @override
  State<InterviewWorkspace> createState() => _InterviewWorkspaceState();
}

class _InterviewWorkspaceState extends State<InterviewWorkspace> {
  String drive = '', roundId = '', query = '', attendanceFilter = '';
  int page = 1, revision = 0;
  final selected = <String, dynamic>{};
  @override
  void initState() {
    super.initState();
    drive = widget.initialDrive ?? '';
    roundId = widget.initialRound ?? '';
  }

  void reload() => setState(() {
    revision++;
    selected.clear();
  });
  bool get staff => api.can('companies.read');
  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey('catalog-$revision'),
    path: '$lifecycleRoot/catalog',
    builder: (catalog, _) => Remote(
      key: ValueKey(
        '${widget.mode}:$drive:$roundId:$page:$query:$attendanceFilter:$revision',
      ),
      path:
          '$lifecycleRoot/${widget.mode == 'rounds' ? 'rounds' : 'interviews'}?${Uri(queryParameters: {if (drive.isNotEmpty) 'drive_id': drive, if (roundId.isNotEmpty) 'round_id': roundId, 'q': query, 'attendance': attendanceFilter, 'page': '$page'}).query}',
      builder: (data, _) => PageContent(
        children: [
          RecruitmentHeading(
            widget.mode == 'rounds'
                ? 'Recruitment rounds'
                : widget.mode == 'attendance'
                ? 'Interview attendance'
                : staff
                ? 'Interview operations'
                : 'My interview schedule',
            staff
                ? 'Configure rounds, coordinate schedules and retain candidate history.'
                : 'Your tests, interview appointments and released results.',
            icon: Icons.event_available_outlined,
            action: widget.mode == 'rounds' && staff
                ? FilledButton.icon(
                    onPressed: drive.isEmpty ? null : () => addRound(),
                    icon: const Icon(Icons.add),
                    label: const Text('Add round'),
                  )
                : null,
          ),
          if (widget.mode != 'rounds')
            RecruitmentSummary(data: data, kind: 'interviews'),
          if (staff)
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final entry in {
                  '/rounds': 'Rounds',
                  '/interviews': 'Schedules & results',
                  '/attendance': 'Attendance',
                  '/calendar': 'Calendar',
                }.entries)
                  OutlinedButton(
                    onPressed: () => context.go(entry.key),
                    child: Text(entry.value),
                  ),
              ],
            ),
          const SizedBox(height: 16),
          ProfileSectionPanel(
            'Find recruitment records',
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                if (staff && widget.mode != 'rounds')
                  SizedBox(
                    width: 260,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('round:$drive'),
                      initialValue: roundId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Recruitment round',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('All rounds'),
                        ),
                        ...(catalog['rounds'] as List)
                            .where(
                              (row) =>
                                  drive.isEmpty || row['drive_id'] == drive,
                            )
                            .map(
                              (row) => DropdownMenuItem(
                                value: row['id'] as String,
                                child: Text(
                                  '${row['sequence']}. ${row['name']}',
                                ),
                              ),
                            ),
                      ],
                      onChanged: (value) => setState(() {
                        roundId = value!;
                        page = 1;
                        selected.clear();
                      }),
                    ),
                  ),
                if (staff)
                  SizedBox(
                    width: 300,
                    child: DropdownButtonFormField<String>(
                      initialValue: drive,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Recruitment drive',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('All drives'),
                        ),
                        ...(catalog['drives'] as List).map(
                          (row) => DropdownMenuItem(
                            value: row['id'] as String,
                            child: Text(row['title']),
                          ),
                        ),
                      ],
                      onChanged: (value) => setState(() {
                        drive = value!;
                        roundId = '';
                        page = 1;
                        selected.clear();
                      }),
                    ),
                  ),
                if (widget.mode != 'rounds')
                  SizedBox(
                    width: 260,
                    child: TextField(
                      decoration: const InputDecoration(
                        labelText: 'Student name or roll number',
                        prefixIcon: Icon(Icons.search),
                      ),
                      onSubmitted: (value) => setState(() {
                        query = value;
                        page = 1;
                      }),
                    ),
                  ),
                if (widget.mode == 'attendance')
                  SizedBox(
                    width: 200,
                    child: DropdownButtonFormField<String>(
                      initialValue: attendanceFilter,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Attendance',
                      ),
                      items:
                          [
                                '',
                                'present',
                                'late',
                                'absent',
                                'excused',
                                'rescheduled',
                                'not_marked',
                              ]
                              .map(
                                (value) => DropdownMenuItem(
                                  value: value,
                                  child: Text(
                                    value.isEmpty
                                        ? 'All statuses'
                                        : fieldLabel(value),
                                  ),
                                ),
                              )
                              .toList(),
                      onChanged: (value) => setState(() {
                        attendanceFilter = value!;
                        page = 1;
                      }),
                    ),
                  ),
                if (widget.mode == 'attendance' && selected.isNotEmpty) ...[
                  for (final status in ['present', 'absent', 'late', 'excused'])
                    FilledButton.tonal(
                      onPressed: drive.isEmpty
                          ? null
                          : () => reviewBulk(context, 'attendance', drive, {
                              'rows': [
                                for (final row in selected.values)
                                  {
                                    'interview_id': row['id'],
                                    'status': status,
                                    'expected_version':
                                        row['attendance_version'],
                                    'reason': 'Staff bulk attendance',
                                  },
                              ],
                            }, reload),
                      child: Text(
                        'Mark ${fieldLabel(status)} (${selected.length})',
                      ),
                    ),
                ],
              ],
            ),
          ),
          if (widget.mode == 'attendance')
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  for (final entry
                      in (data['attendance_totals'] as Map? ?? {}).entries)
                    Chip(
                      label: Text('${fieldLabel(entry.key)}: ${entry.value}'),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 16),
          ProfileSectionPanel(
            '${widget.mode == 'rounds' ? 'Configured rounds' : 'Appointments'} · ${data['total']}',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if ((data['items'] as List).isEmpty)
                  Empty(
                    'No matching records',
                    staff
                        ? 'Choose a drive and configure rounds, then schedule shortlisted candidates.'
                        : 'Your placement office will publish your interview appointments here.',
                  ),
                for (final row in data['items'])
                  widget.mode == 'rounds' ? roundCard(row) : interviewCard(row),
                Row(
                  children: [
                    Text('Page $page'),
                    const Spacer(),
                    IconButton(
                      tooltip: 'Previous page',
                      onPressed: page > 1 ? () => setState(() => page--) : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    IconButton(
                      tooltip: 'Next page',
                      onPressed: page * 20 < data['total']
                          ? () => setState(() => page++)
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (staff && widget.mode != 'rounds')
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: ImportTemplateButtons(
                path: '$lifecycleRoot/results/template',
                filename: 'round-results-template',
                query: {'round_id': roundId},
                enabled: roundId.isNotEmpty,
              ),
            ),
          if (staff && widget.mode != 'rounds')
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: OutlinedButton.icon(
                onPressed: drive.isEmpty ? null : importResults,
                icon: const Icon(Icons.upload_file),
                label: const Text('Import round results · CSV / XLSX'),
              ),
            ),
          if (!staff)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Text(
                'Get your attendance code from the interviewer or placement coordinator. Each code expires after five minutes and can be used once. Check-in is allowed from 30 minutes before your interview until 30 minutes after it ends. Open the interview details to see your local check-in window.',
              ),
            ),
          if (!staff)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: OutlinedButton.icon(
                onPressed: selfCheckin,
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Check in with signed attendance code'),
              ),
            ),
        ],
      ),
    ),
  );
  Widget roundCard(dynamic row) => RecruitmentRecord(
    leading: const Icon(Icons.layers_outlined, color: profileBlue),
    title: Text('${row['sequence']}. ${row['name']}'),
    subtitle: Text(
      '${row['job_title']} · ${fieldLabel(row['assessment_type'] ?? 'round')}',
    ),
    children: [
      Wrap(
        spacing: 20,
        runSpacing: 16,
        children: [
          Info('Duration', '${row['duration_minutes']} minutes'),
          Info(
            'Passing / maximum',
            '${row['passing_score']} / ${row['maximum_score']}',
          ),
          for (final competency in row['rubric'] ?? [])
            Info(competency['name'], 'Maximum ${competency['maximum']}'),
        ],
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          FilledButton.icon(
            onPressed: () => scheduleRound(row),
            icon: const Icon(Icons.event_available),
            label: const Text('Schedule candidates'),
          ),
          OutlinedButton(
            onPressed: () => setState(() {
              roundId = row['id'];
              context.go('/interviews?drive=$drive&round=$roundId');
            }),
            child: const Text('View appointments'),
          ),
        ],
      ),
    ],
  );
  Widget interviewCard(dynamic row) => RecruitmentRecord(
    leading: widget.mode == 'attendance' && staff
        ? Checkbox(
            semanticLabel:
                'Select attendance for ${row['student_name']} · ${row['round_name']}',
            value: selected.containsKey(row['id']),
            onChanged: (value) => setState(() {
              value == true
                  ? selected[row['id']] = row
                  : selected.remove(row['id']);
            }),
          )
        : const Icon(Icons.event_available_outlined),
    title: Text(
      '${staff ? row['student_name'] : row['company_name']} · ${row['round_name']}',
    ),
    subtitle: Text(
      '${localTime(row['scheduled_at'])} · ${row['venue'] ?? 'Online'}\n${listContactText(row)}\n${fieldLabel(row['attendance'])} · ${fieldLabel(row['result'] ?? row['status'] ?? 'scheduled')}',
    ),
    children: [
      Wrap(
        spacing: 20,
        runSpacing: 16,
        children: [
          Info('Company', row['company_name']),
          Info('Ends', localTime(row['ends_at'])),
          Info('Interviewer', row['interviewer_name'] ?? 'To be assigned'),
          if (row['meeting_url'] != null)
            OutlinedButton.icon(
              onPressed:
                  Uri.tryParse('${row['meeting_url']}')?.scheme == 'https'
                  ? () => discoveryOpenUrl(context, row['meeting_url'])
                  : null,
              icon: const Icon(Icons.video_call_outlined),
              label: const Text('Join interview'),
            ),
          if (row['meeting_url'] != null &&
              Uri.tryParse('${row['meeting_url']}')?.scheme != 'https')
            const Text(
              'Meeting link is unavailable or invalid. Contact the placement office.',
            ),
          if (!staff && row['status'] == 'scheduled')
            Info(
              'Check-in window (local time)',
              '${localTime(DateTime.tryParse("${row['scheduled_at']}")?.subtract(const Duration(minutes: 30)))} – ${localTime(DateTime.tryParse("${row['ends_at']}")?.add(const Duration(minutes: 30)))}',
            ),
        ],
      ),
      const SizedBox(height: 14),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          OutlinedButton(
            onPressed: () => showHistory(row),
            child: const Text('Results & history'),
          ),
          if (staff) ...[
            OutlinedButton(
              onPressed: () => mark(row),
              child: const Text('Attendance'),
            ),
            FilledButton.tonal(
              onPressed: () => evaluate(row),
              child: const Text('Evaluate'),
            ),
            if (row['result'] == 'cleared')
              OutlinedButton(
                onPressed: () => progress(row),
                child: const Text('Next round / final selection'),
              ),
            if (row['result'] == 'rejected')
              OutlinedButton(
                onPressed: () => change(row, 'rejected'),
                child: const Text('Confirm rejection'),
              ),
            if (row['status'] == 'scheduled')
              OutlinedButton(
                onPressed: () => reschedule(row),
                child: const Text('Reschedule'),
              ),
            if (row['status'] == 'scheduled')
              TextButton(
                onPressed: () => issueCheckin(row),
                child: const Text('Attendance code'),
              ),
          ],
        ],
      ),
    ],
  );
  Future<void> addRound() async {
    final detail = await api.request('$operationsRoot/drives/$drive');
    if (!mounted) return;
    if (await showEditor(
      context,
      'Configure recruitment round',
      [
        FieldSpec(
          'job_role_id',
          'Job role',
          required: true,
          options: {for (final row in detail['roles']) row['id']: row['title']},
        ),
        const FieldSpec('name', 'Round name', required: true),
        const FieldSpec(
          'sequence',
          'Round order',
          required: true,
          type: 'number',
        ),
        const FieldSpec(
          'assessment_type',
          'Round type',
          required: true,
          options: {
            'resume_screening': 'Resume screening',
            'online_assessment': 'Online assessment',
            'aptitude_test': 'Aptitude test',
            'coding_test': 'Coding test',
            'group_discussion': 'Group discussion',
            'technical_interview': 'Technical interview',
            'managerial_interview': 'Managerial interview',
            'hr_interview': 'HR interview',
            'final_selection': 'Final selection',
          },
        ),
        const FieldSpec(
          'duration_minutes',
          'Duration in minutes',
          required: true,
          type: 'number',
        ),
        const FieldSpec(
          'maximum_score',
          'Maximum score',
          required: true,
          type: 'number',
        ),
        const FieldSpec(
          'passing_score',
          'Passing reference score',
          required: true,
          type: 'number',
        ),
        const FieldSpec(
          'competencies',
          'Competencies: Name=Maximum, one per line',
          type: 'multiline',
        ),
      ],
      {
        'duration_minutes': 60,
        'maximum_score': 100,
        'passing_score': 50,
        'sequence': 1,
        'assessment_type': 'technical_interview',
      },
      (values) {
        final text = '${values.remove('competencies') ?? ''}';
        values['rubric'] = [
          for (final line
              in text.split('\n').where((line) => line.trim().isNotEmpty))
            {
              'name': line.split('=').first.trim(),
              'maximum': line.split('=').last.trim(),
            },
        ];
        return api.request(
          '$lifecycleRoot/rounds',
          method: 'POST',
          data: values,
        );
      },
    )) {
      reload();
    }
  }

  Future<void> scheduleRound(dynamic row) async {
    if (drive.isEmpty) {
      toast(context, 'Select a drive before scheduling.');
      return;
    }
    final ids = await selectApplications(
      context,
      drive,
      roleId: row['job_role_id'],
    );
    if (ids == null || !mounted) return;
    final start = await pickRecruitmentTime(
      context,
      DateTime.now().add(const Duration(days: 1)),
    );
    if (start == null || !mounted) return;
    await showEditor(
      context,
      'Schedule ${ids.length} candidates',
      const [
        FieldSpec('venue', 'Venue'),
        FieldSpec('meeting_url', 'Online meeting link (HTTPS)'),
        FieldSpec('interviewer_name', 'Interviewer', required: true),
        FieldSpec(
          'allow_parallel',
          'Group assessment at the same time',
          options: {'true': 'Yes', 'false': 'No · consecutive time slots'},
        ),
      ],
      {'allow_parallel': 'false'},
      (values) async {
        values['allow_parallel'] = values['allow_parallel'] == 'true';
        values.removeWhere((key, value) => value == null || value == '');
        await reviewBulk(context, 'schedule', drive, {
          'round_id': row['id'],
          'application_ids': ids,
          'starts_at': start.toUtc().toIso8601String(),
          ...values,
        }, reload);
        return {};
      },
    );
  }

  Future<void> mark(dynamic row) async {
    await showEditor(
      context,
      'Record attendance',
      [
        const FieldSpec(
          'status',
          'Attendance',
          required: true,
          options: {
            'present': 'Present',
            'absent': 'Absent',
            'late': 'Late',
            'rescheduled': 'Rescheduled',
            'excused': 'Excused',
            'not_marked': 'Not marked',
          },
        ),
        const FieldSpec(
          'reason',
          'Reason / correction note',
          type: 'multiline',
        ),
      ],
      {'status': row['attendance']},
      (values) => api.request(
        '$lifecycleRoot/interviews/${row['id']}/attendance',
        method: 'POST',
        data: {...values, 'expected_version': row['attendance_version']},
      ),
    );
    reload();
  }

  Future<void> evaluate(dynamic row) async {
    final rubric = (row['rubric'] as List).isEmpty
        ? [
            {'name': 'Overall', 'maximum': row['maximum_score']},
          ]
        : row['rubric'] as List;
    final fields = <FieldSpec>[
      for (final item in rubric)
        FieldSpec(
          'score:${item['name']}',
          '${item['name']} / ${item['maximum']}',
          required: true,
          type: 'number',
        ),
      const FieldSpec(
        'factual_notes',
        'Factual observations',
        type: 'multiline',
      ),
      const FieldSpec(
        'confidential_comments',
        'Confidential interviewer comments',
        type: 'multiline',
      ),
      const FieldSpec(
        'recommendation',
        'Human selection recommendation',
        required: true,
        options: {
          'qualified': 'Qualified',
          'not_qualified': 'Not qualified',
          'on_hold': 'On hold',
          'awaiting_evaluation': 'Awaiting evaluation',
        },
      ),
    ];
    if (await showEditor(
      context,
      'Evaluate ${row['student_name']}',
      fields,
      {'recommendation': 'awaiting_evaluation'},
      (values) => api.request(
        '$lifecycleRoot/interviews/${row['id']}/evaluation',
        method: 'POST',
        data: {
          'scores': {
            for (final item in rubric)
              item['name']: values['score:${item['name']}'],
          },
          'factual_notes': values['factual_notes'] ?? '',
          'confidential_comments': values['confidential_comments'] ?? '',
          'recommendation': values['recommendation'],
          'expected_version': row['record_version'],
        },
      ),
    )) {
      reload();
    }
  }

  Future<void> progress(dynamic row) async {
    await showEditor(
      context,
      'Confirm candidate progression',
      const [
        FieldSpec(
          'status',
          'Decision',
          required: true,
          options: {
            'shortlisted': 'Qualified for next round',
            'selected': 'Final selection',
          },
        ),
        FieldSpec('reason', 'Decision note'),
      ],
      {},
      (values) => api.request(
        '$lifecycleRoot/interviews/${row['id']}/progress',
        method: 'POST',
        data: {...values, 'expected_version': row['record_version']},
      ),
    );
    reload();
  }

  Future<void> change(dynamic row, String status) async {
    try {
      await api.request(
        '$lifecycleRoot/interviews/${row['id']}/progress',
        method: 'POST',
        data: {'status': status, 'expected_version': row['record_version']},
      );
      reload();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> reschedule(dynamic row) async {
    final start = await pickRecruitmentTime(
      context,
      DateTime.parse(row['scheduled_at']).toLocal(),
    );
    if (start == null || !mounted) return;
    try {
      final preview = await api.request(
        '$lifecycleRoot/interviews/${row['id']}/reschedule-preview',
        method: 'POST',
        data: {
          'starts_at': start.toUtc().toIso8601String(),
          'expected_version': row['record_version'],
        },
      );
      if (mounted) await confirmBulkPreview(context, preview, reload);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> showHistory(dynamic row) async {
    final detail = await api.request('$lifecycleRoot/interviews/${row['id']}');
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(row['round_name']),
        content: SizedBox(
          width: 650,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final item in detail['evaluations']) ...[
                  Text(
                    '${fieldLabel(item['recommendation'])} · Score ${item['total_score']}',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final entry in (item['scores'] as Map).entries)
                    Text('${entry.key}: ${entry.value}'),
                  Text(item['factual_notes'] ?? ''),
                  if (item['confidential_comments'] != null)
                    Text(
                      'Interviewer comments: ${item['confidential_comments']}',
                    ),
                  if (api.can('admin.write') &&
                      item['comments_released'] != true)
                    TextButton(
                      onPressed: () async {
                        await api.request(
                          '$lifecycleRoot/evaluations/${item['id']}/release-comments',
                          method: 'POST',
                        );
                        if (c.mounted) Navigator.pop(c);
                      },
                      child: const Text('Approve comments for student release'),
                    ),
                  const Divider(),
                ],
                for (final item in detail['attendance_history'])
                  Text(
                    '${localTime(item['created_at'])} · Attendance ${item['previous_status'] ?? 'not marked'} → ${item['status']}',
                  ),
                for (final item in detail['schedule_history'])
                  Text(
                    '${localTime(item['created_at'])} · Rescheduled to ${localTime(item['after_values']['starts_at'])}',
                  ),
                if ((detail['evaluations'] as List).isEmpty)
                  const Text('Awaiting evaluation.'),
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

  Future<void> importResults() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['csv', 'xlsx'],
    );
    if (file == null) return;
    try {
      final preview = await api.request(
        '$lifecycleRoot/results/import-preview',
        method: 'POST',
        data: FormData.fromMap({
          'drive_id': drive,
          'file': MultipartFile.fromBytes(
            await file.readAsBytes(),
            filename: file.name,
          ),
        }),
      );
      if (mounted) await confirmBulkPreview(context, preview, reload);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> issueCheckin(dynamic row) async {
    try {
      final token = await api.request(
        '$lifecycleRoot/interviews/${row['id']}/checkin-token',
        method: 'POST',
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Single-use attendance code'),
          content: SizedBox(
            width: 550,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Share this code with this candidate only. It expires in five minutes and works within the scheduled check-in window.',
                ),
                const SizedBox(height: 12),
                SelectableText(token['token']),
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
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> selfCheckin() async {
    if (await showEditor(
      context,
      'Interview check-in',
      const [
        FieldSpec(
          'token',
          'Code from your interviewer (single use; expires in 5 minutes)',
          required: true,
          type: 'multiline',
        ),
      ],
      {},
      (values) =>
          api.request('$lifecycleRoot/checkin', method: 'POST', data: values),
    )) {
      reload();
    }
  }
}
