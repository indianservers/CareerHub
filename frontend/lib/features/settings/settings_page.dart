part of '../../main.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) => Remote(
    path: '/catalog',
    builder: (data, reload) => DetailTabbedPage(
      header: [
        const Heading(
          'Institution settings',
          'Maintain the academic structure and workspace access.',
        ),
      ],
      panes: [
        DetailPane('Institution', Icons.account_balance_outlined, [
          TextButton.icon(
            onPressed: () =>
                context.go('/settings/integrations/company-discovery'),
            icon: const Icon(Icons.travel_explore),
            label: const Text('Company discovery integrations'),
          ),
          const GoogleDriveStoragePanel(),
          const SizedBox(height: 16),
          Panel(
            'Institution identity',
            trailing: TextButton(
              onPressed: () async {
                final i = data['institution'];
                if (await showEditor(
                  context,
                  'Edit institution',
                  const [
                    FieldSpec('name', 'Institution name', required: true),
                    FieldSpec('code', 'Institution code', required: true),
                  ],
                  i,
                  (values) => api.request(
                    '/institution',
                    method: 'PUT',
                    data: {
                      ...values,
                      'config': i['config'],
                      'editable_fields': i['editable_fields'],
                    },
                  ),
                )) {
                  reload();
                }
              },
              child: const Text('Edit'),
            ),
            child: Wrap(
              spacing: 24,
              children: [
                Info('Institution', data['institution']['name']),
                Info('Code', data['institution']['code']),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Remote(
            path: '/v1/system/readiness',
            builder: (readiness, _) => Panel(
              'Deployment setup',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Configuration checks help prepare a deployment. They do not certify live delivery or physical-device acceptance.',
                  ),
                  const SizedBox(height: 12),
                  for (final check in readiness['checks'] ?? [])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        check['state'] == 'configured'
                            ? Icons.check_circle_outline
                            : Icons.settings_outlined,
                      ),
                      title: Text(check['label']),
                      subtitle: Text(
                        '${fieldLabel(check['state'])}. ${check['detail']}',
                      ),
                    ),
                  for (final item in readiness['acceptance_required'] ?? [])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text('Acceptance required: $item'),
                    ),
                ],
              ),
            ),
          ),
        ]),
        DetailPane('Academics', Icons.school_outlined, [
          BranchSettings(
            config: Map<String, dynamic>.from(
              data['institution']['config'] ?? {},
            ),
            reload: reload,
          ),
          const SizedBox(height: 24),
          for (final kind in ['departments', 'courses', 'batches']) ...[
            Panel(
              kind[0].toUpperCase() + kind.substring(1),
              trailing: TextButton.icon(
                onPressed: () async {
                  final fields = kind == 'departments'
                      ? const [
                          FieldSpec('name', 'Department name', required: true),
                          FieldSpec('code', 'Code', required: true),
                        ]
                      : kind == 'courses'
                      ? const [
                          FieldSpec('name', 'Course name', required: true),
                          FieldSpec(
                            'semesters',
                            'Number of semesters',
                            type: 'number',
                            required: true,
                          ),
                        ]
                      : const [
                          FieldSpec('name', 'Batch name', required: true),
                          FieldSpec(
                            'admission_year',
                            'Admission year',
                            type: 'number',
                            required: true,
                          ),
                          FieldSpec(
                            'graduation_year',
                            'Graduation year',
                            type: 'number',
                            required: true,
                          ),
                        ];
                  if (await showEditor(
                    context,
                    'Add $kind',
                    fields,
                    {},
                    (values) => api.request(
                      '/catalog/$kind',
                      method: 'POST',
                      data: values,
                    ),
                  )) {
                    reload();
                  }
                },
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add'),
              ),
              child: (data[kind] as List).isEmpty
                  ? const Empty(
                      'Nothing configured yet',
                      'Add academic structure before assigning students.',
                    )
                  : Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: (data[kind] as List)
                          .map<Widget>(
                            (r) => Chip(
                              label: Text('${r['name']} ${r['code'] ?? ''}'),
                            ),
                          )
                          .toList(),
                    ),
            ),
            const SizedBox(height: 24),
          ],
        ]),
        DetailPane('Entry catalogs', Icons.list_alt_outlined, [
          MasterHubSettings(catalog: data, reload: reload),
          const SizedBox(height: 24),
          StudentChoiceSettings(choices: data['entry_choices'], reload: reload),
        ]),
        DetailPane('Access & policies', Icons.admin_panel_settings_outlined, [
          Panel(
            'Student 360 administration',
            trailing: FilledButton.icon(
              onPressed: () => context.go('/settings/student360'),
              icon: const Icon(Icons.tune),
              label: const Text('Open tools'),
            ),
            child: const Text(
              'Manage field-level permissions, confidentiality, grading schemes and linked student workbook imports.',
              style: TextStyle(color: muted),
            ),
          ),
          const SizedBox(height: 24),
          Panel(
            'Student field policy',
            trailing: TextButton(
              onPressed: () => context.go('/settings/student360'),
              child: const Text('Configure precise fields'),
            ),
            child: const Text(
              'Student editing and confidentiality use the versioned field policies. Verified identity, grades and institution identifiers stay protected.',
              style: TextStyle(color: muted),
            ),
          ),
        ]),
        DetailPane('Users', Icons.manage_accounts_outlined, [
          if (api.can('users.write'))
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: FilledButton.icon(
                onPressed: () => context.go('/enrollment-approvals'),
                icon: const Icon(Icons.how_to_reg),
                label: const Text('Review student signup requests'),
              ),
            ),
          Panel(
            'Workspace users',
            trailing: TextButton.icon(
              onPressed: () async {
                await showEditor(
                  context,
                  'Create user',
                  const [
                    FieldSpec('name', 'Full name', required: true),
                    FieldSpec('email', 'Email', required: true),
                    FieldSpec(
                      'password',
                      'Password (12+ characters, uppercase, number)',
                      required: true,
                      type: 'password',
                    ),
                    FieldSpec(
                      'role',
                      'Role',
                      required: true,
                      options: {
                        'officer': 'Placement Officer',
                        'assistant': 'Assistant',
                        'student': 'Student',
                      },
                    ),
                    FieldSpec(
                      'student_id',
                      'Student internal ID (required for students)',
                    ),
                  ],
                  {},
                  (values) {
                    if (values['student_id'] == '') {
                      values['student_id'] = null;
                    }
                    return api.request('/users', method: 'POST', data: values);
                  },
                );
                reload();
              },
              icon: const Icon(Icons.person_add_outlined),
              label: const Text('Create user'),
            ),
            child: Remote(
              key: UniqueKey(),
              path: '/users',
              builder: (users, _) => Column(
                children: (users as List)
                    .map<Widget>(
                      (u) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.person_outline),
                        title: Text(u['name']),
                        subtitle: Text(u['email']),
                        trailing: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Status(u['active'] ? 'active' : 'disabled'),
                            if (u['id'] != api.user?['id'])
                              IconButton(
                                tooltip: 'Manage user access',
                                onPressed: () async {
                                  if (await showEditor(
                                    context,
                                    'Manage ${u['name']}',
                                    const [
                                      FieldSpec(
                                        'role',
                                        'Role',
                                        required: true,
                                        options: {
                                          'officer': 'Placement Officer',
                                          'assistant': 'Assistant',
                                          'student': 'Student',
                                        },
                                      ),
                                      FieldSpec(
                                        'active',
                                        'Account access',
                                        required: true,
                                        options: {
                                          'true': 'Enabled',
                                          'false': 'Disabled',
                                        },
                                      ),
                                    ],
                                    {
                                      'role': (u['roles'] as List).firstOrNull,
                                      'active': '${u['active']}',
                                    },
                                    (values) => api.request(
                                      '/users/${u['id']}',
                                      method: 'PATCH',
                                      data: {
                                        'role': values['role'],
                                        'active': values['active'] == 'true',
                                      },
                                    ),
                                  )) {
                                    reload();
                                  }
                                },
                                icon: const Icon(
                                  Icons.manage_accounts_outlined,
                                ),
                              ),
                          ],
                        ),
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
}

class GoogleDriveStoragePanel extends StatefulWidget {
  const GoogleDriveStoragePanel({super.key});
  @override
  State<GoogleDriveStoragePanel> createState() =>
      _GoogleDriveStoragePanelState();
}

class _GoogleDriveStoragePanelState extends State<GoogleDriveStoragePanel> {
  String? attempt;
  String? authorizationUrl;
  String? message;
  bool busy = false;
  int revision = 0;

  Future<void> act(Future<void> Function() action) async {
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await action();
      if (mounted) {
        setState(() {
          revision++;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          message = error is DioException
              ? '${error.response?.data is Map ? error.response?.data['detail'] ?? 'Drive connection failed' : 'Drive connection failed'}'
              : 'Could not open Google Drive. Please try again.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey('google-drive-$revision'),
    path: '/v1/storage/google-drive',
    builder: (data, reload) => Panel(
      'File storage',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            data['connected'] == true
                ? 'New uploads are stored privately in the connected Google Drive.'
                : data['provider'] == 'google_drive'
                ? 'Google Drive is disconnected. Reconnect to upload or access Drive files.'
                : 'Files currently use server storage. Connect the institution Google account to store new files in Drive.',
          ),
          const SizedBox(height: 8),
          const Text(
            'Existing files stay in their current location. Use the same Google account when reconnecting. Files remain subject to this app’s access permissions.',
          ),
          if (data['configured'] != true)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Server setup required: Google OAuth credentials, callback URL and storage encryption key.',
              ),
            ),
          if (message != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                message!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: busy || data['configured'] != true
                    ? null
                    : () => act(() async {
                        final result = await api.request(
                          '/v1/storage/google-drive/connect',
                          method: 'POST',
                        );
                        if (!mounted) return;
                        setState(() {
                          attempt = result['attempt'] as String;
                          authorizationUrl = result['url'] as String;
                        });
                        await openCrmLink(result['url'] as String);
                      }),
                icon: const Icon(Icons.cloud_outlined),
                label: Text(
                  data['connected'] == true
                      ? 'Reconnect Google Drive'
                      : 'Connect Google Drive',
                ),
              ),
              if (attempt != null)
                TextButton(
                  onPressed: busy ? null : () => openCrmLink(authorizationUrl!),
                  child: const Text('Open Google permission page'),
                ),
              if (attempt != null)
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () => act(() async {
                          await api.request(
                            '/v1/storage/google-drive/complete',
                            method: 'POST',
                            data: {'attempt': attempt},
                          );
                          if (mounted) {
                            setState(() {
                              attempt = null;
                              authorizationUrl = null;
                            });
                          }
                        }),
                  child: const Text('Finish connection'),
                ),
              if (data['connected'] == true)
                TextButton(
                  onPressed: busy
                      ? null
                      : () => act(() async {
                          await api.request(
                            '/v1/storage/google-drive/disconnect',
                            method: 'POST',
                          );
                        }),
                  child: const Text('Disconnect'),
                ),
            ],
          ),
          if (attempt != null)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Grant permission in the opened browser, then return here and finish the connection within 10 minutes.',
              ),
            ),
        ],
      ),
    ),
  );
}

