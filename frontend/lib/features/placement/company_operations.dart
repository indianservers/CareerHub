part of '../../main.dart';

const operationsRoot = '/v1/operations';
Future<void> operationAction(
  BuildContext context,
  String path, {
  String method = 'POST',
  dynamic data,
  VoidCallback? reload,
}) async {
  try {
    await api.request('$operationsRoot$path', method: method, data: data ?? {});
    reload?.call();
  } catch (e) {
    if (context.mounted) {
      toast(context, errorText(e));
    }
  }
}

const companyOperationFields = [
  FieldSpec('name', 'Company / trading name', required: true),
  FieldSpec('legal_name', 'Legal name', required: true),
  FieldSpec('trading_name', 'Trading name (if different)'),
  FieldSpec('website', 'Website'),
  FieldSpec('industry', 'Industry', required: true),
  FieldSpec('sector', 'Business sector'),
  FieldSpec('headquarters', 'Headquarters / city', required: true),
  FieldSpec('company_size', 'Company size'),
  FieldSpec(
    'status',
    'Relationship status',
    required: true,
    options: {
      'prospect': 'Prospect',
      'contacted': 'Contacted',
      'interested': 'Interested',
      'confirmed': 'Confirmed',
      'active': 'Active',
      'completed': 'Drive completed',
      'archived': 'Archived',
    },
  ),
  FieldSpec('hiring_preferences', 'Hiring preferences', type: 'multiline'),
];
const hrOperationFields = [
  FieldSpec('full_name', 'HR contact name', required: true),
  FieldSpec('designation', 'Designation', required: true),
  FieldSpec('department', 'Department'),
  FieldSpec('official_email', 'Business email'),
  FieldSpec('business_phone', 'Business phone'),
  FieldSpec('whatsapp_number', 'WhatsApp (if authorized)'),
  FieldSpec(
    'preferred_channel',
    'Preferred channel',
    options: {
      'email': 'Email',
      'phone': 'Phone',
      'whatsapp': 'WhatsApp',
      'other': 'Other',
    },
  ),
  FieldSpec('office_location', 'Office location'),
  FieldSpec(
    'contact_status',
    'Relationship status',
    required: true,
    options: {'active': 'Active', 'inactive': 'Inactive'},
  ),
  FieldSpec(
    'is_primary',
    'Primary contact',
    options: {'true': 'Yes', 'false': 'No'},
  ),
];
Future<bool> companyEditor(BuildContext context, dynamic initial) async {
  final catalog = await api.request('$operationsRoot/catalog');
  if (!context.mounted) {
    return false;
  }
  return showCRMGuidedEditor(
    context,
    initial == null ? 'Add company' : 'Edit company',
    [
      ...companyOperationFields,
      const FieldSpec('description', 'Description', type: 'multiline'),
      const FieldSpec('contact_email', 'Company email'),
      const FieldSpec('contact_phone', 'Company phone'),
      const FieldSpec('city', 'City'),
      const FieldSpec('state', 'State / province'),
      const FieldSpec('country', 'Country'),
      const FieldSpec('postal_code', 'Postal / ZIP code'),
      const FieldSpec('address', 'Address / locations', type: 'multiline'),
      const FieldSpec('hiring_status', 'Hiring status', options: {
        'active_hiring': 'Active hiring', 'closed': 'Closed', 'unknown': 'Not recorded',
      }),
      const FieldSpec('tags', 'Tags (comma separated)'),
      const FieldSpec('notes', 'Notes', type: 'multiline'),
      FieldSpec(
        'relationship_owner_id',
        'Relationship owner',
        options: {
          for (final user in catalog['users']) user['id']: user['name'],
        },
      ),
    ],
    initial ?? {'status': 'prospect'},
    (values) => api.request(
      '$operationsRoot/companies${initial == null ? '' : '/${initial['id']}?expected_version=${initial['record_version'] ?? 1}'}',
      method: initial == null ? 'POST' : 'PATCH',
      data: values,
    ),
  );
}

