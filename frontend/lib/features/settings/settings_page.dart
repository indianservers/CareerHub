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
        if (api.can('students.read') ||
            api.can('companies.read') ||
            api.can('admin.write'))
          DetailPane('Completion checklist', Icons.checklist_outlined, [
            CollegeSetupChecklist(
              key: ValueKey(
                jsonEncode({
                  'config': data['institution']['config'],
                  'departments': data['departments'],
                  'courses': data['courses'],
                  'batches': data['batches'],
                }),
              ),
            ),
          ]),
        if (api.user?['can_manage_storage'] == true)
          DetailPane('Files & Storage', Icons.cloud_outlined, [
            const FilesStoragePanel(),
          ]),
        DetailPane('Institution', Icons.account_balance_outlined, [
          TextButton.icon(
            onPressed: () =>
                context.go('/settings/integrations/company-discovery'),
            icon: const Icon(Icons.travel_explore),
            label: const Text('Company discovery integrations'),
          ),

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
          CollegeAcademicYearPanel(onChanged: reload),
          const SizedBox(height: 24),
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

class FilesStoragePanel extends StatefulWidget {
  const FilesStoragePanel({super.key});
  @override
  State<FilesStoragePanel> createState() => _FilesStoragePanelState();
}

class _FilesStoragePanelState extends State<FilesStoragePanel> {
  int revision = 0;
  bool busy = false;
  String? message;
  final Map<String, String> attempts = {};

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
          message = error is DioException && error.response?.data is Map
              ? '${error.response?.data['detail'] ?? 'Storage request failed. Retry.'}'
              : 'Storage request failed. Retry.';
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

  Future<void> destination(dynamic data, String module) async {
    final accounts = (data['connections'] as List)
        .where(
          (c) =>
              c['state'] == 'connected' &&
              (module != 'offers' || c['provider'] == 'google_drive'),
        )
        .toList();
    if (accounts.isEmpty) {
      setState(() {
        message = 'Connect a college storage account first.';
      });
      return;
    }
    dynamic selected = accounts.first;
    String folder = selected['root_id'];
    String folderName = selected['root_name'];
    List<dynamic> folders = [];
    String? cursor;
    String? dialogError;
    bool loading = false;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, update) {
          Future<void> browse({bool more = false}) async {
            update(() {
              loading = true;
              dialogError = null;
            });
            try {
              final result = await api.request(
                '/v1/storage/connections/${selected['id']}/folders',
                query: {
                  'parent': folder,
                  if (more && cursor != null) 'cursor': cursor,
                },
              );
              update(() {
                folders = more
                    ? [...folders, ...result['items']]
                    : List<dynamic>.from(result['items']);
                cursor = result['next_cursor'];
              });
            } catch (_) {
              update(() {
                dialogError = 'Cannot browse folders. Check connection permissions and retry.';
              });
            } finally {
              update(() {
                loading = false;
              });
            }
          }

          return AlertDialog(
            title: Text(
              module == '*'
                  ? 'Default storage destination'
                  : '${fieldLabel(module)} destination',
            ),
            content: SizedBox(
              width: 480,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DropdownButtonFormField<String>(
                      initialValue: selected['id'],
                      decoration: const InputDecoration(
                        labelText: 'Connected college account',
                      ),
                      items: [
                        for (final c in accounts)
                          DropdownMenuItem<String>(
                            value: c['id'],
                            child: Text(
                              '${fieldLabel(c['provider'])}: ${c['label']}',
                            ),
                          ),
                      ],
                      onChanged: loading
                          ? null
                          : (id) => update(() {
                              selected = accounts.firstWhere(
                                (c) => c['id'] == id,
                              );
                              folder = selected['root_id'];
                              folderName = selected['root_name'];
                              folders = [];
                              cursor = null;
                            }),
                    ),
                    const SizedBox(height: 12),
                    Text('Selected folder: $folderName'),
                    Wrap(
                      children: [
                        TextButton(
                          onPressed: loading ? null : () => browse(),
                          child: const Text('Browse folders'),
                        ),
                        TextButton(
                          onPressed: loading
                              ? null
                              : () => update(() {
                                  folder = selected['root_id'];
                                  folderName = selected['root_name'];
                                  folders = [];
                                  cursor = null;
                                }),
                          child: const Text('College root'),
                        ),
                      ],
                    ),
                    if (loading) const LinearProgressIndicator(),
                    if (dialogError != null) Text(dialogError!),
                    for (final f in folders)
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.folder_outlined),
                        title: Text(f['name']),
                        onTap: loading
                            ? null
                            : () {
                                update(() {
                                  folder = f['id'];
                                  folderName = f['name'];
                                  folders = [];
                                  cursor = null;
                                });
                                browse();
                              },
                      ),
                    if (cursor != null)
                      TextButton(
                        onPressed: loading ? null : () => browse(more: true),
                        child: const Text('More folders'),
                      ),
                    TextButton.icon(
                      icon: const Icon(Icons.create_new_folder_outlined),
                      label: const Text('Create folder here'),
                      onPressed: loading
                          ? null
                          : () async {
                              final controller = TextEditingController();
                              final name = await showDialog<String>(
                                context: context,
                                builder: (c) => AlertDialog(
                                  title: const Text('New folder'),
                                  content: TextField(
                                    controller: controller,
                                    autofocus: true,
                                    decoration: const InputDecoration(
                                      labelText: 'Folder name',
                                    ),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(c),
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      onPressed: () => Navigator.pop(
                                        c,
                                        controller.text.trim(),
                                      ),
                                      child: const Text('Create'),
                                    ),
                                  ],
                                ),
                              );
                              if (name == null || name.isEmpty) return;
                              try {
                                await api.request(
                                  '/v1/storage/connections/${selected['id']}/folders',
                                  method: 'POST',
                                  data: {'parent': folder, 'name': name},
                                );
                                await browse();
                              } catch (_) {
                                update(() {
                                  dialogError =
                                      'Folder creation failed. Retry.';
                                });
                              }
                            },
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: loading
                    ? null
                    : () async {
                        try {
                          await api.request(
                            '/v1/storage/routing/$module',
                            method: 'PUT',
                            data: {
                              'provider': selected['provider'],
                              'connection_id': selected['id'],
                              'folder_id': folder,
                            },
                          );
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          if (mounted) {
                            setState(() {
                              revision++;
                            });
                          }
                        } catch (_) {
                          update(() {
                            dialogError = 'Destination could not be saved. Review the connection and retry.';
                          });
                        }
                      },
                child: const Text('Save destination'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey('storage-$revision'),
    path: '/v1/storage/settings',
    builder: (data, reload) {
      final connections = data['connections'] as List;
      final overrides = data['overrides'] as List;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Only this college’s placement officers manage storage accounts. All new resumes and offer letters use the connected Google Drive account, even if another provider is the default. Files stay private and existing attachments keep their links. Identity photos stay on the server.',
          ),
          if (busy) const LinearProgressIndicator(),
          if (message != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                message!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          for (final p in data['providers'])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Panel(
                p['name'],
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      p['configured'] == true
                          ? 'OAuth application configured'
                          : 'Server OAuth application setup required',
                    ),
                    for (final c in connections.where(
                      (c) => c['provider'] == p['id'],
                    ))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(c['label']),
                        subtitle: Text(
                          '${fieldLabel(c['state'])}${c['last_error'] == null ? '' : ' · ${fieldLabel(c['last_error'])}'}',
                        ),
                        trailing: TextButton(
                          onPressed: busy || c['state'] != 'connected'
                              ? null
                              : () => act(() async {
                                  await api.request(
                                    '/v1/storage/connections/${c['id']}/disconnect',
                                    method: 'POST',
                                  );
                                }),
                          child: const Text('Disconnect'),
                        ),
                      ),
                    Wrap(
                      spacing: 12,
                      children: [
                        FilledButton.icon(
                          onPressed: busy || p['configured'] != true
                              ? null
                              : () => act(() async {
                                  final result = await api.request(
                                    '/v1/storage/providers/${p['id']}/connect',
                                    method: 'POST',
                                  );
                                  attempts[p['id']] = result['attempt_id'];
                                  await openCrmLink(result['url']);
                                }),
                          icon: const Icon(Icons.link),
                          label: const Text('Connect / reconnect'),
                        ),
                        if (attempts.containsKey(p['id']))
                          OutlinedButton(
                            onPressed: busy
                                ? null
                                : () => act(() async {
                                    await api.request(
                                      '/v1/storage/providers/${p['id']}/complete',
                                      method: 'POST',
                                      data: {'attempt_id': attempts[p['id']]},
                                    );
                                    attempts.remove(p['id']);
                                  }),
                            child: const Text('Finish connection'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          Panel(
            'Module destinations',
            child: Column(
              children: [
                ListTile(
                  title: const Text('Default provider'),
                  subtitle: Text(
                    '${fieldLabel(data['default']['provider'])} · ${data['default']['folder_name'] ?? 'College root'}',
                  ),
                  trailing: TextButton(
                    onPressed: busy ? null : () => destination(data, '*'),
                    child: const Text('Change'),
                  ),
                ),
                for (final module in data['modules'])
                  Builder(
                    builder: (context) {
                      final matches = overrides.where(
                        (p) => p['module'] == module,
                      );
                      final effective = matches.isEmpty
                          ? data['default']
                          : matches.first;
                      return ListTile(
                        title: Text(fieldLabel(module)),
                        subtitle: Text(
                          '${fieldLabel(effective['provider'])} · ${effective['folder_name'] ?? 'College root'}${matches.isEmpty ? ' · Uses default' : ''}',
                        ),
                        trailing: Wrap(
                          children: [
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () => destination(data, module),
                              child: const Text('Override'),
                            ),
                            if (matches.isNotEmpty)
                              IconButton(
                                tooltip: 'Use default',
                                onPressed: () => act(() async {
                                  await api.request(
                                    '/v1/storage/routing/$module',
                                    method: 'DELETE',
                                  );
                                }),
                                icon: const Icon(Icons.undo),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Remote(
            path: '/v1/storage/files',
            builder: (rows, _) => Panel(
              'File register',
              child: Column(
                children: [
                  for (final f in rows)
                    ListTile(
                      title: Text(f['filename']),
                      subtitle: Text(
                        '${fieldLabel(f['module'])} · ${fieldLabel(f['provider'])} · ${f['size']} bytes · ${fieldLabel(f['status'])}${f['error_code'] == null ? '' : ' · ${fieldLabel(f['error_code'])}'}',
                      ),
                      trailing: f['deletion_state'] == 'deleted'
                          ? TextButton(
                              onPressed: busy
                                  ? null
                                  : () => act(() async {
                                      await api.request(
                                        '/v1/storage/files/${f['id']}/restore',
                                        method: 'POST',
                                      );
                                    }),
                              child: const Text('Restore'),
                            )
                          : TextButton(
                              onPressed: busy || f['status'] != 'ready'
                                  ? null
                                  : () async {
                                      final confirmed = await showDialog<bool>(
                                        context: context,
                                        builder: (dialogContext) => AlertDialog(
                                          title: const Text(
                                            'Move document to trash?',
                                          ),
                                          content: Text(
                                            'Delete ${f['filename']} from active storage? The file register is retained.',
                                          ),
                                          actions: [
                                            TextButton(
                                              onPressed: () => Navigator.pop(
                                                dialogContext,
                                                false,
                                              ),
                                              child: const Text('Cancel'),
                                            ),
                                            FilledButton(
                                              onPressed: () => Navigator.pop(
                                                dialogContext,
                                                true,
                                              ),
                                              child: const Text(
                                                'Move to trash',
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                      if (confirmed != true) return;
                                      await act(() async {
                                        await api.request(
                                          '/v1/storage/files/${f['id']}/trash',
                                          method: 'POST',
                                          data: {'confirmed': true},
                                        );
                                      });
                                    },
                              child: const Text('Move to trash'),
                            ),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}