class BranchSettings extends StatelessWidget {
  final Map<String, dynamic> config;
  final VoidCallback reload;
  const BranchSettings({super.key, required this.config, required this.reload});
  @override
  Widget build(BuildContext context) {
    final branches = List<String>.from(config['student_branches'] ?? []);
    return Panel(
      'Student branches',
      trailing: api.can('admin.write')
          ? TextButton.icon(
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Manage branches'),
              onPressed: () async {
                final controller = TextEditingController(
                  text: branches.join('\n'),
                );
                String? error;
                bool saving = false;
                await showDialog<void>(
                  context: context,
                  builder: (dialog) => StatefulBuilder(
                    builder: (c, update) => AlertDialog(
                      title: const Text('Manage student branches'),
                      content: SizedBox(
                        width: 500,
                        child: SingleChildScrollView(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Enter one branch per line. Changes affect dropdown choices; existing student values are preserved.',
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 6,
                                children: [
                                  for (final name in [
                                    'CSE',
                                    'ECE',
                                    'EEE',
                                    'IT',
                                    'MECH',
                                    'CIVIL',
                                    'AIML',
                                    'DS',
                                  ])
                                    ActionChip(
                                      label: Text('+ $name'),
                                      onPressed: saving
                                          ? null
                                          : () {
                                              final values = controller.text
                                                  .split('\n')
                                                  .map(
                                                    (x) =>
                                                        x.trim().toUpperCase(),
                                                  )
                                                  .where((x) => x.isNotEmpty)
                                                  .toSet();
                                              values.add(name);
                                              controller.text = values.join(
                                                '\n',
                                              );
                                              update(() {});
                                            },
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: controller,
                                enabled: !saving,
                                minLines: 5,
                                maxLines: 10,
                                decoration: const InputDecoration(
                                  labelText: 'Branches · one per line',
                                  hintText: 'CSE\nECE\nEEE',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                              if (error != null)
                                Text(
                                  error!,
                                  style: const TextStyle(color: Colors.red),
                                ),
                            ],
                          ),
                        ),
                      ),
                      actions: [
                        TextButton(
                          onPressed: saving ? null : () => Navigator.pop(c),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: saving
                              ? null
                              : () async {
                                  update(() => saving = true);
                                  try {
                                    await api.request(
                                      '/v1/data-entry/branches',
                                      method: 'PUT',
                                      data: {
                                        'expected_version':
                                            config['branches_version'] ?? 0,
                                        'branches': controller.text
                                            .split('\n')
                                            .map((x) => x.trim())
                                            .where((x) => x.isNotEmpty)
                                            .toList(),
                                      },
                                    );
                                    if (c.mounted) Navigator.pop(c);
                                    reload();
                                  } catch (e) {
                                    update(() {
                                      saving = false;
                                      error = errorText(e);
                                    });
                                  }
                                },
                          child: Text(saving ? 'Saving…' : 'Save branches'),
                        ),
                      ],
                    ),
                  ),
                );
              },
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Managed choices used by Add Student, bulk edits and directory filters.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 12),
          if (branches.isEmpty)
            const Text(
              'No branches configured. Add your institution’s branches to reduce typing.',
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final value in branches) Chip(label: Text(value)),
              ],
            ),
        ],
      ),
    );
  }
}