Future<bool> hrEditor(
  BuildContext context,
  String companyId,
  dynamic initial,
) async => showCRMGuidedEditor(
  context,
  initial == null ? 'Add HR contact' : 'Edit HR contact',
  hrOperationFields,
  initial ??
      {
        'preferred_channel': 'email',
        'contact_status': 'active',
        'is_primary': 'false',
      },
  (values) => api.request(
    '$operationsRoot/companies/$companyId/contacts${initial == null ? '' : '/${initial['id']}?expected_version=${initial['record_version'] ?? 1}'}',
    method: initial == null ? 'POST' : 'PATCH',
    data: {
      ...values,
      'preferred_channel': values['preferred_channel'] ?? 'email',
      'contact_status': values['contact_status'] ?? 'active',
      'is_primary':
          values['is_primary'] == true || values['is_primary'] == 'true',
    },
  ),
);

class CompanyDirectoryPage extends StatefulWidget {
  const CompanyDirectoryPage({super.key});
  @override
  State<CompanyDirectoryPage> createState() => _CompanyDirectoryPageState();
}

class _CompanyDirectoryPageState extends State<CompanyDirectoryPage> {
  String q = '', status = '', location = '', sector = '';
  int page = 1, revision = 0;
  Timer? debounce;
  bool hiring = false;
  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey(revision),
    path:
        '$operationsRoot/companies?${Uri(queryParameters: {'q': q, 'status': status, 'location': location, 'sector': sector, 'hiring_history': '$hiring', 'page': '$page'}).query}',
    builder: (data, reload) => PageContent(
      children: [
        Heading(
          'Company relationships',
          'Recruiter CRM, hiring preferences, contacts and recruitment history.',
          action: FilledButton.icon(
            onPressed: () async {
              if (await companyEditor(context, null)) {
                reload();
              }
            },
            icon: const Icon(Icons.add),
            label: const Text('Add company'),
          ),
        ),
        Panel(
          'Search & saved views',
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 300,
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    labelText: 'Company, industry, city or HR contact',
                  ),
                  onChanged: (v) {
                    debounce?.cancel();
                    debounce = Timer(const Duration(milliseconds: 300), () {
                      if (mounted) {
                        setState(() {
                          q = v;
                          page = 1;
                        });
                      }
                    });
                  },
                ),
              ),
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<String>(
                  initialValue: status,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Relationship'),
                  items:
                      [
                            '',
                            'prospect',
                            'contacted',
                            'interested',
                            'confirmed',
                            'active',
                            'completed',
                            'archived',
                          ]
                          .map(
                            (s) => DropdownMenuItem(
                              value: s,
                              child: Text(
                                s.isEmpty ? 'All statuses' : fieldLabel(s),
                              ),
                            ),
                          )
                          .toList(),
                  onChanged: (v) => setState(() {
                    status = v!;
                    page = 1;
                  }),
                ),
              ),
              SizedBox(
                width: 170,
                child: TextField(
                  decoration: const InputDecoration(labelText: 'City'),
                  onSubmitted: (v) => setState(() => location = v),
                ),
              ),
              SizedBox(
                width: 170,
                child: TextField(
                  decoration: const InputDecoration(labelText: 'Sector'),
                  onSubmitted: (v) => setState(() => sector = v),
                ),
              ),
              FilterChip(
                label: const Text('Has completed drives'),
                selected: hiring,
                onSelected: (v) => setState(() => hiring = v),
              ),
              TextButton(
                onPressed: () async {
                  await showEditor(
                    context,
                    'Save company view',
                    const [FieldSpec('name', 'View name', required: true)],
                    {},
                    (values) => api.request(
                      '$operationsRoot/company-saved-filters',
                      method: 'POST',
                      data: {
                        'name': values['name'],
                        'filters': {
                          'q': q,
                          'status': status,
                          'sector': sector,
                          'location': location,
                          'hiring_history': hiring,
                        },
                      },
                    ),
                  );
                },
                child: const Text('Save view'),
              ),
              TextButton(
                onPressed: () async {
                  final views = await api.request(
                    '$operationsRoot/company-saved-filters',
                  );
                  if (!context.mounted) {
                    return;
                  }
                  await showDialog(
                    context: context,
                    builder: (c) => SimpleDialog(
                      title: const Text('Saved company views'),
                      children: [
                        for (final view in views['items'])
                          SimpleDialogOption(
                            child: Text(view['name']),
                            onPressed: () {
                              final f = view['filters'];
                              setState(() {
                                q = f['q'] ?? '';
                                status = f['status'] ?? '';
                                sector = f['sector'] ?? '';
                                location = f['location'] ?? '';
                                hiring = f['hiring_history'] ?? false;
                                page = 1;
                              });
                              Navigator.pop(c);
                            },
                          ),
                      ],
                    ),
                  );
                },
                child: const Text('Load view'),
              ),
              TextButton.icon(
                onPressed: () async {
                  try {
                    final bytes = await api.request(
                      '$operationsRoot/companies/export?format=xlsx',
                      responseType: ResponseType.bytes,
                    );
                    await saveDownload(List<int>.from(bytes), 'companies.xlsx');
                  } catch (e) {
                    if (context.mounted) {
                      toast(context, errorText(e));
                    }
                  }
                },
                icon: const Icon(Icons.download),
                label: const Text('Export Excel'),
              ),
              ImportTemplateButtons(
                path: '$operationsRoot/companies/import/template',
                filename: 'companies-template',
              ),
              TextButton.icon(
                onPressed: () => importCompanies(reload),
                icon: const Icon(Icons.upload_file),
                label: const Text('Import CSV / Excel'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Panel(
          'Company directory · ${data['total']}',
          child: Column(
            children: [
              if ((data['items'] as List).isEmpty)
                const Empty(
                  'No companies found',
                  'Add a recruiter relationship or change your filters.',
                ),
              for (final row in data['items'])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(
                    backgroundColor: const Color(0xFFE8EFFF),
                    child: Text(
                      row['name'][0],
                      style: const TextStyle(color: blue),
                    ),
                  ),
                  title: Text(
                    row['name'],
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '${row['industry']} · ${row['headquarters'] ?? 'Location not recorded'}\nPrimary HR: ${row['primary_hr'] ?? '—'}\n${listContactText(row)}',
                  ),
                  trailing: Status(row['status']),
                  onTap: () => context.go('/companies/${row['id']}'),
                ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Page $page',
                      style: const TextStyle(color: muted),
                    ),
                  ),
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
  Future<void> importCompanies(VoidCallback reload) async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['csv', 'xlsx'],
    );
    if (file == null) {
      return;
    }
    final bytes = await file.readAsBytes();
    try {
      final preview = await api.request(
        '$operationsRoot/companies/import',
        method: 'POST',
        data: FormData.fromMap({
          'file': MultipartFile.fromBytes(bytes, filename: file.name),
        }),
      );
      if (!mounted) {
        return;
      }
      final approved = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Company import preview'),
          content: Text(
            '${preview['valid_rows']} valid rows\n${const JsonEncoder.withIndent('  ').convert(preview['errors'])}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: (preview['errors'] as List).isEmpty
                  ? () => Navigator.pop(c, true)
                  : null,
              child: const Text('Import validated rows'),
            ),
          ],
        ),
      );
      if (approved == true) {
        await api.request(
          '$operationsRoot/companies/import',
          method: 'POST',
          data: FormData.fromMap({
            'commit': true,
            'file': MultipartFile.fromBytes(bytes, filename: file.name),
          }),
        );
        reload();
      }
    } catch (e) {
      if (mounted) {
        toast(context, errorText(e));
      }
    }
  }
}

