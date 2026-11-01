part of '../../main.dart';

const jobListFields = [
  'hr_contact_ids',
  'locations',
  'eligible_degree_programs',
  'eligible_branches',
  'graduation_batch',
  'required_skills',
  'preferred_skills',
  'required_documents',
];
Future<bool> jobEditor(
  BuildContext context,
  dynamic initial, {
  String? companyId,
}) async {
  final catalog = await api.request('$operationsRoot/catalog');
  final entryCatalog = await api.request('/catalog');
  final skills = masterRecords(entryCatalog, 'skills');
  final roles = masterRecords(entryCatalog, 'roles');
  final locations = masterRecords(entryCatalog, 'locations');
  if (!context.mounted) {
    return false;
  }
  final data = <String, dynamic>{
    'company_id': ?companyId,
    'employment_type': 'full_time',
    'work_arrangement': 'onsite',
    'fixed_compensation': '0.00',
    'variable_compensation': '0.00',
    'currency': 'INR',
    'status': 'draft',
    'application_deadline': DateTime.now()
        .add(const Duration(days: 14))
        .toUtc()
        .toIso8601String(),
    if (initial != null) ...Map<String, dynamic>.from(initial),
    if (initial?['requirements'] != null)
      ...Map<String, dynamic>.from(initial['requirements']),
  };
  for (final key in jobListFields) {
    if (data[key] is List) {
      data[key] = (data[key] as List).join(', ');
    }
  }
  return showEditor(
    context,
    initial == null ? 'Create job opening' : 'Edit job opening',
    [
      FieldSpec(
        'company_id',
        'Company',
        required: true,
        options: {for (final c in catalog['companies']) c['id']: c['name']},
      ),
      FieldSpec(
        'job_title',
        'Job title',
        required: true,
        options: roles.isEmpty
            ? null
            : {
                for (final r in roles) r['name']: r['name'],
                if (initial?['job_title'] != null)
                  initial['job_title']: initial['job_title'],
              },
      ),
      const FieldSpec('job_code', 'Job code', required: true),
      FieldSpec(
        'hr_contact_ids',
        'Recruiter associations',
        type: 'tags',
        options: {
          for (final r in catalog['contacts'] ?? [])
            if (r['company_id'] == (companyId ?? data['company_id']) &&
                r['contact_status'] != 'inactive' &&
                r['archived_at'] == null)
              r['id']:
                  '${r['full_name']} · ${r['company_id'] == companyId ? 'Selected company' : (catalog['companies'] as List).where((c) => c['id'] == r['company_id']).firstOrNull?['name'] ?? 'Company'}',
        },
      ),
      const FieldSpec(
        'description',
        'Job description',
        required: true,
        type: 'multiline',
      ),
      const FieldSpec(
        'employment_type',
        'Employment type',
        required: true,
        options: {
          'full_time': 'Full time',
          'internship': 'Internship',
          'contract': 'Contract',
          'internship_to_full_time': 'Internship to full time',
        },
      ),
      const FieldSpec(
        'work_arrangement',
        'Work arrangement',
        required: true,
        options: {'onsite': 'Onsite', 'remote': 'Remote', 'hybrid': 'Hybrid'},
      ),
      const FieldSpec(
        'internship_duration_months',
        'Internship duration (months)',
        type: 'number',
      ),
      const FieldSpec('monthly_stipend', 'Monthly stipend (zero if unpaid)'),
      const FieldSpec(
        'conversion_conditions',
        'Internship conversion conditions',
        type: 'multiline',
      ),
      FieldSpec(
        'locations',
        'Work locations',
        type: locations.isEmpty ? 'text' : 'tags',
        options: locations.isEmpty
            ? null
            : {for (final r in locations) r['name']: r['name']},
      ),
      const FieldSpec(
        'eligible_degree_programs',
        'Eligible course UUIDs (comma separated; optional)',
      ),
      const FieldSpec(
        'eligible_branches',
        'Eligible department codes (comma separated)',
      ),
      const FieldSpec('graduation_batch', 'Graduation years (comma separated)'),
      for (final key in [
        'minimum_class10_percentage',
        'minimum_class12_percentage',
        'minimum_diploma_percentage',
        'minimum_degree_cgpa',
        'minimum_degree_percentage',
      ])
        FieldSpec(key, fieldLabel(key)),
      for (final key in [
        'maximum_active_backlogs',
        'maximum_historical_backlogs',
        'maximum_education_gap_months',
      ])
        FieldSpec(key, fieldLabel(key), type: 'number'),
      FieldSpec(
        'required_skills',
        'Required skills',
        type: skills.isEmpty ? 'text' : 'tags',
        options: skills.isEmpty
            ? null
            : {for (final r in skills) r['name']: r['name']},
      ),
      FieldSpec(
        'preferred_skills',
        'Preferred skills',
        type: skills.isEmpty ? 'text' : 'tags',
        options: skills.isEmpty
            ? null
            : {for (final r in skills) r['name']: r['name']},
      ),
      const FieldSpec(
        'fixed_compensation',
        'Annual fixed compensation',
        required: true,
      ),
      const FieldSpec(
        'variable_compensation',
        'Annual variable compensation',
        required: true,
      ),
      const FieldSpec('currency', 'Currency code', required: true),
      const FieldSpec(
        'service_agreement',
        'Bond / service agreement',
        type: 'multiline',
      ),
      const FieldSpec('vacancies', 'Vacancies', required: true, type: 'number'),
      const FieldSpec(
        'application_deadline',
        'Application deadline (ISO date/time with timezone)',
        required: true,
      ),
      const FieldSpec(
        'recruitment_process',
        'Recruitment process',
        type: 'multiline',
      ),
      const FieldSpec(
        'required_documents',
        'Required document type codes (comma separated)',
      ),
      const FieldSpec(
        'status',
        'Status',
        required: true,
        options: {
          'draft': 'Draft',
          'open': 'Open',
          'closed': 'Closed',
          'archived': 'Archived',
        },
      ),
    ],
    data,
    (values) {
      for (final key in jobListFields) {
        final parts = '${values[key] ?? ''}'
            .split(',')
            .map((v) => v.trim())
            .where((v) => v.isNotEmpty)
            .toList();
        values[key] = key == 'graduation_batch'
            ? parts.map(int.parse).toList()
            : parts;
      }
      values.removeWhere((key, value) => value == null || value == '');
      return api.request(
        '$operationsRoot/jobs${initial == null ? '' : '/${initial['id']}?expected_version=${initial['record_version']}'}',
        method: initial == null ? 'POST' : 'PATCH',
        data: values,
      );
    },
  );
}