class StudentChoiceSettings extends StatefulWidget {
  final dynamic choices;
  final VoidCallback reload;
  const StudentChoiceSettings({
    super.key,
    required this.choices,
    required this.reload,
  });
  @override
  State<StudentChoiceSettings> createState() => _StudentChoiceSettingsState();
}

class _StudentChoiceSettingsState extends State<StudentChoiceSettings> {
  String selected = 'nationality', country = 'India';
  List<String> get countries =>
      List<String>.from(widget.choices?['lists']?['country'] ?? []);
  List<String> get values => List<String>.from(
    selected == 'state'
        ? widget.choices?['states_by_country']?[country] ?? []
        : widget.choices?['lists']?[selected] ?? [],
  );
  Future<void> edit() async {
    final controller = TextEditingController(text: values.join('\n'));
    String? error;
    bool busy = false;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: Text(
            'Manage ${widget.choices['labels'][selected]}${selected == 'state' ? ' · $country' : ''}',
          ),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'One option per line. Add missing choices here so operators can select them. Removing an option does not change existing student records.',
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: controller,
                    enabled: !busy,
                    minLines: 8,
                    maxLines: 14,
                    decoration: const InputDecoration(
                      labelText: 'Dropdown options',
                      hintText: 'One value per line',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Duplicates are rejected. At least one option is required.',
                    style: TextStyle(color: muted),
                  ),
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
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      update(() => busy = true);
                      try {
                        await api.request(
                          '/v1/data-entry/choices',
                          method: 'PUT',
                          data: {
                            'expected_version':
                                widget.choices['record_version'],
                            'key': selected,
                            if (selected == 'state') 'country': country,
                            'values': controller.text
                                .split('\n')
                                .map((v) => v.trim())
                                .where((v) => v.isNotEmpty)
                                .toList(),
                          },
                        );
                        if (c.mounted) Navigator.pop(c);
                        widget.reload();
                      } catch (e) {
                        if (c.mounted) {
                          update(() {
                            error = errorText(e);
                            busy = false;
                          });
                        }
                      }
                    },
              child: Text(busy ? 'Saving…' : 'Save options'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.choices == null) return const SizedBox.shrink();
    if (!countries.contains(country) && countries.isNotEmpty) {
      country = countries.first;
    }
    return Panel(
      'Student dropdown master data',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Shared choices for Add Student, profile editors, student search and applicable bulk edits. New forms load the latest lists. Names, phone numbers, marks and street addresses remain individual entries.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: selected,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Master list'),
            items: [
              for (final e in (widget.choices['labels'] as Map).entries)
                DropdownMenuItem(value: '${e.key}', child: Text('${e.value}')),
            ],
            onChanged: (v) => setState(() => selected = v!),
          ),
          if (selected == 'state') ...[
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              key: ValueKey(countries.join('|')),
              initialValue: country,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Country for these states / provinces',
              ),
              items: [
                for (final v in countries)
                  DropdownMenuItem(value: v, child: Text(v)),
              ],
              onChanged: (v) => setState(() => country = v!),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            '${values.length} choices',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          if (values.isEmpty)
            const Text(
              'No states configured for this country. Add them before student entry.',
            )
          else
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final value in values) Chip(label: Text(value))],
            ),
          if (api.can('admin.write'))
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: OutlinedButton.icon(
                onPressed: edit,
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Manage options'),
              ),
            ),
          const SizedBox(height: 16),
          const Text(
            'Gender, admission mode, residence type, qualification type, result status and proficiency already use fixed validated dropdowns. Departments, courses, batches and branches are managed in their own Settings panels.',
            style: TextStyle(color: muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
