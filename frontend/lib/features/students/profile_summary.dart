part of '../../main.dart';

const studentTabIcons = {
  'Overview': Icons.dashboard_outlined,
  'Personal': Icons.person_outline,
  'Academics': Icons.school_outlined,
  'Skills & Projects': Icons.code,
  'Documents': Icons.folder_outlined,
  'Placements': Icons.work_outline,
  'Activity': Icons.history,
};

const studentRecruitmentKinds = {
  'placement-applications': 'applications',
  'eligibility-results': 'eligibility',
  'shortlisted-applications': 'shortlists',
  'placement-interviews': 'interviews',
  'placement-offers': 'offers',
};

class StudentRecruitmentRecords extends StatelessWidget {
  final String studentId, section;
  final int page;
  final ValueChanged<int> onPage;
  const StudentRecruitmentRecords({
    super.key,
    required this.studentId,
    required this.section,
    required this.page,
    required this.onPage,
  });
  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey('$section:$page'),
    path:
        '/v1/students/$studentId/recruitment-records?kind=${studentRecruitmentKinds[section]}&page=$page',
    builder: (data, _) => Panel(
      section == 'shortlisted-applications'
          ? 'Shortlisted applications'
          : fieldLabel(section.replaceFirst('placement-', '')),
      child: Column(
        children: [
          if ((data['items'] as List).isEmpty)
            const Empty(
              'No matching records',
              'Only recorded recruitment activity is shown.',
            ),
          for (final row in data['items'])
            ExpansionTile(
              key: ValueKey(row['id']),
              title: Text('${row['company_name']} · ${row['job_title']}'),
              subtitle: Text(
                '${row['drive_title']} · ${fieldLabel(row['outcome'] ?? row['status'] ?? 'not_recorded')}',
              ),
              childrenPadding: const EdgeInsets.all(16),
              children: [
                Wrap(
                  spacing: 20,
                  runSpacing: 12,
                  children: [
                    for (final key in [
                      'applied_at',
                      'evaluated_at',
                      'scheduled_at',
                      'result',
                      'annual_ctc',
                      'currency',
                      'joining_date',
                    ])
                      if (row[key] != null)
                        Info(
                          fieldLabel(key),
                          key.endsWith('_at') || key == 'joining_date'
                              ? localTime('${row[key]}')
                              : '${row[key]}',
                        ),
                  ],
                ),
                for (final reason in row['reasons'] ?? [])
                  ListTile(
                    leading: const Icon(Icons.info_outline, size: 18),
                    title: Text(
                      reason['explanation'] ?? 'Result not explained',
                    ),
                    subtitle: Text(fieldLabel(reason['outcome'] ?? 'pending')),
                  ),
              ],
            ),
          lifecyclePager(page, data['total'], onPage),
        ],
      ),
    ),
  );
}

