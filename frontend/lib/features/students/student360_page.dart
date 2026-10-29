part of '../../main.dart';

class AcademicReviewPage extends StatefulWidget {
  const AcademicReviewPage({super.key});
  @override
  State<AcademicReviewPage> createState() => _AcademicReviewPageState();
}

class _AcademicReviewPageState extends State<AcademicReviewPage> {
  String query = '', status = 'pending';
  int page = 1, revision = 0;
  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey('$query:$status:$page:$revision'),
    path:
        '/v1/student-academic-review?${Uri(queryParameters: {'q': query, 'verification': status, 'page': '$page'}).query}',
    builder: (data, _) => PageContent(
      children: [
        const Heading(
          'Academic review',
          'Review semester results and open complete subject, attempt and backlog records.',
        ),
        Panel(
          'Find records',
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 300,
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
              for (final value in ['pending', 'verified', 'rejected', ''])
                ChoiceChip(
                  label: Text(
                    value.isEmpty ? 'All results' : fieldLabel(value),
                  ),
                  selected: status == value,
                  onSelected: (_) => setState(() {
                    status = value;
                    page = 1;
                  }),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Panel(
          'Semester records · ${data['total']}',
          child: Column(
            children: [
              if ((data['items'] as List).isEmpty)
                const Empty(
                  'No matching semester records',
                  'Change the filters or add degree and semester records in Student 360.',
                ),
              for (final row in data['items'])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${row['student']['full_name']} · ${row['student']['roll_number']}',
                  ),
                  subtitle: Text(
                    'Semester ${row['semester']['number']} · ${row['semester']['academic_year']}\nSGPA ${row['semester']['sgpa'] ?? 'Not recorded'} · ${row['semester']['verification']}',
                  ),
                  isThreeLine: true,
                  onTap: () => context.go(
                    '/students/${row['student']['id']}?section=academic-overview',
                  ),
                  trailing:
                      data['can_verify'] == true &&
                          row['semester']['verification'] != 'verified'
                      ? TextButton(
                          onPressed: () async {
                            try {
                              await api.request(
                                '/v1/students/${row['student']['id']}/semesters/${row['semester']['id']}/verify?expected_version=${row['semester']['record_version']}',
                                method: 'POST',
                              );
                              if (mounted) setState(() => revision++);
                            } catch (e) {
                              if (context.mounted) toast(context, errorText(e));
                            }
                          },
                          child: const Text('Verify'),
                        )
                      : const Icon(Icons.chevron_right),
                ),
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
      ],
    ),
  );
}

String fieldLabel(String key) => key
    .replaceAll('_', ' ')
    .replaceAll('-', ' ')
    .split(' ')
    .map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1))
    .join(' ');
const studentGroups = {
  'Profile': [
    'master',
    'contacts',
    'guardians',
    'emergency-contacts',
    'addresses',
  ],
  'Academics': [
    'academic-overview',
    'qualifications',
    'degrees',
    'semesters',
    'subjects',
    'attempts',
    'backlogs',
    'academic-gaps',
  ],
  'Professional': [
    'skills',
    'certifications',
    'projects',
    'project-members',
    'internships',
    'work-experience',
    'languages',
    'achievements',
    'extracurricular-activities',
    'training',
  ],
  'Documents': ['documents'],
  'Placement': ['placement-history'],
  'Activity': ['activity'],
  'Corrections': ['correction-requests'],
};

class Student360Page extends StatefulWidget {
  final String id;
  final String initialSection;
  const Student360Page({
    super.key,
    required this.id,
    this.initialSection = 'master',
  });
  @override
  State<Student360Page> createState() => _Student360PageState();
}

class _Student360PageState extends State<Student360Page> {
  String group = 'Profile', section = 'master';
  int page = 1, revision = 0;
  String sectionQuery = '', sectionSort = 'created_at', verificationFilter = '';
  String get base => '/v1/students/${widget.id}';
  @override
  void initState() {
    super.initState();
    for (final entry in studentGroups.entries) {
      if (entry.value.contains(widget.initialSection)) {
        group = entry.key;
        section = widget.initialSection;
        break;
      }
    }
  }

