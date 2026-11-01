part of '../../main.dart';

const profileInk = Color(0xFF122344),
    profileMuted = Color(0xFF657593),
    profileBlue = Color(0xFF155DFC),
    profileBorder = Color(0xFFE3EAF5);
BoxDecoration profileDecoration() => BoxDecoration(
  color: Colors.white,
  borderRadius: BorderRadius.circular(14),
  border: Border.all(color: profileBorder),
  boxShadow: const [
    BoxShadow(color: Color(0x040B1835), blurRadius: 16, offset: Offset(0, 4)),
  ],
);
String profileNumber(dynamic value) {
  if (value == null) return '—';
  final raw = '$value';
  return raw.contains('.')
      ? raw.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')
      : raw;
}

Widget profileTag(String value, {Color color = profileBlue}) => Container(
  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
  decoration: BoxDecoration(
    color: color.withValues(alpha: .08),
    borderRadius: BorderRadius.circular(7),
  ),
  child: Text(
    value,
    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
  ),
);
Widget profileContact(IconData icon, String value) => Row(
  mainAxisSize: MainAxisSize.min,
  children: [
    Icon(icon, size: 16, color: profileMuted),
    const SizedBox(width: 8),
    Flexible(
      child: Text(
        value,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: profileMuted, fontSize: 13),
      ),
    ),
  ],
);

Widget profileValue(String label, String value) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    Text(label, style: const TextStyle(fontSize: 11, color: profileMuted)),
    const SizedBox(height: 4),
    Text(
      value,
      style: const TextStyle(
        fontSize: 15,
        color: profileInk,
        fontWeight: FontWeight.w700,
      ),
    ),
  ],
);

