part of '../../main.dart';

class StudentWorkspacePreview extends StatelessWidget {
  final String studentId;
  final VoidCallback? onOpenFull;
  final ValueChanged<String>? onOpenSection;
  const StudentWorkspacePreview({
    super.key,
    required this.studentId,
    this.onOpenFull,
    this.onOpenSection,
  });
  @override
  Widget build(BuildContext context) => Remote(
    path: '/v1/students/$studentId/360',
    builder: (data, _) => ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            TextButton.icon(
              onPressed: onOpenFull ?? () => context.go('/students/$studentId'),
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open full profile'),
            ),
            if (api.can('admin.write'))
              TextButton.icon(
                onPressed: () =>
                    context.go('/students/$studentId?section=contacts'),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Update contact details'),
              ),
          ],
        ),
        StudentProfileHeader(overview: data, studentId: studentId),
        const SizedBox(height: 16),
        StudentProfileOverview(
          overview: data,
          studentId: studentId,
          onOpen:
              onOpenSection ??
              (section) => context.go(
                Uri(
                  path: '/students/$studentId',
                  queryParameters: {'section': section},
                ).toString(),
              ),
        ),
      ],
    ),
  );
}

extension _DirectoryWorkspaceViews on _StudentDirectoryPageState {
  Future<void> verifySelectedRecords() async {
    String section = 'semesters';
    dynamic preview;
    String? failure;
    bool busy = false, reviewed = false;
    final checked = <String>{};
    final completed = await showDialog<bool>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: const Text('Review pending verification records'),
          content: SizedBox(
            width: 720,
            height: 500,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: section,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Record section',
                  ),
                  items: [
                    for (final key in [
                      'master',
                      'qualifications',
                      'degrees',
                      'semesters',
                      'attempts',
                      'skills',
                      'certifications',
                    ])
                      DropdownMenuItem(
                        value: key,
                        child: Text(fieldLabel(key)),
                      ),
                  ],
                  onChanged: busy
                      ? null
                      : (value) => update(() {
                          section = value!;
                          preview = null;
                          checked.clear();
                          reviewed = false;
                        }),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Text(
                    'Up to 50 students and 200 pending records per review. Inspect the data and supporting evidence before selecting records. This action does not edit marks.',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          update(() {
                            busy = true;
                            failure = null;
                          });
                          try {
                            final result = await api.request(
                              '$directoryApi/verification/preview',
                              method: 'POST',
                              data: {
                                'selection': selection,
                                'section': section,
                              },
                            );
                            if (dialog.mounted) {
                              update(() {
                                preview = result;
                                checked.clear();
                                reviewed = false;
                              });
                            }
                          } catch (e) {
                            if (dialog.mounted) {
                              update(() => failure = errorText(e));
                            }
                          } finally {
                            if (dialog.mounted) update(() => busy = false);
                          }
                        },
                  icon: const Icon(Icons.fact_check_outlined),
                  label: const Text('Load records for review'),
                ),
                if (busy) const LinearProgressIndicator(),
                if (failure != null)
                  Text(failure!, style: const TextStyle(color: Colors.red)),
                if (preview != null && preview['count'] == 0)
                  const Text('No pending records in this section.'),
                Expanded(
                  child: ListView(
                    children: [
                      for (final row in preview?['items'] ?? [])
                        CheckboxListTile(
                          value: checked.contains(row['id']),
                          onChanged: busy
                              ? null
                              : (yes) => update(
                                  () => yes == true
                                      ? checked.add(row['id'])
                                      : checked.remove(row['id']),
                                ),
                          title: Text(
                            row['student_name'],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                (row['values'] as Map).entries
                                    .map(
                                      (entry) =>
                                          '${fieldLabel(entry.key)}: ${entry.value ?? '—'}',
                                    )
                                    .join(' · '),
                              ),
                              TextButton(
                                onPressed: () => showStudentGridPreview(
                                  context,
                                  row['student_id'],
                                ),
                                child: const Text('Inspect Student 360'),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                CheckboxListTile(
                  dense: true,
                  value: reviewed,
                  onChanged: busy
                      ? null
                      : (value) => update(() => reviewed = value == true),
                  title: const Text(
                    'I reviewed the selected records and supporting evidence.',
                    style: TextStyle(fontSize: 12),
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: busy || checked.isEmpty || !reviewed
                  ? null
                  : () async {
                      update(() {
                        busy = true;
                        failure = null;
                      });
                      try {
                        await api.request(
                          '$directoryApi/verification/${preview['token']}/confirm',
                          method: 'POST',
                          data: {'record_ids': checked.toList()},
                        );
                        if (dialog.mounted) Navigator.pop(dialog, true);
                      } catch (e) {
                        if (dialog.mounted) {
                          update(() => failure = errorText(e));
                        }
                      } finally {
                        if (dialog.mounted) update(() => busy = false);
                      }
                    },
              child: Text('Verify ${checked.length} reviewed records'),
            ),
          ],
        ),
      ),
    );
    if (completed == true && mounted) {
      clearSelection();
      await fetch();
      if (mounted) await loadWorkQueues();
    }
  }

  Future<void> bulkEntryEdit() async {
    const fields = {
      'branch': 'Branch',
      'department_id': 'Department',
      'course_id': 'Course',
      'academic_batch_id': 'Batch',
      'current_year': 'Study year',
      'current_semester': 'Current semester',
      'admission_year': 'Admission year',
      'expected_graduation_year': 'Graduation year',
      'accommodation_type': 'Residence type',
      'nationality': 'Nationality',
      'mother_tongue': 'Mother tongue',
      'academic_regulation': 'Academic regulation',
    };
    String field = 'branch';
    String? value;
    String textValue = '';
    bool onlyEmpty = true, busy = false;
    dynamic preview;
    String? error;
    Map<String, String> choices() {
      final managed = studentMasterOptions(catalog, field, {});
      if (managed != null) return managed;
      if (field == 'branch') {
        return {
          for (final b
              in catalog?['institution']?['config']?['student_branches'] ?? [])
            '$b': '$b',
        };
      }
      final source = {
        'department_id': 'departments',
        'course_id': 'courses',
        'academic_batch_id': 'batches',
      }[field];
      if (source != null) {
        return {
          for (final row in catalog?[source] ?? [])
            '${row['id']}': '${row['name']}',
        };
      }
      if (field == 'current_year') {
        return {for (var n = 1; n <= 10; n++) '$n': 'Year $n'};
      }
      if (field == 'current_semester') {
        return {
          for (var n = 1; n <= 20; n++) '$n': 'Semester ${semesterRoman(n)}',
        };
      }
      if (field.endsWith('_year')) {
        return {
          for (var n = DateTime.now().year + 10; n >= 1950; n--) '$n': '$n',
        };
      }
      if (field == 'accommodation_type') {
        return {'hosteller': 'Hosteller', 'day_scholar': 'Day scholar'};
      }
      return {};
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: Text(
            preview == null
                ? 'Bulk edit $selectionCount students'
                : 'Review bulk changes',
          ),
          content: SizedBox(
            width: 640,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (preview == null) ...[
                    const Text(
                      'Choose one shared value. Existing information is preserved by default. Maximum 500 students per reviewed update.',
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: field,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Field to update',
                      ),
                      items: [
                        for (final entry in fields.entries)
                          DropdownMenuItem(
                            value: entry.key,
                            child: Text(entry.value),
                          ),
                      ],
                      onChanged: busy
                          ? null
                          : (v) => update(() {
                              field = v!;
                              value = null;
                              textValue = '';
                            }),
                    ),
                    const SizedBox(height: 16),
                    if (choices().isNotEmpty)
                      DropdownButtonFormField<String>(
                        key: ValueKey(field),
                        initialValue: value,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'New value',
                        ),
                        items: [
                          for (final entry in choices().entries)
                            DropdownMenuItem(
                              value: entry.key,
                              child: Text(entry.value),
                            ),
                        ],
                        onChanged: busy ? null : (v) => update(() => value = v),
                      )
                    else
                      TextField(
                        key: ValueKey(field),
                        enabled: !busy,
                        decoration: InputDecoration(
                          labelText: 'New ${fields[field]}',
                          helperText: field == 'branch'
                              ? 'Configure branch dropdown choices in Settings.'
                              : null,
                        ),
                        onChanged: (v) => textValue = v,
                      ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Fill empty values only'),
                      subtitle: const Text(
                        'Uncheck only when you intend to replace existing values.',
                      ),
                      value: onlyEmpty,
                      onChanged: busy
                          ? null
                          : (v) => update(() => onlyEmpty = v!),
                    ),
                  ] else ...[
                    Text(
                      '${preview['edits'].length} students will change; ${preview['skipped']} unchanged / already filled.',
                    ),
                    const Text(
                      'Master verification resets to Pending. All changes are audited. A stale record cancels the entire update.',
                      style: TextStyle(color: muted),
                    ),
                    const SizedBox(height: 12),
                    for (final row in (preview['edits'] as List).take(50))
                      ListTile(
                        dense: true,
                        title: Text('${row['name']}'),
                        subtitle: Text(
                          '${fields[field]}: ${row['before'][field] == null ? 'Empty' : choices()['${row['before'][field]}'] ?? row['before'][field]} → ${choices()['${row['values'][field]}'] ?? row['values'][field]}',
                        ),
                      ),
                    if ((preview['edits'] as List).length > 50)
                      const Text(
                        'Showing first 50 changes; the displayed total includes every reviewed student.',
                      ),
                  ],
                  if (error != null)
                    Text(error!, style: const TextStyle(color: Colors.red)),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            if (preview != null)
              TextButton(
                onPressed: busy ? null : () => update(() => preview = null),
                child: const Text('Back'),
              ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      update(() {
                        busy = true;
                        error = null;
                      });
                      try {
                        if (preview == null) {
                          final raw = value ?? textValue.trim();
                          if (raw.isEmpty) {
                            throw Exception('Choose or enter a value.');
                          }
                          final numeric = [
                            'current_year',
                            'current_semester',
                            'admission_year',
                            'expected_graduation_year',
                          ].contains(field);
                          final result = await api.request(
                            '/v1/data-entry/bulk/preview',
                            method: 'POST',
                            data: {
                              'selection': selection,
                              'values': {field: numeric ? int.parse(raw) : raw},
                              'only_empty': onlyEmpty,
                            },
                          );
                          update(() => preview = result);
                        } else {
                          final result = await api.request(
                            '/v1/data-entry/bulk/${preview['token']}/confirm',
                            method: 'POST',
                            data: {},
                          );
                          if (c.mounted) Navigator.pop(c);
                          if (mounted) {
                            clearSelection();
                            await fetch();
                            if (mounted) await loadWorkQueues();
                            if (mounted) {
                              toast(
                                context,
                                '${result['updated']} students updated',
                              );
                            }
                          }
                        }
                      } catch (e) {
                        update(() => error = errorText(e));
                      } finally {
                        if (c.mounted) update(() => busy = false);
                      }
                    },
              child: Text(
                busy
                    ? 'Working…'
                    : preview == null
                    ? 'Preview changes'
                    : 'Apply reviewed changes',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> bulkStudentStatus() async {
    await showEditor(
      context,
      'Review student status',
      const [
        FieldSpec(
          'status',
          'Student status',
          required: true,
          options: {
            'active': 'Active',
            'passed': 'Passed',
            'discontinued': 'Discontinued',
          },
        ),
      ],
      {},
      (values) async {
        final proposal = await api.request(
          '$directoryApi/status/preview',
          method: 'POST',
          data: {'selection': selection, 'status': values['status']},
        );
        if (!mounted) return {};
        final counts = <String, int>{};
        for (final row in proposal['changes']) {
          final before = '${row['before']['status']}';
          counts[before] = (counts[before] ?? 0) + 1;
        }
        final approved =
            await showDialog<bool>(
              context: context,
              builder: (dialog) => AlertDialog(
                title: Text(
                  'Review ${proposal['changes'].length} student updates',
                ),
                content: SizedBox(
                  width: 600,
                  height: 400,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Change to ${values['status']}. Current statuses: $counts. Unchanged records are skipped. Master verification resets to Pending.',
                      ),
                      Expanded(
                        child: ListView(
                          children: [
                            for (final row in proposal['changes'])
                              ListTile(
                                title: Text('${row['name'] ?? row['id']}'),
                                subtitle: Text(
                                  '${row['before']['status']} → ${values['status']}',
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialog, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(dialog, true),
                    child: const Text('Apply reviewed changes'),
                  ),
                ],
              ),
            ) ??
            false;
        if (!approved) return {};
        final result = await api.request(
          '/v1/grids/students/edits/${proposal['token']}/confirm',
          method: 'POST',
          data: {},
        );
        if (mounted) {
          clearSelection();
          await fetch();
          if (mounted) await loadWorkQueues();
        }
        return result;
      },
    );
  }

  Future<void> notifySelectedStudents({String? studentId}) async {
    try {
      final templates = await api.request('$communicationRoot/templates');
      if (!mounted) return;
      final items = templates['items'] as List;
      if (items.isEmpty) {
        toast(
          context,
          'Configure notification templates in Communications first.',
        );
        return;
      }
      final key = 'directory-${DateTime.now().microsecondsSinceEpoch}';
      await showEditor(
        context,
        'Review selected student notification',
        [
          FieldSpec(
            'template_id',
            'Message template',
            required: true,
            options: {
              for (final row in items)
                row['id']: '${row['name']} (${row['channel']})',
            },
          ),
          for (final variable in templates['variables'])
            if (variable != 'student_name')
              FieldSpec(variable, fieldLabel(variable)),
        ],
        {},
        (values) async {
          final recipients = await api.request(
            '$directoryApi/recipients',
            method: 'POST',
            data: studentId == null
                ? selection
                : {
                    'student_ids': [studentId],
                  },
          );
          final template = items.firstWhere(
            (row) => row['id'] == values['template_id'],
          );
          final payload = <String, dynamic>{
            'template_id': template['id'],
            'channel': template['channel'],
            'audience': {
              'kind': 'students',
              'student_ids': recipients['student_ids'],
            },
            'variables': {
              for (final variable in templates['variables'])
                if (variable != 'student_name' &&
                    '${values[variable] ?? ''}'.isNotEmpty)
                  variable: values[variable],
            },
            'idempotency_key': key,
          };
          final preview = await api.request(
            '$communicationRoot/audience-preview',
            method: 'POST',
            data: payload,
          );
          if (!mounted) return {};
          final samples = (preview['items'] as List)
              .map(
                (row) =>
                    '${row['student_name']}\n${row['subject']}\n${row['body']}',
              )
              .join('\n\n');
          final approved = await gridConfirm(
            context,
            'Review ${preview['count']} local notifications',
            '$samples\n\nLocal preview/outbox only. Email and WhatsApp are not sent externally.',
          );
          if (!approved) return {};
          return api.request(
            '$communicationRoot/batches',
            method: 'POST',
            data: {...payload, 'review_token': preview['review_token']},
          );
        },
      );
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<Map<String, dynamic>?> directoryExportOptions(bool all) async {
    final allowed = [
      'student_code',
      'name',
      'roll_number',
      'department',
      'course',
      'batch',
      'class10_percentage',
      'class12_percentage',
      'diploma_percentage',
      'cgpa',
      'cgpa_scale',
      'active_backlogs',
      'historical_backlogs',
      'skills',
      'placement_status',
      if (api.can('admin.write')) 'email',
      if (api.can('admin.write')) 'phone',
    ];
    var format = state['export_layout']?['format'] ?? 'xlsx';
    bool fullProfile = false;
    final ordered = List<String>.from(
      state['export_layout']?['columns'] ??
          allowed.where((key) => key != 'email' && key != 'phone').toList(),
    )..removeWhere((key) => !allowed.contains(key));
    final chosen = ordered.toSet();
    for (final key in allowed) {
      if (!ordered.contains(key)) ordered.add(key);
    }
    return showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (context, update) => AlertDialog(
          title: Text('Choose export columns and format'),
          content: SizedBox(
            width: 540,
            height: 500,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final entry in <String, List<String>>{
                        'Company shortlist': [
                          'student_code',
                          'name',
                          'department',
                          'course',
                          'cgpa',
                          'active_backlogs',
                          'skills',
                        ],
                        'Contact sheet': [
                          'student_code',
                          'name',
                          'department',
                          'email',
                          'phone',
                        ],
                        'Academic details': [
                          'student_code',
                          'name',
                          'class10_percentage',
                          'class12_percentage',
                          'diploma_percentage',
                          'cgpa',
                          'cgpa_scale',
                          'active_backlogs',
                          'historical_backlogs',
                        ],
                      }.entries)
                        ActionChip(
                          label: Text(entry.key),
                          onPressed: () => update(() {
                            fullProfile = false;
                            chosen
                              ..clear()
                              ..addAll(entry.value.where(allowed.contains));
                            ordered
                              ..removeWhere(chosen.contains)
                              ..insertAll(
                                0,
                                entry.value.where(allowed.contains),
                              );
                          }),
                        ),
                    ],
                  ),
                  Text(
                    chosen.any((key) => key == 'email' || key == 'phone') ||
                            fullProfile
                        ? 'Includes personal contact details. Aadhaar is always masked.'
                        : 'No email or phone fields selected. Aadhaar is always masked.',
                  ),
                  if (api.can('admin.write'))
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Full Student 360 workbook'),
                      subtitle: const Text(
                        'All profile sections, including contacts and guardians. Aadhaar is always masked. Up to 1,000 students.',
                      ),
                      value: fullProfile,
                      onChanged: (yes) => update(() {
                        fullProfile = yes;
                        if (yes) format = 'xlsx';
                      }),
                    ),
                  DropdownButtonFormField<String>(
                    key: ValueKey(format),
                    initialValue: format,
                    decoration: const InputDecoration(labelText: 'File format'),
                    items: const [
                      DropdownMenuItem(
                        value: 'xlsx',
                        child: Text('Excel (.xlsx)'),
                      ),
                      DropdownMenuItem(value: 'csv', child: Text('CSV')),
                    ],
                    onChanged: fullProfile
                        ? null
                        : (value) => update(() => format = value),
                  ),
                  if (!fullProfile)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: Text(
                        'Choose and reorder authorized columns. Save this search to reuse the export layout. Officers can explicitly include email and phone; primary contacts are used when available.',
                      ),
                    ),
                  if (!fullProfile)
                    SizedBox(
                      height: 260,
                      child: ReorderableListView.builder(
                        itemCount: ordered.length,
                        onReorderItem: (oldIndex, newIndex) => update(() {
                          ordered.insert(newIndex, ordered.removeAt(oldIndex));
                        }),
                        itemBuilder: (_, index) => CheckboxListTile(
                          key: ValueKey(ordered[index]),
                          dense: true,
                          title: Text(gridFieldLabel(ordered[index])),
                          value: chosen.contains(ordered[index]),
                          onChanged: (yes) => update(
                            () => yes == true
                                ? chosen.add(ordered[index])
                                : chosen.remove(ordered[index]),
                          ),
                        ),
                      ),
                    ),
                  if (!fullProfile)
                    const Text(
                      'Preview: sample from the current page (the full file uses your chosen scope)',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  if (!fullProfile)
                    SizedBox(
                      height: 90,
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ordered
                                  .where(chosen.contains)
                                  .map(gridFieldLabel)
                                  .join(' | '),
                            ),
                            for (final row
                                in rows
                                    .where(
                                      (row) => all || rowSelected(row['id']),
                                    )
                                    .take(3))
                              Text(
                                ordered
                                    .where(chosen.contains)
                                    .map((field) => '${row[field] ?? '—'}')
                                    .join(' | '),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: chosen.isEmpty
                  ? null
                  : () => Navigator.pop(dialog, {
                      'format': format,
                      'full_profile': fullProfile,
                      'columns': ordered.where(chosen.contains).toList(),
                    }),
              child: const Text('Download reviewed export'),
            ),
          ],
        ),
      ),
    );
  }

  List<GridColumnDefinition<Map<String, dynamic>>> get workspaceColumns {
    final fields = <(String, String, double)>[
      ('name', 'Student', 260),
      ('roll_number', 'Roll number', 130),
      ('email', 'Email', 240),
      ('phone', 'Mobile', 160),
      ('registration_number', 'Registration number', 170),
      ('department', 'Department', 120),
      ('skills', 'Skills', 170),
      ('course', 'Course', 160),
      ('batch', 'Batch', 120),
      ('linkedin_url', 'LinkedIn Profile', 150),
      ('project_details', 'Project Details', 260),
      ('class10_percentage', '10th %', 110),
      ('class12_percentage', '12th %', 110),
      ('cgpa', 'CGPA', 110),
      ('active_backlogs', 'Active backlogs', 130),
      ('historical_backlogs', 'Historical backlogs', 145),
      ('documents', 'Documents', 140),
      ('verification', 'Profile verification', 160),
      ('status', 'Student status', 130),
      ('readiness', 'Readiness', 130),
      ('placement_status', 'Placement', 150),
      ('completion', 'Profile %', 120),
      ('application_count', 'Applications', 120),
      ('interview_count', 'Interviews attended', 145),
      ('offer_count', 'Offers received', 130),
      ('created_at', 'Registered', 160),
    ];
    return [
      for (final (field, title, size) in fields)
        GridColumnDefinition<Map<String, dynamic>>(
          field: field,
          title: title,
          width: size,
          value: (row) => field == 'project_details'
              ? (row['projects'] as List? ?? [])
                    .map((p) => p['title'] ?? 'Restricted title')
                    .join(' · ')
              : row[field],
          sortable: ![
            'skills',
            'linkedin_url',
            'project_details',
          ].contains(field),
          editable: field == 'status' && api.can('admin.write'),
          options: field == 'status'
              ? const ['active', 'passed', 'discontinued']
              : null,
          type:
              [
                'cgpa',
                'class10_percentage',
                'class12_percentage',
                'active_backlogs',
                'historical_backlogs',
                'completion',
                'application_count',
                'interview_count',
                'offer_count',
              ].contains(field)
              ? 'number'
              : field == 'status'
              ? 'enum'
              : field == 'created_at'
              ? 'date'
              : 'text',
          group:
              [
                'name',
                'roll_number',
                'department',
                'course',
                'batch',
              ].contains(field)
              ? 'Identity'
              : 'Academic & placement',
          cellBuilder: field == 'name'
              ? (_, row) => student(row, contacts: false)
              : field == 'status'
              ? (_, row) => pill(
                  fieldLabel(row['status'] ?? 'unknown'),
                  row['status'] == 'active' ? const Color(0xFF079669) : muted,
                  icon: Icons.circle,
                )
              : field == 'skills'
              ? (_, row) => skillChips(row)
              : field == 'linkedin_url'
              ? (_, row) => linkedInCell(row)
              : field == 'project_details'
              ? (_, row) => projectDetailsCell(row, compact: true)
              : null,
        ),
    ];
  }

  Future<void> academicDirectoryFilters() async {
    final result = await showAcademicFilters(
      context,
      state['academic_filters'],
      count: (expression, token) async {
        final response = await api.request(
          '$directoryApi/query',
          method: 'POST',
          data: {
            ...state,
            'page': 1,
            'size': 1,
            'academic_filters': expression,
          },
          cancelToken: token,
        );
        return response['total'];
      },
    );
    if (result != null) change('academic_filters', result, immediate: true);
  }

  Future<void> advancedDirectoryFilters() async {
    final expression = await gridAdvancedFilters(
      context,
      workspaceColumns
          .where(
            (c) => ![
              'skills',
              'linkedin_url',
              'project_details',
            ].contains(c.field),
          )
          .toList(),
      state['filters'],
      count: (expression, cancellation) async {
        final response = await api.request(
          '$directoryApi/query',
          method: 'POST',
          data: {...state, 'filters': expression, 'page': 1, 'size': 1},
          cancelToken: cancellation,
        );
        return response['total'];
      },
    );
    if (expression != null) change('filters', expression, immediate: true);
  }

  Map<String, dynamic> get defaultStudentGridLayout {
    const primary = [
      'name',
      'roll_number',
      'email',
      'phone',
      'department',
      'status',
    ];
    return {
      'hidden': [
        for (final col in workspaceColumns)
          if (!primary.contains(col.field)) col.field,
      ],
      'columns': [
        ...primary,
        ...workspaceColumns
            .map((col) => col.field)
            .where((field) => !primary.contains(field)),
      ],
      'widths': {
        'name': 240.0,
        'department': 105.0,
        'cgpa': 85.0,
        'active_backlogs': 110.0,
        'placement_status': 140.0,
        'completion': 100.0,
      },
      'pins': {'name': 'left', 'roll_number': 'left'},
      'density': 'comfortable',
    };
  }

  Widget directoryGridTools() {
    final gridColumns = workspaceColumns;
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton.icon(
          icon: const Icon(Icons.account_tree_outlined, size: 16),
          label: const Text('Nested AND / OR criteria'),
          onPressed: academicDirectoryFilters,
        ),
        TextButton(
          onPressed: advancedDirectoryFilters,
          child: const Text('Other criteria'),
        ),
        TextButton(
          onPressed: selectMatching,
          child: Text('Select all ${data?['total'] ?? 0} matching students'),
        ),
        PopupMenuButton<String>(
          tooltip: 'Column presets',
          onSelected: applyColumnPreset,
          itemBuilder: (_) => [
            for (final title in [
              'Contact details',
              'Academic review',
              'Placement readiness',
            ])
              PopupMenuItem(value: title, child: Text(title)),
          ],
          child: const Padding(
            padding: EdgeInsets.all(10),
            child: Text('Column presets ▾'),
          ),
        ),
        PopupMenuButton<String>(
          tooltip: 'Row density',
          icon: const Icon(Icons.density_small, size: 18),
          onSelected: (value) => updateGridLayout({
            ...Map<String, dynamic>.from(
              state['grid_layout'] ?? defaultStudentGridLayout,
            ),
            'density': value,
          }),
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'compact', child: Text('Compact')),
            PopupMenuItem(value: 'comfortable', child: Text('Comfortable')),
            PopupMenuItem(value: 'spacious', child: Text('Spacious')),
          ],
        ),
        TextButton.icon(
          onPressed: () async {
            captureDirectoryGrid();
            final current = Map<String, dynamic>.from(
              state['grid_layout'] ?? {},
            );
            final hidden = Set<String>.from(current['hidden'] ?? []);
            final widths = Map<String, double>.from(current['widths'] ?? {});
            final pins = Map<String, String>.from(current['pins'] ?? {});
            final order = List<String>.from(
              current['columns'] ?? gridColumns.map((column) => column.field),
            );
            final saved = await gridColumnSettings(
              context,
              gridColumns,
              hidden,
              widths,
              pins,
              order,
            );
            if (saved == true && mounted) {
              updateGridLayout({
                'hidden': hidden.toList(),
                'widths': widths,
                'pins': pins,
                'columns': order,
              });
              writeUrl();
            }
          },
          icon: const Icon(Icons.view_column_outlined, size: 16),
          label: const Text('Columns'),
        ),
      ],
    );
  }

  Widget enterpriseResults(double width) {
    workspaceSelection.token = snapshotId;
    workspaceSelection.matchingCount = snapshotCount;
    final gridColumns = workspaceColumns;
    return Column(
      children: [
        PlacementDataGrid<Map<String, dynamic>>(
          key: directoryGridKey,
          adapter: HttpGridDataSourceAdapter('students'),
          embedded: true,
          actionsWidth: 230,
          maxEmbeddedHeight: 320,
          rowActionsBuilder: (row) => directoryQuickActions(row),
          showColumnGroups: false,
          columns: gridColumns,
          selectionController: workspaceSelection,
          defaultView: GridViewPreset(
            'Student workspace',
            Map<String, dynamic>.from(
              state['grid_layout'] ?? defaultStudentGridLayout,
            ),
          ),
          controlledPage: GridPage(
            rows: List<Map<String, dynamic>>.from(
              rows.map((r) => Map<String, dynamic>.from(r)),
            ),
            columns: gridColumns,
            total: data['total'],
            population: data['overall']['total'],
            title: 'Students',
          ),
          onPreview: (row) => previewStudent(row['id']),
          onControlledReload: fetch,
          actions: [
            GridActionDefinition(
              'Full profile',
              Icons.open_in_new,
              (row) => profile(row['id']),
            ),
          ],
          initialSorts: [
            for (final sort in state['sorts'] ?? [])
              GridSortDefinition(sort['field'], sort['direction']),
          ],
          onControlledSort: directorySort,
          onControlledFilter: (column) async {
            if (['linkedin_url', 'project_details'].contains(column.field)) {
              toast(context, 'Open the profile details from this column.');
              return;
            }
            final value = await gridFilterPopover(
              context,
              column,
              allowTopN: false,
            );
            if (value != null) {
              change(
                'filters',
                state['filters'] == null
                    ? value
                    : {
                        'op': 'and',
                        'children': [state['filters'], value],
                      },
                immediate: true,
              );
            }
          },
        ),
        pagination(),
      ],
    );
  }

  Widget compactResults(double width) {
    final list = compactList(width);
    if (state['view'] != '360' || width < 850) return list;
    final id = focusedStudent ?? (rows.isEmpty ? null : rows.first['id']);
    return SizedBox(
      height: 650,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: SingleChildScrollView(child: compactList(width * .6)),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 2,
            child: id == null
                ? const Center(child: Text('Select a student'))
                : Card(
                    child: StudentWorkspacePreview(
                      key: ValueKey(id),
                      studentId: id,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget compactList(double width) => Column(
    children: [
      for (final row in rows)
        Card(
          margin: const EdgeInsets.only(bottom: 6),
          child: ListTile(
            dense: true,
            leading: Checkbox(
              value: rowSelected(row['id']),
              onChanged: (yes) => selectRow(row['id'], yes == true),
            ),
            title: Row(
              children: [
                Expanded(child: student(row)),
                if (width > 600) ...[
                  academics(row),
                  const SizedBox(width: 24),
                  status(row),
                ],
              ],
            ),
            subtitle: width <= 600
                ? Text(
                    'CGPA ${score(row['cgpa'])} · ${text(row['active_backlogs'])} backlogs · ${text(row['placement_status'])}',
                  )
                : null,
            trailing: IconButton(
              tooltip: 'Preview Student 360°',
              icon: const Icon(Icons.chevron_right),
              onPressed: () => previewStudent(row['id']),
            ),
            onTap: () => previewStudent(row['id']),
          ),
        ),
      pagination(),
    ],
  );

  Widget directoryBreakdowns(double width) {
    final breakdowns = data?['insights']?['breakdowns'] as Map? ?? {};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            for (final (key, label) in [
              ('total', 'Matching students'),
              ('active', 'Active'),
              ('ready', 'Placement-ready'),
              ('with_backlogs', 'With backlogs'),
              ('incomplete', 'Academics incomplete'),
              ('placed', 'Placed'),
            ])
              Chip(label: Text('$label: ${data?['summary']?[key] ?? 0}')),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final (field, title) in [
              ('department_id', 'Department'),
              ('batch_id', 'Batch'),
              ('placement_status', 'Placement status'),
              ('documents', 'Document verification'),
            ])
              SizedBox(
                width: width > 800 ? (width - 12) / 2 : width,
                child: insightCard(
                  title,
                  SingleChildScrollView(
                    child: Column(
                      children: [
                        for (final value in breakdowns[field] ?? [])
                          ListTile(
                            dense: true,
                            title: Text(
                              text(value['label'], missing: 'Unassigned'),
                            ),
                            subtitle: LinearProgressIndicator(
                              value: data['total'] == 0
                                  ? 0
                                  : value['count'] / data['total'],
                            ),
                            trailing: Text('${value['count']}'),
                            onTap: () => change(
                              {
                                    'department_id': 'department_ids',
                                    'batch_id': 'batch_ids',
                                  }.containsKey(field)
                                  ? {
                                      'department_id': 'department_ids',
                                      'batch_id': 'batch_ids',
                                    }[field]!
                                  : field,
                              field == 'documents'
                                  ? value['key']
                                  : [value['key'] ?? '__missing__'],
                              immediate: true,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class DirectoryRecruitmentBoard extends StatefulWidget {
  final Map<String, dynamic> query;
  final void Function(String) onPreview;
  final String? initialDrive, initialRole;
  final void Function(String?, String?)? onScopeChanged;
  final bool Function(String)? isSelected;
  final void Function(String, bool)? onSelect;
  const DirectoryRecruitmentBoard({
    super.key,
    required this.query,
    required this.onPreview,
    this.initialDrive,
    this.initialRole,
    this.onScopeChanged,
    this.isSelected,
    this.onSelect,
  });
  @override
  State<DirectoryRecruitmentBoard> createState() =>
      _DirectoryRecruitmentBoardState();
}

class _DirectoryRecruitmentBoardState extends State<DirectoryRecruitmentBoard> {
  String? drive, jobRole;
  @override
  void initState() {
    super.initState();
    drive = widget.initialDrive;
    jobRole = widget.initialRole;
  }

  int revision = 0;
  String? error;
  bool busy = false;
  Future<void> move(dynamic row, String target) async {
    final approved = await gridConfirm(
      context,
      'Change application status?',
      '${row['name']} → ${fieldLabel(target)}. Current permissions, version and recruitment policies will be checked.',
    );
    if (!approved || !mounted) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await api.request(
        '$lifecycleRoot/applications/${row['application_id']}/status',
        method: 'POST',
        data: {'status': target, 'expected_version': row['record_version']},
      );
      if (mounted) setState(() => revision++);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Remote(
        path: '$lifecycleRoot/catalog',
        builder: (catalog, _) => Column(
          children: [
            DropdownButtonFormField<String>(
              initialValue: drive,
              decoration: const InputDecoration(
                labelText: 'Recruitment drive (required)',
              ),
              isExpanded: true,
              items: [
                for (final row in catalog['drives'] ?? [])
                  DropdownMenuItem(
                    value: row['id'] as String,
                    child: Text(row['title'], overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (value) => setState(() {
                      drive = value;
                      jobRole = null;
                      revision++;
                      widget.onScopeChanged?.call(drive, jobRole);
                    }),
            ),
            if (drive != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: DropdownButtonFormField<String>(
                  key: ValueKey(drive),
                  initialValue: jobRole ?? '',
                  decoration: const InputDecoration(labelText: 'Job role'),
                  isExpanded: true,
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('All roles in this drive'),
                    ),
                    for (final row in catalog['job_roles'] ?? [])
                      if (row['drive_id'] == drive)
                        DropdownMenuItem(
                          value: row['id'] as String,
                          child: Text(
                            row['title'],
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                  ],
                  onChanged: busy
                      ? null
                      : (value) => setState(() {
                          jobRole = value!.isEmpty ? null : value;
                          revision++;
                          widget.onScopeChanged?.call(drive, jobRole);
                        }),
                ),
              ),
          ],
        ),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'Drive-specific applications · up to 25 cards per stage. Offer release and placement use the offer and joining workflows.',
        ),
      ),
      if (error != null)
        Text(error!, style: const TextStyle(color: Colors.red)),
      if (busy) const LinearProgressIndicator(),
      if (drive != null)
        Remote(
          key: ValueKey('$drive:$revision:${jsonEncode(widget.query)}'),
          path: '$directoryApi/board',
          method: 'POST',
          data: {
            ...widget.query,
            'drive_id': drive,
            if (jobRole != null) 'job_role_id': jobRole,
          },
          builder: (data, _) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final column in data['columns'])
                  SizedBox(
                    width: 265,
                    child: DragTarget<Map<String, dynamic>>(
                      onWillAcceptWithDetails: (details) =>
                          !busy &&
                          api.can('companies.write') &&
                          (details.data['allowed_transitions'] as List)
                              .contains(column['target']),
                      onAcceptWithDetails: (details) =>
                          move(details.data, column['target']),
                      builder: (context, incoming, rejected) => Card(
                        color: incoming.isEmpty
                            ? const Color(0xFFF2F6FC)
                            : const Color(0xFFDDEBFF),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            children: [
                              ListTile(
                                dense: true,
                                title: Text(
                                  column['title'],
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                trailing: Text('${column['total']}'),
                              ),
                              for (final row in column['items'])
                                LongPressDraggable<Map<String, dynamic>>(
                                  data: Map<String, dynamic>.from(row),
                                  feedback: Material(
                                    elevation: 5,
                                    child: SizedBox(
                                      width: 240,
                                      child: ListTile(title: Text(row['name'])),
                                    ),
                                  ),
                                  child: Card(
                                    child: ListTile(
                                      leading: widget.onSelect == null
                                          ? null
                                          : Checkbox(
                                              value:
                                                  widget.isSelected?.call(
                                                    row['student_id'],
                                                  ) ??
                                                  false,
                                              onChanged: (value) =>
                                                  widget.onSelect!(
                                                    row['student_id'],
                                                    value == true,
                                                  ),
                                            ),
                                      title: Text(row['name']),
                                      subtitle: Text(
                                        '${row['roll_number'] ?? '—'}\n${listContactText(row)}\n${fieldLabel(row['status'] ?? 'not_applied')}',
                                      ),
                                      onTap: () =>
                                          widget.onPreview(row['student_id']),
                                      trailing:
                                          (row['allowed_transitions'] as List)
                                                  .isEmpty ||
                                              !api.can('companies.write')
                                          ? IconButton(
                                              tooltip: 'Review student profile',
                                              icon: const Icon(
                                                Icons.open_in_new,
                                                size: 16,
                                              ),
                                              onPressed: () => widget.onPreview(
                                                row['student_id'],
                                              ),
                                            )
                                          : PopupMenuButton<String>(
                                              tooltip: 'Application actions',
                                              onSelected: (value) =>
                                                  move(row, value),
                                              itemBuilder: (_) => [
                                                if (api.can('companies.write'))
                                                  for (final target
                                                      in row['allowed_transitions'])
                                                    PopupMenuItem(
                                                      value: target,
                                                      enabled: !busy,
                                                      child: Text(
                                                        fieldLabel(target),
                                                      ),
                                                    ),
                                              ],
                                            ),
                                    ),
                                  ),
                                ),
                              if (column['total'] > column['items'].length)
                                TextButton(
                                  onPressed: () => context.go('/applications'),
                                  child: const Text(
                                    'Open paginated applications',
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
    ],
  );
}
