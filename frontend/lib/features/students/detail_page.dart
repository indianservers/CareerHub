part of '../../main.dart';

class DetailPage extends StatefulWidget {
  final String id;
  final bool student;
  const DetailPage({super.key, required this.id, required this.student});
  @override
  State<DetailPage> createState() => _DetailPageState();
}

class _DetailPageState extends State<DetailPage> {
  int tab = 0;
  String get root => widget.student ? '/students' : '/companies';
  List<String> get tabs => widget.student
      ? [
          'Overview',
          'Academics',
          'Skills',
          'Certifications',
          'Projects',
          'Internships',
          'Contacts',
          'Guardians',
          'Addresses',
          'Documents',
          'Placement history',
        ]
      : [
          'Overview',
          'HR contacts',
          'Notes',
          'Locations',
          'Hiring history',
          'Job openings',
          'Drives',
          'Documents',
        ];
  Future<void> add(dynamic data, VoidCallback reload) async {
    final section = tabs[tab].toLowerCase().replaceAll(' ', '_');
    final fields = section == 'academics'
        ? const [
            FieldSpec(
              'number',
              'Semester number (1–20)',
              type: 'number',
              required: true,
            ),
            FieldSpec('academic_year', 'Academic year'),
            FieldSpec('sgpa', 'SGPA / 10', type: 'number'),
            FieldSpec('cgpa', 'CGPA / 10', type: 'number'),
            FieldSpec(
              'total_credits',
              'Total credits',
              type: 'number',
              required: true,
            ),
            FieldSpec(
              'earned_credits',
              'Earned credits',
              type: 'number',
              required: true,
            ),
          ]
        : sectionFields(section);
    if (await showEditor(
      context,
      'Add ${section.replaceAll('_', ' ')}',
      fields,
      {},
      (values) => api.request(
        '$root/${widget.id}/${section == 'academics'
            ? 'semesters'
            : widget.student
            ? 'sections/$section'
            : section}',
        method: 'POST',
        data: section == 'academics' ? values : {'data': values},
      ),
    )) {
      reload();
    }
  }

  @override
  Widget build(BuildContext context) => Remote(
    path: '$root/${widget.id}',
    builder: (data, reload) {
      final editable = api.can(
        widget.student ? 'students.write' : 'companies.write',
      );
      final section = tabs[tab].toLowerCase().replaceAll(' ', '_');
      final selfEditable =
          widget.student &&
          (api.user?['editable_fields'] as List? ??
                  ['skills', 'certifications'])
              .contains(section);
      final future = widget.student
          ? section == 'placement_history'
          : [
              'hiring_history',
              'job_openings',
              'drives',
              'documents',
            ].contains(section);
      return PageContent(
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => context.go(
                widget.student && !api.can('students.read') ? '/' : root,
              ),
              icon: const Icon(Icons.arrow_back, size: 16),
              label: const Text('Back to workspace'),
            ),
          ),
          const SizedBox(height: 14),
          Heading(
            data[widget.student ? 'full_name' : 'name'],
            widget.student
                ? '${data['roll_number']}  ·  ${data['registration_number']}'
                : (data['industry'].isEmpty
                      ? 'Company profile'
                      : data['industry']),
            action: editable
                ? OutlinedButton.icon(
                    onPressed: () async {
                      final catalog = await api.request('/catalog');
                      if (!context.mounted) {
                        return;
                      }
                      if (await showEditor(
                        context,
                        widget.student ? 'Edit student' : 'Edit company',
                        widget.student ? studentFields(catalog) : companyFields,
                        data,
                        (values) => api.request(
                          '$root/${widget.id}',
                          method: 'PUT',
                          data: {
                            ...values,
                            if (widget.student) 'identity': data['identity'],
                            if (!widget.student) 'details': data['details'],
                          },
                        ),
                      )) {
                        reload();
                      }
                    },
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Edit profile'),
                  )
                : const Status('Read only'),
          ),
          SizedBox(
            height: 50,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: tabs.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) => ChoiceChip(
                label: Text(tabs[i]),
                selected: tab == i,
                onSelected: (_) => setState(() => tab = i),
                showCheckmark: false,
                selectedColor: blue,
                labelStyle: TextStyle(color: tab == i ? Colors.white : muted),
              ),
            ),
          ),
          const SizedBox(height: 24),
          if (tab == 0)
            Panel(
              widget.student ? 'Student information' : 'Company information',
              child: Wrap(
                spacing: 24,
                runSpacing: 24,
                children: [
                  for (final key
                      in widget.student
                          ? [
                              'full_name',
                              'roll_number',
                              'registration_number',
                              'status',
                              'created_at',
                            ]
                          : [
                              'name',
                              'website',
                              'industry',
                              'status',
                              'created_at',
                            ])
                    Info(
                      key.replaceAll('_', ' ').toUpperCase(),
                      '${data[key] ?? 'Not recorded'}',
                    ),
                  if (widget.student && editable)
                    TextButton.icon(
                      onPressed: () async {
                        if (await showEditor(
                          context,
                          'Personal details',
                          const [
                            FieldSpec('preferred_name', 'Preferred name'),
                            FieldSpec(
                              'date_of_birth',
                              'Date of birth (YYYY-MM-DD)',
                            ),
                            FieldSpec('gender', 'Gender'),
                            FieldSpec('admission_year', 'Admission year'),
                            FieldSpec('graduation_year', 'Graduation year'),
                            FieldSpec('specialization', 'Specialization'),
                          ],
                          data['identity'],
                          (values) => api.request(
                            '$root/${widget.id}',
                            method: 'PUT',
                            data: {
                              for (final key in [
                                'full_name',
                                'roll_number',
                                'registration_number',
                                'department_id',
                                'course_id',
                                'batch_id',
                              ])
                                key: data[key],
                              'identity': values,
                            },
                          ),
                        )) {
                          reload();
                        }
                      },
                      icon: const Icon(Icons.badge_outlined),
                      label: const Text('Personal details'),
                    ),
                  if (widget.student)
                    ...((data['identity'] as Map).entries.map(
                      (e) => Info(e.key.replaceAll('_', ' '), '${e.value}'),
                    )),
                ],
              ),
            ),
          if (future)
            const Panel(
              'Recruitment workspace',
              child: Empty(
                'Coming in the recruitment phase',
                'This workflow is not available yet. No placement activity has been inferred.',
              ),
            ),
          if (widget.student && section == 'documents')
            DocumentsPanel(studentId: widget.id),
          if (tab > 0 && !future && section != 'documents')
            Panel(
              tabs[tab],
              trailing: editable || selfEditable
                  ? TextButton.icon(
                      onPressed: () => add(data, reload),
                      icon: const Icon(Icons.add, size: 16),
                      label: Text(
                        section == 'academics'
                            ? 'Add / update semester'
                            : 'Add record',
                      ),
                    )
                  : null,
              child: section == 'academics'
                  ? academicView(data, reload)
                  : records(data[section] as List? ?? [], section, reload),
            ),
          if (tab == 0 &&
              widget.student &&
              api.can('students.archive') &&
              data['status'] != 'archived')
            Padding(
              padding: const EdgeInsets.only(top: 24),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: Colors.red),
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('Archive student?'),
                        content: const Text(
                          'The record will be retained and excluded from active lists.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('Archive'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == true) {
                      try {
                        await api.request(
                          '$root/${widget.id}/archive',
                          method: 'POST',
                        );
                        reload();
                      } catch (e) {
                        if (context.mounted) {
                          toast(context, errorText(e));
                        }
                      }
                    }
                  },
                  icon: const Icon(Icons.archive_outlined),
                  label: const Text('Archive student'),
                ),
              ),
            ),
        ],
      );
    },
  );
  Widget records(List rows, String section, VoidCallback reload) => rows.isEmpty
      ? const Empty(
          'No records yet',
          'Records added here will be saved to the institution workspace.',
        )
      : Column(
          children: rows
              .map<Widget>(
                (r) => Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    border: Border.all(color: const Color(0xFFE5EAF3)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 24,
                        runSpacing: 16,
                        children: ((r['data'] ?? {}) as Map).entries
                            .where(
                              (e) => e.value != null && '${e.value}'.isNotEmpty,
                            )
                            .map<Widget>(
                              (e) => Info(
                                e.key.replaceAll('_', ' '),
                                '${e.value}',
                              ),
                            )
                            .toList(),
                      ),
                      if (api.can(
                            widget.student
                                ? 'students.write'
                                : 'companies.write',
                          ) ||
                          (widget.student &&
                              (api.user?['editable_fields'] as List? ?? [])
                                  .contains(section)))
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () async {
                              final fields = section == 'qualifications'
                                  ? qualificationFields
                                  : sectionFields(section);
                              if (await showEditor(
                                context,
                                'Edit ${section.replaceAll('_', ' ')}',
                                fields,
                                r['data'],
                                (values) => api.request(
                                  '$root/${widget.id}/${widget.student ? 'sections/$section' : section}/${r['id']}',
                                  method: 'PUT',
                                  data: {'data': values},
                                ),
                              )) {
                                reload();
                              }
                            },
                            icon: const Icon(Icons.edit_outlined, size: 14),
                            label: const Text('Edit'),
                          ),
                        ),
                      if (r['verification'] != null)
                        Row(
                          children: [
                            Status(r['verification']),
                            if (api.can('academics.write') &&
                                r['verification'] != 'verified')
                              TextButton(
                                onPressed: () async {
                                  try {
                                    await api.request(
                                      '/verify/$section/${r['id']}',
                                      method: 'POST',
                                    );
                                    reload();
                                  } catch (e) {
                                    if (mounted) {
                                      toast(context, errorText(e));
                                    }
                                  }
                                },
                                child: const Text('Verify'),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              )
              .toList(),
        );
  Widget academicView(dynamic data, VoidCallback reload) {
    final rows = data['semesters'] as List;
    rows.sort((a, b) => (a['number'] as int).compareTo(b['number']));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (api.can('academics.write'))
          Wrap(
            spacing: 12,
            children: [
              TextButton.icon(
                onPressed: () async {
                  if (await showEditor(
                    context,
                    'Add qualification',
                    const [
                      FieldSpec(
                        'level',
                        'Level',
                        required: true,
                        options: {
                          '10th': 'Class 10',
                          '12th': 'Class 12',
                          'diploma': 'Diploma',
                          'other': 'Other',
                        },
                      ),
                      FieldSpec('board', 'Board / university'),
                      FieldSpec(
                        'institution',
                        'School / institution',
                        required: true,
                      ),
                      FieldSpec('passing_year', 'Passing year', type: 'number'),
                      FieldSpec('marks', 'Marks obtained'),
                      FieldSpec('maximum_marks', 'Maximum marks'),
                      FieldSpec('percentage', 'Percentage'),
                      FieldSpec('grade', 'Grade'),
                      FieldSpec('result', 'Result'),
                    ],
                    {},
                    (values) => api.request(
                      '/students/${widget.id}/sections/qualifications',
                      method: 'POST',
                      data: {'data': values},
                    ),
                  )) {
                    reload();
                  }
                },
                icon: const Icon(Icons.add),
                label: const Text('Class 10 / 12 / diploma'),
              ),
              TextButton.icon(
                onPressed: () async {
                  if (await showEditor(
                    context,
                    'Record backlog',
                    const [
                      FieldSpec('subject', 'Subject', required: true),
                      FieldSpec(
                        'semester',
                        'Semester',
                        required: true,
                        type: 'number',
                      ),
                    ],
                    {},
                    (values) => api.request(
                      '/students/${widget.id}/backlogs',
                      method: 'POST',
                      data: values,
                    ),
                  )) {
                    reload();
                  }
                },
                icon: const Icon(Icons.add),
                label: const Text('Backlog'),
              ),
            ],
          ),
        records(data['qualifications'], 'qualifications', reload),
        const SizedBox(height: 20),
        const Text(
          'Degree semester records',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 14),
        if (rows.isEmpty)
          const Empty(
            'No semester results recorded',
            'Missing marks stay unknown until an authorized officer records them.',
          ),
        for (final r in rows)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              backgroundColor: const Color(0xFFEEF2FF),
              child: Text(
                '${r['number']}',
                style: const TextStyle(color: blue),
              ),
            ),
            title: Text(
              'Semester ${r['number']}   ·   SGPA ${r['sgpa'] ?? '—'}   ·   CGPA ${r['cgpa'] ?? '—'}',
              style: const TextStyle(fontSize: 13),
            ),
            subtitle: Text(
              '${r['earned_credits']} / ${r['total_credits']} credits',
              style: const TextStyle(color: muted, fontSize: 11),
            ),
            trailing:
                r['verification'] != 'verified' && api.can('academics.write')
                ? TextButton(
                    onPressed: () async {
                      try {
                        await api.request(
                          '/verify/semesters/${r['id']}',
                          method: 'POST',
                        );
                        reload();
                      } catch (e) {
                        if (mounted) {
                          toast(context, errorText(e));
                        }
                      }
                    },
                    child: const Text('Verify'),
                  )
                : Status(r['verification']),
          ),
        const Divider(height: 36),
        const Text(
          'Backlog history',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        if ((data['backlogs'] as List).isEmpty)
          const Empty(
            'No backlogs recorded',
            'Cleared subjects remain in the history.',
          ),
        for (final r in data['backlogs'])
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(r['subject']),
            subtitle: Text('Semester ${r['semester']}'),
            trailing: r['cleared_at'] != null
                ? const Status('cleared')
                : api.can('academics.write')
                ? TextButton(
                    onPressed: () async {
                      try {
                        await api.request(
                          '/backlogs/${r['id']}/clear',
                          method: 'POST',
                        );
                        reload();
                      } catch (e) {
                        if (mounted) {
                          toast(context, errorText(e));
                        }
                      }
                    },
                    child: const Text('Mark cleared'),
                  )
                : const Status('active'),
          ),
      ],
    );
  }
}