class ProfileMetric extends StatelessWidget {
  final String label, value;
  final IconData icon;
  final Color color;
  final String? tooltip;
  final List<double> trend;
  const ProfileMetric({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    this.tooltip,
    this.trend = const [],
  });
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip ?? '$label: $value',
    child: Container(
      padding: const EdgeInsets.all(13),
      constraints: const BoxConstraints(minHeight: 76),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .035),
        border: Border.all(color: color.withValues(alpha: .12)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Stack(
        children: [
          if (trend.length > 1)
            Positioned(
              right: 0,
              bottom: 0,
              width: 80,
              height: 32,
              child: CustomPaint(
                painter: AcademicTrendPainter([trend], [color]),
              ),
            ),
          Row(
            children: [
              Container(
                width: 43,
                height: 43,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 25),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: value.length > 10 ? 16 : 24,
                        fontWeight: FontWeight.w800,
                        color: profileInk,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: profileMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class StudentOverviewHighlights extends StatelessWidget {
  final dynamic overview;
  final ValueChanged<String> onOpen;
  const StudentOverviewHighlights({
    super.key,
    required this.overview,
    required this.onOpen,
  });
  @override
  Widget build(BuildContext context) {
    final academic =
        (overview['academic_summaries'] as List? ?? []).firstOrNull;
    final counts = overview['section_counts'] ?? {};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdaptivePair(
          left: Panel(
            'Academic highlights',
            child: Wrap(
              spacing: 22,
              runSpacing: 14,
              children: [
                for (final q in overview['qualification_highlights'] ?? [])
                  if ([
                    'class10',
                    'class12',
                    'diploma',
                  ].contains(q['qualification_type']))
                    Info(
                      fieldLabel(q['qualification_type']),
                      q['percentage'] == null
                          ? 'Not recorded'
                          : '${profileNumber(q['percentage'])}%',
                    ),
                Info(
                  'Credits earned',
                  profileNumber(academic?['earned_credits']),
                ),
                Info(
                  'Semesters completed',
                  profileNumber(academic?['completed_semesters']),
                ),
              ],
            ),
          ),
          right: Panel(
            'Skills & career',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final skill in overview['top_skills'] ?? [])
                      profileTag('${skill['name'] ?? 'Skill'}'),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 18,
                  runSpacing: 8,
                  children: [
                    for (final key in [
                      'certifications',
                      'internships',
                      'projects',
                    ])
                      Info(
                        key == 'internships'
                            ? 'Completed Internships'
                            : fieldLabel(key),
                        '${key == 'internships' ? overview['completed_internships'] ?? 0 : counts[key] ?? 0}',
                      ),
                  ],
                ),
                if (overview['career_preferences']?['preferred_roles']
                        is List &&
                    (overview['career_preferences']['preferred_roles'] as List)
                        .isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      'Preferred roles: ${(overview['career_preferences']['preferred_roles'] as List).join(', ')}',
                      style: const TextStyle(fontSize: 12, color: profileMuted),
                    ),
                  ),
                TextButton(
                  onPressed: () => onOpen('skills'),
                  child: const Text('View skills & projects'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Panel(
          'Recent activity',
          trailing: TextButton(
            onPressed: () => onOpen('activity'),
            child: const Text('View All Activity'),
          ),
          child: Column(
            children: [
              if ((overview['recent_activity'] as List? ?? []).isEmpty)
                const Text('No recent activity recorded.'),
              for (final event in overview['recent_activity'] ?? [])
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.history, size: 18),
                  title: Text(
                    '${fieldLabel(event['section'])} · ${fieldLabel(event['action'])}',
                  ),
                  trailing: Text(
                    localTime(event['created_at']),
                    style: const TextStyle(fontSize: 11, color: profileMuted),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

final profileAcademicStates = <String, Map<String, dynamic>>{};

class StudentAcademicWorkspace extends StatefulWidget {
  final dynamic data;
  final String stateKey;
  const StudentAcademicWorkspace({
    super.key,
    required this.data,
    required this.stateKey,
  });
  @override
  State<StudentAcademicWorkspace> createState() =>
      _StudentAcademicWorkspaceState();
}

class _StudentAcademicWorkspaceState extends State<StudentAcademicWorkspace> {
  late Map<String, dynamic> preferences;
  String get degreeId => '${preferences['degree'] ?? ''}';
  List<dynamic> get summaries => widget.data['summaries'] as List? ?? [];
  dynamic get summary =>
      summaries.where((s) => '${s['degree_id']}' == degreeId).firstOrNull ??
      summaries.firstOrNull;
  List<dynamic> get semesters =>
      (List<dynamic>.from(widget.data['semesters'] ?? [])
          .where(
            (s) =>
                summary == null ||
                s['degree_enrollment_id'] == null ||
                s['degree_enrollment_id'] == summary['degree_id'],
          )
          .toList()
        ..sort(
          (a, b) => ((a['number'] as num?) ?? 0).compareTo(
            (b['number'] as num?) ?? 0,
          ),
        ));
  List<dynamic> get subjects => (widget.data['subjects'] as List? ?? [])
      .where((s) => semesters.any((sem) => sem['id'] == s['semester_id']))
      .toList();
  List<dynamic> get attempts => widget.data['attempts'] as List? ?? [];
  String get selected => '${preferences['semester'] ?? 'all'}';
  Set<String> get expanded => Set<String>.from(preferences['expanded'] ?? []);
  String get query => '${preferences['query'] ?? ''}';
  String get sort => '${preferences['sort'] ?? 'code'}';
  bool get descending => preferences['descending'] == true;
  @override
  void initState() {
    super.initState();
    final key = '${api.user?['id']}:${widget.stateKey}';
    if (profileAcademicStates.length > 100) profileAcademicStates.clear();
    preferences = profileAcademicStates.putIfAbsent(key, () => {});
    initializeSelection();
  }

  void initializeSelection() {
    if (semesters.isEmpty) {
      preferences['semester'] = 'all';
      return;
    }
    if (semesters.any((s) => '${s['id']}' == selected) ||
        selected == 'all' && preferences.containsKey('semester')) {
      return;
    }
    final latest = semesters.where(completed).lastOrNull ?? semesters.last;
    preferences['semester'] = '${latest['id']}';
    preferences['expanded'] = ['${latest['id']}'];
  }

  dynamic stats(dynamic semester) =>
      (summary?['semester_summaries'] as List? ?? [])
          .where((s) => s['semester_id'] == semester['id'])
          .firstOrNull ??
      semester;
  dynamic chosen(dynamic subject) {
    final selectedId = summary?['selected_attempt_ids']?[subject['id']];
    final records =
        attempts.where((a) => a['subject_id'] == subject['id']).toList()..sort(
          (a, b) => ((a['attempt_number'] as num?) ?? 0).compareTo(
            (b['attempt_number'] as num?) ?? 0,
          ),
        );
    return selectedId == null
        ? records.lastOrNull
        : records.where((a) => a['id'] == selectedId).firstOrNull;
  }

  bool completed(dynamic semester) {
    final result = stats(semester);
    if (result['completed'] != null) return result['completed'] == true;
    final records = subjects
        .where((s) => s['semester_id'] == semester['id'])
        .toList();
    return records.isNotEmpty &&
        records.every(
          (s) => [
            'passed',
            'failed',
            'absent',
          ].contains(chosen(s)?['result_status']),
        );
  }

  void select(String value) => setState(() {
    preferences['semester'] = value;
    if (value != 'all') preferences['expanded'] = [value];
  });
  void toggle(String id) => setState(() {
    final ids = expanded;
    ids.contains(id) ? ids.remove(id) : ids.add(id);
    preferences['expanded'] = ids.toList();
  });
  double? number(dynamic value) => num.tryParse('$value')?.toDouble();
  List<dynamic> rows(dynamic semester) {
    final result = subjects
        .where(
          (s) =>
              s['semester_id'] == semester['id'] &&
              '${s['subject_code']} ${s['subject_name']}'
                  .toLowerCase()
                  .contains(query.toLowerCase()),
        )
        .toList();
    dynamic value(dynamic s) => switch (sort) {
      'credits' => number(s['credits']),
      'grade' => number(chosen(s)?['grade_points']),
      'marks' =>
        chosen(s) == null
            ? null
            : (number(chosen(s)['internal_marks']) ?? 0) +
                  (number(chosen(s)['external_marks']) ?? 0),
      _ => '${s['subject_code']} ${s['subject_name']}',
    };
    result.sort((a, b) {
      final va = value(a), vb = value(b);
      if (va == null) return vb == null ? 0 : 1;
      if (vb == null) return -1;
      final c = va is num && vb is num
          ? va.compareTo(vb)
          : '$va'.compareTo('$vb');
      return descending ? -c : c;
    });
    return result;
  }

  Future<void> details(dynamic subject) => showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text('${subject['subject_code']} · ${subject['subject_name']}'),
      content: SizedBox(
        width: 660,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 25,
                runSpacing: 16,
                children: [
                  Info(
                    'Subject type',
                    fieldLabel(subject['category'] ?? 'not_recorded'),
                  ),
                  Info('Credits', profileNumber(subject['credits'])),
                  Info(
                    'Maximum internal marks',
                    profileNumber(subject['maximum_internal_marks']),
                  ),
                  Info(
                    'Maximum external marks',
                    profileNumber(subject['maximum_external_marks']),
                  ),
                  Info(
                    'Selected attempt policy',
                    fieldLabel(summary?['attempt_policy'] ?? 'latest'),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              for (final a
                  in attempts
                      .where((a) => a['subject_id'] == subject['id'])
                      .toList()
                    ..sort(
                      (a, b) => ((a['attempt_number'] as num?) ?? 0).compareTo(
                        (b['attempt_number'] as num?) ?? 0,
                      ),
                    ))
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: profileDecoration(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Attempt ${a['attempt_number']} · ${fieldLabel(a['exam_type'] ?? 'regular')} · ${a['exam_date'] ?? 'Date not recorded'}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 20,
                        runSpacing: 12,
                        children: [
                          Info(
                            'Internal marks',
                            '${profileNumber(a['internal_marks'])} / ${profileNumber(subject['maximum_internal_marks'])}',
                          ),
                          Info(
                            'External marks',
                            '${profileNumber(a['external_marks'])} / ${profileNumber(subject['maximum_external_marks'])}',
                          ),
                          Info(
                            'Total marks',
                            number(a['internal_marks']) == null ||
                                    number(a['external_marks']) == null
                                ? 'Not recorded'
                                : profileNumber(
                                    number(a['internal_marks'])! +
                                        number(a['external_marks'])!,
                                  ),
                          ),
                          Info('Grade', '${a['grade'] ?? '—'}'),
                          Info(
                            'Grade points',
                            profileNumber(a['grade_points']),
                          ),
                          Info(
                            'Result',
                            fieldLabel(a['result_status'] ?? 'not_recorded'),
                          ),
                          Info(
                            'Verification',
                            fieldLabel(a['verification'] ?? 'pending'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              if (!attempts.any((a) => a['subject_id'] == subject['id']))
                const Text('Marks not recorded'),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Close'),
        ),
      ],
    ),
  );
  Widget subjectTable(dynamic semester, double width) {
    final records = rows(semester);
    if (records.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Text('No matching subjects or results recorded.'),
      );
    }
    if (width < 700) {
      return Column(
        children: [
          for (final s in records)
            InkWell(
              onTap: () => details(s),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: profileBorder)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${s['subject_code']} · ${s['subject_name']}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        color: profileInk,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 18,
                      runSpacing: 8,
                      children: [
                        Text('Credits: ${profileNumber(s['credits'])}'),
                        Text(
                          'Internal: ${profileNumber(chosen(s)?['internal_marks'])} / ${profileNumber(s['maximum_internal_marks'])}',
                        ),
                        Text(
                          'External: ${profileNumber(chosen(s)?['external_marks'])} / ${profileNumber(s['maximum_external_marks'])}',
                        ),
                        Text('Grade: ${chosen(s)?['grade'] ?? '—'}'),
                        Text(
                          'Points: ${profileNumber(chosen(s)?['grade_points'])}',
                        ),
                        Text(
                          'Result: ${chosen(s)?['result_status'] ?? 'Not recorded'}',
                        ),
                      ],
                    ),
                    if (chosen(s) == null) const Text('Marks not recorded'),
                    const SizedBox(height: 6),
                    const Text(
                      'View mark breakdown & attempts',
                      style: TextStyle(color: profileBlue, fontSize: 11),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    }
    Widget cell(String value, {double? width}) => SizedBox(
      width: width,
      child: Tooltip(
        message: value,
        child: Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12, color: profileInk),
        ),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: width),
        child: DataTable(
          showCheckboxColumn: false,
          sortColumnIndex: {'code': 1, 'credits': 3, 'grade': 7}[sort],
          sortAscending: !descending,
          headingRowHeight: 36,
          dataRowMinHeight: 39,
          dataRowMaxHeight: 43,
          horizontalMargin: 20,
          columnSpacing: 24,
          dividerThickness: .5,
          headingRowColor: const WidgetStatePropertyAll(Color(0xFFF2F6FD)),
          headingTextStyle: const TextStyle(fontSize: 11, color: profileMuted),
          columns: [
            const DataColumn(label: Text('#')),
            DataColumn(
              label: const Text('Subject Code'),
              onSort: (_, asc) => setState(() {
                preferences['sort'] = 'code';
                preferences['descending'] = !asc;
              }),
            ),
            const DataColumn(label: Text('Subject Name')),
            DataColumn(
              label: const Text('Credits'),
              numeric: true,
              onSort: (_, asc) => setState(() {
                preferences['sort'] = 'credits';
                preferences['descending'] = !asc;
              }),
            ),
            const DataColumn(label: Text('Internal Marks')),
            const DataColumn(label: Text('External Marks')),
            const DataColumn(label: Text('Grade')),
            DataColumn(
              label: const Text('Grade Points'),
              numeric: true,
              onSort: (_, asc) => setState(() {
                preferences['sort'] = 'grade';
                preferences['descending'] = !asc;
              }),
            ),
            const DataColumn(label: Text('Result')),
          ],
          rows: [
            for (final (i, s) in records.indexed)
              DataRow(
                color: WidgetStatePropertyAll(
                  i.isOdd ? const Color(0xFFFAFCFF) : Colors.white,
                ),
                onSelectChanged: (_) => details(s),
                cells: [
                  DataCell(cell('${i + 1}')),
                  DataCell(cell('${s['subject_code'] ?? '—'}', width: 90)),
                  DataCell(
                    cell('${s['subject_name'] ?? 'Subject'}', width: 220),
                  ),
                  DataCell(cell(profileNumber(s['credits']))),
                  DataCell(
                    cell(
                      '${profileNumber(chosen(s)?['internal_marks'])} / ${profileNumber(s['maximum_internal_marks'])}',
                    ),
                  ),
                  DataCell(
                    cell(
                      '${profileNumber(chosen(s)?['external_marks'])} / ${profileNumber(s['maximum_external_marks'])}',
                    ),
                  ),
                  DataCell(
                    profileTag(
                      '${chosen(s)?['grade'] ?? '—'}',
                      color: const Color(0xFF079669),
                    ),
                  ),
                  DataCell(cell(profileNumber(chosen(s)?['grade_points']))),
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        profileTag(
                          fieldLabel(chosen(s)?['result_status'] ?? 'pending'),
                          color: chosen(s)?['result_status'] == 'passed'
                              ? const Color(0xFF079669)
                              : const Color(0xFFB54708),
                        ),
                        if (attempts
                                .where((a) => a['subject_id'] == s['id'])
                                .length >
                            1) ...[
                          const SizedBox(width: 6),
                          Tooltip(
                            message: 'Multiple examination attempts. Open for full history.',
                            child: Icon(
                              Icons.history,
                              size: 16,
                              color: profileBlue,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget subjectPerformance() {
    final graded =
        subjects
            .where((s) => number(chosen(s)?['grade_points']) != null)
            .toList()
          ..sort(
            (a, b) =>
                number(chosen(a)['grade_points'])!
                    .compareTo(number(chosen(b)['grade_points'])!),
          );
    if (graded.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Text(
          'Subject performance is available after graded results are recorded.',
        ),
      );
    }
    final average =
        graded
            .map((s) => number(chosen(s)['grade_points'])!)
            .reduce((a, b) => a + b) /
        graded.length;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 26,
            runSpacing: 12,
            children: [
              Info(
                'Mean subject grade points',
                profileNumber(average.toStringAsFixed(3)),
              ),
              Info(
                'Failed subjects',
                '${subjects.where((s) => ['failed', 'absent'].contains(chosen(s)?['result_status'])).length}',
              ),
            ],
          ),
          const SizedBox(height: 12),
          for (final entry in <(String, List<dynamic>)>[
            ('Highest scoring subjects', graded.reversed.take(3).toList()),
            ('Lowest scoring subjects', graded.take(3).toList()),
          ]) ...[
            Text(
              entry.$1,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: profileInk,
              ),
            ),
            for (final subject in entry.$2)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${subject['subject_code']} · ${subject['subject_name']}',
                ),
                trailing: Text(
                  '${profileNumber(chosen(subject)['grade_points'])} / ${profileNumber(summary?['scale'])}',
                ),
                onTap: () => details(subject),
              ),
          ],
        ],
      ),
    );
  }

  Widget semesterCard(dynamic semester, double width) {
    final metric = stats(semester),
        id = '${semester['id']}',
        open = expanded.contains('${semester['id']}');
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: profileDecoration(),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 18,
              runSpacing: 10,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        'Semester ${semester['number']}  ·  ${semester['academic_year'] ?? 'Year not recorded'}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: profileInk,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    profileTag(
                      fieldLabel(semester['verification'] ?? 'pending'),
                      color: semester['verification'] == 'verified'
                          ? const Color(0xFF079669)
                          : profileMuted,
                    ),
                  ],
                ),
                Wrap(
                  spacing: 30,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    profileValue('SGPA', profileNumber(metric['sgpa'])),
                    profileValue('CGPA', profileNumber(metric['cgpa'])),
                    Info(
                      'Credits Earned',
                      profileNumber(
                        metric['earned_credits'] ?? semester['earned_credits'],
                      ),
                    ),
                    if ((metric['active_backlogs'] ?? 0) > 0)
                      profileValue('Backlogs', '${metric['active_backlogs']}'),
                    IconButton.filledTonal(
                      onPressed: () => toggle(id),
                      tooltip:
                          '${open ? 'Collapse' : 'Expand'} Semester ${semester['number']}',
                      icon: Icon(
                        open
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 20,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (open) subjectTable(semester, width),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth;
      final semesterStats =
          (summary?['semester_summaries'] as List? ?? []).toList()..sort(
            (a, b) => ((a['number'] as num?) ?? 0).compareTo(
              (b['number'] as num?) ?? 0,
            ),
          );
      final sgpa = semesterStats
          .where((s) => s['sgpa'] != null)
          .map((s) => number(s['sgpa'])!)
          .toList();
      final cgpa = semesterStats
          .where((s) => s['cgpa'] != null)
          .map((s) => number(s['cgpa'])!)
          .toList();
      var cumulativeEarned = 0.0;
      final earned = semesterStats
          .map((s) => cumulativeEarned += number(s['earned_credits']) ?? 0)
          .toList();
      final n = width >= 1000 ? 4 : 2;
      return Container(
        padding: EdgeInsets.all(width < 600 ? 12 : 20),
        decoration: profileDecoration(),
        child: Material(
          color: Colors.transparent,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 15,
                runSpacing: 12,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0EAFE),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          Icons.bar_chart,
                          color: Color(0xFF7444F4),
                        ),
                      ),
                      const SizedBox(width: 15),
                      const Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Academic Performance',
                              style: TextStyle(
                                fontSize: 23,
                                fontWeight: FontWeight.w800,
                                color: profileInk,
                              ),
                            ),
                            SizedBox(height: 3),
                            Text(
                              'Track your semester-wise performance, subjects, credits and grades.',
                              style: TextStyle(
                                fontSize: 13,
                                color: profileMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  SizedBox(
                    width: 190,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('semester-$selected'),
                      initialValue: selected,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(
                          Icons.calendar_month_outlined,
                          size: 18,
                        ),
                        isDense: true,
                        border: OutlineInputBorder(),
                        contentPadding: EdgeInsets.all(12),
                      ),
                      isExpanded: true,
                      items: [
                        const DropdownMenuItem(
                          value: 'all',
                          child: Text('All Semesters'),
                        ),
                        for (final sem in semesters)
                          DropdownMenuItem(
                            value: '${sem['id']}',
                            child: Text('Semester ${sem['number']}'),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) select(v);
                      },
                    ),
                  ),
                  IconButton(
                    tooltip: 'Search and sort subjects',
                    onPressed: () => setState(
                      () => preferences['show_tools'] =
                          preferences['show_tools'] != true,
                    ),
                    icon: const Icon(
                      Icons.manage_search,
                      size: 22,
                      color: profileBlue,
                    ),
                  ),
                ],
              ),
              if (summaries.length > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: summary?['degree_id'],
                    decoration: const InputDecoration(
                      labelText: 'Degree enrollment',
                    ),
                    items: [
                      for (final s in summaries)
                        DropdownMenuItem(
                          value: '${s['degree_id']}',
                          child: Text(
                            '${s['university']} · ${s['grading_scheme']}',
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      preferences['degree'] = v;
                      preferences.remove('semester');
                      initializeSelection();
                    }),
                  ),
                ),
              const SizedBox(height: 20),
              LayoutBuilder(
                builder: (c, b) {
                  final metrics =
                      <(String, String, IconData, Color, List<double>)>[
                        (
                          'CGPA',
                          profileNumber(summary?['cgpa']),
                          Icons.school_outlined,
                          profileBlue,
                          cgpa,
                        ),
                        (
                          'Total Credits Earned',
                          profileNumber(summary?['earned_credits']),
                          Icons.description_outlined,
                          const Color(0xFF079669),
                          earned,
                        ),
                        (
                          'Subjects Completed',
                          summary?['subjects_completed']?.toString() ?? '—',
                          Icons.bar_chart_outlined,
                          const Color(0xFF7444F4),
                          [],
                        ),
                        (
                          'Academic Standing',
                          summary?['academic_standing'] ?? 'Not recorded',
                          Icons.star_outline,
                          const Color(0xFFEA790A),
                          [],
                        ),
                      ];
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final e in metrics)
                        SizedBox(
                          width: (b.maxWidth - (n - 1) * 12) / n,
                          child: ProfileMetric(
                            label: e.$1,
                            value: e.$2,
                            icon: e.$3,
                            color: e.$4,
                            trend: e.$5,
                            tooltip: e.$1 == 'Academic Standing'
                                ? 'No overall letter-grade or academic-standing policy has been recorded. Subject grades remain visible below.'
                                : null,
                          ),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              if (width >= 700 && semesters.isNotEmpty)
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFFF2F6FD),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final sem in semesters)
                          TextButton(
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 25,
                                vertical: 13,
                              ),
                              backgroundColor: selected == '${sem['id']}'
                                  ? profileBlue
                                  : Colors.transparent,
                              foregroundColor: selected == '${sem['id']}'
                                  ? Colors.white
                                  : profileMuted,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9),
                              ),
                            ),
                            onPressed: () => select('${sem['id']}'),
                            child: Column(
                              children: [
                                Text(
                                  'Semester ${sem['number']}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                  ),
                                ),
                                Text(
                                  '${sem['academic_year'] ?? ''}',
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              if (preferences['show_tools'] == true) ...[
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: width < 700 ? math.max(160, width - 24) : 330,
                      child: TextFormField(
                        key: ValueKey('subject-query-${widget.stateKey}'),
                        initialValue: query,
                        decoration: const InputDecoration(
                          hintText: 'Search subjects by name or code',
                          prefixIcon: Icon(Icons.search, size: 18),
                          isDense: true,
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.all(12),
                        ),
                        onChanged: (v) =>
                            setState(() => preferences['query'] = v),
                      ),
                    ),
                    SizedBox(
                      width: 180,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: sort,
                        decoration: const InputDecoration(
                          labelText: 'Sort subjects',
                          isDense: true,
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.all(12),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'code',
                            child: Text('Subject'),
                          ),
                          DropdownMenuItem(
                            value: 'marks',
                            child: Text('Total marks'),
                          ),
                          DropdownMenuItem(
                            value: 'credits',
                            child: Text('Credits'),
                          ),
                          DropdownMenuItem(
                            value: 'grade',
                            child: Text('Grade points'),
                          ),
                        ],
                        onChanged: (v) =>
                            setState(() => preferences['sort'] = v),
                      ),
                    ),
                    IconButton(
                      onPressed: () => setState(
                        () => preferences['descending'] = !descending,
                      ),
                      tooltip: descending
                          ? 'Sort ascending'
                          : 'Sort descending',
                      icon: Icon(
                        descending ? Icons.south : Icons.north,
                        size: 18,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              if (semesters.isEmpty)
                const Empty(
                  'No semesters recorded',
                  'Academic records will appear when an authorized officer records the curriculum and results.',
                )
              else
                for (final sem in semesters.where(
                  (s) => selected == 'all' || '${s['id']}' == selected,
                ))
                  semesterCard(
                    sem,
                    math.max(0, width - (width < 600 ? 24 : 40)),
                  ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text(
                  'Previous Qualifications',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                children: [
                  for (final q in widget.data['qualifications'] ?? [])
                    ListTile(
                      dense: true,
                      title: Text(
                        '${fieldLabel(q['qualification_type'] ?? 'qualification')} · ${q['institution_name'] ?? 'Institution not recorded'}',
                      ),
                      subtitle: Text(
                        '${q['board_or_university'] ?? 'Board not recorded'} · ${q['passing_year'] ?? 'Year not recorded'}',
                      ),
                      trailing: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            q['percentage'] != null
                                ? '${profileNumber(q['percentage'])}%'
                                : q['cgpa'] != null
                                ? '${profileNumber(q['cgpa'])} / ${profileNumber(q['cgpa_scale'])}'
                                : 'Not recorded',
                          ),
                          profileTag(
                            fieldLabel(q['verification'] ?? 'pending'),
                          ),
                        ],
                      ),
                    ),
                  if ((widget.data['qualifications'] as List? ?? []).isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No previous qualifications recorded.'),
                    ),
                ],
              ),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text(
                  'Academic Analytics',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                children: [
                  if (sgpa.length > 1 || cgpa.length > 1)
                    AcademicTrendChart(
                      semesters: semesterStats,
                      scale: number(summary?['scale']) ?? 10,
                    ),
                  subjectPerformance(),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 28,
                    runSpacing: 16,
                    children: [
                      Info(
                        'Active Backlogs',
                        profileNumber(summary?['active_backlogs']),
                      ),
                      Info(
                        'Historical Backlogs',
                        profileNumber(summary?['historical_backlogs']),
                      ),
                      Info(
                        'Cleared Backlogs',
                        '${(widget.data['backlogs'] as List? ?? []).where((b) => b['active'] == false).length}',
                      ),
                      Info(
                        'Pending results',
                        '${subjects.where((s) => chosen(s) == null || chosen(s)?['result_status'] == 'withheld').length}',
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if ((number(summary?['recorded_curriculum_credits']) ?? 0) >
                      0)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Credits earned: ${profileNumber(summary?['earned_credits'])} of ${profileNumber(summary?['recorded_curriculum_credits'])} recorded subject credits',
                        ),
                        const SizedBox(height: 8),
                        LinearProgressIndicator(
                          value:
                              ((number(summary?['earned_credits']) ?? 0) /
                                      number(
                                        summary?['recorded_curriculum_credits'],
                                      )!)
                                  .clamp(0, 1),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Total program credit requirement has not been configured.',
                          style: TextStyle(color: profileMuted, fontSize: 11),
                        ),
                      ],
                    ),
                  const SizedBox(height: 16),
                  for (final sem in semesterStats)
                    ListTile(
                      dense: true,
                      title: Text('Semester ${sem['number']}'),
                      trailing: Text(
                        '${sem['active_backlogs'] ?? 0} active backlogs',
                      ),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    summary?['calculation'] ??
                        'GPA is available when graded results are recorded.',
                    style: const TextStyle(fontSize: 11, color: profileMuted),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

class AcademicTrendPainter extends CustomPainter {
  final List<List<double>> series;
  final List<Color> colors;
  final double? scale;
  AcademicTrendPainter(this.series, this.colors, {this.scale});
  @override
  void paint(Canvas canvas, Size size) {
    final all = series.expand((s) => s).toList();
    if (all.isEmpty) return;
    final minimum = scale == null ? all.reduce(math.min) : 0.0;
    final maximum = scale ?? all.reduce(math.max);
    final range = maximum - minimum;
    for (final (index, values) in series.indexed) {
      if (values.length < 2) continue;
      final path = Path();
      for (var i = 0; i < values.length; i++) {
        final x = i / (values.length - 1) * size.width,
            y = range == 0
                ? size.height / 2
                : size.height - (values[i] - minimum) / range * size.height;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = colors[index]
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(AcademicTrendPainter old) => true;
}

class AcademicTrendChart extends StatefulWidget {
  final List<dynamic> semesters;
  final double scale;
  const AcademicTrendChart({
    super.key,
    required this.semesters,
    required this.scale,
  });
  @override
  State<AcademicTrendChart> createState() => _AcademicTrendChartState();
}

class _AcademicTrendChartState extends State<AcademicTrendChart> {
  int? focus;
  @override
  Widget build(BuildContext context) {
    final rows = widget.semesters
        .where((s) => s['sgpa'] != null && s['cgpa'] != null)
        .toList();
    if (rows.length < 2) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'SGPA / Cumulative CGPA trend',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 18,
          children: [
            profileTag('SGPA', color: profileBlue),
            profileTag('Cumulative CGPA', color: const Color(0xFF7444F4)),
            Text(
              'Scale: ${profileNumber(widget.scale)}',
              style: const TextStyle(color: profileMuted, fontSize: 12),
            ),
          ],
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (c, b) => MouseRegion(
            onHover: (e) => setState(
              () =>
                  focus = (e.localPosition.dx / b.maxWidth * (rows.length - 1))
                      .round()
                      .clamp(0, rows.length - 1),
            ),
            child: GestureDetector(
              onTapDown: (e) => setState(
                () => focus =
                    (e.localPosition.dx / b.maxWidth * (rows.length - 1))
                        .round()
                        .clamp(0, rows.length - 1),
              ),
              child: SizedBox(
                height: 120,
                child: CustomPaint(
                  painter: AcademicTrendPainter(
                    [
                      rows.map((s) => double.parse('${s['sgpa']}')).toList(),
                      rows.map((s) => double.parse('${s['cgpa']}')).toList(),
                    ],
                    [profileBlue, const Color(0xFF7444F4)],
                    scale: widget.scale,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 15,
          children: [
            for (final (i, row) in rows.indexed)
              TextButton(
                onPressed: () => setState(() => focus = i),
                child: Text(
                  'Sem ${row['number']}',
                  style: const TextStyle(fontSize: 11),
                ),
              ),
          ],
        ),
        if (focus != null)
          Text(
            'Semester ${rows[focus!]['number']} · SGPA ${profileNumber(rows[focus!]['sgpa'])} · CGPA ${profileNumber(rows[focus!]['cgpa'])}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
              color: profileInk,
            ),
          ),
      ],
    );
  }
}
