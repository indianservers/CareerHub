part of '../../main.dart';

const intelligenceRoot = '/v1/placement-matching';
const intelligenceOutcomes = {
  'eligible': 'Eligible',
  'needs_review': 'Needs review',
  'ineligible': 'Ineligible',
};
final intelligenceState = <String, Map<String, dynamic>>{};
bool get canUseIntelligence =>
    api.can('companies.read') && api.can('students.read');
Widget intelligenceBadge(String value) => Chip(
  label: Text(intelligenceOutcomes[value] ?? fieldLabel(value)),
  visualDensity: VisualDensity.compact,
);
String intelligenceLink({String? companyId, String? prospectId}) => Uri(
  path: '/placement/requirements',
  queryParameters: {
    'company_id': ?companyId,
    'company_prospect_id': ?prospectId,
  },
).toString();

String intelligenceCohortLabel(Map cohort) {
  final labels = <String>[];
  if (cohort['student_ids'] is List) {
    labels.add('${(cohort['student_ids'] as List).length} selected students');
  }
  if (cohort['graduation_year'] != null) {
    labels.add('Graduation ${cohort['graduation_year']}');
  }
  if (cohort['course_id'] != null) labels.add('Selected course');
  if (cohort['department_id'] != null) labels.add('Selected branch');
  if ((cohort['skills'] as List? ?? []).isNotEmpty) {
    labels.add('Skills: ${(cohort['skills'] as List).join(', ')}');
  }
  if (cohort['preferred_location'] != null) {
    labels.add('Preferred location: ${cohort['preferred_location']}');
  }
  if (cohort['work_mode'] != null) {
    labels.add('Work mode: ${cohort['work_mode']}');
  }
  return labels.isEmpty ? 'All active students' : labels.join(' / ');
}

Future<void> hiringRequirementEditor(
  BuildContext context, {
  Map? initial,
  Map<String, String> association = const {},
}) async {
  final id = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        HiringRequirementEditor(initial: initial, association: association),
  );
  if (context.mounted && id != null) context.go('/placement/requirements/$id');
}

Future<Map<String, dynamic>?> intelligenceCohort(
  BuildContext context, {
  Map initial = const {},
}) async {
  final catalog = await api.request('$intelligenceRoot/catalog');
  if (!context.mounted) return null;
  Map<String, dynamic>? result;
  await showEditor(
    context,
    'Select academic/professional cohort',
    [
      const FieldSpec('graduation_year', 'Graduation year'),
      FieldSpec(
        'course_id',
        'Course',
        options: {
          '': 'Any',
          for (final c in catalog['courses']) '${c['id']}': '${c['name']}',
        },
      ),
      FieldSpec(
        'department_id',
        'Branch',
        options: {
          '': 'Any',
          for (final c in catalog['departments']) '${c['id']}': '${c['name']}',
        },
      ),
      const FieldSpec('skills', 'Declared skill names (comma separated)'),
      const FieldSpec('preferred_location', 'Declared preferred location'),
      const FieldSpec(
        'work_mode',
        'Declared work mode',
        options: {
          '': 'Any',
          'onsite': 'Onsite',
          'hybrid': 'Hybrid',
          'remote': 'Remote',
        },
      ),
    ],
    {...initial, 'skills': (initial['skills'] as List? ?? []).join(', ')},
    (v) async {
      result = {
        for (final e in v.entries)
          if (e.value != null && e.value != '')
            e.key: e.key == 'graduation_year'
                ? int.parse('${e.value}')
                : e.key == 'skills'
                ? '${e.value}'
                      .split(',')
                      .map((s) => s.trim())
                      .where((s) => s.isNotEmpty)
                      .toList()
                : e.value,
        if (initial['student_ids'] != null)
          'student_ids': initial['student_ids'],
      };
      return {};
    },
  );
  return result;
}

class HiringRequirementEditor extends StatefulWidget {
  final Map? initial;
  final Map<String, String> association;
  const HiringRequirementEditor({
    super.key,
    this.initial,
    this.association = const {},
  });
  @override
  State<HiringRequirementEditor> createState() =>
      _HiringRequirementEditorState();
}