  void reload() => setState(() {
    revision++;
  });
  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey('${widget.id}:$revision'),
    path: '$base/360',
    builder: (overview, _) => Remote(
      path: '/v1/student-schema',
      builder: (schema, _) {
        final student = overview['student'];
        final summaries = overview['academic_summaries'] as List;
        final allowed = List<String>.from(
          overview['permissions'][section] ?? [],
        );
        final officer = overview['is_officer'] == true;
        return PageContent(
          children: [
            Wrap(
              spacing: 12,
              children: [
                TextButton.icon(
                  onPressed: () =>
                      context.go(api.can('students.read') ? '/students' : '/'),
                  icon: const Icon(Icons.arrow_back, size: 16),
                  label: const Text('Workspace'),
                ),
                if (officer)
                  TextButton.icon(
                    onPressed: () => context.go('/settings/student360'),
                    icon: const Icon(Icons.tune, size: 16),
                    label: const Text('Policies & data tools'),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Wrap(
                  spacing: 24,
                  runSpacing: 20,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StudentPhoto(
                      studentId: widget.id,
                      version: student['record_version'],
                      hasPhoto: student['profile_photo_reference'] != null,
                    ),
                    SizedBox(
                      width: 300,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            student['full_name'],
                            style: Theme.of(context).textTheme.headlineMedium,
                          ),
                          const SizedBox(height: 9),
                          SelectableText(
                            '${student['student_code']}  ·  ${student['roll_number']}',
                            style: const TextStyle(color: muted),
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              Status(student['student_status']),
                              Status(
                                student['profile_verification_status'] ??
                                    'pending',
                              ),
                              if (!officer) const Status('Protected records'),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Info(
                      'Profile completeness',
                      '${overview['profile_completeness']}%',
                    ),
                    Info(
                      'Computed CGPA',
                      summaries.isEmpty || summaries.first['cgpa'] == null
                          ? 'Not computed'
                          : '${summaries.first['cgpa']} / ${summaries.first['scale']}',
                    ),
                    Info(
                      'Active / historical backlogs',
                      summaries.isEmpty
                          ? 'Not recorded'
                          : '${summaries.first['active_backlogs']} / ${summaries.first['historical_backlogs']}',
                    ),
                    if (officer)
                      TextButton.icon(
                        onPressed: () async {
                          final picked = await FilePicker.pickFile(
                            type: FileType.custom,
                            allowedExtensions: ['png', 'jpg', 'jpeg'],
                          );
                          if (picked == null) {
                            return;
                          }
                          final bytes = await picked.readAsBytes();
                          try {
                            await api.request(
                              '$base/photo',
                              method: 'POST',
                              data: FormData.fromMap({
                                'expected_version': student['record_version'],
                                'file': MultipartFile.fromBytes(
                                  bytes,
                                  filename: picked.name,
                                  contentType: DioMediaType.parse(
                                    picked.extension == 'png'
                                        ? 'image/png'
                                        : 'image/jpeg',
                                  ),
                                ),
                              }),
                            );
                            reload();
                          } catch (e) {
                            if (context.mounted) {
                              toast(context, errorText(e));
                            }
                          }
                        },
                        icon: const Icon(Icons.add_a_photo_outlined),
                        label: const Text('Photo'),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: studentGroups.keys
                    .map(
                      (key) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(key),
                          selected: group == key,
                          showCheckmark: false,
                          onSelected: (_) => setState(() {
                            group = key;
                            section = studentGroups[key]!.first;
                            page = 1;
                            sectionQuery = '';
                            sectionSort = 'created_at';
                            verificationFilter = '';
                          }),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ),
            if (studentGroups[group]!.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: studentGroups[group]!
                      .map(
                        (key) => ActionChip(
                          backgroundColor: section == key
                              ? const Color(0xFFE5EDFF)
                              : Colors.white,
                          label: Text(
                            '${fieldLabel(key)}${overview['section_counts'][key] != null ? ' · ${overview['section_counts'][key]}' : ''}',
                            style: TextStyle(
                              color: section == key ? blue : muted,
                            ),
                          ),
                          onPressed: () => setState(() {
                            section = key;
                            page = 1;
                            sectionQuery = '';
                            sectionSort = 'created_at';
                            verificationFilter = '';
                          }),
                        ),
                      )
                      .toList(),
                ),
              ),
            const SizedBox(height: 20),
            if (section == 'master')
              Panel(
                'Identity & admissions',
                trailing: allowed.isNotEmpty
                    ? TextButton.icon(
                        onPressed: () async {
                          if (await editStudentRecord(
                            context,
                            widget.id,
                            'master',
                            schema,
                            student,
                            allowed,
                          )) {
                            reload();
                          }
                        },
                        icon: const Icon(Icons.edit_outlined, size: 16),
                        label: const Text('Edit'),
                      )
                    : null,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 24,
                      runSpacing: 20,
                      children:
                          (schema['sections']['master']['schema']['properties']
                                  as Map)
                              .keys
                              .where((k) => student[k] != null)
                              .map<Widget>(
                                (key) => Info(
                                  fieldLabel(key),
                                  '${overview['reference_labels']?[key] ?? student[key]}',
                                ),
                              )
                              .toList(),
                    ),
                    const SizedBox(height: 20),
                    if (officer &&
                        student['profile_verification_status'] != 'verified')
                      FilledButton.icon(
                        onPressed: () => action(
                          '$base/master/${widget.id}/verify?expected_version=${student['record_version']}',
                        ),
                        icon: const Icon(Icons.verified_outlined),
                        label: const Text('Verify identity'),
                      ),
                    if (!officer)
                      Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: TextButton.icon(
                          onPressed: () =>
                              correction(schema, 'master', student),
                          icon: const Icon(Icons.edit_note),
                          label: const Text('Request a correction'),
                        ),
                      ),
                  ],
                ),
              ),
            if (section == 'academic-overview')
              Remote(
                path: '$base/academics',
                builder: (data, _) => Column(
                  children: [
                    if ((data['summaries'] as List).isEmpty)
                      const Panel(
                        'Academic progress',
                        child: Empty(
                          'No degree enrollment recorded',
                          'Create an enrollment with an approved grading scheme before entering semester subjects.',
                        ),
                      ),
                    for (final summary in data['summaries'])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Panel(
                          summary['university'],
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 24,
                                runSpacing: 20,
                                children: [
                                  Info(
                                    'CGPA',
                                    '${summary['cgpa'] ?? 'Unknown'} / ${summary['scale']}',
                                  ),
                                  Info(
                                    'Percentage',
                                    '${summary['percentage'] ?? 'No conversion policy'}',
                                  ),
                                  Info(
                                    'Credits earned / attempted',
                                    '${summary['earned_credits']} / ${summary['attempted_credits']}',
                                  ),
                                  Info(
                                    'Semesters recorded',
                                    '${summary['recorded_semesters']} / ${summary['expected_semesters']}',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),
                              Text(
                                summary['calculation'],
                                style: const TextStyle(
                                  color: muted,
                                  fontSize: 12,
                                ),
                              ),
                              for (final semester
                                  in summary['semester_summaries'] ?? [])
                                ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    'Semester ${semester['number']} · Computed SGPA ${semester['sgpa'] ?? 'Not computed'}',
                                  ),
                                  subtitle: Text(
                                    '${semester['earned_credits']} / ${semester['credits']} credits · ${semester['subjects_with_results']} of ${semester['subjects_recorded']} subjects have results',
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    Panel(
                      'Semester progress',
                      child: Column(
                        children: (data['semesters'] as List)
                            .map<Widget>(
                              (s) => ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: CircleAvatar(
                                  child: Text('${s['number']}'),
                                ),
                                title: Text(
                                  'Semester ${s['number']} · ${s['academic_year']}',
                                ),
                                subtitle: Text(
                                  'SGPA ${s['sgpa'] ?? 'Unknown'} · ${s['earned_credits']} credits',
                                ),
                                trailing: Status(s['verification']),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ],
                ),
              ),
            if (section == 'documents')
              Student360Documents(studentId: widget.id, officer: officer),
            if (section == 'placement-history')
              Remote(
                path: '$base/placement-history',
                builder: (data, _) => Panel(
                  'Placement journey',
                  child: Column(
                    children: [
                      Wrap(
                        spacing: 20,
                        runSpacing: 20,
                        children: (data['metrics'] as Map).entries
                            .map<Widget>(
                              (e) => Info(fieldLabel(e.key), '${e.value}'),
                            )
                            .toList(),
                      ),
                      if ((data['applications'] as List).isEmpty)
                        const Empty(
                          'No recruitment participation yet',
                          'Counts are derived from persisted applications, attendance, offers and joining records.',
                        ),
                      for (final collection in [
                        'applications',
                        'interviews',
                        'assessments',
                        'offers',
                      ])
                        if ((data[collection] as List? ?? []).isNotEmpty)
                          ExpansionTile(
                            title: Text(fieldLabel(collection)),
                            children: [
                              for (final row in data[collection])
                                ListTile(
                                  title: Text(
                                    '${row['company_name'] ?? row['title'] ?? fieldLabel(collection)} · ${row['job_title'] ?? ''}',
                                  ),
                                  subtitle: Text(
                                    collection == 'applications'
                                        ? '${row['drive_title']}\nApplied ${row['applied_at']} · ${row['status']}'
                                        : collection == 'interviews'
                                        ? '${row['scheduled_at']}\nAttendance: ${row['attendance']} · Result: ${row['result'] ?? 'Pending'}'
                                        : collection == 'offers'
                                        ? '${row['currency']} ${row['annual_ctc']} · ${row['offered_at']}\nDecision: ${row['decision']} · Joining: ${row['joining_status']}'
                                        : 'Score: ${row['score'] ?? 'Pending'} / ${row['maximum_score']}',
                                  ),
                                  isThreeLine: collection != 'assessments',
                                ),
                            ],
                          ),
                    ],
                  ),
                ),
              ),
            if (section == 'backlogs')
              Remote(
                path: '$base/backlogs',
                builder: (data, _) => Panel(
                  'Subject-wise backlog timeline',
                  child: (data['items'] as List).isEmpty
                      ? const Empty(
                          'No backlog history recorded',
                          'Failed attempts are preserved after supplementary clearance.',
                        )
                      : Column(
                          children: (data['items'] as List)
                              .map<Widget>(
                                (row) => ExpansionTile(
                                  title: Text(
                                    '${row['subject_code']} · ${row['subject_name']}',
                                  ),
                                  subtitle: Text(
                                    '${row['number_of_attempts']} attempts · ${row['active'] ? 'Active' : 'Cleared ${row['clearance_date']}'}',
                                  ),
                                  children: (row['attempts'] as List)
                                      .map<Widget>(
                                        (a) => ListTile(
                                          title: Text(
                                            'Attempt ${a['attempt_number']} · ${a['exam_date']}',
                                          ),
                                          trailing: Status(a['result_status']),
                                        ),
                                      )
                                      .toList(),
                                ),
                              )
                              .toList(),
                        ),
                ),
              ),
            if (section == 'activity')
              Remote(
                path: '$base/activity?page=$page',
                builder: (data, _) => Panel(
                  'Student change history',
                  child: Column(
                    children: [
                      for (final row in data['items'])
                        ExpansionTile(
                          title: Text(
                            '${fieldLabel(row['section'])} · ${row['action']}',
                          ),
                          subtitle: Text('${row['created_at']}'),
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: SelectableText(
                                const JsonEncoder.withIndent('  ').convert(
                                  row['after_values'] ??
                                      {'changed_fields': row['changed_fields']},
                                ),
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                      pager(data['total']),
                    ],
                  ),
                ),
              ),
            if (section == 'correction-requests')
              Remote(
                path: '$base/correction-requests',
                builder: (data, _) => Panel(
                  'Correction requests',
                  child: (data['items'] as List).isEmpty
                      ? const Empty(
                          'No correction requests',
                          'Use Request a correction on an inaccurate protected record.',
                        )
                      : Column(
                          children: (data['items'] as List)
                              .map<Widget>(
                                (row) => ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    '${fieldLabel(row['section'])} · ${fieldLabel(row['field'])}',
                                  ),
                                  subtitle: Text(
                                    '${row['reason']}\nProposed: ${row['proposed_value']['value']}',
                                  ),
                                  isThreeLine: true,
                                  trailing:
                                      officer && row['status'] == 'pending'
                                      ? TextButton(
                                          onPressed: () async {
                                            if (await showEditor(
                                              context,
                                              'Review correction',
                                              const [
                                                FieldSpec(
                                                  'decision',
                                                  'Decision',
                                                  required: true,
                                                  options: {
                                                    'approved':
                                                        'Approve and apply',
                                                    'rejected': 'Reject',
                                                  },
                                                ),
                                                FieldSpec(
                                                  'notes',
                                                  'Review notes',
                                                  required: true,
                                                  type: 'multiline',
                                                ),
                                              ],
                                              {},
                                              (values) => api.request(
                                                '/v1/correction-requests/${row['id']}/review',
                                                method: 'POST',
                                                data: values,
                                              ),
                                            )) {
                                              reload();
                                            }
                                          },
                                          child: const Text('Review'),
                                        )
                                      : Status(row['status']),
                                ),
                              )
                              .toList(),
                        ),
                ),
              ),
            if (schema['sections'].containsKey(section) && section != 'master')
              Remote(
                key: ValueKey(
                  '$section:$page:$sectionQuery:$sectionSort:$verificationFilter',
                ),
                path:
                    '$base/$section?${Uri(queryParameters: {'page': '$page', 'q': sectionQuery, 'sort': sectionSort, 'verification': verificationFilter}).query}',
                builder: (data, _) => Panel(
                  fieldLabel(section),
                  trailing: allowed.isNotEmpty
                      ? TextButton.icon(
                          onPressed: () async {
                            if (await editStudentRecord(
                              context,
                              widget.id,
                              section,
                              schema,
                              null,
                              allowed,
                            )) {
                              reload();
                            }
                          },
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Add record'),
                        )
                      : null,
                  child: Column(
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: [
                          SizedBox(
                            width: 260,
                            child: TextFormField(
                              key: ValueKey('search-$section-$sectionQuery'),
                              initialValue: sectionQuery,
                              decoration: const InputDecoration(
                                labelText: 'Search this section',
                                prefixIcon: Icon(Icons.search),
                              ),
                              onFieldSubmitted: (value) => setState(() {
                                sectionQuery = value;
                                page = 1;
                              }),
                            ),
                          ),
                          SizedBox(
                            width: 220,
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: sectionSort,
                              decoration: const InputDecoration(
                                labelText: 'Sort records',
                              ),
                              items:
                                  <String>{
                                        'created_at',
                                        '-created_at',
                                        ...((schema['sections'][section]['schema']['properties']
                                                as Map)
                                            .keys
                                            .cast<String>()
                                            .where(
                                              (key) => !key.endsWith('_id'),
                                            )),
                                      }
                                      .map(
                                        (key) => DropdownMenuItem(
                                          value: key,
                                          child: Text(
                                            key == '-created_at'
                                                ? 'Newest first'
                                                : fieldLabel(key),
                                          ),
                                        ),
                                      )
                                      .toList(),
                              onChanged: (value) => setState(() {
                                sectionSort = value!;
                                page = 1;
                              }),
                            ),
                          ),
                          if (![
                            'contacts',
                            'guardians',
                            'addresses',
                            'emergency-contacts',
                            'subjects',
                            'project-members',
                          ].contains(section))
                            SizedBox(
                              width: 180,
                              child: DropdownButtonFormField<String>(
                                isExpanded: true,
                                initialValue: verificationFilter,
                                decoration: const InputDecoration(
                                  labelText: 'Verification',
                                ),
                                items: ['', 'pending', 'verified', 'rejected']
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
                                  verificationFilter = value!;
                                  page = 1;
                                }),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      if ((data['items'] as List).isEmpty)
                        const Empty(
                          'No records yet',
                          'Unknown information remains blank until it is recorded.',
                        ),
                      for (final row in data['items'])
                        Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: ExpansionTile(
                            title: Text(
                              '${row['title'] ?? row['name'] ?? row['institution_name'] ?? row['subject_name'] ?? row['employer'] ?? row['member_name'] ?? row['language'] ?? row['value'] ?? row['university'] ?? row['line1'] ?? row['reason'] ?? (row['number'] != null ? 'Semester ${row['number']}' : 'Attempt ${row['attempt_number']}')}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            subtitle: row['verification'] != null
                                ? Text(
                                    'Verification: ${row['verification']}',
                                    style: const TextStyle(
                                      color: muted,
                                      fontSize: 12,
                                    ),
                                  )
                                : null,
                            childrenPadding: const EdgeInsets.all(16),
                            children: [
                              Wrap(
                                spacing: 20,
                                runSpacing: 18,
                                children:
                                    (schema['sections'][section]['schema']['properties']
                                            as Map)
                                        .keys
                                        .where(
                                          (key) =>
                                              row[key] != null &&
                                              '${row[key]}'.isNotEmpty,
                                        )
                                        .map<Widget>(
                                          (key) => Info(
                                            fieldLabel(
                                              key.toString().replaceAll(
                                                '_id',
                                                '',
                                              ),
                                            ),
                                            '${row['reference_labels']?[key] ?? row[key]}',
                                          ),
                                        )
                                        .toList(),
                              ),
                              if (section == 'subjects')
                                Padding(
                                  padding: const EdgeInsets.only(top: 16),
                                  child: Wrap(
                                    spacing: 20,
                                    runSpacing: 16,
                                    children: [
                                      Info(
                                        'Attempts',
                                        '${row['attempt_count'] ?? 0}',
                                      ),
                                      if (row['latest_attempt'] != null) ...[
                                        Info(
                                          'Latest internal / external marks',
                                          '${row['latest_attempt']['internal_marks']} / ${row['latest_attempt']['external_marks']}',
                                        ),
                                        Info(
                                          'Grade / points',
                                          '${row['latest_attempt']['grade']} / ${row['latest_attempt']['grade_points']}',
                                        ),
                                        Info(
                                          'Result',
                                          '${row['latest_attempt']['result_status']}',
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              const SizedBox(height: 16),
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  if (allowed.isNotEmpty &&
                                      section != 'attempts')
                                    TextButton.icon(
                                      onPressed: () async {
                                        if (await editStudentRecord(
                                          context,
                                          widget.id,
                                          section,
                                          schema,
                                          row,
                                          allowed,
                                        )) {
                                          reload();
                                        }
                                      },
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 16,
                                      ),
                                      label: const Text('Edit'),
                                    ),
                                  if (officer &&
                                      row['verification'] != null &&
                                      row['verification'] != 'verified')
                                    TextButton.icon(
                                      onPressed: () => action(
                                        '$base/$section/${row['id']}/verify?expected_version=${row['record_version']}',
                                      ),
                                      icon: const Icon(
                                        Icons.verified_outlined,
                                        size: 16,
                                      ),
                                      label: const Text('Verify'),
                                    ),
                                  if (!officer)
                                    TextButton(
                                      onPressed: () =>
                                          correction(schema, section, row),
                                      child: const Text('Request a correction'),
                                    ),
                                  if (allowed.isNotEmpty &&
                                      ![
                                        'qualifications',
                                        'degrees',
                                        'semesters',
                                        'subjects',
                                        'attempts',
                                        'academic-gaps',
                                      ].contains(section))
                                    TextButton(
                                      onPressed: () async {
                                        final confirmed =
                                            await showDialog<bool>(
                                              context: context,
                                              builder: (c) => AlertDialog(
                                                title: const Text(
                                                  'Archive this record?',
                                                ),
                                                content: const Text(
                                                  'The record remains in the audit history.',
                                                ),
                                                actions: [
                                                  TextButton(
                                                    onPressed: () =>
                                                        Navigator.pop(c, false),
                                                    child: const Text('Cancel'),
                                                  ),
                                                  FilledButton(
                                                    onPressed: () =>
                                                        Navigator.pop(c, true),
                                                    child: const Text(
                                                      'Archive',
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            );
                                        if (confirmed == true) {
                                          await action(
                                            '$base/$section/${row['id']}?expected_version=${row['record_version']}',
                                            method: 'DELETE',
                                          );
                                        }
                                      },
                                      child: const Text('Archive'),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      pager(data['total']),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
  Widget pager(dynamic total) => Row(
    children: [
      Expanded(
        child: Text(
          'Page $page · $total records',
          style: const TextStyle(color: muted, fontSize: 12),
        ),
      ),
      IconButton(
        tooltip: 'Previous page',
        onPressed: page > 1 ? () => setState(() => page--) : null,
        icon: const Icon(Icons.chevron_left),
      ),
      IconButton(
        tooltip: 'Next page',
        onPressed: page * 20 < total ? () => setState(() => page++) : null,
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );
  Future<void> action(String path, {String method = 'POST'}) async {
    try {
      await api.request(
        path,
        method: method,
        data: method == 'POST' ? {} : null,
      );
      reload();
    } catch (e) {
      if (mounted) {
        toast(context, errorText(e));
      }
    }
  }

  Future<void> correction(
    dynamic schema,
    String targetSection,
    dynamic row,
  ) async {
    final fields =
        (schema['sections'][targetSection]['schema']['properties'] as Map).keys
            .where(
              (key) => !key.toString().endsWith('_id') && key != 'student_code',
            );
    if (await showEditor(
      context,
      'Request a correction',
      [
        FieldSpec(
          'field',
          'Field',
          required: true,
          options: {for (final key in fields) key: fieldLabel(key)},
        ),
        const FieldSpec('value', 'Proposed value', required: true),
        const FieldSpec('reason', 'Reason', required: true, type: 'multiline'),
      ],
      {},
      (values) => api.request(
        '$base/correction-requests',
        method: 'POST',
        data: {
          'section': targetSection,
          'record_id': row['id'],
          'field': values['field'],
          'proposed_value': {'value': values['value']},
          'reason': values['reason'],
        },
      ),
    )) {
      reload();
    }
  }
}

class StudentPhoto extends StatelessWidget {
  final String studentId;
  final int version;
  final bool hasPhoto;
  const StudentPhoto({
    super.key,
    required this.studentId,
    required this.version,
    required this.hasPhoto,
  });
  @override
  Widget build(BuildContext context) => hasPhoto
      ? FutureBuilder(
          future: api.request(
            '/v1/students/$studentId/photo',
            responseType: ResponseType.bytes,
          ),
          builder: (_, data) => ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: data.hasData
                ? Image.memory(
                    Uint8List.fromList(List<int>.from(data.data)),
                    height: 92,
                    width: 92,
                    fit: BoxFit.cover,
                  )
                : const SizedBox(
                    height: 92,
                    width: 92,
                    child: Center(child: CircularProgressIndicator()),
                  ),
          ),
        )
      : Container(
          height: 92,
          width: 92,
          decoration: BoxDecoration(
            color: const Color(0xFFE8EFFF),
            borderRadius: BorderRadius.circular(14),
          ),
          child: const Icon(
            Icons.person_outline_rounded,
            size: 48,
            color: blue,
          ),
        );
}

Future<bool> editStudentRecord(
  BuildContext context,
  String studentId,
  String section,
  dynamic schema,
  dynamic row,
  List<String> allowed,
) async {
  final catalog = await api.request('/catalog');
  final refs = <String, List>{
    'department_id': catalog['departments'],
    'course_id': catalog['courses'],
    'academic_batch_id': catalog['batches'],
    'campus_id': schema['references']['campuses'],
    'specialization_id': schema['references']['specializations'],
    'grading_scheme_id': schema['references']['grading-schemes'],
    'skill_catalog_id': schema['references']['skill-catalog'],
  };
  final props = schema['sections'][section]['schema']['properties'] as Map;
  final related = {
    'degree_enrollment_id': 'degrees',
    'semester_id': 'semesters',
    'subject_id': 'subjects',
    'project_id': 'projects',
    'evidence_document_id': 'documents',
  };
  for (final entry in related.entries) {
    if (allowed.contains(entry.key)) {
      final records = <dynamic>[];
      int referencePage = 1;
      while (true) {
        final result = await api.request(
          '/v1/students/$studentId/${entry.value}?size=100&page=$referencePage',
        );
        final chunk = result['items'] as List;
        records.addAll(chunk);
        if (chunk.length < 100 ||
            records.length >= (result['total'] ?? records.length)) {
          break;
        }
        referencePage++;
      }
      refs[entry.key] = records;
    }
  }
  final required = List<String>.from(
    schema['sections'][section]['schema']['required'] ?? [],
  );
  final fields = <FieldSpec>[];
  for (final key in props.keys.where((key) => allowed.contains(key))) {
    final prop = props[key] as Map;
    final types = prop['anyOf'] as List? ?? [prop];
    final typed = types.firstWhere(
      (p) => p['type'] != 'null',
      orElse: () => <String, dynamic>{},
    ) as Map;
    Map<String, String>? options;
    if (refs.containsKey(key)) {
      options = {
        for (final r in refs[key]!)
          r['id']:
              '${r['name'] ?? r['university'] ?? r['subject_code'] ?? r['title'] ?? r['filename'] ?? 'Semester ${r['number']}'}',
      };
    } else if ((prop['enum'] ?? typed['enum']) != null) {
      options = {
        for (final v in (prop['enum'] ?? typed['enum'])) '$v': fieldLabel('$v'),
      };
    } else if (schema['enum_options'][key] != null) {
      options = {
        for (final v in schema['enum_options'][key]) '$v': fieldLabel('$v'),
      };
    } else if (typed['type'] == 'boolean') {
      options = {'true': 'Yes', 'false': 'No'};
    }
    fields.add(
      FieldSpec(
        key,
        '${fieldLabel(key)}${typed['format'] == 'date' ? ' (YYYY-MM-DD)' : ''}',
        required: row == null && required.contains(key),
        type: typed['type'] == 'integer'
            ? 'number'
            : [
                'description',
                'responsibilities',
                'outcomes',
                'remarks',
                'contribution',
              ].contains(key)
            ? 'multiline'
            : 'text',
        options: options,
      ),
    );
  }
  if (!context.mounted) {
    return false;
  }
  return showEditor(
    context,
    '${row == null ? 'Add' : 'Edit'} ${fieldLabel(section)}',
    fields,
    row ?? {},
    (values) {
      for (final key in values.keys.toList()) {
        final prop = props[key] as Map;
        final types = prop['anyOf'] as List? ?? [prop];
        if (types.any((p) => p['type'] == 'boolean') && values[key] != null) {
          values[key] = values[key] == 'true' || values[key] == true;
        }
        if (values[key] == '' || values[key] == null) {
          if (row == null) {
            values.remove(key);
          } else if (!required.contains(key)) {
            values[key] = null;
          }
        }
        if (row != null &&
            row[key] is String &&
            (row[key] as String).startsWith('••••') &&
            values[key] == row[key]) {
          values.remove(key);
        }
      }
      return api.request(
        section == 'master'
            ? row == null
                  ? '/v1/students'
                  : '/v1/students/$studentId?expected_version=${row['record_version']}'
            : '/v1/students/$studentId/$section${row == null ? '' : '/${row['id']}?expected_version=${row['record_version']}'}',
        method: row == null ? 'POST' : 'PATCH',
        data: values,
      );
    },
  );
}

class Student360Documents extends StatefulWidget {
  final String studentId;
  final bool officer;
  const Student360Documents({
    super.key,
    required this.studentId,
    required this.officer,
  });
  @override
  State<Student360Documents> createState() => _Student360DocumentsState();
}

class _Student360DocumentsState extends State<Student360Documents> {
  int revision = 0;
  Future<void> upload(String code, dynamic previous) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (file == null) {
      return;
    }
    final size = await file.length();
    if (size == null || size > 5000000) {
      if (mounted) {
        toast(context, 'Choose a PDF no larger than 5 MB.');
      }
      return;
    }
    try {
      await api.request(
        '/v1/students/${widget.studentId}/documents${previous == null ? '' : '/${previous['id']}/versions'}',
        method: 'POST',
        data: FormData.fromMap({
          'document_type_code': code,
          if (previous != null) 'expected_version': previous['record_version'],
          'file': MultipartFile.fromBytes(
            await file.readAsBytes(),
            filename: file.name,
            contentType: DioMediaType.parse('application/pdf'),
          ),
        }),
      );
      if (mounted) {
        setState(() => revision++);
      }
    } catch (e) {
      if (mounted) {
        toast(context, errorText(e));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Remote(
    path: '/v1/document-types',
    builder: (types, _) => Remote(
      key: ValueKey(revision),
      path: '/v1/students/${widget.studentId}/documents',
      builder: (data, reload) => Panel(
        'Documents & certificate evidence',
        trailing: PopupMenuButton<String>(
          tooltip: 'Upload document',
          icon: const Icon(Icons.upload_file_outlined),
          itemBuilder: (_) => (types['items'] as List)
              .where(
                (r) =>
                    widget.officer ||
                    ['resume', 'certification_evidence'].contains(r['code']),
              )
              .map<PopupMenuEntry<String>>(
                (r) => PopupMenuItem(value: r['code'], child: Text(r['name'])),
              )
              .toList(),
          onSelected: (code) => upload(code, null),
        ),
        child: Column(
          children: [
            if ((data['items'] as List).isEmpty)
              const Empty(
                'No documents submitted',
                'Certificate files are private. Students can see metadata and verification status.',
              ),
            for (final row in data['items'])
              Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: ExpansionTile(
                  title: Text(row['filename']),
                  subtitle: Text(
                    '${fieldLabel(row['document_type_code'] ?? 'other')} · ${row['verification']}',
                  ),
                  childrenPadding: const EdgeInsets.all(16),
                  children: [
                    Wrap(
                      spacing: 20,
                      runSpacing: 12,
                      children: [
                        Info('Version', '${row['record_version']}'),
                        Info(
                          'File size',
                          '${row['size_bytes'] ?? 'Unknown'} bytes',
                        ),
                        if (widget.officer)
                          Info('Malware scan', '${row['scan_status']}'),
                      ],
                    ),
                    Wrap(
                      spacing: 10,
                      children: [
                        if (row['can_download'] == true)
                          TextButton.icon(
                            onPressed: () async {
                              try {
                                final bytes = await api.request(
                                  '/v1/documents/${row['id']}/download',
                                  responseType: ResponseType.bytes,
                                );
                                await saveDownload(
                                  List<int>.from(bytes),
                                  row['filename'],
                                );
                              } catch (e) {
                                if (context.mounted) {
                                  toast(context, errorText(e));
                                }
                              }
                            },
                            icon: const Icon(Icons.download_outlined),
                            label: const Text('Download'),
                          ),
                        TextButton(
                          onPressed: () =>
                              upload(row['document_type_code'], row),
                          child: const Text('Submit new version'),
                        ),
                        if (widget.officer)
                          TextButton(
                            onPressed: () async {
                              if (await showEditor(
                                context,
                                'Verify document',
                                const [
                                  FieldSpec(
                                    'status',
                                    'Decision',
                                    required: true,
                                    options: {
                                      'verified': 'Verify',
                                      'rejected': 'Reject',
                                    },
                                  ),
                                  FieldSpec(
                                    'remarks',
                                    'Review notes',
                                    type: 'multiline',
                                  ),
                                ],
                                {},
                                (values) => api.request(
                                  '/v1/documents/${row['id']}/verify',
                                  method: 'POST',
                                  data: {
                                    ...values,
                                    'expected_version': row['record_version'],
                                  },
                                ),
                              )) {
                                reload();
                              }
                            },
                            child: const Text('Verify / reject'),
                          ),
                      ],
                    ),
                    Remote(
                      path: '/v1/documents/${row['id']}/versions',
                      builder: (versions, _) => Column(
                        children: (versions['versions'] as List)
                            .map<Widget>(
                              (v) => ListTile(
                                dense: true,
                                title: Text(
                                  'File version ${v['version_number']}',
                                ),
                                subtitle: Text('${v['created_at']}'),
                                trailing: Text('${v['size_bytes']} bytes'),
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
    ),
  );
}
