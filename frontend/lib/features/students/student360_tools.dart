part of '../../main.dart';

class Student360Tools extends StatefulWidget {
  const Student360Tools({super.key});
  @override
  State<Student360Tools> createState() => _Student360ToolsState();
}

class _Student360ToolsState extends State<Student360Tools> {
  int revision = 0;
  dynamic job;
  bool busy = false, partial = false;
  String csvSheet = 'Student master';
  String exportFormat = 'xlsx', exportCodes = '';
  final Map<String, Set<String>> exportFields = {
    'master': {
      'student_code',
      'first_name',
      'last_name',
      'roll_number',
      'university_registration_number',
    },
  };
  @override
  void initState() {
    super.initState();
    workspaceDrafts[this] = (
      dirty: () => job != null && job['status'] != 'committed',
      busy: () => busy,
    );
  }

  @override
  void dispose() {
    workspaceDrafts.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey(revision),
    path: '/v1/student-schema',
    builder: (schema, _) => DetailTabbedPage(
      header: [
        Heading(
          'Student 360 administration',
          'Field policies, academic reference data and linked workbook exchange.',
          action: TextButton(
            onPressed: () => context.go('/settings'),
            child: const Text('Back to settings'),
          ),
        ),
      ],
      panes: [
        DetailPane('Reference data', Icons.school_outlined, [
          Panel(
            'Academic reference data',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Grading policies are explicit and immutable. Create a new policy version to change calculations. No universal CGPA conversion is assumed.',
                  style: TextStyle(color: muted, height: 1.6),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final kind in [
                      'campuses',
                      'specializations',
                      'grading-schemes',
                      'skill-catalog',
                    ])
                      OutlinedButton.icon(
                        onPressed: () => addReference(kind),
                        icon: const Icon(Icons.add, size: 16),
                        label: Text(fieldLabel(kind)),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                for (final kind in [
                  'campuses',
                  'specializations',
                  'grading-schemes',
                  'skill-catalog',
                ])
                  ExpansionTile(
                    title: Text(
                      '${fieldLabel(kind)} · ${(schema['references'][kind] as List).length}',
                    ),
                    children: (schema['references'][kind] as List)
                        .map<Widget>(
                          (r) => ListTile(
                            dense: true,
                            title: Text(r['name']),
                            subtitle: SelectableText(
                              '${r['id']}${kind == 'grading-schemes' ? '\nScale ${r['scale']} · ${r['attempt_policy']} attempt · conversion ${r['percentage_multiplier'] ?? 'not configured'} × CGPA + ${r['percentage_offset'] ?? 'not configured'}' : ''}',
                            ),
                          ),
                        )
                        .toList(),
                  ),
              ],
            ),
          ),
        ]),
        DetailPane('Field policies', Icons.admin_panel_settings_outlined, [
          Remote(
            key: ValueKey('policies:$revision'),
            path: '/v1/student-field-permissions',
            builder: (data, _) => Panel(
              'Field-level editing & confidentiality',
              trailing: TextButton.icon(
                onPressed: () => addPolicy(schema),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Configure field'),
              ),
              child: Column(
                children: [
                  const Text(
                    'Students can edit skills, projects and certification submissions by default. Identity, marks, institution keys and verification states remain protected. Assistants require an explicit field grant.',
                    style: TextStyle(color: muted, height: 1.6),
                  ),
                  if ((data['items'] as List).isEmpty)
                    const Empty(
                      'Default policies are active',
                      'Add precise overrides for a role, section and field.',
                    ),
                  for (final row in data['items'])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${row['role']} · ${fieldLabel(row['section'])} · ${fieldLabel(row['field'])}',
                      ),
                      subtitle: Text(
                        'Edit ${row['can_edit']} · ${row['privacy']} · mask ${row['mask_for_student']} · file access ${row['can_read_file']}',
                      ),
                    ),
                ],
              ),
            ),
          ),
        ]),
        DetailPane('Import', Icons.upload_file_outlined, [
          Panel(
            'Linked student workbook import',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'The workbook links student profiles, school marks, degrees, semesters, subjects and exam attempts using student_code and stable record keys. Preview never saves student records.',
                  style: TextStyle(color: muted, height: 1.6),
                ),
                const SizedBox(height: 16),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Explicit partial-success mode',
                    style: TextStyle(fontSize: 13),
                  ),
                  subtitle: const Text(
                    'Default: any error rolls back the entire import.',
                    style: TextStyle(fontSize: 12),
                  ),
                  value: partial,
                  onChanged: busy
                      ? null
                      : (v) => setState(() {
                          partial = v;
                          job = null;
                        }),
                ),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: csvSheet,
                  decoration: const InputDecoration(
                    labelText: 'CSV target sheet (XLSX uses its sheet names)',
                  ),
                  items:
                      const [
                            'Student master',
                            'Contacts',
                            'Guardians',
                            'Class 10',
                            'Class 12',
                            'Diploma',
                            'Degree',
                            'Semesters',
                            'Subjects',
                            'Backlogs',
                            'Skills',
                            'Certifications',
                          ]
                          .map(
                            (name) => DropdownMenuItem(
                              value: name,
                              child: Text(name),
                            ),
                          )
                          .toList(),
                  onChanged: busy
                      ? null
                      : (value) => setState(() {
                          csvSheet = value!;
                          job = null;
                        }),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    OutlinedButton.icon(
                      onPressed: busy
                          ? null
                          : () async {
                              try {
                                final bytes = await api.request(
                                  '/v1/students/import/template',
                                  responseType: ResponseType.bytes,
                                );
                                await saveDownload(
                                  List<int>.from(bytes),
                                  'student360-template.xlsx',
                                );
                              } catch (e) {
                                if (context.mounted) {
                                  toast(context, errorText(e));
                                }
                              }
                            },
                      icon: const Icon(Icons.download),
                      label: const Text('Download workbook template'),
                    ),
                    ImportTemplateButtons(
                      path: '/v1/students/import/template',
                      filename:
                          'student360-${csvSheet.toLowerCase().replaceAll(' ', '-')}-template',
                      query: {'sheet': csvSheet},
                      formats: const ['csv'],
                      enabled: !busy,
                    ),
                    FilledButton.icon(
                      onPressed: busy ? null : preview,
                      icon: const Icon(Icons.upload_file_outlined),
                      label: Text(
                        busy
                            ? 'Processing…'
                            : 'Choose workbook / CSV & preview',
                      ),
                    ),
                    if (job != null && job['status'] != 'committed')
                      FilledButton(
                        onPressed:
                            busy ||
                                (!partial &&
                                    (job['errors'] as List).isNotEmpty) ||
                                (job['summary']['conflicts'] as List? ?? [])
                                    .isNotEmpty
                            ? null
                            : commit,
                        child: const Text('Commit this preview'),
                      ),
                  ],
                ),
                if (job != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 20,
                          runSpacing: 16,
                          children: [
                            Info('Import status', '${job['status']}'),
                            Info(
                              'Rows to create',
                              '${job['summary']['created']}',
                            ),
                            Info(
                              'Identical rows skipped',
                              '${job['summary']['skipped']}',
                            ),
                            Info('Errors', '${(job['errors'] as List).length}'),
                            Info(
                              'Records saved',
                              '${job['summary']['committed_rows'] ?? 0}',
                            ),
                          ],
                        ),
                        if (job['status'] != 'committed' &&
                            !partial &&
                            (job['errors'] as List).isNotEmpty)
                          const Text(
                            'No records have been saved. Correct the errors in Excel and upload the full workbook again.',
                          ),
                        if ((job['summary']['conflicts'] as List? ?? [])
                            .isNotEmpty)
                          const Text(
                            'Matching records need review. Use the student directory import to review duplicate choices before saving.',
                          ),
                        if ((job['errors'] as List).isNotEmpty)
                          ImportErrorDownload(
                            errors: List<dynamic>.from(job['errors']),
                          ),
                        for (final error in job['errors'])
                          ListTile(
                            dense: true,
                            leading: const Icon(
                              Icons.error_outline,
                              color: Colors.red,
                            ),
                            title: Text(
                              '${error['sheet']} · row ${error['row']}',
                            ),
                            subtitle: Text('${error['error']}'),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ]),
        DetailPane('Export', Icons.download_outlined, [
          Panel(
            'Role-filtered export builder',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Select exact fields. Government identifiers and certificate storage references are never exportable. Personal fields require officer authorization.',
                  style: TextStyle(color: muted, height: 1.6),
                ),
                const SizedBox(height: 12),
                for (final entry in (schema['sections'] as Map).entries)
                  ExpansionTile(
                    title: Text(fieldLabel(entry.key)),
                    subtitle: Text(
                      '${exportFields[entry.key]?.length ?? 0} selected fields',
                    ),
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: (entry.value['schema']['properties'] as Map)
                              .keys
                              .map<Widget>(
                                (field) => FilterChip(
                                  label: Text(
                                    fieldLabel(field),
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  selected:
                                      exportFields[entry.key]?.contains(
                                        field,
                                      ) ??
                                      false,
                                  onSelected: (v) => setState(() {
                                    final set = exportFields.putIfAbsent(
                                      entry.key,
                                      () => {},
                                    );
                                    v ? set.add(field) : set.remove(field);
                                    if (set.isEmpty) {
                                      exportFields.remove(entry.key);
                                    }
                                  }),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          try {
                            final bytes = await api.request(
                              '/v1/students/export',
                              method: 'POST',
                              data: {
                                'fields': {
                                  for (final e in exportFields.entries)
                                    e.key: e.value.toList(),
                                },
                                'format': exportFormat,
                                if (exportCodes.trim().isNotEmpty)
                                  'student_codes': exportCodes
                                      .split(',')
                                      .map((code) => code.trim())
                                      .where((code) => code.isNotEmpty)
                                      .toList(),
                              },
                              responseType: ResponseType.bytes,
                            );
                            await saveDownload(
                              List<int>.from(bytes),
                              'student360.$exportFormat',
                            );
                          } catch (e) {
                            if (context.mounted) {
                              toast(context, errorText(e));
                            }
                          }
                        },
                  icon: const Icon(Icons.download),
                  label: Text(
                    'Export selected fields (${exportFormat.toUpperCase()})',
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: 200,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: exportFormat,
                        decoration: const InputDecoration(
                          labelText: 'Export format',
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'xlsx',
                            child: Text('Excel workbook'),
                          ),
                          DropdownMenuItem(
                            value: 'csv',
                            child: Text('CSV (one section)'),
                          ),
                        ],
                        onChanged: (value) =>
                            setState(() => exportFormat = value!),
                      ),
                    ),
                    SizedBox(
                      width: 400,
                      child: TextField(
                        decoration: const InputDecoration(
                          labelText: 'Student codes, comma separated',
                          helperText: 'Blank exports all active students, maximum 1000.',
                        ),
                        onChanged: (value) => exportCodes = value,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ]),
        DetailPane('History', Icons.history, [
          Remote(
            key: ValueKey('imports:$revision'),
            path: '/v1/students/import/history',
            builder: (data, _) => Panel(
              'Import history',
              child: Column(
                children: (data['items'] as List)
                    .map<Widget>(
                      (row) => ListTile(
                        title: Text(
                          '${row['status']} · ${row['summary']['created']} created · ${(row['errors'] as List).length} errors',
                        ),
                        subtitle: Text('${row['created_at']}'),
                      ),
                    )
                    .toList(),
              ),
            ),
          ),
        ]),
      ],
    ),
  );
  Future<void> addReference(String kind) async {
    final catalog = await api.request('/catalog');
    if (!mounted) {
      return;
    }
    final fields = kind == 'grading-schemes'
        ? const [
            FieldSpec('name', 'Policy name / version', required: true),
            FieldSpec('scale', 'Maximum grade points', required: true),
            FieldSpec(
              'attempt_policy',
              'Attempt selection',
              required: true,
              options: {
                'latest': 'Latest attempt',
                'best': 'Best grade points',
              },
            ),
            FieldSpec(
              'percentage_multiplier',
              'Optional percentage multiplier',
            ),
            FieldSpec('percentage_offset', 'Optional percentage offset'),
          ]
        : kind == 'campuses'
        ? const [
            FieldSpec('name', 'Campus name', required: true),
            FieldSpec('code', 'Campus code', required: true),
          ]
        : kind == 'specializations'
        ? [
            const FieldSpec('name', 'Specialization name', required: true),
            FieldSpec(
              'course_id',
              'Course',
              required: true,
              options: {for (final c in catalog['courses']) c['id']: c['name']},
            ),
          ]
        : const [
            FieldSpec('name', 'Skill name', required: true),
            FieldSpec('category', 'Category', required: true),
          ];
    if (await showEditor(context, 'Add ${fieldLabel(kind)}', fields, {}, (
      values,
    ) {
      values.removeWhere((key, value) => value == null || value == '');
      return api.request(
        '/v1/student-reference/$kind',
        method: 'POST',
        data: values,
      );
    })) {
      setState(() => revision++);
    }
  }

  Future<void> addPolicy(dynamic schema) async {
    final selected = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Choose policy section'),
        children: [
          for (final key in [
            'master',
            ...(schema['sections'] as Map).keys.where((k) => k != 'master'),
            'documents',
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, key),
              child: Text(fieldLabel(key)),
            ),
        ],
      ),
    );
    if (selected == null || !mounted) {
      return;
    }
    final fields = selected == 'documents'
        ? (await api.request(
            '/v1/document-types',
          ))['items'].map((r) => r['code']).toList()
        : (schema['sections'][selected]['schema']['properties'] as Map).keys
              .toList();
    if (!mounted) {
      return;
    }
    if (await showEditor(
      context,
      'Configure ${fieldLabel(selected)}',
      [
        const FieldSpec(
          'role',
          'Role',
          required: true,
          options: {'student': 'Student', 'assistant': 'PO Assistant'},
        ),
        FieldSpec(
          'field',
          'Field / document type',
          required: true,
          options: {for (final field in fields) '$field': fieldLabel('$field')},
        ),
        const FieldSpec(
          'can_edit',
          'Allow editing / upload',
          required: true,
          options: {'true': 'Allow', 'false': 'Deny'},
        ),
        const FieldSpec(
          'privacy',
          'Privacy classification',
          required: true,
          options: {
            'public': 'Public',
            'personal': 'Personal',
            'confidential': 'Confidential',
          },
        ),
        const FieldSpec(
          'mask_for_student',
          'Mask in student presentation',
          required: true,
          options: {'true': 'Mask', 'false': 'Show'},
        ),
        if (selected == 'documents')
          const FieldSpec(
            'can_read_file',
            'Allow assistant file retrieval',
            required: true,
            options: {'true': 'Allow', 'false': 'Deny'},
          ),
      ],
      {
        'can_edit': 'false',
        'privacy': 'personal',
        'mask_for_student': 'false',
        'can_read_file': 'false',
      },
      (values) => api.request(
        '/v1/student-field-permissions',
        method: 'PUT',
        data: {
          ...values,
          'section': selected,
          'can_edit': values['can_edit'] == 'true',
          'mask_for_student': values['mask_for_student'] == 'true',
          'can_read_file': values['can_read_file'] == 'true',
        },
      ),
    )) {
      setState(() => revision++);
    }
  }

  Future<void> preview() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'csv'],
    );
    if (file == null) {
      return;
    }
    setState(() => busy = true);
    try {
      final result = await api.request(
        '/v1/students/import/preview',
        method: 'POST',
        data: FormData.fromMap({
          'partial_success': partial,
          'csv_sheet': csvSheet,
          'file': MultipartFile.fromBytes(
            await file.readAsBytes(),
            filename: file.name,
          ),
        }),
      );
      if (mounted) {
        setState(() => job = result);
      }
    } catch (e) {
      if (mounted) {
        toast(context, errorText(e));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> commit() async {
    setState(() => busy = true);
    try {
      final result = await api.request(
        '/v1/students/import/commit',
        method: 'POST',
        data: {'job_id': job['id']},
      );
      if (mounted) {
        setState(() {
          job = result;
          revision++;
        });
      }
    } catch (e) {
      if (mounted) {
        toast(context, errorText(e));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }
}