class _HiringRequirementEditorState extends State<HiringRequirementEditor> {
  final fields = <String, TextEditingController>{};
  Map<String, dynamic> criteria = {
    'role_title': '',
    'hiring_type': 'full_time',
    'work_mode': 'unknown',
    'timezone': 'Asia/Kolkata',
    'compensation_currency': 'INR',
    'compensation_period': 'unknown',
    'open_eligibility': false,
    'academics': <dynamic>[],
    'required_skills': <dynamic>[],
    'preferred_skills': <dynamic>[],
    'course_ids': <dynamic>[],
    'department_ids': <dynamic>[],
  };
  Map? catalog, source;
  String? companyId, prospectId, ownerId, error;
  bool busy = false;
  String? sourceId;
  final text = TextEditingController();
  @override
  void initState() {
    super.initState();
    if (widget.initial != null) {
      criteria = {
        ...criteria,
        ...Map<String, dynamic>.from(
          widget.initial!['current_version']['data'],
        ),
      };
      companyId = widget.initial!['company_id'];
      prospectId = widget.initial!['company_prospect_id'];
      ownerId = widget.initial!['owner_id'];
      sourceId = widget.initial!['current_version']['source_id'];
    }
    companyId ??= widget.association['company_id'];
    prospectId ??= widget.association['company_prospect_id'];
    load();
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    text.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final c = await api.request('$intelligenceRoot/catalog');
      if (mounted) setState(() => catalog = Map.from(c));
    } catch (e) {
      if (mounted) {
        setState(() => error = e is FormatException ? e.message : errorText(e));
      }
    }
  }

  TextEditingController controller(String key) => fields.putIfAbsent(
    key,
    () => TextEditingController(
      text: criteria[key] is List
          ? (criteria[key] as List).join(', ')
          : criteria[key] == null
          ? ''
          : '${criteria[key]}',
    ),
  );
  Widget input(String key, String label, {int lines = 1}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: TextField(
      controller: controller(key),
      maxLines: lines,
      decoration: InputDecoration(labelText: label),
      onChanged: (v) => criteria[key] = v,
    ),
  );
  Widget choice(String key, String label, Map<String, String> choices) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: DropdownButtonFormField<String>(
          key: ValueKey('$key:${criteria[key]}'),
          initialValue: '${criteria[key] ?? choices.keys.first}',
          isExpanded: true,
          decoration: InputDecoration(labelText: label),
          items: [
            for (final e in choices.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) => setState(() => criteria[key] = v),
        ),
      );
  Future<void> act(Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) {
        setState(() => error = e is FormatException ? e.message : errorText(e));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> academic() async {
    await showEditor(
      context,
      'Explicit academic threshold',
      const [
        FieldSpec(
          'level',
          'Academic level',
          required: true,
          options: {
            'class10': 'Class 10',
            'class12': 'Class 12',
            'diploma': 'Diploma',
            'degree': 'Degree',
            'semester': 'Specific semester',
          },
        ),
        FieldSpec(
          'unit',
          'Unit',
          required: true,
          options: {'percentage': 'Percentage', 'cgpa': 'CGPA'},
        ),
        FieldSpec('minimum', 'Minimum value', required: true),
        FieldSpec('scale', 'CGPA scale (required for CGPA)'),
        FieldSpec('semester', 'Semester number (only for semester level)'),
      ],
      {},
      (v) async {
        setState(
          () => (criteria['academics'] as List).add({
            for (final e in v.entries)
              if (e.value != null && e.value != '') e.key: e.value,
          }),
        );
        return {};
      },
    );
  }

  Future<void> skill(String group) async {
    await showEditor(
      context,
      '${group == 'required_skills' ? 'Required' : 'Preferred'} role skill',
      const [
        FieldSpec('name', 'Skill name', required: true),
        FieldSpec(
          'minimum_proficiency',
          'Minimum proficiency',
          options: {
            'any': 'Any declared level',
            'beginner': 'Beginner',
            'intermediate': 'Intermediate',
            'advanced': 'Advanced',
            'expert': 'Expert',
          },
        ),
        FieldSpec(
          'evidence',
          'Required evidence',
          options: {
            'declared': 'Student declared',
            'document_supported': 'Document supported',
            'assessment_supported': 'Assessment supported',
            'officer_reviewed': 'Officer reviewed',
          },
        ),
      ],
      {'minimum_proficiency': 'any', 'evidence': 'declared'},
      (v) async {
        setState(() => (criteria[group] as List).add(v));
        return {};
      },
    );
  }

  Future<void> extract({bool upload = false}) async {
    if (upload) {
      final f = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['pdf', 'docx'],
      );
      if (f == null) return;
      final content = await f.readAsBytes();
      if (content.length > 5000000) throw Exception('Choose a file up to 5 MB');
      source = Map.from(
        await api.request(
          '$intelligenceRoot/sources/upload',
          method: 'POST',
          data: FormData.fromMap({
            'file': MultipartFile.fromBytes(content, filename: f.name),
          }),
        ),
      );
    } else {
      source = Map.from(
        await api.request(
          '$intelligenceRoot/sources',
          method: 'POST',
          data: {'text': text.text},
        ),
      );
    }
    sourceId = source!['id'];
    source = Map.from(
      await api.request(
        '$intelligenceRoot/sources/$sourceId/extract',
        method: 'POST',
        data: {},
      ),
    );
  }

  void applyProposal() {
    setState(() {
      criteria = {
        ...criteria,
        ...Map<String, dynamic>.from(source!['proposal']['criteria']),
      };
      for (final entry in fields.entries) {
        final value = criteria[entry.key];
        entry.value.text = value is List
            ? value.join(', ')
            : value == null
            ? ''
            : '$value';
      }
    });
  }

  Future<void> save() async {
    final title = controller('role_title').text.trim();
    if (title.length < 2 || title.length > 200) {
      throw FormatException(
        'Enter a role title between 2 and 200 characters on the Essentials tab.',
      );
    }
    final data = Map<String, dynamic>.from(criteria)..['role_title'] = title;
    for (final key in ['graduation_years', 'required_semesters']) {
      final value = controller(key).text.trim();
      data[key] = value.isEmpty
          ? <int>[]
          : value.split(',').map((x) {
              final number = int.tryParse(x.trim());
              if (number == null) {
                throw FormatException(
                  'Enter ${key == 'graduation_years' ? 'graduation years' : 'semester numbers'} as whole numbers separated by commas.',
                );
              }
              return number;
            }).toList();
    }
    for (final key in [
      'active_backlog_limit',
      'historical_backlog_limit',
      'openings',
    ]) {
      final v = controller(key).text.trim();
      final number = v.isEmpty ? null : int.tryParse(v);
      if (v.isNotEmpty &&
          (number == null || number < (key == 'openings' ? 1 : 0))) {
        throw FormatException(
          '${fieldLabel(key)} must be a ${key == 'openings' ? 'positive' : 'non-negative'} whole number.',
        );
      }
      data[key] = number;
    }
    for (final key in [
      'compensation_min',
      'compensation_max',
      'deadline',
      'source_url',
    ]) {
      final v = controller(key).text.trim();
      data[key] = v.isEmpty ? null : v;
    }
    data['ambiguities'] = controller('ambiguities').text
        .split('\n')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final extra = controller('additional_rules').text.trim();
    data['additional_rules'] = extra.isEmpty ? null : jsonDecode(extra);
    final row = await api.request(
      '$intelligenceRoot/requirements${widget.initial == null ? '' : '/${widget.initial!['id']}'}',
      method: widget.initial == null ? 'POST' : 'PUT',
      data: {
        'criteria': data,
        'company_id': companyId,
        'company_prospect_id': prospectId,
        'source_id': sourceId,
        'owner_id': ownerId,
        if (widget.initial != null)
          'expected_version': widget.initial!['record_version'],
      },
    );
    if (mounted) Navigator.pop(context, '${row['id']}');
  }

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 760;
    // Initialize structured text once, without converting JSON into executable input.
    fields.putIfAbsent(
      'additional_rules',
      () => TextEditingController(
        text: criteria['additional_rules'] == null
            ? ''
            : const JsonEncoder.withIndent('  ')
                  .convert(criteria['additional_rules']),
      ),
    );
    fields.putIfAbsent(
      'ambiguities',
      () => TextEditingController(
        text: (criteria['ambiguities'] as List? ?? []).join('\n'),
      ),
    );
    Widget multi(String key, String label, String list) => Panel(
      label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            children: [
              for (final id in criteria[key] as List)
                InputChip(
                  label: Text(
                    '${(catalog?[list] as List? ?? []).cast<Map>().firstWhere((c) => c['id'] == id, orElse: () => {'name': id})['name']}',
                  ),
                  onDeleted: () =>
                      setState(() => (criteria[key] as List).remove(id)),
                ),
            ],
          ),
          DropdownButton<String>(
            isExpanded: true,
            hint: Text('Add $label'),
            items: [
              for (final c in catalog?[list] ?? [])
                DropdownMenuItem(
                  value: '${c['id']}',
                  child: Text('${c['name']}'),
                ),
            ],
            onChanged: (v) => setState(() {
              if (!(criteria[key] as List).contains(v)) {
                (criteria[key] as List).add(v);
              }
            }),
          ),
        ],
      ),
    );
    return Dialog(
      insetPadding: EdgeInsets.all(narrow ? 8 : 24),
      child: SizedBox(
        width: 980,
        height: MediaQuery.sizeOf(context).height * .9,
        child: DefaultTabController(
          length: 4,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: Heading(
                  widget.initial == null
                      ? 'Create Hiring Requirement'
                      : 'Edit requirement · new version',
                  'Start with a role title and company. Add optional details now or finish them later.',
                ),
              ),
              const TabBar(
                isScrollable: true,
                tabs: [
                  Tab(text: 'Essentials'),
                  Tab(text: 'Academic Rules'),
                  Tab(text: 'Skills & Work'),
                  Tab(text: 'Source & Review'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    PageContent(
                      children: [
                        if (catalog == null)
                          const LinearProgressIndicator()
                        else ...[
                          DropdownButtonFormField<String>(
                            initialValue: companyId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Company',
                            ),
                            items: [
                              const DropdownMenuItem(
                                value: '',
                                child: Text('Use a saved company prospect'),
                              ),
                              for (final c in catalog!['companies'])
                                DropdownMenuItem(
                                  value: '${c['id']}',
                                  child: Text('${c['name']}'),
                                ),
                            ],
                            onChanged: (v) =>
                                setState(() => companyId = v == '' ? null : v),
                          ),
                          ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: const Text(
                              'Use a prospect or assign an owner',
                            ),
                            children: [
                              DropdownButtonFormField<String>(
                                initialValue: prospectId,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText:
                                      'Saved company prospect (optional)',
                                ),
                                items: [
                                  const DropdownMenuItem(
                                    value: '',
                                    child: Text('None'),
                                  ),
                                  for (final c in catalog!['company_prospects'])
                                    DropdownMenuItem(
                                      value: '${c['id']}',
                                      child: Text('${c['name']}'),
                                    ),
                                ],
                                onChanged: (v) => setState(
                                  () => prospectId = v == '' ? null : v,
                                ),
                              ),
                              if (api.can('admin.write'))
                                DropdownButtonFormField<String>(
                                  initialValue: ownerId,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Owner (defaults to you)',
                                  ),
                                  items: [
                                    for (final u in catalog!['users'])
                                      DropdownMenuItem(
                                        value: '${u['id']}',
                                        child: Text('${u['name']}'),
                                      ),
                                  ],
                                  onChanged: (v) => ownerId = v,
                                ),
                            ],
                          ),
                        ],
                        input('role_title', 'Role title'),
                        const Text(
                          'Only the role title is required to save a draft. Eligibility and approval can be completed later.',
                        ),
                        choice('hiring_type', 'Hiring type', const {
                          'unknown': 'Unknown / clarify',
                          'full_time': 'Full time',
                          'internship': 'Internship',
                          'apprenticeship': 'Apprenticeship',
                          'other': 'Other',
                        }),
                        input('location', 'Work location (optional)'),
                        choice('work_mode', 'Work mode', const {
                          'unknown': 'Not decided yet',
                          'onsite': 'Onsite',
                          'hybrid': 'Hybrid',
                          'remote': 'Remote',
                        }),
                        input('openings', 'Number of openings (optional)'),
                        input(
                          'graduation_years',
                          'Graduation years (optional, e.g. 2026, 2027)',
                        ),
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: const Text('Add a job description (optional)'),
                          children: [
                            input('description', 'Role description', lines: 5),
                          ],
                        ),
                        const Text(
                          'Need more detail? Use Academic Rules for eligibility, Skills & Work for skills and pay, or Source & Review to import a job description.',
                        ),
                      ],
                    ),
                    PageContent(
                      children: [
                        multi('course_ids', 'Eligible courses', 'courses'),
                        multi(
                          'department_ids',
                          'Eligible branches',
                          'departments',
                        ),
                        for (final a in List.from(criteria['academics']))
                          ListTile(
                            title: Text(
                              '${a['level']} ${a['semester'] ?? ''}: minimum ${a['minimum']} ${a['unit']} ${a['scale'] == null ? '' : '(scale ${a['scale']})'}',
                            ),
                            trailing: IconButton(
                              tooltip: 'Remove academic condition',
                              onPressed: () => setState(
                                () => (criteria['academics'] as List).remove(a),
                              ),
                              icon: const Icon(Icons.close),
                            ),
                          ),
                        OutlinedButton.icon(
                          onPressed: academic,
                          icon: const Icon(Icons.add),
                          label: const Text('Add academic threshold'),
                        ),
                        const Text(
                          'No universal CGPA conversion is used. Missing results or incompatible scales require review.',
                        ),
                        input(
                          'required_semesters',
                          'Required verified semester numbers (comma separated)',
                        ),
                        input(
                          'active_backlog_limit',
                          'Maximum active backlogs (blank = unspecified)',
                        ),
                        input(
                          'historical_backlog_limit',
                          'Maximum historical backlogs (blank = unspecified)',
                        ),
                        SwitchListTile(
                          value: criteria['open_eligibility'] == true,
                          onChanged: (v) =>
                              setState(() => criteria['open_eligibility'] = v),
                          title: const Text(
                            'Explicitly allow open academic eligibility when no mandatory criteria are configured',
                          ),
                        ),
                        input(
                          'additional_rules',
                          'Additional approved job-related rule JSON (optional)',
                          lines: 5,
                        ),
                      ],
                    ),
                    PageContent(
                      children: [
                        for (final group in [
                          'required_skills',
                          'preferred_skills',
                        ])
                          Panel(
                            fieldLabel(group),
                            child: Column(
                              children: [
                                for (final s in List.from(criteria[group]))
                                  ListTile(
                                    title: Text('${s['name']}'),
                                    subtitle: Text(
                                      '${s['minimum_proficiency'] ?? 'any'} · ${s['evidence'] ?? 'declared'}',
                                    ),
                                    trailing: IconButton(
                                      tooltip: 'Remove skill',
                                      onPressed: () => setState(
                                        () =>
                                            (criteria[group] as List).remove(s),
                                      ),
                                      icon: const Icon(Icons.close),
                                    ),
                                  ),
                                TextButton.icon(
                                  onPressed: () => skill(group),
                                  icon: const Icon(Icons.add),
                                  label: const Text('Add skill'),
                                ),
                              ],
                            ),
                          ),
                        const Text(
                          'Declared skills are not proven competence. Proficiency/evidence requirements are evaluated separately.',
                        ),

                        input(
                          'compensation_min',
                          'Minimum compensation (optional)',
                        ),
                        input(
                          'compensation_max',
                          'Maximum compensation (optional)',
                        ),
                        input('compensation_currency', 'Currency'),
                        choice(
                          'compensation_period',
                          'Compensation period',
                          const {
                            'unknown': 'Not supplied',
                            'hour': 'Per hour',
                            'month': 'Per month',
                            'year': 'Per year',
                            'total': 'Total',
                          },
                        ),
                        input(
                          'deadline',
                          'Deadline ISO 8601 with offset (optional)',
                        ),
                        input('timezone', 'IANA timezone'),
                      ],
                    ),
                    PageContent(
                      children: [
                        TextField(
                          controller: text,
                          maxLines: 6,
                          decoration: const InputDecoration(
                            labelText: 'Paste a job description',
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            OutlinedButton.icon(
                              onPressed: busy
                                  ? null
                                  : () => act(() => extract()),
                              icon: const Icon(Icons.auto_awesome_outlined),
                              label: const Text('Fill fields from description'),
                            ),
                            OutlinedButton.icon(
                              onPressed: busy
                                  ? null
                                  : () => act(() => extract(upload: true)),
                              icon: const Icon(Icons.upload_file),
                              label: const Text('Upload text PDF / DOCX'),
                            ),
                          ],
                        ),
                        const Text(
                          'Import an optional PDF or Word document up to 5 MB. Review suggested fields before applying them. Scanned PDFs need OCR.',
                        ),
                        if (source != null) ...[
                          Text(
                            'Source: ${source!['name']} · ${source!['extraction_version'] ?? 'Stored text, no extraction'}',
                          ),
                          ExpansionTile(
                            title: const Text('Review original source text'),
                            children: [
                              SelectableText('${source!['text'] ?? ''}'),
                            ],
                          ),
                          if (source!['demo'] == true)
                            const Text(
                              'DEMO extraction fixture · not a live AI response',
                            ),
                          if (source!['proposal'] != null) ...[
                            SelectableText(
                              const JsonEncoder.withIndent('  ')
                                  .convert(source!['proposal']),
                            ),
                            FilledButton(
                              onPressed: applyProposal,
                              child: const Text(
                                'Apply proposal to editable draft',
                              ),
                            ),
                          ],
                        ],
                        input('source_url', 'Source link (optional)'),
                        input(
                          'ambiguities',
                          'Unresolved ambiguities (one per line; clarify before approval)',
                          lines: 4,
                        ),
                        const Text(
                          'Approval is a separate officer action. Every proposed value remains editable; no typical industry threshold is inferred.',
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (busy) const LinearProgressIndicator(),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Wrap(
                  spacing: 12,
                  alignment: WrapAlignment.end,
                  children: [
                    TextButton(
                      onPressed: busy ? null : () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                    FilledButton.icon(
                      onPressed: busy ? null : () => act(save),
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('Save draft'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class PlacementIntelligencePage extends StatefulWidget {
  final String mode;
  final Map<String, String> query;
  const PlacementIntelligencePage({
    super.key,
    this.mode = 'dashboard',
    this.query = const {},
  });
  @override
  State<PlacementIntelligencePage> createState() =>
      _PlacementIntelligencePageState();
}

class _PlacementIntelligencePageState extends State<PlacementIntelligencePage> {
  Map<String, dynamic>? data;
  Map<String, dynamic> cohort = {};
  String? error, jobId;
  bool busy = false;
  Timer? timer;
  final search = TextEditingController();
  int requirementPage = 1;
  String requirementStatus = '';
  @override
  void initState() {
    super.initState();
    if (widget.query['student_id'] != null) {
      cohort['student_ids'] = [widget.query['student_id']];
    }
    final cached = intelligenceState['${api.user?['id']}:${widget.mode}'];
    if (cached != null && cached['association'] == jsonEncode(widget.query)) {
      search.text = cached['search'] ?? '';
      requirementStatus = cached['status'] ?? '';
      requirementPage = cached['page'] ?? 1;
    }
    if (cached != null &&
        widget.query['student_id'] == null &&
        widget.query['cohort'] != 'selected') {
      cohort = Map.from(cached['cohort'] ?? cohort);
    }
    if (widget.query['cohort'] == 'selected') {
      cohort = Map.from(
        intelligenceState['cohort-navigation:${api.user?['id']}']?['cohort'] ??
            {},
      );
    }
    if (canUseIntelligence ||
        widget.mode == 'settings' && api.can('admin.write')) {
      load();
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    intelligenceState['${api.user?['id']}:${widget.mode}'] = {
      'cohort': cohort,
      'association': jsonEncode(widget.query),
      'search': search.text,
      'status': requirementStatus,
      'page': requirementPage,
    };
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      dynamic r;
      if (widget.mode == 'fit') {
        r = {'items': []};
      } else {
        r = await api.request(
          '$intelligenceRoot/${widget.mode == 'requirements'
              ? 'requirements'
              : widget.mode == 'settings'
              ? 'settings'
              : 'dashboard'}',
          query: widget.mode == 'requirements'
              ? {
                  ...widget.query,
                  'q': search.text,
                  'page': requirementPage,
                  if (requirementStatus.isNotEmpty) 'status': requirementStatus,
                }
              : null,
        );
      }
      if (mounted) {
        setState(() {
          data = Map.from(r);
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> act(Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> fit() async {
    final r = await api.request(
      '$intelligenceRoot/fit',
      method: 'POST',
      data: cohort,
    );
    jobId = r['job_id'];
    await poll();
    timer?.cancel();
    if (mounted && data?['status'] != 'ready') {
      timer = Timer.periodic(const Duration(seconds: 2), (_) => poll());
    }
  }

  Future<void> poll() async {
    try {
      final r = await api.request('$intelligenceRoot/fit/$jobId');
      if (!mounted || !context.mounted) return;
      setState(() => data = Map.from(r));
      if (['ready', 'failed', 'expired'].contains(r['status'])) timer?.cancel();
    } catch (e) {
      timer?.cancel();
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> configure() async {
    final c = Map.from(data!['configuration']);
    await showEditor(
      context,
      'Approve a new scoring/taxonomy version',
      const [
        FieldSpec(
          'required_weight',
          'Required skill presence weight',
          required: true,
        ),
        FieldSpec(
          'preferred_weight',
          'Preferred skill presence weight',
          required: true,
        ),
        FieldSpec(
          'evidence_weight',
          'Supported evidence weight',
          required: true,
        ),
        FieldSpec(
          'assessment_pass_percent',
          'Assessment support threshold (%)',
          required: true,
        ),
        FieldSpec('aliases', 'Approved skill aliases JSON', type: 'multiline'),
        FieldSpec(
          'approved_course_equivalents',
          'Approved course equivalences JSON',
          type: 'multiline',
        ),
        FieldSpec(
          'certification_skills',
          'Reviewed certification title mappings JSON',
          type: 'multiline',
        ),
      ],
      {
        ...c,
        for (final key in [
          'aliases',
          'approved_course_equivalents',
          'certification_skills',
        ])
          key: const JsonEncoder.withIndent('  ').convert(c[key]),
      },
      (v) => api.request(
        '$intelligenceRoot/settings',
        method: 'PUT',
        data: {
          for (final key in [
            'required_weight',
            'preferred_weight',
            'evidence_weight',
            'assessment_pass_percent',
          ])
            key: int.parse('${v[key]}'),
          for (final key in [
            'aliases',
            'approved_course_equivalents',
            'certification_skills',
          ])
            key: jsonDecode('${v[key]}'),
        },
      ),
    );
    await load();
  }

  Future<void> brief(
    Map company, {
    bool useAi = false,
    bool refresh = false,
  }) async {
    final result = await api.request(
      '$intelligenceRoot/briefs',
      method: 'POST',
      data: {
        company['company_prospect'] == true
                ? 'company_prospect_id'
                : 'company_id':
            company['id'],
        'use_ai': useAi,
        'refresh': refresh,
      },
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Company research brief - ${company['name']}'),
        content: SizedBox(
          width: 700,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Generated ${localTime(result['updated_at'])}'),
                const Text('Stored source facts'),
                SelectableText(
                  const JsonEncoder.withIndent('  ').convert(result['facts']),
                ),
                for (final source in result['facts']['sources'] ?? [])
                  if (source['url'] != null)
                    TextButton(
                      onPressed: () => discoveryOpenUrl(d, source['url']),
                      child: Text('Open source - ${source['date']}'),
                    ),
                const Divider(),
                Text('${result['suggestions']['method']}'),
                for (final q in result['suggestions']['questions'] ?? [])
                  Text('Question: $q'),
                for (final suggestion
                    in result['suggestions']['suggestions'] ?? [])
                  Text('AI suggestion - $suggestion'),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('Close'),
          ),
          if (!useAi)
            TextButton(
              onPressed: () {
                Navigator.pop(d);
                act(() => brief(company, useAi: true));
              },
              child: const Text('Generate AI suggestions (optional)'),
            ),
          TextButton(
            onPressed: () {
              Navigator.pop(d);
              act(() => brief(company, useAi: useAi, refresh: true));
            },
            child: const Text('Controlled refresh (daily limit'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.mode == 'settings'
        ? !api.can('admin.write')
        : !canUseIntelligence) {
      return const Center(
        child: Text('Authorized placement staff access required.'),
      );
    }
    final title = switch (widget.mode) {
      'requirements' => 'Hiring Requirements',
      'fit' => 'Company Fit Explorer',
      'settings' => 'Matching Settings',
      _ => 'Placement Intelligence',
    };
    return PageContent(
      children: [
        Heading(
          title,
          'Approved eligibility, transparent skill evidence and officer review',
        ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            TextButton(
              onPressed: () => context.go('/placement/intelligence'),
              child: const Text('Placement Intelligence'),
            ),
            TextButton(
              onPressed: () => context.go('/placement/requirements'),
              child: const Text('Hiring Requirements'),
            ),
            TextButton(
              onPressed: () => context.go('/companies/fit'),
              child: const Text('Find Suitable Companies'),
            ),
            if (api.can('companies.write'))
              FilledButton.icon(
                onPressed: () =>
                    hiringRequirementEditor(context, association: widget.query),
                icon: const Icon(Icons.add),
                label: const Text('Create Hiring Requirement'),
              ),
            if (api.can('admin.write'))
              TextButton(
                onPressed: () => context.go('/settings/placement-matching'),
                child: const Text('Matching Settings'),
              ),
          ],
        ),
        if (busy) const LinearProgressIndicator(),
        if (error != null)
          Panel('Request could not complete', child: Text(error!)),
        if (data == null && error == null) const ContentSkeleton(),
        if (data != null && widget.mode == 'dashboard') ...[
          Wrap(
            spacing: 12,
            children: [
              for (final e in (data!['counts'] as Map).entries)
                Chip(label: Text('${fieldLabel('${e.key}')}: ${e.value}')),
            ],
          ),
          for (final pair in [
            ('Active hiring requirements', 'active'),
            ('Awaiting officer review', 'awaiting_review'),
          ])
            Panel(
              pair.$1,
              child: Column(
                children: [
                  if ((data![pair.$2] as List).isEmpty)
                    const ListTile(
                      title: Text(
                        'No records yet. Create a requirement, review its source and approve the criteria.',
                      ),
                    ),
                  for (final r in data![pair.$2])
                    ListTile(
                      title: Text('${r['title']}'),
                      subtitle: Text(
                        '${r['company_name']} · version ${r['current_version']['number']} ${r['demo'] == true ? '· DEMO' : ''}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () =>
                          context.go('/placement/requirements/${r['id']}'),
                    ),
                ],
              ),
            ),
          Panel(
            'Recent matching runs',
            child: Column(
              children: [
                if ((data!['recent_runs'] as List).isEmpty)
                  const Text(
                    'No matching runs. Open an approved requirement to choose a cohort.',
                  ),
                for (final r in data!['recent_runs'])
                  ListTile(
                    title: Text(
                      '${fieldLabel('${r['status']}')} · ${r['counts']}',
                    ),
                    subtitle: Text(
                      '${localTime(r['created_at'])} · run ${r['id']}',
                    ),
                  ),
              ],
            ),
          ),
          Panel(
            'Missing-data review',
            child: Column(
              children: [
                for (final r in data!['missing_data_alerts'])
                  Text(
                    '${r['needs_review']} needs review · ${r['stale'] == true ? 'STALE · recompute' : 'stored snapshot'} · run ${r['run_id']}',
                  ),
                if ((data!['missing_data_alerts'] as List).isEmpty)
                  const Text(
                    'Missing-data counts appear after a completed matching run.',
                  ),
              ],
            ),
          ),
          Panel(
            'Strong skill alignment in stored runs',
            child: Column(
              children: [
                for (final r in data!['strong_alignment'])
                  Text(
                    '${r['matched_students']} result records have alignment index ≥ 70 · requirement version ${r['requirement_version_id']}',
                  ),
                if ((data!['strong_alignment'] as List).isEmpty)
                  const Text(
                    'No source-backed alignment results yet. Scores never establish hiring demand.',
                  ),
              ],
            ),
          ),
        ],
        if (data != null && widget.mode == 'requirements') ...[
          TextField(
            controller: search,
            decoration: const InputDecoration(labelText: 'Search role title'),
            onSubmitted: (_) {
              requirementPage = 1;
              load();
            },
          ),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: () {
                  requirementPage = 1;
                  load();
                },
                child: const Text('Search'),
              ),
              for (final status in ['', 'draft', 'approved', 'closed'])
                ChoiceChip(
                  label: Text(
                    status.isEmpty ? 'All statuses' : fieldLabel(status),
                  ),
                  selected: requirementStatus == status,
                  onSelected: (_) {
                    setState(() {
                      requirementStatus = status;
                      requirementPage = 1;
                    });
                    load();
                  },
                ),
              TextButton(
                onPressed: requirementPage > 1
                    ? () {
                        requirementPage--;
                        load();
                      }
                    : null,
                child: const Text('Previous'),
              ),
              Text(
                'Page $requirementPage / ${((data!['total'] as num) / 20).ceil().clamp(1, 99999)}',
              ),
              TextButton(
                onPressed: requirementPage * 20 < (data!['total'] as num)
                    ? () {
                        requirementPage++;
                        load();
                      }
                    : null,
                child: const Text('Next'),
              ),
            ],
          ),
          if ((data!['items'] as List).isEmpty)
            const Panel(
              'No requirements',
              child: Text(
                'Create a manual requirement or review a job-description extraction. Drafts do not affect matching.',
              ),
            ),
          for (final r in data!['items'])
            Card(
              child: ListTile(
                title: Text(
                  '${r['demo'] == true ? 'DEMO · ' : ''}${r['title']}',
                ),
                subtitle: Text(
                  '${r['company_name']} · ${r['status']} · version ${r['current_version']['number']}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go('/placement/requirements/${r['id']}'),
              ),
            ),
        ],
        if (data != null && widget.mode == 'fit') ...[
          Text('Cohort: ${intelligenceCohortLabel(cohort)}'),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => act(() async {
                  final c = await intelligenceCohort(context, initial: cohort);
                  if (c != null && mounted) setState(() => cohort = c);
                }),
                icon: const Icon(Icons.filter_alt_outlined),
                label: const Text('Choose cohort'),
              ),
              if (cohort.isNotEmpty)
                TextButton(
                  onPressed: () => setState(() => cohort = {}),
                  child: const Text('Clear cohort'),
                ),
              FilledButton.icon(
                onPressed: busy ? null : () => act(fit),
                icon: const Icon(Icons.travel_explore),
                label: const Text('Explore company fit'),
              ),
            ],
          ),
          if (data!['status'] != null)
            Text(
              'Background query: ${data!['status']} · ${data!['progress'] ?? 0} companies processed',
            ),
          if (data!['stale'] == true)
            const Text(
              'STALE · student, company, requirement or scoring inputs changed. Request a fresh fit query.',
            ),
          if (data!['error'] != null) Text('${data!['error']}'),
          if (data!['result'] == null)
            const Text(
              'Choose a cohort and request a fit query. Eligibility counts appear only when current approved matching results exist; exploratory overlap is labeled separately.',
            ),
          if (data!['result'] != null)
            TextField(
              controller: search,
              decoration: const InputDecoration(
                labelText: 'Filter companies by name / sector',
              ),
              onChanged: (_) => setState(() {}),
            ),
          for (final c in (data!['result']?['items'] as List? ?? []).where(
            (c) => '${c['name']} ${c['sector'] ?? ''}'.toLowerCase().contains(
              search.text.toLowerCase(),
            ),
          ))
            Panel(
              '${c['name']} · ${c['fit_type'] == 'requirement_based' ? 'Approved requirement evidence' : 'Exploratory relevance'}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Sector: ${c['sector'] ?? 'Unknown'}'),
                  Text(
                    '${c['students_with_relevant_skills'] ?? 'Unknown'} students share recorded role skills · eligibility ${c['eligible_count'] ?? 'unknown'}',
                  ),
                  Text('${c['explanation']}'),
                  for (final missing in c['missing_evidence'])
                    Text('Missing: $missing'),
                  for (final s in c['sources'])
                    Text('Source: ${s['source']} · ${localTime(s['date'])}'),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () => context.go(
                          intelligenceLink(
                            companyId: c['company_prospect'] == true
                                ? null
                                : c['id'],
                            prospectId: c['company_prospect'] == true
                                ? c['id']
                                : null,
                          ),
                        ),
                        child: const Text('Review / create requirements'),
                      ),
                      TextButton(
                        onPressed: () => act(() => brief(Map.from(c))),
                        child: const Text('Company research brief'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
        if (data != null && widget.mode == 'settings') ...[
          Panel(
            'Versioned deterministic scoring',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Configuration ${data!['configuration']['configuration_version']} · ${data!['configuration']['formula_version']}',
                ),
                SelectableText(
                  const JsonEncoder.withIndent('  ')
                      .convert(data!['configuration']),
                ),
                OutlinedButton.icon(
                  onPressed: () => act(configure),
                  icon: const Icon(Icons.rule_outlined),
                  label: const Text('Review / approve configuration'),
                ),
              ],
            ),
          ),
          Panel(
            'AI integration',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data!['ai_configured'] == true
                      ? 'Trusted AI service configured; live account validation is separate.'
                      : 'AI not configured. Manual entry and deterministic matching remain available.',
                ),
                for (final s in data!['setup']) Text('$s'),
              ],
            ),
          ),
          if (data!['demo_enabled'] == true)
            OutlinedButton.icon(
              onPressed: () => act(() async {
                final r = await api.request(
                  '$intelligenceRoot/demo',
                  method: 'POST',
                  data: {},
                );
                if (mounted && context.mounted) {
                  intelligenceState['demo'] = {'student_ids': r['student_ids']};
                  toast(
                    context,
                    'Labeled demo fixtures saved. Open Hiring Requirements to review and approve them.',
                  );
                }
              }),
              icon: const Icon(Icons.science_outlined),
              label: const Text('Create / reuse labeled local demo'),
            ),
        ],
      ],
    );
  }
}

class RequirementMatchingPage extends StatefulWidget {
  final String id;
  const RequirementMatchingPage({super.key, required this.id});
  @override
  State<RequirementMatchingPage> createState() =>
      _RequirementMatchingPageState();
}

class _RequirementMatchingPageState extends State<RequirementMatchingPage> {
  Map<String, dynamic>? data, run, results, gaps;
  Map<String, dynamic> cohort = {};
  List<Map<String, dynamic>> rows = [];
  String? error, runId;
  String outcome = 'eligible', displayedOutcome = 'eligible', view = 'table';
  int page = 1;
  Map<String, dynamic> resultFilters = {};
  bool busy = false;
  Timer? timer;
  final q = TextEditingController();
  final selection = GridSelectionController();
  final hidden = <String>{};
  @override
  void initState() {
    super.initState();
    selection.addListener(changed);
    final c = intelligenceState['requirement:${widget.id}:${api.user?['id']}'];
    if (c != null) {
      cohort = Map.from(c['cohort'] ?? {});
      outcome = c['outcome'] ?? 'eligible';
      q.text = c['q'] ?? '';
      page = c['page'] ?? 1;
      hidden.addAll((c['hidden'] as List? ?? []).cast<String>());
      view = c['view'] ?? 'table';
      resultFilters = Map.from(c['result_filters'] ?? {});
      runId = c['run_id'];
    }
    if (canUseIntelligence) load();
  }

  void changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    timer?.cancel();
    selection.removeListener(changed);
    selection.dispose();
    intelligenceState['requirement:${widget.id}:${api.user?['id']}'] = {
      'cohort': cohort,
      'outcome': outcome,
      'view': view,
      'run_id': runId,
      'result_filters': resultFilters,
      'q': q.text,
      'page': page,
      'hidden': hidden.toList(),
    };
    q.dispose();
    super.dispose();
  }

  Future<void> act(Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> load() async {
    try {
      final r = await api.request(
        '$intelligenceRoot/requirements/${widget.id}',
      );
      if (!mounted || !context.mounted) return;
      setState(() => data = Map.from(r));
      if (runId == null && (r['runs'] as List).isNotEmpty) {
        runId = r['runs'][0]['id'];
      }
      if (runId != null) await poll();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> poll() async {
    try {
      final r = await api.request('$intelligenceRoot/runs/$runId');
      if (!mounted || !context.mounted) return;
      setState(() {
        run = Map.from(r);
        final history = data?['runs'] as List?;
        if (history != null) {
          data!['runs'] = [
            for (final item in history)
              if (item['id'] == r['id'])
                {...Map<String, dynamic>.from(item), ...r}
              else
                item,
          ];
        }
      });
      if (r['status'] == 'complete') {
        timer?.cancel();
        await fetch();
        final g = await api.request('$intelligenceRoot/runs/$runId/gaps');
        if (mounted) setState(() => gaps = Map.from(g));
      } else if (r['status'] == 'failed') {
        timer?.cancel();
      } else {
        timer ??= Timer.periodic(const Duration(seconds: 2), (_) => poll());
      }
    } catch (e) {
      timer?.cancel();
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> fetch({bool reset = false}) async {
    if (reset) page = 1;
    final requestedOutcome = outcome;
    final r = await api.request(
      '$intelligenceRoot/runs/$runId/results',
      query: {
        ...resultFilters,
        'outcome': requestedOutcome,
        'q': q.text,
        'page': page,
        'size': 20,
      },
    );
    if (!mounted || !context.mounted) return;
    selection.clear();
    setState(() {
      results = Map.from(r);
      displayedOutcome = requestedOutcome;
      rows = [
        for (final s in r['items'])
          {...Map<String, dynamic>.from(s), 'name': s['snapshot']['name']},
      ];
    });
  }

  Future<void> filterResults() async {
    final catalog = await api.request('$intelligenceRoot/catalog');
    if (!mounted) return;
    await showEditor(
      context,
      'Filter matching results',
      [
        FieldSpec(
          'department_id',
          'Branch',
          options: {
            '': 'Any',
            for (final d in catalog['departments'])
              '${d['id']}': '${d['name']}',
          },
        ),
        const FieldSpec('graduation_year', 'Graduation year'),
        const FieldSpec(
          'min_alignment',
          'Minimum skill alignment index (0-100)',
        ),
      ],
      resultFilters,
      (values) async {
        final next = <String, dynamic>{};
        for (final entry in values.entries) {
          if (entry.value == null || '${entry.value}'.trim().isEmpty) continue;
          next[entry.key] = entry.key == 'department_id'
              ? entry.value
              : num.parse('${entry.value}');
        }
        if (next['min_alignment'] != null &&
            (next['min_alignment'] < 0 || next['min_alignment'] > 100)) {
          throw Exception('Alignment must be 0-100');
        }
        resultFilters = next;
        await fetch(reset: true);
        return {};
      },
    );
  }

  Future<void> start() async {
    final r = await api.request(
      '$intelligenceRoot/requirements/${widget.id}/runs',
      method: 'POST',
      data: cohort,
    );
    runId = r['id'];
    timer?.cancel();
    timer = null;
    results = null;
    gaps = null;
    await load();
  }

  Future<void> approve(String action) async {
    await showEditor(
      context,
      action == 'approve'
          ? 'Approve current requirement'
          : 'Requirement status',
      const [
        FieldSpec(
          'reason',
          'Officer review / status reason',
          required: true,
          type: 'multiline',
        ),
      ],
      {},
      (v) => api.request(
        '$intelligenceRoot/requirements/${widget.id}/action',
        method: 'POST',
        data: {
          'action': action,
          'expected_version': data!['record_version'],
          'reason': v['reason'],
        },
      ),
    );
    await load();
  }

  Future<void> explain(Map r) async {
    await discoveryFilterSurface(
      context: context,
      builder: (d) => Dialog(
        child: SizedBox(
          width: 720,
          height: MediaQuery.sizeOf(d).height * .8,
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Heading(
                    '${r['snapshot']['name']}',
                    'Calculated ${intelligenceOutcomes[r['outcome']]} · alignment ${r['alignment']['score'] ?? 'qualitative only'}',
                  ),
                  Text('${r['alignment']['notice']}'),
                  for (final e in r['explanation'])
                    ListTile(
                      leading: Icon(
                        e['state'] == 'pass'
                            ? Icons.check_circle_outline
                            : e['state'] == 'fail'
                            ? Icons.cancel_outlined
                            : Icons.help_outline,
                      ),
                      title: Text('${e['rule']} · ${e['state']}'),
                      subtitle: SelectableText(
                        'Required: ${e['required']}\nStudent: ${e['student']}\n${e['reason']}${e['source'] == null ? '' : '\nConversion source: ${e['source']}'}',
                      ),
                    ),
                  const Divider(),
                  Text('Formula ${r['alignment']['formula_version']}'),
                  for (final c in (r['alignment']['components'] as Map).entries)
                    Text(
                      '${c.key}: ${c.value['matched']} / ${c.value['total']} · weight ${c.value['weight']}',
                    ),
                  for (final s in r['alignment']['skills'])
                    ListTile(
                      title: Text(
                        '${s['group']} · ${s['name']} · ${s['state']}',
                      ),
                      subtitle: Text('Evidence: ${s['evidence']}'),
                    ),
                  Wrap(
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(d),
                        child: const Text('Close'),
                      ),
                      TextButton(
                        onPressed: () {
                          Navigator.pop(d);
                          context.go('/students/${r['student_id']}');
                        },
                        child: const Text('Open authorized Student 360'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> compare() async {
    final chosen = rows.where((r) => selection.ids.contains(r['id'])).toList();
    if (chosen.length < 2 || chosen.length > 4) {
      throw Exception('Select two to four students on this page.');
    }
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Compare calculated academic / skill evidence'),
        content: SizedBox(
          width: 900,
          child: SingleChildScrollView(
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final r in chosen)
                  SizedBox(
                    width: 260,
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${r['snapshot']['name']}'),
                            intelligenceBadge(r['outcome']),
                            Text(
                              'Alignment index: ${r['alignment']['score'] ?? 'No numeric formula'}',
                            ),
                            Text(
                              'Year: ${r['snapshot']['graduation_year']} · CGPA ${r['snapshot']['degree_cgpa'] ?? 'Unknown'}',
                            ),
                            Text(
                              'Active / historical backlogs: ${r['snapshot']['active_backlogs'] ?? 'Unknown'} / ${r['snapshot']['historical_backlogs'] ?? 'Unknown'}',
                            ),
                            for (final e in r['explanation'])
                              Text('${e['rule']}: ${e['state']}'),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> saveShortlist() async {
    await showEditor(
      context,
      'Save selected eligible candidates',
      const [FieldSpec('name', 'Shortlist name', required: true)],
      {},
      (v) => api.request(
        '$intelligenceRoot/runs/$runId/shortlists',
        method: 'POST',
        data: {
          'name': v['name'],
          'student_ids': [
            for (final r in rows.where((r) => selection.ids.contains(r['id'])))
              r['student_id'],
          ],
        },
      ),
    );
    await load();
  }

  Future<void> updateShortlist(String id, {List<String>? ids}) async {
    final s = await api.request('$intelligenceRoot/shortlists/$id');
    if (!mounted || !context.mounted) return;
    final catalog = await api.request('$intelligenceRoot/catalog');
    if (!mounted || !context.mounted) return;
    if (ids == null) {
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: Text('${s['name']}${s['stale'] == true ? ' · STALE' : ''}'),
          content: SizedBox(
            width: 780,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final m in s['members'])
                    ListTile(
                      title: Text(
                        '${m['result']['snapshot']['name']} · ${intelligenceOutcomes[m['result']['outcome']]}',
                      ),
                      subtitle: Text(
                        'Manual review: ${m['member']['review_data'] ?? 'None'} · ${m['member']['removed'] == true ? 'Removed' : 'Included'}\nOverride: ${m['member']['override_reason'] ?? 'None'}',
                      ),
                      trailing: TextButton(
                        onPressed: () async {
                          Navigator.pop(d);
                          await updateShortlist(
                            id,
                            ids: ['${m['result']['student_id']}'],
                          );
                        },
                        child: const Text('Review'),
                      ),
                    ),
                  const Divider(),
                  for (final e in s['history'])
                    Text(
                      '${e['action']} · ${localTime(e['created_at'])} · ${e['detail']}',
                    ),
                ],
              ),
            ),
          ),
          actions: [
            if (api.can('companies.write') && data!['company_id'] != null)
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(d);
                  prepareOutreach(
                    context,
                    companyId: data!['company_id'],
                    requirementId: widget.id,
                    shortlistId: id,
                  );
                },
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Prepare Candidate Submission'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(d),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      return;
    }
    await showEditor(
      context,
      'Record a shortlist review / manual decision',
      [
        FieldSpec(
          'action',
          'Action',
          required: true,
          options: {
            'include': 'Include with reason',
            'remove': 'Remove with reason',
            'review': 'Needs officer review',
            if (api.can('matching.approve'))
              'select': 'Manual selection decision',
            if (api.can('matching.approve'))
              'reject': 'Manual rejection decision',
          },
        ),
        const FieldSpec(
          'reason',
          'Reason (calculated eligibility remains unchanged)',
          required: true,
          type: 'multiline',
        ),
        const FieldSpec('notes', 'Internal notes', type: 'multiline'),
        FieldSpec(
          'reviewer_id',
          'Assigned reviewer',
          options: {
            for (final u in catalog['users']) '${u['id']}': '${u['name']}',
          },
        ),
      ],
      {},
      (v) => api.request(
        '$intelligenceRoot/shortlists/$id/members',
        method: 'POST',
        data: {
          'expected_version': s['record_version'],
          'student_ids': ids,
          'action': v['action'],
          'reason': v['reason'],
          'notes': v['notes'] ?? '',
          if (v['reviewer_id'] != null && v['reviewer_id'] != '')
            'reviewer_id': v['reviewer_id'],
        },
      ),
    );
    await load();
  }

  Future<void> export() async {
    String? job;
    String format = 'xlsx';
    await showEditor(
      context,
      'Review permitted export fields',
      [
        const FieldSpec(
          'kind',
          'Export report',
          required: true,
          options: {
            'eligible': 'Eligible candidate list',
            'shortlist': 'Saved shortlist',
            'rules': 'Per-rule outcome report',
            'gaps': 'Cohort skill-gap summary',
          },
        ),
        const FieldSpec(
          'columns',
          'Included fields (comma separated)',
          required: true,
          type: 'multiline',
        ),
        const FieldSpec(
          'format',
          'Format',
          options: {'csv': 'CSV', 'xlsx': 'XLSX'},
        ),
        FieldSpec(
          'shortlist_id',
          'Shortlist (for shortlist export)',
          options: {
            for (final s in data!['shortlists']) '${s['id']}': '${s['name']}',
          },
        ),
        const FieldSpec(
          'confirmation',
          'Type EXPORT to confirm the reviewed fields',
          required: true,
        ),
      ],
      {
        'kind': 'eligible',
        'columns': 'name, student_id, outcome, alignment, requirement_version, matching_date, manual_selection, override_reason',
        'format': 'xlsx',
      },
      (v) async {
        if (v['confirmation'] != 'EXPORT') {
          throw Exception('Type EXPORT after reviewing fields.');
        }
        format = v['format'] ?? 'xlsx';
        final r = await api.request(
          '$intelligenceRoot/runs/$runId/exports',
          method: 'POST',
          data: {
            'kind': v['kind'],
            'columns': '${v['columns']}'
                .split(',')
                .map((c) => c.trim())
                .where((c) => c.isNotEmpty)
                .toList(),
            'format': format,
            if (v['shortlist_id'] != null && v['shortlist_id'] != '')
              'shortlist_id': v['shortlist_id'],
            'confirmed': true,
          },
        );
        job = r['job_id'];
        return r;
      },
    );
    if (job == null || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (d) => MatchingExportDialog(id: job!, format: format),
    );
  }

  List<GridColumnDefinition<Map<String, dynamic>>> get columns => [
    for (final e in {
      'name': 'Student',
      'roll_number': 'Student ID',
      'department': 'Branch',
      'graduation_year': 'Graduation year',
      'degree_cgpa': 'Relevant CGPA',
      'active_backlogs': 'Active backlogs',
      'outcome': 'Eligibility',
      'alignment': 'Skill alignment index',
      'missing': 'Missing / ambiguous information',
    }.entries)
      if (!hidden.contains(e.key))
        GridColumnDefinition(
          field: e.key,
          title: e.value,
          sortable: false,
          width: e.key == 'name'
              ? 230
              : e.key == 'missing'
              ? 300
              : 170,
          value: (r) => switch (e.key) {
            'outcome' => intelligenceOutcomes[r['outcome']],
            'alignment' => r['alignment']['score'] ?? 'Qualitative only',
            'missing' =>
              (r['explanation'] as List)
                  .where((c) => c['state'] == 'unknown')
                  .map((c) => c['rule'])
                  .join(', '),
            _ => r['snapshot'][e.key] ?? 'Unknown',
          },
        ),
  ];
  @override
  Widget build(BuildContext context) {
    if (!canUseIntelligence) {
      return const Center(
        child: Text('Authorized placement staff access required.'),
      );
    }
    if (data == null) {
      return PageContent(
        children: [
          if (error != null) Text(error!) else const ContentSkeleton(),
        ],
      );
    }
    final r = data!,
        c = Map<String, dynamic>.from(r['current_version']['data']);
    final narrow = MediaQuery.sizeOf(context).width < 760;
    return DefaultTabController(
      length: 5,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Heading(
                  '${r['demo'] == true ? 'DEMO · ' : ''}${r['title']}',
                  '${r['company_name']} · ${r['status']} · requirement version ${r['current_version']['number']}',
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    TextButton(
                      onPressed: () => context.go('/placement/requirements'),
                      child: const Text('Hiring Requirements'),
                    ),
                    if (api.can('companies.write'))
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () async {
                                await hiringRequirementEditor(
                                  context,
                                  initial: r,
                                );
                                if (mounted) await load();
                              },
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Edit · new draft version'),
                      ),
                    if (api.can('matching.approve')) ...[
                      if (r['status'] != 'approved')
                        FilledButton.icon(
                          onPressed: busy
                              ? null
                              : () => act(() => approve('approve')),
                          icon: const Icon(Icons.fact_check_outlined),
                          label: const Text('Approve current criteria'),
                        ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => act(
                                () => approve(
                                  r['status'] == 'closed' ? 'reopen' : 'close',
                                ),
                              ),
                        child: Text(
                          r['status'] == 'closed'
                              ? 'Reopen draft'
                              : 'Close requirement',
                        ),
                      ),
                    ],
                    if (r['company_id'] != null)
                      TextButton(
                        onPressed: () =>
                            context.go('/companies/${r['company_id']}'),
                        child: const Text('Company'),
                      ),
                    if (r['company_prospect_id'] != null)
                      TextButton(
                        onPressed: () => context.go(
                          '/companies/prospects/${r['company_prospect_id']}',
                        ),
                        child: const Text('Company Prospect'),
                      ),
                  ],
                ),
                if (busy) const LinearProgressIndicator(),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Overview'),
              Tab(text: 'Eligibility Rules'),
              Tab(text: 'Matching Students'),
              Tab(text: 'Skill Gaps'),
              Tab(text: 'Sources & History'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                PageContent(
                  children: [
                    Panel(
                      'Role and hiring evidence',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final key in [
                            'role_title',
                            'description',
                            'hiring_type',
                            'location',
                            'work_mode',
                            'compensation_min',
                            'compensation_max',
                            'compensation_currency',
                            'compensation_period',
                            'deadline',
                            'timezone',
                            'openings',
                          ])
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: SelectableText(
                                '${fieldLabel(key)}: ${discoveryValue(c[key])}',
                              ),
                            ),
                          Text('Owner: ${r['owner_id']}'),
                          const Text(
                            'Unspecified compensation, openings and hiring criteria remain unknown.',
                          ),
                        ],
                      ),
                    ),
                    Panel(
                      'Saved shortlists',
                      child: Column(
                        children: [
                          for (final s in r['shortlists'])
                            ListTile(
                              title: Text('${s['name']}'),
                              onTap: () => act(() => updateShortlist(s['id'])),
                            ),
                          if ((r['shortlists'] as List).isEmpty)
                            const Text(
                              'Run approved matching, select eligible results, and save a shortlist. No messages will be sent.',
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                PageContent(
                  children: [
                    const Text(
                      'Deterministic mandatory rules govern eligibility. An alignment score cannot override a failed rule.',
                    ),
                    for (final key in [
                      'graduation_years',
                      'course_ids',
                      'department_ids',
                      'academics',
                      'required_semesters',
                      'active_backlog_limit',
                      'historical_backlog_limit',
                      'required_skills',
                      'additional_rules',
                      'ambiguities',
                      'open_eligibility',
                    ])
                      Panel(
                        fieldLabel(key),
                        child: SelectableText(
                          const JsonEncoder.withIndent('  ').convert(c[key]),
                        ),
                      ),
                    OutlinedButton(
                      onPressed: () => context.go('/criteria'),
                      child: const Text('Existing eligibility rule workspace'),
                    ),
                  ],
                ),
                PageContent(
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () => act(() async {
                                  final selected = await intelligenceCohort(
                                    context,
                                    initial: cohort,
                                  );
                                  if (selected != null && mounted) {
                                    setState(() => cohort = selected);
                                  }
                                }),
                          icon: const Icon(Icons.filter_alt_outlined),
                          label: const Text('Choose cohort'),
                        ),
                        if (cohort.isNotEmpty)
                          TextButton(
                            onPressed: () => setState(() => cohort = {}),
                            child: const Text('Clear cohort'),
                          ),
                        if (intelligenceState['demo'] != null &&
                            r['demo'] == true)
                          TextButton(
                            onPressed: () => setState(
                              () => cohort = {
                                'student_ids':
                                    intelligenceState['demo']!['student_ids'],
                              },
                            ),
                            child: const Text('Use labeled demo cohort'),
                          ),
                        if (api.can('matching.run'))
                          FilledButton.icon(
                            onPressed: busy || r['status'] != 'approved'
                                ? null
                                : () => act(start),
                            icon: const Icon(Icons.play_arrow_outlined),
                            label: const Text('Run / recompute matching'),
                          ),
                      ],
                    ),
                    Text('Cohort: ${intelligenceCohortLabel(cohort)}'),
                    const SizedBox(height: 12),
                    if ((r['runs'] as List).isNotEmpty)
                      DropdownButtonFormField<String>(
                        initialValue:
                            (r['runs'] as List).any((x) => x['id'] == runId)
                            ? runId
                            : null,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Stored run history',
                        ),
                        items: [
                          for (final item in r['runs'])
                            DropdownMenuItem(
                              value: '${item['id']}',
                              child: Text(
                                '${localTime(item['created_at'])} - ${item['status']} - ${item['id']}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (id) {
                          if (id != null) {
                            act(() async {
                              runId = id;
                              results = null;
                              gaps = null;
                              await poll();
                            });
                          }
                        },
                      ),
                    if (run != null) ...[
                      Text(
                        'Background run: ${run!['status']} · ${run!['progress']} processed · ${run!['counts']}',
                      ),
                      if (run!['stale'] == true)
                        const Text(
                          'STALE · requirement, taxonomy/scoring or student inputs changed. Explicitly recompute before shortlist/export.',
                        ),
                      if (run!['error'] != null) Text('${run!['error']}'),
                    ],
                    if (results == null)
                      const Text(
                        'No completed matching results. Approve the current requirement and run matching for a selected cohort.',
                      ),
                    if (results != null) ...[
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final e in intelligenceOutcomes.entries)
                            ChoiceChip(
                              label: Text(e.value),
                              selected: outcome == e.key,
                              onSelected: (_) {
                                if (busy) return;
                                outcome = e.key;
                                act(() => fetch(reset: true));
                              },
                            ),
                          SizedBox(
                            width: narrow ? double.infinity : 260,
                            child: TextField(
                              controller: q,
                              decoration: const InputDecoration(
                                labelText: 'Search name / student ID',
                              ),
                              onSubmitted: (_) => act(() => fetch(reset: true)),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => act(filterResults),
                            icon: const Icon(Icons.filter_alt_outlined),
                            label: Text(
                              'Result filters (${resultFilters.length})',
                            ),
                          ),
                          if (resultFilters.isNotEmpty)
                            TextButton(
                              onPressed: () => act(() async {
                                resultFilters = {};
                                await fetch(reset: true);
                              }),
                              child: const Text('Clear filters'),
                            ),
                          IconButton(
                            tooltip: 'Table view',
                            onPressed: () => setState(() => view = 'table'),
                            icon: const Icon(Icons.table_rows_outlined),
                          ),
                          IconButton(
                            tooltip: 'Card view',
                            onPressed: () => setState(() => view = 'cards'),
                            icon: const Icon(Icons.grid_view_outlined),
                          ),
                          PopupMenuButton<String>(
                            tooltip: 'Column visibility',
                            itemBuilder: (_) => [
                              for (final k in [
                                'name',
                                'roll_number',
                                'department',
                                'graduation_year',
                                'degree_cgpa',
                                'active_backlogs',
                                'outcome',
                                'alignment',
                                'missing',
                              ])
                                CheckedPopupMenuItem(
                                  value: k,
                                  checked: !hidden.contains(k),
                                  child: Text(fieldLabel(k)),
                                ),
                            ],
                            onSelected: (v) => setState(
                              () => hidden.contains(v)
                                  ? hidden.remove(v)
                                  : hidden.add(v),
                            ),
                            child: const Padding(
                              padding: EdgeInsets.all(8),
                              child: Text('Columns'),
                            ),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Text(
                            '${results!['total']} ${intelligenceOutcomes[displayedOutcome]} · page $page',
                          ),
                          if (selection.count > 0) ...[
                            Text('${selection.count} selected on this page'),
                            TextButton(
                              onPressed: () => act(compare),
                              child: const Text('Compare selected'),
                            ),
                            if (api.can('companies.write'))
                              TextButton(
                                onPressed: () => act(saveShortlist),
                                child: const Text('Save eligible shortlist'),
                              ),
                            for (final s in r['shortlists'])
                              TextButton(
                                onPressed: () => act(
                                  () => updateShortlist(
                                    s['id'],
                                    ids: [
                                      for (final row in rows.where(
                                        (x) => selection.ids.contains(x['id']),
                                      ))
                                        '${row['student_id']}',
                                    ],
                                  ),
                                ),
                                child: Text('Review in ${s['name']}'),
                              ),
                          ],
                          if (api.can('matching.export'))
                            OutlinedButton.icon(
                              onPressed: () => act(export),
                              icon: const Icon(Icons.download_outlined),
                              label: const Text('Review export'),
                            ),
                        ],
                      ),
                      if (rows.isEmpty)
                        const Text(
                          'No students in this outcome/filter. Other outcomes remain separately available.',
                        ),
                      if (rows.isNotEmpty && view == 'table' && !narrow)
                        PlacementDataGrid<Map<String, dynamic>>(
                          adapter: HttpGridDataSourceAdapter(
                            'placement-matching',
                          ),
                          embedded: true,
                          columns: columns,
                          selectionController: selection,
                          controlledPage: GridPage(
                            rows: rows,
                            columns: columns,
                            total: rows.length,
                            population: rows.length,
                            title: 'Calculated student matches',
                            exportAllowed: false,
                          ),
                          permissions: const GridPermissionPolicy(),
                          onPreview: explain,
                          onControlledReload: () => fetch(),
                        ),
                      if (view == 'cards' || narrow)
                        for (final s in rows)
                          Card(
                            child: ListTile(
                              leading: Checkbox(
                                value: selection.ids.contains(s['id']),
                                onChanged: (v) => selection.toggle(
                                  s['id'],
                                  v ?? false,
                                  rows.indexOf(s),
                                  [for (final row in rows) '${row['id']}'],
                                ),
                              ),
                              title: Text('${s['snapshot']['name']}'),
                              subtitle: Text(
                                '${intelligenceOutcomes[s['outcome']]} · skill index ${s['alignment']['score'] ?? 'qualitative'}\nUnknown criteria: ${(s['explanation'] as List).where((e) => e['state'] == 'unknown').length}',
                              ),
                              isThreeLine: true,
                              onTap: () => explain(s),
                            ),
                          ),
                      Wrap(
                        children: [
                          TextButton(
                            onPressed: page > 1
                                ? () => act(() async {
                                    page--;
                                    await fetch();
                                  })
                                : null,
                            child: const Text('Previous'),
                          ),
                          TextButton(
                            onPressed: page * 20 < (results!['total'] as int)
                                ? () => act(() async {
                                    page++;
                                    await fetch();
                                  })
                                : null,
                            child: const Text('Next'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
                PageContent(
                  children: [
                    if (gaps == null)
                      const Text(
                        'Complete a matching run to inspect skill evidence coverage.',
                      ),
                    if (gaps != null) ...[
                      Text('${gaps!['notice']}'),
                      for (final s in gaps!['skills'])
                        Panel(
                          '${s['group']} · ${s['name']}',
                          child: Semantics(
                            container: true,
                            explicitChildNodes: true,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Semantics(
                                  label:
                                      '${s['supported']} of ${s['total']} have supported evidence',
                                  child: LinearProgressIndicator(
                                    value: s['total'] == 0
                                        ? 0
                                        : s['supported'] / s['total'],
                                  ),
                                ),
                                Text(
                                  '${s['declared_or_better']} declared or better · ${s['supported']} supported · ${s['unknown']} unknown · ${s['total']} evaluated',
                                ),
                                TextButton(
                                  onPressed: () => showDialog<void>(
                                    context: context,
                                    builder: (_) => MatchingGapDialog(
                                      runId: runId!,
                                      name: '${s['name']}',
                                      group: '${s['group']}',
                                    ),
                                  ),
                                  child: const Text(
                                    'Inspect contributing records',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      for (final b in gaps!['blockers'])
                        ListTile(
                          title: Text('${b['rule']} · ${b['state']}'),
                          trailing: Text('${b['count']}'),
                        ),
                      OutlinedButton.icon(
                        onPressed: () => act(() async {
                          final s = await api.request(
                            '$intelligenceRoot/runs/$runId/learning-suggestions',
                            method: 'POST',
                            data: {},
                          );
                          if (!mounted || !context.mounted) return;
                          await showDialog<void>(
                            context: context,
                            builder: (d) => AlertDialog(
                              title: const Text(
                                'AI learning / assessment suggestions',
                              ),
                              content: SingleChildScrollView(
                                child: Text(
                                  const JsonEncoder.withIndent('  ').convert(s),
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(d),
                                  child: const Text('Close'),
                                ),
                              ],
                            ),
                          );
                        }),
                        icon: const Icon(Icons.auto_awesome_outlined),
                        label: const Text(
                          'Suggest learning topics (optional AI)',
                        ),
                      ),
                    ],
                  ],
                ),
                PageContent(
                  children: [
                    for (final s in r['sources'])
                      Panel(
                        '${s['name']}${s['demo'] == true ? ' · DEMO fixture' : ''}',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Extraction: ${s['extraction_version'] ?? 'manual text'} · source hash ${s['digest']}',
                            ),
                            SelectableText('${s['text']}'),
                            if (s['proposal'] != null)
                              SelectableText(
                                const JsonEncoder.withIndent('  ')
                                    .convert(s['proposal']),
                              ),
                          ],
                        ),
                      ),
                    for (final v in r['versions'])
                      Panel(
                        'Requirement version ${v['number']}',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              v['approved_at'] == null
                                  ? 'Draft · not used for matching'
                                  : 'Approved ${localTime(v['approved_at'])} by ${v['approved_by']}',
                            ),
                            Text('Corrections: ${v['corrections']}'),
                          ],
                        ),
                      ),
                    for (final e in r['activity'])
                      ListTile(
                        title: Text('${e['kind']}'),
                        subtitle: Text(
                          '${localTime(e['created_at'])} · ${e['detail']}',
                        ),
                      ),
                    OutlinedButton.icon(
                      onPressed: () => act(() async {
                        final p = await api.request(
                          '$intelligenceRoot/semantic-suggestions',
                          method: 'POST',
                          data: {'requirement_id': widget.id},
                        );
                        if (!mounted || !context.mounted) return;
                        await showDialog<void>(
                          context: context,
                          builder: (d) => AlertDialog(
                            title: const Text(
                              'Semantic skill suggestions · not applied',
                            ),
                            content: SingleChildScrollView(
                              child: Text(
                                const JsonEncoder.withIndent('  ').convert(p),
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(d),
                                child: const Text('Close'),
                              ),
                            ],
                          ),
                        );
                      }),
                      icon: const Icon(Icons.auto_awesome_outlined),
                      label: const Text(
                        'Propose semantic skill aliases (optional AI)',
                      ),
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
}

class MatchingExportDialog extends StatefulWidget {
  final String id, format;
  const MatchingExportDialog({
    super.key,
    required this.id,
    required this.format,
  });
  @override
  State<MatchingExportDialog> createState() => _MatchingExportDialogState();
}

class MatchingGapDialog extends StatefulWidget {
  final String runId, name, group;
  const MatchingGapDialog({
    super.key,
    required this.runId,
    required this.name,
    required this.group,
  });
  @override
  State<MatchingGapDialog> createState() => _MatchingGapDialogState();
}

class _MatchingGapDialogState extends State<MatchingGapDialog> {
  Map? data;
  String? error;
  int page = 1;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final r = await api.request(
        '$intelligenceRoot/runs/${widget.runId}/gap-records',
        query: {'name': widget.name, 'group': widget.group, 'page': page},
      );
      if (mounted) setState(() => data = Map.from(r));
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Missing / unconfirmed evidence: ${widget.name}'),
    content: SizedBox(
      width: 550,
      height: 400,
      child: error != null
          ? Text(error!)
          : data == null
          ? const ContentSkeleton()
          : ListView(
              children: [
                Text('${data!['total']} contributing records - page $page'),
                for (final r in data!['items'])
                  ListTile(
                    title: Text('${r['name']}'),
                    subtitle: Text('${r['student_id']}'),
                    onTap: () {
                      Navigator.pop(context);
                      context.go('/students/${r['student_id']}');
                    },
                  ),
              ],
            ),
    ),
    actions: [
      TextButton(
        onPressed: page > 1
            ? () {
                page--;
                load();
              }
            : null,
        child: const Text('Previous'),
      ),
      TextButton(
        onPressed: data != null && page * 50 < (data!['total'] as int)
            ? () {
                page++;
                load();
              }
            : null,
        child: const Text('Next'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}

class _MatchingExportDialogState extends State<MatchingExportDialog> {
  String state = 'queued';
  String? error;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    poll();
    timer = Timer.periodic(const Duration(seconds: 2), (_) => poll());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> poll() async {
    try {
      final r = await api.request('/v1/operations/exports');
      final jobs = (r['items'] as List).cast<Map>();
      final job = jobs.firstWhere(
        (j) => j['id'] == widget.id,
        orElse: () => {},
      );
      if (mounted) setState(() => state = '${job['status'] ?? 'queued'}');
      if (['ready', 'failed', 'expired'].contains(state)) timer?.cancel();
    } catch (e) {
      timer?.cancel();
      if (mounted) setState(() => error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Private matching export'),
    content: Text(
      error ?? 'Status: $state. No external sharing or notifications are sent.',
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
      FilledButton.icon(
        onPressed: state != 'ready'
            ? null
            : () async {
                try {
                  final bytes = await api.request(
                    '/v1/operations/exports/${widget.id}/download',
                    responseType: ResponseType.bytes,
                  );
                  await saveDownload(
                    List<int>.from(bytes),
                    'placement-matching.${widget.format}',
                  );
                } catch (e) {
                  if (mounted) setState(() => error = errorText(e));
                }
              },
        icon: const Icon(Icons.download),
        label: const Text('Download'),
      ),
    ],
  );
}