List<FieldSpec> sectionFields(String section) => switch (section) {
  'skills' => const [
    FieldSpec('name', 'Skill', required: true),
    FieldSpec('category', 'Category'),
    FieldSpec(
      'proficiency',
      'Proficiency',
      options: {
        'beginner': 'Beginner',
        'intermediate': 'Intermediate',
        'advanced': 'Advanced',
      },
    ),
    FieldSpec('experience', 'Experience / exposure'),
  ],
  'certifications' => const [
    FieldSpec('title', 'Certification title', required: true),
    FieldSpec('issuer', 'Issuing organization', required: true),
    FieldSpec('issue_date', 'Issue date'),
    FieldSpec('expiry_date', 'Expiry date'),
    FieldSpec('credential_id', 'Credential ID'),
    FieldSpec('verification_url', 'Verification URL'),
  ],
  'projects' => const [
    FieldSpec('title', 'Project title', required: true),
    FieldSpec('description', 'Description', type: 'multiline'),
    FieldSpec('technologies', 'Technology stack'),
    FieldSpec('contribution', 'Your contribution'),
    FieldSpec('repository', 'Repository URL'),
    FieldSpec('demo', 'Demo URL'),
  ],
  'internships' => const [
    FieldSpec('company', 'Company', required: true),
    FieldSpec('role', 'Role', required: true),
    FieldSpec('start_date', 'Start date'),
    FieldSpec('end_date', 'End date'),
    FieldSpec('outcome', 'Outcome', type: 'multiline'),
  ],
  'contacts' => const [
    FieldSpec('college_email', 'College email'),
    FieldSpec('personal_email', 'Personal email'),
    FieldSpec('mobile', 'Mobile number'),
    FieldSpec('alternate_mobile', 'Alternate contact'),
  ],
  'guardians' => const [
    FieldSpec('name', 'Full name', required: true),
    FieldSpec('relationship', 'Relationship', required: true),
    FieldSpec('mobile', 'Contact number'),
    FieldSpec('occupation', 'Occupation'),
    FieldSpec('emergency', 'Emergency contact (yes/no)'),
  ],
  'addresses' => const [
    FieldSpec(
      'type',
      'Address type',
      options: {'permanent': 'Permanent', 'current': 'Current'},
    ),
    FieldSpec('address', 'Address', type: 'multiline', required: true),
    FieldSpec('city', 'City'),
    FieldSpec('state', 'State'),
    FieldSpec('country', 'Country'),
    FieldSpec('postal_code', 'Postal code'),
  ],
  'hr_contacts' => const [
    FieldSpec('full_name', 'Full name', required: true),
    FieldSpec('designation', 'Designation'),
    FieldSpec('official_email', 'Official email'),
    FieldSpec('business_mobile', 'Business mobile'),
    FieldSpec('whatsapp', 'WhatsApp (if authorized)'),
    FieldSpec('office_location', 'Office location'),
    FieldSpec('primary_contact', 'Primary contact (yes/no)'),
    FieldSpec('relationship_owner', 'Relationship owner'),
    FieldSpec('notes', 'Notes', type: 'multiline'),
  ],
  'locations' => const [
    FieldSpec('city', 'City', required: true),
    FieldSpec('address', 'Office address', type: 'multiline'),
  ],
  _ => const [
    FieldSpec('title', 'Title', required: true),
    FieldSpec('notes', 'Notes', type: 'multiline', required: true),
  ],
};