class StudentProfileHeader extends StatelessWidget {
  final dynamic overview;
  final String studentId;
  final List<Widget> actions;
  const StudentProfileHeader({
    super.key,
    required this.overview,
    required this.studentId,
    this.actions = const [],
  });
  @override
  Widget build(BuildContext context) {
    final student = overview['student'];
    final labels = overview['reference_labels'] ?? {};
    final completeness = (overview['profile_completeness'] as num? ?? 0)
        .toDouble();
    if (UiLayout.mobile(context)) {
      final primary = actions.whereType<OutlinedButton>().firstOrNull;
      final secondary = actions
          .where((w) => w != primary)
          .whereType<ButtonStyleButton>()
          .toList();
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StudentPhoto(
                    name: student['full_name'] ?? '',
                    studentId: studentId,
                    version: student['record_version'] ?? 1,
                    hasPhoto: student['profile_photo_reference'] != null,
                    size: 44,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${student['full_name'] ?? 'Student'}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          [student['roll_number'], student['student_code']]
                              .where((v) => v != null && '$v'.isNotEmpty)
                              .toSet()
                              .join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                [
                  labels['course_id'],
                  student['branch'] ?? labels['department_id'],
                  student['expected_graduation_year'],
                ].where((v) => v != null && '$v'.isNotEmpty).join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: muted),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  Status(student['student_status'] ?? 'Not recorded'),
                  Status(student['profile_verification_status'] ?? 'pending'),
                  Status(
                    overview['placement_summary']?['status'] ??
                        'Placement not recorded',
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Semantics(
                label: 'Profile completeness ${completeness.round()} percent',
                child: LinearProgressIndicator(
                  value: (completeness / 100).clamp(0, 1),
                  minHeight: 3,
                ),
              ),
              if (primary != null || secondary.isNotEmpty)
                Row(
                  children: [
                    if (primary != null) Expanded(child: primary),
                    if (secondary.isNotEmpty)
                      PopupMenuButton<int>(
                        tooltip: 'Profile actions',
                        onSelected: (i) => secondary[i].onPressed?.call(),
                        itemBuilder: (_) => [
                          for (var i = 0; i < secondary.length; i++)
                            PopupMenuItem(
                              value: i,
                              enabled: secondary[i].onPressed != null,
                              child:
                                  secondary[i].child ??
                                  const Text('Profile action'),
                            ),
                        ],
                      ),
                  ],
                ),
            ],
          ),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  StudentPhoto(
                    name: student['full_name'] ?? '',
                    studentId: studentId,
                    version: student['record_version'] ?? 1,
                    hasPhoto: student['profile_photo_reference'] != null,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(
                          student['full_name'] ?? 'Student',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: navy,
                          ),
                        ),
                        const SizedBox(height: 6),
                        SelectableText(
                          '${student['roll_number'] ?? 'Roll number not recorded'}  |  ${student['student_code'] ?? ''}',
                          style: const TextStyle(color: muted),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          [
                                labels['course_id'],
                                student['branch'] ?? labels['department_id'],
                                labels['academic_batch_id'] ??
                                    student['expected_graduation_year'],
                              ]
                              .where((v) => v != null && '$v'.isNotEmpty)
                              .join(' · '),
                          style: const TextStyle(color: muted),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            Status(student['student_status'] ?? 'Not recorded'),
                            Status(
                              student['profile_verification_status'] ??
                                  'pending',
                            ),
                            Status(
                              overview['placement_summary']?['status'] ??
                                  'Placement not recorded',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 20,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: constraints.maxWidth.clamp(0, 240),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Profile completeness · ${completeness.round()}%',
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                        const SizedBox(height: 6),
                        Semantics(
                          label:
                              overview['completeness_definition'] ??
                              'Recorded profile information',
                          child: LinearProgressIndicator(
                            value: (completeness / 100).clamp(0, 1),
                            minHeight: 5,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ],
                    ),
                  ),
                  ...actions,
                  if (!api.can('students.read'))
                    const Text(
                      'Read-only profile · contact your placement office for corrections',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class StudentProfileOverview extends StatelessWidget {
  final dynamic overview;
  final String studentId;
  final ValueChanged<String> onOpen;
  const StudentProfileOverview({
    super.key,
    required this.overview,
    required this.studentId,
    required this.onOpen,
  });
  @override
  Widget build(BuildContext context) {
    final summaries = overview['academic_summaries'] as List? ?? [];
    final academic = summaries.isEmpty ? null : summaries.first;
    final counts = overview['section_counts'] ?? {};
    final missing = <String, String>{
      for (final entry in {
        'contacts': 'Contact information',
        'qualifications': 'School qualifications',
        'degrees': 'Degree enrollment',
        'skills': 'Skills',
        'projects': 'Projects',
        'documents': 'Documents',
      }.entries)
        if ((counts[entry.key] ?? 0) == 0) entry.key: entry.value,
    };
    final placement = overview['placement_summary'] ?? {};
    final upcoming = overview['upcoming_activities'] as List? ?? [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdaptivePair(
          left: Panel(
            'Academic performance',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 24,
                  runSpacing: 16,
                  children: [
                    Info(
                      'Degree CGPA',
                      academic?['cgpa'] == null
                          ? 'Not computed'
                          : '${academic['cgpa']} / ${academic['scale']}',
                    ),
                    Info(
                      'Active backlogs',
                      academic?['active_backlogs']?.toString() ??
                          'Not recorded',
                    ),
                    Info(
                      'Historical backlogs',
                      academic?['historical_backlogs']?.toString() ??
                          'Not recorded',
                    ),
                    TextButton.icon(
                      onPressed: () => onOpen('academic-overview'),
                      icon: const Icon(Icons.school_outlined, size: 16),
                      label: const Text('View academics'),
                    ),
                  ],
                ),
                if (academic != null) AcademicMiniChart(summary: academic),
              ],
            ),
          ),
          right: Panel(
            'Placement summary',
            child: Wrap(
              spacing: 24,
              runSpacing: 16,
              children: [
                for (final key in ['applications', 'interviews', 'offers'])
                  Info(
                    fieldLabel(key),
                    placement[key]?.toString() ?? 'Not recorded',
                  ),
                TextButton.icon(
                  onPressed: () => onOpen('placement-history'),
                  icon: const Icon(Icons.work_outline, size: 16),
                  label: const Text('View placements'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        StudentQuickContact(overview: overview, studentId: studentId),
        const SizedBox(height: 16),
        StudentQuickRecords(studentId: studentId),
        const SizedBox(height: 16),
        AdaptivePair(
          left: Panel(
            'Missing information',
            child: missing.isEmpty
                ? const Empty(
                    'Core sections recorded',
                    'Completeness reflects recorded information, not placement eligibility.',
                  )
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final entry in missing.entries)
                        ActionChip(
                          avatar: const Icon(Icons.info_outline, size: 16),
                          label: Text(entry.value),
                          onPressed: () => onOpen(entry.key),
                        ),
                    ],
                  ),
          ),
          right: Panel(
            'Upcoming activities',
            child: upcoming.isEmpty
                ? const Empty(
                    'No upcoming interviews recorded',
                    'Scheduled recruitment activities will appear here.',
                  )
                : Column(
                    children: [
                      for (final event in upcoming)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.event_outlined),
                          title: Text(localTime(event['scheduled_at'])),
                          subtitle: Text(
                            fieldLabel(event['status'] ?? 'scheduled'),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 16),
        Panel(
          'Important alerts',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (overview['student']['profile_verification_status'] !=
                  'verified')
                const Text(
                  'Profile verification is pending. Unverified information may affect eligibility.',
                  style: TextStyle(color: muted),
                ),
              if (academic == null)
                const Text(
                  'Academic eligibility cannot be inferred until degree results are recorded.',
                  style: TextStyle(color: muted),
                ),
              if (academic != null &&
                  overview['student']['profile_verification_status'] ==
                      'verified')
                const Text(
                  'Check individual drive rules for eligibility; profile completeness does not guarantee qualification.',
                  style: TextStyle(color: muted),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

String studentInitialSection(Uri uri) {
  final section = uri.queryParameters['section'];
  if (section != null &&
      studentGroups.values.any((items) => items.contains(section))) {
    return section;
  }
  final label = studentGroups.keys
      .where((key) => detailTabId(key) == uri.queryParameters['tab'])
      .firstOrNull;
  return label == null ? 'overview' : studentGroups[label]!.first;
}

class AcademicMiniChart extends StatelessWidget {
  final dynamic summary;
  const AcademicMiniChart({super.key, required this.summary});
  @override
  Widget build(BuildContext context) {
    final results = (summary['semester_summaries'] as List? ?? [])
        .where((r) => r['sgpa'] != null)
        .take(12)
        .toList();
    final scale = double.tryParse('${summary['scale']}') ?? 10;
    if (results.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        children: [
          for (final result in results)
            Semantics(
              label:
                  'Semester ${result['number']}, SGPA ${result['sgpa']} out of $scale',
              child: SizedBox(
                width: 40,
                child: Column(
                  children: [
                    Text(
                      double.tryParse('${result['sgpa']}')
                              ?.toStringAsFixed(1) ??
                          '—',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(
                      height: 65,
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Container(
                          width: 27,
                          height:
                              65 *
                              ((double.tryParse('${result['sgpa']}') ?? 0) /
                                      scale)
                                  .clamp(0, 1),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            gradient: const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFF9BDDFB), blue],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Sem ${result['number']}',
                      style: const TextStyle(fontSize: 10, color: muted),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class StudentQuickContact extends StatelessWidget {
  final dynamic overview;
  final String studentId;
  const StudentQuickContact({
    super.key,
    required this.overview,
    required this.studentId,
  });
  @override
  Widget build(BuildContext context) {
    final student = overview['student'] ?? {};
    final labels = overview['reference_labels'] ?? {};
    return AdaptivePair(
      left: Panel(
        'Contact details',
        child: Remote(
          path: '/v1/students/$studentId/contacts?size=100',
          builder: (data, _) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if ((data['items'] as List? ?? []).isEmpty)
                const Text('Contact details not recorded or unavailable.'),
              for (final contact in data['items'] ?? [])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: Icon(
                    '${contact['contact_type']}'.contains('email')
                        ? Icons.email_outlined
                        : Icons.phone_outlined,
                  ),
                  title: SelectableText(
                    '${contact['value'] ?? 'Not available'}',
                  ),
                  subtitle: Text(
                    '${contact['label'] ?? fieldLabel(contact['contact_type'] ?? 'Contact')}${contact['is_primary'] == true ? ' · Primary' : ''}',
                  ),
                ),
            ],
          ),
        ),
      ),
      right: Panel(
        'Course & enrollment',
        child: Wrap(
          spacing: 24,
          runSpacing: 16,
          children: [
            Info(
              'Course',
              '${labels['course_id'] ?? student['programme'] ?? student['degree_name'] ?? 'Not recorded'}',
            ),
            Info(
              'Department',
              '${labels['department_id'] ?? student['branch'] ?? 'Not recorded'}',
            ),
            Info(
              'Batch',
              '${labels['academic_batch_id'] ?? student['expected_graduation_year'] ?? 'Not recorded'}',
            ),
            Info(
              'Year / semester',
              '${student['current_year'] ?? '—'} / ${student['current_semester'] ?? '—'}',
            ),
            Info(
              'Campus',
              '${labels['campus_id'] ?? student['college_name'] ?? 'Not recorded'}',
            ),
          ],
        ),
      ),
    );
  }
}

class StudentQuickRecords extends StatelessWidget {
  final String studentId;
  const StudentQuickRecords({super.key, required this.studentId});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Remote(
        path: '/v1/students/$studentId/academics',
        builder: (data, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Panel(
              'Previous qualifications & marks',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if ((data['qualifications'] as List? ?? []).isEmpty)
                    const Text('Previous qualification marks not recorded.'),
                  for (final q in data['qualifications'] ?? [])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${fieldLabel(q['qualification_type'] ?? 'Qualification')} · ${q['institution_name'] ?? ''}',
                      ),
                      subtitle: Text(
                        '${q['board_or_university'] ?? ''} · ${q['passing_year'] ?? 'Year not recorded'}',
                      ),
                      trailing: Text(
                        q['percentage'] != null
                            ? '${q['percentage']}%'
                            : q['cgpa'] != null
                            ? '${q['cgpa']} / ${q['cgpa_scale'] ?? '—'}'
                            : q['marks_obtained'] != null
                            ? '${q['marks_obtained']} / ${q['maximum_marks'] ?? '—'}'
                            : 'Marks not recorded',
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            StudentSemesterMarks(data: Map<String, dynamic>.from(data)),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Remote(
        path: '/v1/students/$studentId/skills?size=100',
        builder: (data, _) => Panel(
          'Skills at a glance',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if ((data['items'] as List? ?? []).isEmpty)
                const Text('No skills recorded.'),
              for (final skill in data['items'] ?? [])
                Chip(
                  label: Text(
                    '${skill['name'] ?? 'Skill'} · ${skill['proficiency'] ?? 'Not rated'}',
                  ),
                ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
      Remote(
        path: '/v1/students/$studentId/placement-history',
        builder: (data, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Panel(
              'Previous interviews & results',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if ((data['interviews'] as List? ?? []).isEmpty)
                    const Text('No interviews recorded.'),
                  for (final interview in data['interviews'] ?? [])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.work_history_outlined),
                      title: Text(
                        '${interview['company_name'] ?? 'Company not recorded'} · ${interview['job_title'] ?? 'Interview'}',
                      ),
                      subtitle: Text(
                        '${localTime(interview['scheduled_at'])} · Attendance: ${fieldLabel(interview['attendance'] ?? 'not_recorded')}',
                      ),
                      trailing: Status(
                        '${interview['result'] ?? interview['status'] ?? 'pending'}',
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Panel(
              'Applications & offers',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if ((data['applications'] as List? ?? []).isEmpty &&
                      (data['offers'] as List? ?? []).isEmpty)
                    const Text('No applications or offers recorded.'),
                  for (final application in data['applications'] ?? [])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${application['company_name'] ?? 'Company'} · ${application['job_title'] ?? 'Application'}',
                      ),
                      subtitle: Text('${application['drive_title'] ?? ''}'),
                      trailing: Status('${application['status'] ?? 'pending'}'),
                    ),
                  for (final offer in data['offers'] ?? [])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.task_alt),
                      title: Text(
                        '${offer['company_name'] ?? 'Company'} · ${offer['currency'] ?? ''} ${offer['annual_ctc'] ?? 'Package not recorded'}',
                      ),
                      subtitle: Text(
                        'Decision: ${offer['decision'] ?? 'pending'} · Joining: ${offer['joining_status'] ?? 'Not recorded'}',
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
