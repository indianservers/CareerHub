part of '../../main.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) => Remote(
    path: '/catalog',
    builder: (data, reload) => PageContent(
      children: [
        const Heading(
          'Institution settings',
          'Maintain the academic structure and workspace access.',
        ),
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
        const SizedBox(height: 24),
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
                              icon: const Icon(Icons.manage_accounts_outlined),
                            ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        ),
      ],
    ),
  );
}
