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
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
  'Overview': ['overview'],
  'Personal': [
    'master',
    'contacts',
    'guardians',
    'emergency-contacts',
    'addresses',
    'identity-details',
    'profile-consent',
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
  'Skills & Projects': [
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
  'Placements': [
    'placement-history',
    'placement-applications',
    'eligibility-results',
    'shortlisted-applications',
    'placement-interviews',
    'placement-offers',
    'placement-preferences',
  ],
  'Activity': ['activity', 'correction-requests'],
};

class Student360Page extends StatefulWidget {
  final String id;
  final String initialSection;
  final String? returnTo;
  const Student360Page({
    super.key,
    required this.id,
    this.initialSection = 'overview',
    this.returnTo,
  });
  @override
  State<Student360Page> createState() => _Student360PageState();
}

class _Student360PageState extends State<Student360Page> {
  String group = 'Overview', section = 'overview';
  final sectionState =
      <String, ({int page, String query, String sort, String verification})>{};
  final lastSection = <String, String>{};
  bool uploadingPhoto = false, exportingProfile = false;
  int page = 1, revision = 0;
  String sectionQuery = '', sectionSort = 'created_at', verificationFilter = '';
  String get base => '/v1/students/${widget.id}';
  @override
  void initState() {
    super.initState();
    syncSection();
  }

  void syncSection() {
    final requested = widget.initialSection;
    for (final entry in studentGroups.entries) {
      if (entry.value.contains(requested)) {
        group = entry.key;
        section = requested;
        final saved = sectionState[section];
        page = saved?.page ?? 1;
        sectionQuery = saved?.query ?? '';
        sectionSort = saved?.sort ?? 'created_at';
        verificationFilter = saved?.verification ?? '';
        return;
      }
    }
    group = 'Overview';
    section = 'overview';
  }

  @override
  void didUpdateWidget(Student360Page old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id || old.initialSection != widget.initialSection) {
      sectionState[section] = (
        page: page,
        query: sectionQuery,
        sort: sectionSort,
        verification: verificationFilter,
      );
      if (old.id != widget.id) {
        sectionState.clear();
        lastSection.clear();
      }
      syncSection();
    }
  }

  void selectSection(String next) {
    sectionState[section] = (
      page: page,
      query: sectionQuery,
      sort: sectionSort,
      verification: verificationFilter,
    );
    lastSection[group] = section;
    final target = studentGroups.entries
        .firstWhere((e) => e.value.contains(next))
        .key;
    if (GoRouter.maybeOf(context) == null) {
      setState(() {
        group = target;
        section = next;
        final saved = sectionState[next];
        page = saved?.page ?? 1;
        sectionQuery = saved?.query ?? '';
        sectionSort = saved?.sort ?? 'created_at';
        verificationFilter = saved?.verification ?? '';
      });
      return;
    }
    final uri = GoRouterState.of(context).uri;
    context.go(
      uri
          .replace(
            queryParameters: {
              ...uri.queryParameters,
              'tab': detailTabId(target),
              'section': next,
            },
          )
          .toString(),
    );
  }

  Future<void> shareProfile() async {
    final link = Uri.base
        .replace(fragment: '/students/${widget.id}?section=$section')
        .toString();
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Share authorized profile link'),
        content: SizedBox(
          width: 500,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This link requires sign-in. It grants no access: only people already authorized to view this student can open it.',
              ),
              const SizedBox(height: 16),
              SelectableText(link),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: link));
              if (dialog.mounted) Navigator.pop(dialog);
            },
            icon: const Icon(Icons.copy, size: 17),
            label: const Text('Copy profile link'),
          ),
        ],
      ),
    );
  }

  Future<void> exportProfile() async {
    if (exportingProfile) return;
    setState(() => exportingProfile = true);
    try {
      final bytes = await api.request(
        '$base/profile-export',
        responseType: ResponseType.bytes,
      );
      await saveDownload(List<int>.from(bytes), 'student-${widget.id}.xlsx');
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => exportingProfile = false);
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
        final allowed = api.can('students.read')
            ? List<String>.from(overview['permissions'][section] ?? [])
            : <String>[];
        final officer = overview['is_officer'] == true;
        return DetailTabbedPage(
          cacheVersion: revision,
          retainPanels: false,
          selected: group,
          onSelected: (label) =>
              selectSection(lastSection[label] ?? studentGroups[label]!.first),
          header: [
            if (!SharedWorkspaceShell.contains(context) ||
                widget.returnTo != null)
              Wrap(
                spacing: 12,
                children: [
                  TextButton.icon(
                    onPressed: () => context.go(
                      api.can('students.read')
                          ? (widget.returnTo != null &&
                                    (widget.returnTo == '/students' ||
                                        widget.returnTo!.startsWith(
                                          '/students?',
                                        ))
                                ? widget.returnTo!
                                : '/students')
                          : '/',
                    ),
                    icon: const Icon(Icons.arrow_back, size: 16),
                    label: const Text('Workspace'),
                  ),
                  if (officer)
                    TextButton.icon(
                      onPressed: () => context.go('/settings/student360'),
                      icon: const Icon(Icons.tune, size: 16),
                      label: const Text('Policies & data tools'),
                    ),
                  if (api.can('admin.write'))
                    TextButton.icon(
                      onPressed: () =>
                          reviewStudentDuplicates(context, widget.id),
                      icon: const Icon(Icons.merge_type, size: 16),
                      label: const Text('Review duplicates'),
                    ),
                ],
              ),
            StudentProfileHeader(
              overview: overview,
              studentId: widget.id,
              actions: [
                OutlinedButton.icon(
                  onPressed: shareProfile,
                  icon: const Icon(Icons.share_outlined, size: 17),
                  label: const Text('Share Profile'),
                ),
                PopupMenuButton<String>(
                  tooltip: 'More profile actions',
                  onSelected: selectSection,
                  itemBuilder: (_) => [
                    for (final key in studentGroups[group]!)
                      PopupMenuItem(value: key, child: Text(fieldLabel(key))),
                  ],
                  icon: const Icon(Icons.more_horiz),
                ),
                if (!api.can('students.read') || api.can('reports.read'))
                  OutlinedButton.icon(
                    onPressed: exportingProfile ? null : exportProfile,
                    icon: const Icon(Icons.file_download_outlined, size: 17),
                    label: Text(
                      exportingProfile ? 'Exporting…' : 'Export Profile',
                    ),
                  ),
                if (canUseIntelligence)
                  TextButton.icon(
                    onPressed: () =>
                        context.go('/companies/fit?student_id=${widget.id}'),
                    icon: const Icon(Icons.travel_explore),
                    label: const Text('Find Suitable Companies'),
                  ),
                if (api.can('students.read') &&
                    (overview['permissions']['master'] as List? ?? [])
                        .isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () async {
                      if (await editStudentRecord(
                        context,
                        widget.id,
                        'master',
                        schema,
                        student,
                        List<String>.from(overview['permissions']['master']),
                      )) {
                        reload();
                      }
                    },
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Edit Profile'),
                  ),
                if (officer)
                  TextButton.icon(
                    onPressed: uploadingPhoto
                        ? null
                        : () => uploadPhoto(student),
                    icon: const Icon(Icons.add_a_photo_outlined, size: 16),
                    label: Text(uploadingPhoto ? 'Uploading…' : 'Photo'),
                  ),
              ],
            ),
          ],
          panes: [
            for (final label in studentGroups.keys)
              DetailPane(
                label,
                studentTabIcons[label]!,
                label == group
                    ? [
                        if (group == 'Skills & Projects')
                          ProfileStatsStrip(
                            metrics: [
                              for (final entry
                                  in <(String, String, IconData, Color)>[
                                    (
                                      'skills',
                                      'Skills',
                                      Icons.auto_awesome_outlined,
                                      profileBlue,
                                    ),
                                    (
                                      'projects',
                                      'Projects',
                                      Icons.code,
                                      Color(0xFF7444F4),
                                    ),
                                    (
                                      'certifications',
                                      'Certifications',
                                      Icons.workspace_premium_outlined,
                                      Color(0xFF079669),
                                    ),
                                    (
                                      'internships',
                                      'Internships',
                                      Icons.work_outline,
                                      Color(0xFFEA790A),
                                    ),
                                  ])
                                (
                                  entry.$2,
                                  '${overview['section_counts'][entry.$1] ?? 0}',
                                  entry.$3,
                                  entry.$4,
                                ),
                            ],
                          ),
                        if (studentGroups[group]!.length > 1 &&
                            group != 'Academics')
                          ProfileSectionNav(
                            group: group,
                            selected: section,
                            counts: overview['section_counts'],
                            onSelected: selectSection,
                          ),
                        if (section == 'overview')
                          StudentProfileOverview(
                            overview: overview,
                            studentId: widget.id,
                            onOpen: selectSection,
                          ),
                        if (section == 'master')
                          ProfileSectionPanel(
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
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 16,
                                    ),
                                    label: const Text('Edit'),
                                  )
                                : null,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                ProfilePersonalDetails(
                                  student: student,
                                  properties:
                                      schema['sections']['master']['schema']['properties'],
                                  labels: overview['reference_labels'],
                                ),
                                const SizedBox(height: 20),
                                if (officer &&
                                    student['profile_verification_status'] !=
                                        'verified')
                                  FilledButton.icon(
                                    onPressed: () => action(
                                      '$base/master/${widget.id}/verify?expected_version=${student['record_version']}',
                                    ),
                                    icon: const Icon(Icons.verified_outlined),
                                    label: const Text('Verify identity'),
                                  ),
                                if (!officer && api.can('students.read'))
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
                            builder: (data, _) => StudentAcademicWorkspace(
                              data: data,
                              stateKey: widget.id,
                            ),
                          ),
                        if (section == 'documents')
                          Student360Documents(
                            studentId: widget.id,
                            officer: officer,
                          ),
                        if (studentRecruitmentKinds.containsKey(section))
                          StudentRecruitmentRecords(
                            studentId: widget.id,
                            section: section,
                            page: page,
                            onPage: (value) => setState(() => page = value),
                          ),
                        if (section == 'placement-history')
                          PlacementTimeline(studentId: widget.id),
                        if (section == 'backlogs')
                          Remote(
                            path: '$base/backlogs',
                            builder: (data, _) => ProfileSectionPanel(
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
                                                      trailing: Status(
                                                        a['result_status'],
                                                      ),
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
                            builder: (data, _) => ProfileSectionPanel(
                              'Student change history',
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if ((data['items'] as List).isEmpty)
                                    const Empty(
                                      'No activity recorded',
                                      'Profile changes and verification events will appear here.',
                                    ),
                                  for (final row in data['items'])
                                    ProfileActivityEvent(row: row),
                                  pager(data['total']),
                                ],
                              ),
                            ),
                          ),
                        if (section == 'correction-requests')
                          Remote(
                            path: '$base/correction-requests',
                            builder: (data, _) => ProfileSectionPanel(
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
                                                  officer &&
                                                      row['status'] == 'pending'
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
                                                                'approved': 'Approve and apply',
                                                                'rejected':
                                                                    'Reject',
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
                                                          (
                                                            values,
                                                          ) => api.request(
                                                            '/v1/correction-requests/${row['id']}/review',
                                                            method: 'POST',
                                                            data: values,
                                                          ),
                                                        )) {
                                                          reload();
                                                        }
                                                      },
                                                      child: const Text(
                                                        'Review',
                                                      ),
                                                    )
                                                  : Status(row['status']),
                                            ),
                                          )
                                          .toList(),
                                    ),
                            ),
                          ),
                        if (schema['sections'].containsKey(section) &&
                            section != 'master')
                          Remote(
                            key: ValueKey(
                              '$section:$page:$sectionQuery:$sectionSort:$verificationFilter',
                            ),
                            path:
                                '$base/$section?${Uri(queryParameters: {'page': '$page', 'q': sectionQuery, 'sort': sectionSort, 'verification': verificationFilter}).query}',
                            builder: (data, _) => ProfileSectionPanel(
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
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Wrap(
                                    spacing: 12,
                                    runSpacing: 12,
                                    children: [
                                      SizedBox(
                                        width: 260,
                                        child: TextFormField(
                                          key: ValueKey(
                                            'search-$section-$sectionQuery',
                                          ),
                                          initialValue: sectionQuery,
                                          decoration: const InputDecoration(
                                            labelText: 'Search this section',
                                            prefixIcon: Icon(Icons.search),
                                          ),
                                          onFieldSubmitted: (value) =>
                                              setState(() {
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
                                                          (key) => !key
                                                              .endsWith('_id'),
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
                                            items:
                                                [
                                                      '',
                                                      'pending',
                                                      'verified',
                                                      'rejected',
                                                    ]
                                                    .map(
                                                      (
                                                        value,
                                                      ) => DropdownMenuItem(
                                                        value: value,
                                                        child: Text(
                                                          value.isEmpty
                                                              ? 'All statuses'
                                                              : fieldLabel(
                                                                  value,
                                                                ),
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
                                    ProfileRecordCard(
                                      icon: profileSectionIcon(section),
                                      title:
                                          '${row['title'] ?? row['name'] ?? row['full_name'] ?? row['institution_name'] ?? row['subject_name'] ?? row['employer'] ?? row['member_name'] ?? row['language'] ?? row['value'] ?? row['university'] ?? row['line1'] ?? row['reason'] ?? (row['number'] != null
                                                  ? 'Semester ${row['number']}'
                                                  : row['attempt_number'] != null
                                                  ? 'Attempt ${row['attempt_number']}'
                                                  : '${profileSectionName(section)} record')}',
                                      subtitle: profileRecordSubtitle(
                                        section,
                                        row,
                                      ),
                                      children: [
                                        ProfilePropertyGrid(
                                          values: <String, dynamic>{
                                            for (final key
                                                in (schema['sections'][section]['schema']['properties']
                                                        as Map)
                                                    .keys)
                                              if (row[key] != null &&
                                                  '${row[key]}'.isNotEmpty)
                                                '$key': row[key],
                                          },
                                          labels: row['reference_labels'],
                                        ),
                                        if (section == 'subjects')
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 16,
                                            ),
                                            child: Wrap(
                                              spacing: 20,
                                              runSpacing: 16,
                                              children: [
                                                Info(
                                                  'Attempts',
                                                  '${row['attempt_count'] ?? 0}',
                                                ),
                                                if (row['latest_attempt'] !=
                                                    null) ...[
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
                                                row['verification'] !=
                                                    'verified')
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
                                            if (!officer &&
                                                api.can('students.read'))
                                              TextButton(
                                                onPressed: () => correction(
                                                  schema,
                                                  section,
                                                  row,
                                                ),
                                                child: const Text(
                                                  'Request a correction',
                                                ),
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
                                                                  Navigator.pop(
                                                                    c,
                                                                    false,
                                                                  ),
                                                              child: const Text(
                                                                'Cancel',
                                                              ),
                                                            ),
                                                            FilledButton(
                                                              onPressed: () =>
                                                                  Navigator.pop(
                                                                    c,
                                                                    true,
                                                                  ),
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
                                  pager(data['total']),
                                ],
                              ),
                            ),
                          ),
                      ]
                    : [],
              ),
          ],
        );
      },
    ),
  );
  Future<void> uploadPhoto(dynamic student) async {
    if (uploadingPhoto) return;
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['png', 'jpg', 'jpeg'],
    );
    if (picked == null || !mounted) return;
    setState(() => uploadingPhoto = true);
    try {
      await api.request(
        '$base/photo',
        method: 'POST',
        data: FormData.fromMap({
          'expected_version': student['record_version'],
          'file': MultipartFile.fromBytes(
            await picked.readAsBytes(),
            filename: picked.name,
            contentType: DioMediaType.parse(
              picked.extension == 'png' ? 'image/png' : 'image/jpeg',
            ),
          ),
        }),
      );
      if (mounted) {
        toast(context, 'Profile photo saved');
        reload();
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => uploadingPhoto = false);
    }
  }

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

class StudentPhoto extends StatefulWidget {
  final String studentId, name;
  final int version;
  final bool hasPhoto;
  final double size;
  const StudentPhoto({
    super.key,
    required this.studentId,
    required this.version,
    required this.hasPhoto,
    this.name = '',
    this.size = 80,
  });
  @override
  State<StudentPhoto> createState() => _StudentPhotoState();
}

class _StudentPhotoState extends State<StudentPhoto> {
  Future<dynamic>? photo;
  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    photo = widget.hasPhoto
        ? api.request(
            '/v1/students/${widget.studentId}/photo',
            responseType: ResponseType.bytes,
          )
        : null;
  }

  @override
  void didUpdateWidget(StudentPhoto old) {
    super.didUpdateWidget(old);
    if (old.studentId != widget.studentId ||
        old.version != widget.version ||
        old.hasPhoto != widget.hasPhoto) {
      load();
    }
  }

  Widget initials() {
    final parts = widget.name.trim().split(RegExp(r'\s+'));
    return Container(
      height: widget.size,
      width: widget.size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFE8EFFF),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        parts
            .where((p) => p.isNotEmpty)
            .take(2)
            .map((p) => p[0])
            .join()
            .toUpperCase(),
        style: TextStyle(
          fontSize: widget.size * .325,
          color: blue,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => photo == null
      ? initials()
      : FutureBuilder(
          future: photo,
          builder: (_, data) => data.hasError
              ? Tooltip(message: 'Profile photo unavailable', child: initials())
              : ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: data.hasData
                      ? Image.memory(
                          Uint8List.fromList(List<int>.from(data.data)),
                          height: widget.size,
                          width: widget.size,
                          fit: BoxFit.cover,
                        )
                      : SizedBox(
                          height: widget.size,
                          width: widget.size,
                          child: Center(child: CircularProgressIndicator()),
                        ),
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
    if (section == 'skills' &&
        schema['master_hub'] != null &&
        masterRecords(schema, 'skills').isNotEmpty &&
        ['name', 'category'].contains(key)) {
      continue;
    }
    final prop = props[key] as Map;
    final types = prop['anyOf'] as List? ?? [prop];
    final typed = types.firstWhere(
      (p) => p['type'] != 'null',
      orElse: () => <String, dynamic>{},
    ) as Map;
    Map<String, String>? options = studentMasterOptions(
      schema,
      key,
      Map.from(row ?? {}),
      section: section,
    );
    if (key == 'skill_catalog_id' && schema['master_hub'] != null) {
      options = {
        for (final r in masterRecords(schema, 'skills'))
          r['id']: '${r['name']} · ${r['category']}',
        if (row?[key] != null) '${row![key]}': '${row['name']} (existing)',
      };
    }
    if (key == 'technologies' &&
        section == 'projects' &&
        masterRecords(schema, 'skills').isNotEmpty) {
      options = {
        for (final r in masterRecords(schema, 'skills')) r['name']: r['name'],
      };
    }
    if (options != null) {
      // Shared institution master data takes precedence over free text.
    } else if (refs.containsKey(key)) {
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
        required:
            row == null &&
            (required.contains(key) ||
                section == 'skills' &&
                    key == 'skill_catalog_id' &&
                    masterRecords(schema, 'skills').isNotEmpty),
        selectionValues: section == 'certifications' && key == 'title'
            ? {
                for (final r in masterRecords(schema, 'certifications'))
                  r['name']: {'issuer': '${r['issuer']}'},
              }
            : section == 'training' && key == 'title'
            ? {
                for (final r in masterRecords(schema, 'training'))
                  r['name']: {'provider': '${r['provider']}'},
              }
            : null,
        type:
            options != null &&
                [
                  'technologies',
                  'preferred_roles',
                  'preferred_locations',
                ].contains(key)
            ? 'tags'
            : typed['type'] == 'integer'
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
        dependsOn: {
          'state': 'country',
          'district': 'state',
          'city': 'district',
          'hostel_block': 'hostel_name',
          'hostel_room': 'hostel_block',
          'boarding_point': 'transport_route',
          'programme': 'college_name',
          'branch': 'programme',
        }[key],
        choicesBuilder:
            options != null &&
                [
                  'district',
                  'city',
                  'hostel_block',
                  'hostel_room',
                  'boarding_point',
                  'programme',
                  'branch',
                ].contains(key)
            ? (values) =>
                  studentMasterOptions(schema, key, values, section: section) ??
                  {}
            : null,
        optionGroups: key == 'state' && schema['entry_choices'] != null
            ? {
                for (final entry
                    in (schema['entry_choices']['states_by_country'] as Map)
                        .entries)
                  '${entry.key}': {for (final v in entry.value) '$v': '$v'},
              }
            : null,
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
        if (row != null && jsonEncode(values[key]) == jsonEncode(row[key])) {
          values.remove(key);
          continue;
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
  int maxFileBytes = 20000000;
  final documentSearch = TextEditingController();
  String documentVerification = '';
  @override
  void dispose() {
    documentSearch.dispose();
    super.dispose();
  }

  List<dynamic> visibleDocuments(dynamic data) => (data['items'] as List)
      .where(
        (row) =>
            (documentVerification.isEmpty ||
                row['verification'] == documentVerification) &&
            '${row['filename']} ${row['document_type_code']}'
                .toLowerCase()
                .contains(documentSearch.text.trim().toLowerCase()),
      )
      .toList();

  Future<void> upload(String code, dynamic previous) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: code == 'resume'
          ? ['pdf', 'docx']
          : ['pdf', 'png', 'jpg', 'jpeg'],
    );
    if (file == null) {
      return;
    }
    final size = await file.length();
    if (size == null || size > maxFileBytes) {
      if (mounted) {
        toast(
          context,
          'Choose a supported file no larger than $maxFileBytes bytes.',
        );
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
            contentType: DioMediaType.parse(
              file.name.toLowerCase().endsWith('.docx')
                  ? 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
                  : file.name.toLowerCase().endsWith('.png')
                  ? 'image/png'
                  : RegExp(
                      r'\.jpe?g$',
                      caseSensitive: false,
                    ).hasMatch(file.name)
                  ? 'image/jpeg'
                  : 'application/pdf',
            ),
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
      builder: (data, reload) => ProfileSectionPanel(
        'Documents & certificate evidence',
        trailing:
            api.can('students.read') ||
                api.user?['student_id'] == widget.studentId
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton.icon(
                    onPressed: () {
                      maxFileBytes =
                          types['max_file_bytes'] as int? ?? maxFileBytes;
                      upload('resume', null);
                    },
                    icon: const Icon(Icons.upload_file_outlined),
                    label: const Text('Upload resume'),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Upload document',
                    icon: const Icon(Icons.upload_file_outlined),
                    itemBuilder: (_) => (types['items'] as List)
                        .where(
                          (r) =>
                              widget.officer ||
                              (api.can('students.read') &&
                                  [
                                    'resume',
                                    'certification_evidence',
                                  ].contains(r['code'])) ||
                              [
                                'resume',
                                'certification_evidence',
                              ].contains(r['code']),
                        )
                        .map<PopupMenuEntry<String>>(
                          (r) => PopupMenuItem(
                            value: r['code'],
                            child: Text(r['name']),
                          ),
                        )
                        .toList(),
                    onSelected: (code) {
                      maxFileBytes =
                          types['max_file_bytes'] as int? ?? maxFileBytes;
                      upload(code, null);
                    },
                  ),
                ],
              )
            : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ProfileStatsStrip(
              metrics: [
                (
                  'Documents',
                  '${(data['items'] as List).length}',
                  Icons.folder_outlined,
                  profileBlue,
                ),
                for (final status in ['verified', 'pending', 'rejected'])
                  (
                    fieldLabel(status),
                    '${(data['items'] as List).where((r) => r['verification'] == status).length}',
                    status == 'verified'
                        ? Icons.verified_outlined
                        : status == 'rejected'
                        ? Icons.error_outline
                        : Icons.schedule,
                    status == 'verified'
                        ? const Color(0xFF079669)
                        : status == 'rejected'
                        ? const Color(0xFFBC3434)
                        : const Color(0xFFB56B08),
                  ),
              ],
            ),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 260,
                  child: TextField(
                    controller: documentSearch,
                    decoration: const InputDecoration(
                      labelText: 'Search documents',
                      prefixIcon: Icon(Icons.search, size: 18),
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SizedBox(
                  width: 200,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey(documentVerification),
                    initialValue: documentVerification,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Document verification',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('All statuses'),
                      ),
                      for (final status in ['verified', 'pending', 'rejected'])
                        DropdownMenuItem(
                          value: status,
                          child: Text(fieldLabel(status)),
                        ),
                    ],
                    onChanged: (value) =>
                        setState(() => documentVerification = value ?? ''),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    documentSearch.clear();
                    documentVerification = '';
                  }),
                  child: const Text('Clear filters'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if ((data['items'] as List).isNotEmpty &&
                visibleDocuments(data).isEmpty)
              const Empty(
                'No matching documents',
                'Try another search or clear the verification filter.',
              ),
            if ((data['items'] as List).isEmpty)
              const Empty(
                'No documents submitted',
                'Certificate files are private. Students can see metadata and verification status.',
              ),
            for (final row in visibleDocuments(data))
              ProfileRecordCard(
                icon: Icons.picture_as_pdf_outlined,
                color: const Color(0xFFCF4D55),
                title:
                    '${row['filename']}${row['is_current_resume'] == true ? ' · Current resume' : ''}',
                subtitle: profileRecordSubtitle('documents', row),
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
                          onPressed: () => previewPrivateDocument(
                            context,
                            '/v1/documents/${row['id']}/download',
                          ),
                          icon: const Icon(Icons.visibility_outlined),
                          label: const Text('Preview'),
                        ),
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
                      if (api.can('students.read') ||
                          (api.user?['student_id'] == widget.studentId &&
                              [
                                'resume',
                                'certification_evidence',
                              ].contains(row['document_type_code'])))
                        TextButton(
                          onPressed: () {
                            maxFileBytes =
                                types['max_file_bytes'] as int? ?? maxFileBytes;
                            upload(row['document_type_code'], row);
                          },
                          child: const Text('Submit new version'),
                        ),
                      if (widget.officer ||
                          (api.user?['student_id'] == widget.studentId &&
                              [
                                'resume',
                                'certification_evidence',
                              ].contains(row['document_type_code'])))
                        TextButton(
                          child: const Text('Delete document'),
                          onPressed: () async {
                            final confirmed = await showDialog<bool>(
                              context: context,
                              builder: (dialogContext) => AlertDialog(
                                title: const Text('Delete document?'),
                                content: const Text(
                                  'Remove this document from the active profile? Previous versions are retained for authorized access.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(dialogContext, false),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(dialogContext, true),
                                    child: const Text('Delete'),
                                  ),
                                ],
                              ),
                            );
                            if (confirmed != true) return;
                            try {
                              await api.request(
                                '/v1/students/${widget.studentId}/documents/${row['id']}/delete',
                                method: 'POST',
                                data: {
                                  'confirmed': true,
                                  'expected_version': row['record_version'],
                                },
                              );
                              reload();
                            } catch (e) {
                              if (context.mounted) toast(context, errorText(e));
                            }
                          },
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
                              trailing: row['can_download'] == true
                                  ? IconButton(
                                      tooltip: 'Download this version',
                                      icon: const Icon(Icons.download_outlined),
                                      onPressed: () async {
                                        try {
                                          final bytes = await api.request(
                                            '/v1/documents/${row['id']}/download?version=${v['version_number']}',
                                            responseType: ResponseType.bytes,
                                          );
                                          await saveDownload(
                                            List<int>.from(bytes),
                                            v['filename'] ?? row['filename'],
                                          );
                                        } catch (e) {
                                          if (context.mounted) {
                                            toast(context, errorText(e));
                                          }
                                        }
                                      },
                                    )
                                  : Text('${v['size_bytes']} bytes'),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}

class StudentSemesterMarks extends StatelessWidget {
  final Map<String, dynamic> data;
  const StudentSemesterMarks({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final semesters = List<Map<String, dynamic>>.from(data['semesters'] ?? [])
      ..sort(
        (a, b) =>
            ((a['number'] as num?) ?? 0).compareTo((b['number'] as num?) ?? 0),
      );
    final subjects = List<Map<String, dynamic>>.from(data['subjects'] ?? []);
    final attempts = List<Map<String, dynamic>>.from(data['attempts'] ?? []);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (semesters.isEmpty)
          const Panel(
            'Semester marks',
            child: Text('No semester records yet.'),
          ),
        for (final semester in semesters)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Panel(
              'Semester ${semester['number']} · ${semester['academic_year'] ?? ''}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 24,
                    runSpacing: 12,
                    children: [
                      Info('SGPA', '${semester['sgpa'] ?? 'Not recorded'}'),
                      Info('CGPA', '${semester['cgpa'] ?? 'Not recorded'}'),
                      Info(
                        'Credits earned',
                        '${semester['earned_credits'] ?? 'Not recorded'}',
                      ),
                      Status('${semester['verification'] ?? 'pending'}'),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (!subjects.any((s) => s['semester_id'] == semester['id']))
                    const Text('No subjects recorded for this semester.'),
                  for (final subject in subjects.where(
                    (s) => s['semester_id'] == semester['id'],
                  ))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${subject['subject_code'] ?? ''} · ${subject['subject_name'] ?? 'Subject'}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            'Credits: ${subject['credits'] ?? 'Not recorded'}',
                          ),
                          if (!attempts.any(
                            (a) => a['subject_id'] == subject['id'],
                          ))
                            const Text('Marks not recorded'),
                          for (final attempt
                              in (attempts
                                  .where(
                                    (a) => a['subject_id'] == subject['id'],
                                  )
                                  .toList()
                                ..sort(
                                  (a, b) => ((a['attempt_number'] as num?) ?? 0)
                                      .compareTo(
                                        (b['attempt_number'] as num?) ?? 0,
                                      ),
                                )))
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Wrap(
                                spacing: 20,
                                runSpacing: 8,
                                children: [
                                  Text(
                                    'Attempt ${attempt['attempt_number']} · ${attempt['exam_type'] ?? ''}',
                                  ),
                                  Text(
                                    'Internal: ${attempt['internal_marks'] ?? '—'} / ${subject['maximum_internal_marks'] ?? '—'}',
                                  ),
                                  Text(
                                    'External: ${attempt['external_marks'] ?? '—'} / ${subject['maximum_external_marks'] ?? '—'}',
                                  ),
                                  Text(
                                    'Grade: ${attempt['grade'] ?? '—'} · Points: ${attempt['grade_points'] ?? '—'}',
                                  ),
                                  Text(
                                    'Result: ${attempt['result_status'] ?? 'Not recorded'}',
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
          ),
      ],
    );
  }
}