class JobsPage extends StatefulWidget {
  const JobsPage({super.key});
  @override
  State<JobsPage> createState() => _JobsPageState();
}

class _JobsPageState extends State<JobsPage> {
  int page = 1;
  String q = '';
  @override
  Widget build(BuildContext context) => Remote(
    path:
        '$operationsRoot/jobs?${Uri(queryParameters: {'q': q, 'page': '$page'}).query}',
    builder: (data, reload) => PageContent(
      children: [
        Heading(
          'Job openings',
          'Compensation, recruitment requirements and company hiring roles.',
          action: FilledButton.icon(
            onPressed: () async {
              if (await jobEditor(context, null)) {
                reload();
              }
            },
            icon: const Icon(Icons.add),
            label: const Text('Create opening'),
          ),
        ),
        TextField(
          decoration: const InputDecoration(
            labelText: 'Search jobs',
            prefixIcon: Icon(Icons.search),
            hintText: 'Search job title or code',
          ),
          onSubmitted: (v) => setState(() {
            q = v;
            page = 1;
          }),
        ),
        const SizedBox(height: 20),
        Panel(
          'Openings · ${data['total']}',
          child: Column(
            children: [
              if ((data['items'] as List).isEmpty)
                const Empty(
                  'No job openings',
                  'Add a company and define its first recruitment role.',
                ),
              for (final job in data['items'])
                ExpansionTile(
                  title: Text(job['job_title']),
                  subtitle: Text(
                    '${job['job_code']} · ${job['currency']} ${job['fixed_compensation']} fixed + ${job['variable_compensation']} variable',
                  ),
                  trailing: Status(job['status']),
                  childrenPadding: const EdgeInsets.all(18),
                  children: [
                    Wrap(
                      spacing: 20,
                      runSpacing: 18,
                      children: [
                        Info('Employment', job['employment_type']),
                        Info('Work arrangement', job['work_arrangement']),
                        Info('Vacancies', '${job['vacancies']}'),
                        Info(
                          'Application deadline',
                          job['application_deadline'],
                        ),
                        Info(
                          'Service agreement',
                          '${job['service_agreement'] ?? 'None recorded'}',
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(job['description']),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 14,
                      runSpacing: 14,
                      children: (job['requirements'] as Map).entries
                          .where((e) => e.value != null && '${e.value}' != '[]')
                          .map<Widget>(
                            (e) => Info(fieldLabel(e.key), '${e.value}'),
                          )
                          .toList(),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        if (await jobEditor(context, job)) {
                          reload();
                        }
                      },
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Edit unlinked opening'),
                    ),
                  ],
                ),
              Row(
                children: [
                  Expanded(child: Text('Page $page')),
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
      ],
    ),
  );
}

class DrivesPage extends StatefulWidget {
  const DrivesPage({super.key});
  @override
  State<DrivesPage> createState() => _DrivesPageState();
}

class _DrivesPageState extends State<DrivesPage> {
  String status = '';
  int page = 1;
  @override
  Widget build(BuildContext context) => Remote(
    path: '$operationsRoot/drives?status=$status&page=$page',
    builder: (data, _) => PageContent(
      children: [
        Heading(
          'Recruitment drives',
          'Manage company visits, roles, eligibility and applications.',
          action: FilledButton.icon(
            onPressed: () => context.go('/drives/new'),
            icon: const Icon(Icons.add),
            label: const Text('Create drive'),
          ),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children:
              [
                    '',
                    'draft',
                    'scheduled',
                    'published',
                    'applications_open',
                    'applications_closed',
                    'in_progress',
                    'completed',
                    'cancelled',
                    'archived',
                  ]
                  .map(
                    (value) => ChoiceChip(
                      label: Text(
                        value.isEmpty ? 'All drives' : fieldLabel(value),
                      ),
                      selected: status == value,
                      onSelected: (_) => setState(() {
                        status = value;
                        page = 1;
                      }),
                    ),
                  )
                  .toList(),
        ),
        const SizedBox(height: 20),
        Panel(
          'Drives · ${data['total']}',
          child: Column(
            children: [
              if ((data['items'] as List).isEmpty)
                const Empty(
                  'No recruitment drives',
                  'Use the creation wizard to connect a company, its job roles and recruitment schedule.',
                ),
              for (final row in data['items'])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(child: Icon(Icons.work_outline)),
                  title: Text(row['title']),
                  subtitle: Text(
                    '${row['scheduled_at']} · ${row['mode'] ?? ''}',
                  ),
                  trailing: Status(row['status']),
                  onTap: () => context.go('/drives/${row['id']}'),
                ),
              Row(
                children: [
                  Expanded(child: Text('Page $page')),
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
      ],
    ),
  );
}

class DriveWizard extends StatefulWidget {
  const DriveWizard({super.key});
  @override
  State<DriveWizard> createState() => _DriveWizardState();
}

class _DriveWizardState extends State<DriveWizard> {
  int step = 0;
  String? companyId, hrId, backupHrId, coordinatorId, assistantId;
  final eligibleBatches = <String>{};
  final description = TextEditingController(),
      academicYear = TextEditingController(),
      meeting = TextEditingController(),
      notes = TextEditingController();
  final selectedJobs = <String>{};
  final title = TextEditingController(), venue = TextEditingController();
  String mode = 'on_campus';
  DateTime starts = DateTime.now(),
      ends = DateTime.now().add(const Duration(days: 10)),
      scheduled = DateTime.now().add(const Duration(days: 12));
  Map<String, dynamic> expression = {
    'op': 'and',
    'children': [
      {'field': 'degree_cgpa', 'operator': 'gte', 'value': '7.0'},
    ],
  };
  bool busy = false;
  String? error;
  String? initialSnapshot;
  String get draftSnapshot => jsonEncode({
    'text': [
      title.text,
      venue.text,
      description.text,
      academicYear.text,
      meeting.text,
      notes.text,
    ],
    'company': companyId,
    'hr': hrId,
    'backupHr': backupHrId,
    'coordinator': coordinatorId,
    'assistant': assistantId,
    'jobs': selectedJobs.toList()..sort(),
    'batches': eligibleBatches.toList()..sort(),
    'mode': mode,
    'starts': starts.toIso8601String(),
    'ends': ends.toIso8601String(),
    'scheduled': scheduled.toIso8601String(),
    'expression': expression,
  });
  @override
  void initState() {
    super.initState();
    initialSnapshot = draftSnapshot;
    workspaceDrafts[this] = (
      dirty: () => draftSnapshot != initialSnapshot,
      busy: () => busy,
    );
  }

  @override
  void dispose() {
    workspaceDrafts.remove(this);
    for (final controller in [description, academicYear, meeting, notes]) {
      controller.dispose();
    }
    title.dispose();
    venue.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Remote(
    path: '$operationsRoot/catalog',
    builder: (catalog, _) => PageContent(
      children: [
        const Heading(
          'Create recruitment drive',
          'Company & HR → job roles → eligibility → schedule → review & publish.',
        ),
        Card(
          child: SizedBox(
            height: 720,
            child: Stepper(
              currentStep: step,
              type:
                  MediaQuery.sizeOf(context).width > 1250 &&
                      MediaQuery.textScalerOf(context).scale(14) <= 16
                  ? StepperType.horizontal
                  : StepperType.vertical,
              onStepTapped: (v) => setState(() => step = v),
              onStepContinue: busy
                  ? null
                  : () {
                      if (step == 0 && (companyId == null || hrId == null)) {
                        toast(context, 'Select a company and HR contact.');
                        return;
                      }
                      if (step == 1 && selectedJobs.isEmpty) {
                        toast(context, 'Choose at least one job opening.');
                        return;
                      }
                      if (step < 4) {
                        setState(() => step++);
                      }
                    },
              onStepCancel: step > 0 ? () => setState(() => step--) : null,
              controlsBuilder: (c, d) => step == 4
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(top: 20),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          FilledButton(
                            onPressed: d.onStepContinue,
                            child: const Text('Continue'),
                          ),
                          TextButton(
                            onPressed: d.onStepCancel,
                            child: const Text('Back'),
                          ),
                        ],
                      ),
                    ),
              steps: [
                Step(
                  title: const Text('Company & HR'),
                  isActive: step >= 0,
                  content: Column(
                    children: [
                      RemoteCompanyOptionField(
                        value: companyId,
                        label: 'Company',
                        required: true,
                        options: {
                          for (final row in catalog['companies'])
                            '${row['id']}': '${row['name']}',
                        },
                        onChanged: (v) => setState(() {
                          companyId = v;
                          hrId = null;
                          backupHrId = null;
                          selectedJobs.clear();
                        }),
                      ),
                      const SizedBox(height: 16),
                      if (companyId != null)
                        Remote(
                          key: ValueKey(companyId),
                          path:
                              '$operationsRoot/contacts?company_id=$companyId&size=100',
                          builder: (data, _) => Column(
                            children: [
                              SearchableOptionField(
                                value: hrId,
                                label: 'HR contact',
                                required: true,
                                options: {
                                  for (final row in data['items'])
                                    if (row['contact_status'] != 'inactive' &&
                                        row['archived_at'] == null)
                                      '${row['id']}':
                                          '${row['full_name'] ?? 'HR contact'}',
                                },
                                onChanged: (v) => setState(() {
                                  hrId = v;
                                  if (backupHrId == v) backupHrId = null;
                                }),
                              ),
                              const SizedBox(height: 16),
                              SearchableOptionField(
                                value: backupHrId,
                                label: 'Backup HR contact',
                                options: {
                                  for (final row in data['items'])
                                    if (row['id'] != hrId &&
                                        row['contact_status'] != 'inactive' &&
                                        row['archived_at'] == null)
                                      '${row['id']}':
                                          '${row['full_name'] ?? 'HR contact'}',
                                },
                                onChanged: (v) =>
                                    setState(() => backupHrId = v),
                              ),
                            ],
                          ),
                        ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        initialValue: coordinatorId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Recruitment coordinator',
                        ),
                        items: (catalog['users'] as List)
                            .map(
                              (r) => DropdownMenuItem(
                                value: r['id'] as String,
                                child: Text(r['name']),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setState(() => coordinatorId = v),
                      ),
                      const SizedBox(height: 16),
                      DropdownButtonFormField<String>(
                        initialValue: assistantId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'PO Assistant responsible',
                        ),
                        items: (catalog['users'] as List)
                            .map(
                              (row) => DropdownMenuItem(
                                value: row['id'] as String,
                                child: Text(row['name']),
                              ),
                            )
                            .toList(),
                        onChanged: (value) =>
                            setState(() => assistantId = value),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: academicYear,
                        decoration: const InputDecoration(
                          labelText: 'Academic year',
                          hintText: '2026–2027',
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: description,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Drive description',
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: meeting,
                        decoration: const InputDecoration(
                          labelText: 'Online meeting link (HTTPS)',
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: notes,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          labelText: 'Internal staff notes',
                        ),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final batch in catalog['batches'] ?? [])
                            FilterChip(
                              label: Text(batch['name']),
                              selected: eligibleBatches.contains(batch['id']),
                              onSelected: (selected) => setState(() {
                                selected
                                    ? eligibleBatches.add(batch['id'])
                                    : eligibleBatches.remove(batch['id']);
                              }),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Step(
                  title: const Text('Job roles'),
                  isActive: step >= 1,
                  content: companyId == null
                      ? const Text('Select a company first.')
                      : Remote(
                          path:
                              '$operationsRoot/jobs?company_id=$companyId&size=100',
                          builder: (data, reload) => Column(
                            children: [
                              for (final job in data['items'])
                                CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(job['job_title']),
                                  subtitle: Text(
                                    '${job['vacancies']} vacancies · ${job['fixed_compensation']} fixed + ${job['variable_compensation']} variable',
                                  ),
                                  value: selectedJobs.contains(job['id']),
                                  onChanged: (v) => setState(() {
                                    v == true
                                        ? selectedJobs.add(job['id'])
                                        : selectedJobs.remove(job['id']);
                                  }),
                                ),
                              TextButton.icon(
                                onPressed: () async {
                                  if (await jobEditor(
                                    context,
                                    null,
                                    companyId: companyId,
                                  )) {
                                    reload();
                                  }
                                },
                                icon: const Icon(Icons.add),
                                label: const Text('Create job opening'),
                              ),
                            ],
                          ),
                        ),
                ),
                Step(
                  title: const Text('Eligibility'),
                  isActive: step >= 2,
                  content: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Additional criteria are combined with each opening’s requirements. Missing or unverified academic values remain pending.',
                        style: TextStyle(color: muted),
                      ),
                      const SizedBox(height: 16),
                      EligibilityBuilder(
                        expression: expression,
                        onChanged: (value) => expression = value,
                      ),
                    ],
                  ),
                ),
                Step(
                  title: const Text('Schedule'),
                  isActive: step >= 3,
                  content: Column(
                    children: [
                      TextField(
                        controller: title,
                        decoration: const InputDecoration(
                          labelText: 'Drive title',
                        ),
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        initialValue: mode,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Drive mode',
                        ),
                        items: ['on_campus', 'off_campus', 'online', 'hybrid']
                            .map(
                              (value) => DropdownMenuItem(
                                value: value,
                                child: Text(fieldLabel(value)),
                              ),
                            )
                            .toList(),
                        onChanged: (v) => setState(() => mode = v!),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: venue,
                        decoration: const InputDecoration(
                          labelText: 'Venue / online meeting instructions',
                        ),
                      ),
                      const SizedBox(height: 14),
                      dateControl(
                        'Application opens',
                        starts,
                        (value) => setState(() => starts = value),
                      ),
                      dateControl(
                        'Application closes',
                        ends,
                        (value) => setState(() => ends = value),
                      ),
                      dateControl(
                        'Recruitment drive',
                        scheduled,
                        (value) => setState(() => scheduled = value),
                      ),
                    ],
                  ),
                ),
                Step(
                  title: const Text('Review'),
                  isActive: step >= 4,
                  content: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Info(
                        'Drive title',
                        title.text.isEmpty ? 'Not entered' : title.text,
                      ),
                      const SizedBox(height: 16),
                      Info('Selected job roles', '${selectedJobs.length}'),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.fact_check_outlined),
                        label: const Text('Preview eligible student counts'),
                        onPressed: busy
                            ? null
                            : () async {
                                try {
                                  final result = await api.request(
                                    '$operationsRoot/eligibility-preview',
                                    method: 'POST',
                                    data: {
                                      'company_id': companyId,
                                      'job_opening_ids': selectedJobs.toList(),
                                      'eligible_batch_ids': eligibleBatches
                                          .toList(),
                                      'expression': expression,
                                    },
                                  );
                                  if (!context.mounted) return;
                                  await showDialog<void>(
                                    context: context,
                                    builder: (context) => AlertDialog(
                                      title: const Text('Eligibility preview'),
                                      content: SingleChildScrollView(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            for (final item in result['items'])
                                              ListTile(
                                                title: Text(
                                                  '${item['job_title']}',
                                                ),
                                                subtitle: Text(
                                                  'Eligible: ${item['counts']['eligible']} · Ineligible: ${item['counts']['ineligible']} · Pending: ${item['counts']['pending']}',
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.pop(context),
                                          child: const Text('Close'),
                                        ),
                                      ],
                                    ),
                                  );
                                } catch (e) {
                                  if (context.mounted) toast(context, '$e');
                                }
                              },
                      ),
                      const SizedBox(height: 16),
                      Info(
                        'Application window',
                        '${starts.toLocal()} → ${ends.toLocal()}',
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Publication validates the company, HR contact, roles, dates and structured criteria in one transaction. External notifications are not sent.',
                        style: TextStyle(color: muted, height: 1.6),
                      ),
                      const SizedBox(height: 20),
                      if (error != null)
                        Text(error!, style: const TextStyle(color: Colors.red)),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          OutlinedButton(
                            onPressed: busy ? null : () => save(false),
                            child: const Text('Save draft'),
                          ),
                          FilledButton.icon(
                            onPressed: busy ? null : () => save(true),
                            icon: const Icon(Icons.publish),
                            label: Text(
                              busy ? 'Saving…' : 'Review complete · publish',
                            ),
                          ),
                          TextButton(
                            onPressed: busy
                                ? null
                                : () => setState(() => step--),
                            child: const Text('Back'),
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
      ],
    ),
  );
  Widget dateControl(
    String label,
    DateTime value,
    ValueChanged<DateTime> change,
  ) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: Text(localTime(value.toIso8601String())),
    trailing: const Icon(Icons.edit_calendar),
    onTap: () async {
      final date = await showDatePicker(
        context: context,
        initialDate: value,
        firstDate: DateTime.now().subtract(const Duration(days: 365)),
        lastDate: DateTime.now().add(const Duration(days: 3650)),
      );
      if (date == null || !mounted) {
        return;
      }
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(value),
      );
      if (time != null) {
        change(
          DateTime(date.year, date.month, date.day, time.hour, time.minute),
        );
      }
    },
  );
  Future<void> save(bool publish) async {
    if (title.text.trim().isEmpty ||
        companyId == null ||
        hrId == null ||
        selectedJobs.isEmpty) {
      setState(
        () =>
            error = 'Complete the company, HR, roles and title before saving.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final row = await api.request(
        '$operationsRoot/drives/wizard',
        method: 'POST',
        data: {
          'drive': {
            'company_id': companyId,
            'hr_contact_id': hrId,
            'backup_hr_contact_id': backupHrId,
            'coordinator_id': coordinatorId,
            'assistant_id': assistantId,
            'description': description.text,
            'academic_year': academicYear.text,
            'meeting_url': meeting.text.trim().isEmpty
                ? null
                : meeting.text.trim(),
            'internal_notes': notes.text,
            'eligible_batch_ids': eligibleBatches.toList(),
            'title': title.text.trim(),
            'venue': venue.text,
            'mode': mode,
            'application_start': starts.toUtc().toIso8601String(),
            'application_end': ends.toUtc().toIso8601String(),
            'scheduled_at': scheduled.toUtc().toIso8601String(),
          },
          'job_opening_ids': selectedJobs.toList(),
          'expression': expression,
          'publish': publish,
        },
      );
      if (mounted) {
        initialSnapshot = draftSnapshot;
        setState(() => busy = false);
        toast(context, publish ? 'Drive published' : 'Drive draft saved');
        context.go('/drives/${row['id']}');
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = errorText(e));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }
}

class DriveOperationsPage extends StatelessWidget {
  final String id;
  const DriveOperationsPage({super.key, required this.id});
  @override
  Widget build(BuildContext context) => Remote(
    path: '$operationsRoot/drives/$id',
    builder: (data, reload) => DetailTabbedPage(
      header: [
        TextButton.icon(
          onPressed: () => context.go('/drives'),
          icon: const Icon(Icons.arrow_back),
          label: const Text('Recruitment drives'),
        ),
        Heading(
          data['title'],
          '${data['company']['name']} · ${data['status']}',
          action: PopupMenuButton<String>(
            tooltip: 'Change drive status',
            itemBuilder: (_) => (data['allowed_transitions'] as List)
                .map<PopupMenuEntry<String>>(
                  (status) => PopupMenuItem(
                    value: status,
                    child: Text(fieldLabel(status)),
                  ),
                )
                .toList(),
            onSelected: (status) async {
              String? reason;
              if (status == 'cancelled' ||
                  status == 'postponed' ||
                  data['status'] == 'postponed') {
                await showEditor(
                  context,
                  'Record drive schedule decision',
                  const [
                    FieldSpec(
                      'reason',
                      'Cancellation, postponement or reconfirmation reason',
                      required: true,
                      type: 'multiline',
                    ),
                  ],
                  {},
                  (values) async {
                    reason = values['reason'];
                  },
                );
                if (reason == null) {
                  return;
                }
              }
              if (context.mounted) {
                await operationAction(
                  context,
                  '/drives/$id/status',
                  data: {
                    'status': status,
                    'expected_version': data['record_version'],
                    'reason': reason,
                  },
                  reload: reload,
                );
              }
            },
            child: const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Change status ▾', style: TextStyle(color: blue)),
            ),
          ),
        ),
      ],
      panes: [
        DetailPane('Overview', Icons.event_outlined, [
          if (data['outreach_context'] != null)
            Panel(
              'Outreach handoff',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Requirement: ${data['outreach_context']['requirement_id'] ?? 'Not linked'} · Shortlist: ${data['outreach_context']['shortlist_id'] ?? 'Not linked'}',
                  ),
                  Text('${data['outreach_context']['notes'] ?? ''}'),
                  TextButton(
                    onPressed: () => context.go(
                      '/placement/outreach/${data['outreach_context']['opportunity_id']}',
                    ),
                    child: const Text('Open source outreach opportunity'),
                  ),
                ],
              ),
            ),
          Panel(
            'Drive schedule',
            child: Wrap(
              spacing: 20,
              runSpacing: 20,
              children: [
                Info('Applications open', crmTime(data, 'application_start')),
                Info('Applications close', crmTime(data, 'application_end')),
                Info('Drive date', crmTime(data, 'scheduled_at')),
                Info('Mode', fieldLabel(data['mode'] ?? 'on_campus')),
                Info('Venue', data['venue'] ?? 'Not recorded'),
              ],
            ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: () => context.go('/calendar'),
            icon: const Icon(Icons.calendar_month),
            label: const Text('Open recruitment calendar'),
          ),
        ]),
        DetailPane('Job roles & eligibility', Icons.rule, [
          for (final role in data['roles'])
            Padding(
              padding: const EdgeInsets.only(bottom: 20),
              child: Panel(
                role['title'],
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 20,
                      runSpacing: 16,
                      children: [
                        Info(
                          'Annual package',
                          '${role['opening']['currency']} ${role['annual_ctc']}',
                        ),
                        Info('Vacancies', '${role['opening']['vacancies']}'),
                        Info(
                          'Criteria version',
                          '${role['rule']?['version'] ?? 'Not configured'}',
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(role['opening']['description']),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        if (role['rule'] != null)
                          OutlinedButton.icon(
                            onPressed: () => context.go(
                              '/criteria/${role['rule']['rule_set_id']}',
                            ),
                            icon: const Icon(Icons.rule),
                            label: const Text('Edit visual criteria'),
                          ),
                        if (role['rule'] != null)
                          FilledButton.icon(
                            onPressed: () async {
                              try {
                                final counts = await api.request(
                                  '$operationsRoot/rule-versions/${role['rule']['id']}/evaluate',
                                  method: 'POST',
                                  data: {},
                                );
                                if (context.mounted) {
                                  toast(
                                    context,
                                    '${counts['counts']['eligible']} eligible · ${counts['counts']['pending']} pending',
                                  );
                                  context.go(
                                    '/eligibility/${role['rule']['id']}',
                                  );
                                }
                              } catch (e) {
                                if (context.mounted) {
                                  toast(context, errorText(e));
                                }
                              }
                            },
                            icon: const Icon(Icons.people_outline),
                            label: const Text('Calculate & inspect students'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ]),
        DetailPane('Operations', Icons.groups_outlined, [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              OutlinedButton.icon(
                onPressed: () => context.go('/rounds?drive=$id'),
                icon: const Icon(Icons.format_list_numbered),
                label: const Text('Configure selection rounds'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/interviews?drive=$id'),
                icon: const Icon(Icons.event),
                label: const Text('Interview operations'),
              ),
              OutlinedButton(
                onPressed: () => editDriveDetails(context, data, reload),
                child: const Text('Edit draft details'),
              ),
              OutlinedButton(
                onPressed: () => duplicateRecruitmentDrive(context, data),
                child: const Text('Duplicate as template'),
              ),
              if (api.can('admin.write'))
                OutlinedButton(
                  onPressed: () =>
                      editRegistrationWindow(context, data, reload),
                  child: const Text('Change registration deadline'),
                ),
            ],
          ),
        ]),
        DetailPane('Documents', Icons.folder_outlined, [
          DriveDocuments(driveId: id),
        ]),
        DetailPane('Activity', Icons.history, [
          Panel(
            'Drive status history',
            child: Column(
              children: [
                for (final event in data['status_history'])
                  ListTile(
                    leading: const Icon(Icons.history),
                    title: Text(
                      '${fieldLabel(event['previous_status'])} → ${fieldLabel(event['status'])}',
                    ),
                    subtitle: Text(event['created_at']),
                  ),
              ],
            ),
          ),
        ]),
      ],
    ),
  );
}