class Company360Page extends StatelessWidget {
  final String id;
  const Company360Page({super.key, required this.id});
  @override
  Widget build(BuildContext context) => Remote(
    path: '$operationsRoot/companies/$id',
    builder: (row, reload) => DetailTabbedPage(
      header: [
        TextButton.icon(
          onPressed: () => context.go('/companies'),
          icon: const Icon(Icons.arrow_back),
          label: const Text('Company directory'),
        ),
        TextButton.icon(
          onPressed: () => context.go(
            recruiterSearchLink(row, companyId: id, returnTo: '/companies/$id'),
          ),
          icon: const Icon(Icons.person_search_outlined),
          label: const Text('Find HR Contacts'),
        ),
        if (api.can('companies.write'))
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              TextButton.icon(
                onPressed: () => prepareOutreach(context, companyId: id),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Prepare Outreach'),
              ),
              TextButton.icon(
                onPressed: () =>
                    prepareOutreach(context, companyId: id, meeting: true),
                icon: const Icon(Icons.event_outlined),
                label: const Text('Schedule Meeting'),
              ),
            ],
          ),
        TextButton.icon(
          onPressed: () => watchPlacementRecord(context, 'company', id),
          icon: const Icon(Icons.visibility_outlined),
          label: const Text('Watch Company'),
        ),
        if (canUseIntelligence)
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              TextButton.icon(
                onPressed: () => context.go(intelligenceLink(companyId: id)),
                icon: const Icon(Icons.people_outline),
                label: const Text('Match Students'),
              ),
              if (api.can('companies.write'))
                TextButton.icon(
                  onPressed: () => hiringRequirementEditor(
                    context,
                    association: {'company_id': id},
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('Create Hiring Requirement'),
                ),
            ],
          ),
        Heading(
          row['name'],
          '${row['industry']} · ${row['status']}',
          action: OutlinedButton.icon(
            onPressed: () async {
              if (await companyEditor(context, row)) {
                reload();
              }
            },
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Edit profile'),
          ),
        ),
      ],
      panes: [
        DetailPane('Overview', Icons.business_outlined, [
          Panel(
            'Company profile',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 24,
                  runSpacing: 20,
                  children: [
                    for (final key in [
                      'legal_name',
                      'trading_name',
                      'website',
                      'industry',
                      'sector',
                      'headquarters',
                      'company_size',
                      'hiring_preferences',
                    ])
                      if (row[key] != null)
                        Info(fieldLabel(key), '${row[key]}'),
                  ],
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  children: [
                    TextButton.icon(
                      onPressed: () async {
                        final file = await FilePicker.pickFile(
                          type: FileType.custom,
                          allowedExtensions: ['jpg', 'jpeg', 'png'],
                        );
                        if (file == null) {
                          return;
                        }
                        try {
                          await api.request(
                            '$operationsRoot/companies/$id/logo',
                            method: 'POST',
                            data: FormData.fromMap({
                              'expected_version': row['record_version'] ?? 1,
                              'file': MultipartFile.fromBytes(
                                await file.readAsBytes(),
                                filename: file.name,
                                contentType: DioMediaType.parse(
                                  file.extension == 'png'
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
                      icon: const Icon(Icons.image_outlined),
                      label: const Text('Upload company logo'),
                    ),
                    if (row['logo_reference'] != null)
                      FutureBuilder(
                        future: api.request(
                          '$operationsRoot/companies/$id/logo',
                          responseType: ResponseType.bytes,
                        ),
                        builder: (_, snapshot) => snapshot.hasData
                            ? Image.memory(
                                Uint8List.fromList(
                                  List<int>.from(snapshot.data),
                                ),
                                height: 60,
                                width: 100,
                                fit: BoxFit.contain,
                              )
                            : const SizedBox(height: 60, width: 100),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          if (row['hiring_summary'] != null)
            Panel(
              'Hiring history · distinct attendance and joining',
              child: Wrap(
                spacing: 24,
                runSpacing: 16,
                children: [
                  for (final e in (row['hiring_summary'] as Map).entries)
                    Info(fieldLabel(e.key), '${e.value}'),
                ],
              ),
            ),
        ]),
        DetailPane('HR Contacts', Icons.contacts_outlined, [
          Panel(
            'HR contacts',
            trailing: TextButton.icon(
              onPressed: () async {
                if (await hrEditor(context, id, null)) {
                  reload();
                }
              },
              icon: const Icon(Icons.add),
              label: const Text('Add contact'),
            ),
            child: Column(
              children: [
                if ((row['contacts'] as List).isEmpty)
                  const Empty(
                    'No contacts yet',
                    'Maintain official recruiter contacts and preferred channels.',
                  ),
                for (final contact in row['contacts'])
                  ExpansionTile(
                    title: Text(
                      contact['full_name'] ??
                          contact['data']['full_name'] ??
                          'HR contact',
                    ),
                    subtitle: Text(
                      '${contact['designation'] ?? ''} · ${contact['official_email'] ?? ''}',
                    ),
                    children: [
                      Wrap(
                        spacing: 20,
                        runSpacing: 16,
                        children: [
                          for (final field in hrOperationFields)
                            if (contact[field.key] != null)
                              Info(field.label, '${contact[field.key]}'),
                        ],
                      ),
                      TextButton.icon(
                        onPressed: () async {
                          if (await hrEditor(context, id, contact)) {
                            reload();
                          }
                        },
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Edit contact'),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ]),
        DetailPane('Recruitment', Icons.work_outline, [
          AdaptivePair(
            left: Panel(
              'Job openings',
              trailing: TextButton(
                onPressed: () => context.go('/jobs'),
                child: const Text('Manage'),
              ),
              child: Column(
                children: [
                  for (final job in row['jobs'])
                    ListTile(
                      title: Text(job['job_title']),
                      subtitle: Text(
                        '${job['currency']} ${job['fixed_compensation']} fixed + ${job['variable_compensation']} variable',
                      ),
                      trailing: Status(job['status']),
                    ),
                  if ((row['jobs'] as List).isEmpty)
                    const Empty(
                      'No job openings',
                      'Create roles with compensation and eligibility requirements.',
                    ),
                ],
              ),
            ),
            right: Panel(
              'Recruitment history',
              child: Column(
                children: [
                  for (final drive in row['drives'])
                    ListTile(
                      title: Text(drive['title']),
                      subtitle: Text('${drive['scheduled_at']}'),
                      trailing: Status(drive['status']),
                      onTap: () => context.go('/drives/${drive['id']}'),
                    ),
                  if ((row['drives'] as List).isEmpty)
                    const Empty(
                      'No recruitment drives',
                      'A company may host multiple drives and job roles.',
                    ),
                ],
              ),
            ),
          ),
        ]),
        DetailPane('Activity', Icons.history, [
          Panel(
            'Relationship activity & notes',
            trailing: TextButton.icon(
              onPressed: () async {
                if (await showEditor(
                  context,
                  'Log recruiter interaction',
                  const [
                    FieldSpec(
                      'event_type',
                      'Interaction type',
                      required: true,
                      options: {
                        'note': 'Note',
                        'call': 'Call',
                        'meeting': 'Meeting',
                        'follow_up': 'Follow-up',
                        'email_received': 'Email received',
                      },
                    ),
                    FieldSpec(
                      'notes',
                      'Interaction notes',
                      required: true,
                      type: 'multiline',
                    ),
                  ],
                  {},
                  (values) => api.request(
                    '$operationsRoot/companies/$id/activity',
                    method: 'POST',
                    data: values,
                  ),
                )) {
                  reload();
                }
              },
              icon: const Icon(Icons.note_add_outlined),
              label: const Text('Log activity'),
            ),
            child: Column(
              children: [
                for (final event in row['activity'])
                  ListTile(
                    leading: const Icon(Icons.history, size: 18),
                    title: Text(
                      '${fieldLabel(event['event_type'])} · ${event['notes']}',
                    ),
                    subtitle: Text('${event['created_at']}'),
                  ),
              ],
            ),
          ),
        ]),
      ],
    ),
  );
}

class ContactsPage extends StatefulWidget {
  const ContactsPage({super.key});
  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  String q = '';
  int page = 1;
  @override
  Widget build(BuildContext context) => Remote(
    path:
        '$operationsRoot/contacts?${Uri(queryParameters: {'q': q, 'page': '$page'}).query}',
    builder: (data, reload) => PageContent(
      children: [
        const Heading(
          'HR contacts',
          'Search and maintain your recruiter relationships.',
        ),
        TextField(
          decoration: const InputDecoration(
            labelText: 'Search contacts',
            prefixIcon: Icon(Icons.search),
            hintText: 'Search name, email or business phone',
          ),
          onSubmitted: (v) => setState(() {
            q = v;
            page = 1;
          }),
        ),
        const SizedBox(height: 20),
        Panel(
          'Contacts · ${data['total']}',
          child: Column(
            children: [
              for (final row in data['items'])
                ListTile(
                  title: Text(row['full_name'] ?? 'HR contact'),
                  subtitle: Text(
                    '${row['designation'] ?? ''}\n${listContactText(row)}',
                  ),
                  trailing: TextButton(
                    onPressed: () async {
                      if (await hrEditor(context, row['company_id'], row)) {
                        reload();
                      }
                    },
                    child: const Text('Edit'),
                  ),
                  onTap: () => context.go('/companies/${row['company_id']}'),
                ),
              Row(
                children: [
                  const Spacer(),
                  IconButton(
                    tooltip: 'Previous page',
                    onPressed: page > 1 ? () => setState(() => page--) : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text('Page $page'),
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