const qualificationFields = [
  FieldSpec(
    'level',
    'Level',
    required: true,
    options: {
      '10th': 'Class 10',
      '12th': 'Class 12',
      'diploma': 'Diploma',
      'other': 'Other',
    },
  ),
  FieldSpec('board', 'Board / university'),
  FieldSpec('institution', 'School / institution', required: true),
  FieldSpec('passing_year', 'Passing year', type: 'number'),
  FieldSpec('marks', 'Marks obtained'),
  FieldSpec('maximum_marks', 'Maximum marks'),
  FieldSpec('percentage', 'Percentage'),
  FieldSpec('grade', 'Grade'),
  FieldSpec('result', 'Result'),
];

class DocumentsPanel extends StatefulWidget {
  final String studentId;
  const DocumentsPanel({super.key, required this.studentId});
  @override
  State<DocumentsPanel> createState() => _DocumentsPanelState();
}

class _DocumentsPanelState extends State<DocumentsPanel> {
  int revision = 0;
  bool uploading = false;
  @override
  Widget build(BuildContext context) => Panel(
    'Certificate evidence',
    trailing: TextButton.icon(
      onPressed: uploading
          ? null
          : () async {
              final picked = await FilePicker.pickFiles(
                type: FileType.custom,
                allowedExtensions: ['pdf'],
              );
              if (picked.isEmpty || !context.mounted) {
                return;
              }
              final file = picked.single;
              final size = await file.length();
              if (!context.mounted) {
                return;
              }
              if (size == null || size > 5000000) {
                toast(context, 'Choose a PDF no larger than 5 MB.');
                return;
              }
              setState(() => uploading = true);
              try {
                await api.request(
                  '/students/${widget.studentId}/documents',
                  method: 'POST',
                  data: FormData.fromMap({
                    'file': MultipartFile.fromBytes(
                      await file.readAsBytes(),
                      filename: file.name,
                    ),
                  }),
                );
                if (context.mounted) {
                  setState(() => revision++);
                  toast(
                    context,
                    'Evidence submitted for officer verification.',
                  );
                }
              } catch (e) {
                if (context.mounted) {
                  toast(context, errorText(e));
                }
              } finally {
                if (mounted) {
                  setState(() => uploading = false);
                }
              }
            },
      icon: const Icon(Icons.upload_file_outlined),
      label: Text(uploading ? 'Uploading…' : 'Submit PDF'),
    ),
    child: api.can('documents.read')
        ? Remote(
            key: ValueKey(revision),
            path: '/students/${widget.studentId}/documents',
            builder: (rows, reload) => (rows as List).isEmpty
                ? const Empty(
                    'No evidence submitted',
                    'PDF evidence is stored privately and available to authorized officers.',
                  )
                : Column(
                    children: rows
                        .map<Widget>(
                          (r) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.picture_as_pdf_outlined),
                            title: Text(r['filename']),
                            subtitle: Text(r['verification']),
                            trailing: Wrap(
                              children: [
                                if (r['verification'] != 'verified' &&
                                    api.can('academics.write'))
                                  IconButton(
                                    tooltip: 'Verify document',
                                    onPressed: () async {
                                      try {
                                        await api.request(
                                          '/verify/documents/${r['id']}',
                                          method: 'POST',
                                        );
                                        reload();
                                      } catch (e) {
                                        if (context.mounted) {
                                          toast(context, errorText(e));
                                        }
                                      }
                                    },
                                    icon: const Icon(Icons.verified_outlined),
                                  ),
                                IconButton(
                                  tooltip: 'Download evidence',
                                  onPressed: () async {
                                    try {
                                      final bytes = await api.request(
                                        '/documents/${r['id']}',
                                        responseType: ResponseType.bytes,
                                      );
                                      saveDownload(
                                        List<int>.from(bytes),
                                        r['filename'],
                                      );
                                    } catch (e) {
                                      if (context.mounted) {
                                        toast(context, errorText(e));
                                      }
                                    }
                                  },
                                  icon: const Icon(Icons.download_outlined),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
          )
        : const Empty(
            'Private certificate storage',
            'You may submit evidence. Protected files can be opened only by authorized placement officers.',
          ),
  );
}
