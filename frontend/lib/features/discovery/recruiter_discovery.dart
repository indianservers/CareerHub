part of '../../main.dart';

const recruiterRoot = '/v1/recruiter-discovery';
const recruiterStatuses = {
  'new': 'New',
  'researching': 'Researching',
  'relevant': 'Relevant',
  'added': 'Added to HR Contacts',
  'archived': 'Archived',
};
const recruiterProfileFields = [
  FieldSpec('name', 'Professional name', required: true),
  FieldSpec('title', 'Job title'),
  FieldSpec('company_name', 'Company name'),
  FieldSpec('company_domain', 'Company website domain'),
  FieldSpec('work_email', 'Business email'),
  FieldSpec('work_phone', 'Business phone'),
  FieldSpec('city', 'City'),
  FieldSpec('country', 'Country'),
  FieldSpec('linkedin_url', 'Supplied LinkedIn URL'),
  FieldSpec('company_linkedin_url', 'Supplied company LinkedIn URL'),
  FieldSpec('source_url', 'Source URL'),
];
Map<String, dynamic> recruiterProfile(Map row) =>
    Map<String, dynamic>.from(row['effective_profile'] ?? row['profile'] ?? {});
String recruiterSearchLink(
  Map profile, {
  String? companyId,
  String? prospectId,
  String? returnTo,
}) => Uri(
  path: '/companies/recruiters/discover',
  queryParameters: {
    if (profile['name'] != null) 'company_name': '${profile['name']}',
    if (profile['website'] != null) 'company_domain': '${profile['website']}',
    'company_id': ?companyId,
    'company_prospect_id': ?prospectId,
    'returnTo': ?returnTo,
  },
).toString();
final recruiterStateCache = <String, Map<String, dynamic>>{};

Future<void> recruiterUpdateContact(BuildContext context, String id) async {
  final preview = await api.request(
    '$recruiterRoot/prospects/$id/contact-update-preview',
  );
  if (!context.mounted) return;
  final selected = <String>{};
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setDialog) => AlertDialog(
        title: Text('Update linked HR contact · ${preview['company_name']}'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${preview['warning']}'),
                if ((preview['changes'] as Map).isEmpty)
                  const Text('No new known professional fields to apply.'),
                for (final e in (preview['changes'] as Map).entries)
                  CheckboxListTile(
                    value: selected.contains(e.key),
                    onChanged: (v) => setDialog(
                      () => v == true
                          ? selected.add('${e.key}')
                          : selected.remove(e.key),
                    ),
                    title: Text(fieldLabel('${e.key}')),
                    subtitle: Text(
                      '${discoveryValue(e.value['before'])} → ${discoveryValue(e.value['after'])}',
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: selected.isEmpty ? null : () => Navigator.pop(d, true),
            child: const Text('Apply selected fields'),
          ),
        ],
      ),
    ),
  );
  if (confirmed == true) {
    await api.request(
      '$recruiterRoot/prospects/$id/contact-update',
      method: 'POST',
      data: {
        'quote': preview['quote'],
        'fields': selected.toList(),
        'confirmed': true,
      },
    );
  }
}

Future<void> recruiterBillable(
  BuildContext context,
  List<String> ids,
  String operation, {
  bool refresh = false,
}) async {
  try {
    final quote = await api.request(
      '$recruiterRoot/billable/preview',
      method: 'POST',
      data: {'ids': ids, 'operation': operation, 'refresh': refresh},
    );
    if (!context.mounted) return;
    final agreed = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('${fieldLabel(operation)} · review estimated cost'),
        content: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${quote['estimated_credits']} estimated credits · ${(quote['items'] as List).length} contacts',
              ),
              Text('${quote['warning']}'),
              for (final i in quote['items'])
                Text(
                  '${i['id']} · ${i['existing_status'] ?? '${i['estimate']} estimated credits'}',
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Confirm paid request'),
          ),
        ],
      ),
    );
    if (agreed != true) return;
    final result = await api.request(
      '$recruiterRoot/billable/execute',
      method: 'POST',
      data: {'quote': quote['quote'], 'confirmed': true},
    );
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Processing results'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final i in result['items'])
                ListTile(
                  title: Text('${i['status']}'),
                  subtitle: Text('${i['id']}'),
                ),
              Text('${result['notice']}'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  } catch (e) {
    if (context.mounted) toast(context, errorText(e));
  }
}

Future<void> recruiterConvert(BuildContext context, String id) async {
  try {
    final preview = await api.request(
      '$recruiterRoot/prospects/$id/conversion-preview',
    );
    if (!context.mounted) return;
    final review = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Company and HR conversion preview'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final e in (preview['fields'] as Map).entries)
                SelectableText(
                  '${fieldLabel('${e.key}')}: ${discoveryValue(e.value)}',
                ),
              Text(
                preview['new_company'] == null
                    ? 'Existing company: ${preview['company_id']}'
                    : 'New company: ${preview['new_company']['name']}  -  ${preview['new_company']['website']}',
              ),
              for (final c in preview['company_matches'])
                Text('Company match: ${c['name']}  -  ${c['match']}'),
              Text('${preview['warning']}'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Continue to create / link'),
          ),
        ],
      ),
    );
    if (review != true || !context.mounted) return;
    final duplicateOptions = <String, String>{
      '': 'Create a new HR contact',
      for (final m in preview['duplicates'])
        '${m['id']}':
            'Link ${m['name']} · ${m['signals']} ${m['archived'] == true ? '· archived' : ''} ${m['do_not_contact'] == true ? '· do not contact' : ''}',
    };
    await showEditor(
      context,
      'Review company and HR contact',
      [
        FieldSpec(
          'existing_contact_id',
          'Create or link',
          options: duplicateOptions,
        ),
        const FieldSpec(
          'company_id',
          'Company (optional; required if correcting a match)',
        ),
        const FieldSpec(
          'review',
          'Type CONFIRM after reviewing the fields',
          required: true,
        ),
      ],
      {'company_id': preview['company_id']},
      (v) async {
        if (v['review'] != 'CONFIRM') {
          throw Exception(
            'Type CONFIRM to approve the reviewed company/contact fields.',
          );
        }
        return api.request(
          '$recruiterRoot/prospects/$id/convert',
          method: 'POST',
          data: {
            'expected_version': preview['prospect']['record_version'],
            'confirmed': true,
            if (v['existing_contact_id'] != null &&
                v['existing_contact_id'] != '')
              'existing_contact_id': v['existing_contact_id'],
            if (v['company_id'] != null && v['company_id'] != '')
              'company_id': v['company_id'],
          },
        );
      },
    );
  } catch (e) {
    if (context.mounted) toast(context, errorText(e));
  }
}

class RecruiterDiscoveryPage extends StatefulWidget {
  final bool saved;
  final Map<String, String> initialQuery;
  const RecruiterDiscoveryPage({
    super.key,
    this.saved = false,
    this.initialQuery = const {},
  });
  @override
  State<RecruiterDiscoveryPage> createState() => _RecruiterDiscoveryPageState();
}

class _RecruiterDiscoveryPageState extends State<RecruiterDiscoveryPage> {
  Map<String, dynamic>? capabilitiesData;
  Map<String, dynamic> filters = {};
  List<Map<String, dynamic>> rows = [];
  final keyword = TextEditingController();
  final selection = GridSelectionController();
  String provider = 'apollo', view = 'table', savedStatus = '', warning = '';
  String? error;
  bool busy = false, searched = false;
  int page = 1;
  int? nextPage;
  int total = 0;
  final hidden = <String>{};
  String get cacheKey =>
      '${api.user?['id']}:${api.token.hashCode}:${widget.saved}:${jsonEncode(widget.initialQuery)}';
  @override
  void initState() {
    super.initState();
    selection.addListener(selectionChanged);
    provider = widget.initialQuery['provider'] ?? 'apollo';
    final c = recruiterStateCache[cacheKey];
    if (c != null &&
        DateTime.now().difference(c['cached_at'] as DateTime).inMinutes < 10) {
      filters = Map<String, dynamic>.from(c['filters']);
      provider = c['provider'];
      view = c['view'];
      savedStatus = c['status'];
      page = c['page'];
      rows = List<Map<String, dynamic>>.from(c['rows'] ?? []);
      total = c['total'] ?? 0;
      nextPage = c['next_page'];
      searched = c['searched'] ?? false;
    }
    keyword.text = widget.saved
        ? ''
        : widget.initialQuery['company_name'] ?? '';
    if (api.can('companies.read')) init();
  }

  @override
  void dispose() {
    recruiterStateCache[cacheKey] = {
      'filters': filters,
      'provider': provider,
      'view': view,
      'status': savedStatus,
      'page': page,
      'rows': rows,
      'total': total,
      'next_page': nextPage,
      'searched': searched,
      'cached_at': DateTime.now(),
    };
    while (recruiterStateCache.length > 10) {
      recruiterStateCache.remove(recruiterStateCache.keys.first);
    }
    selection.removeListener(selectionChanged);
    keyword.dispose();
    selection.dispose();
    super.dispose();
  }

  void selectionChanged() {
    if (mounted) setState(() {});
  }

  Future<void> init() async {
    try {
      final c = await api.request('$recruiterRoot/capabilities');
      if (!mounted) return;
      setState(() => capabilitiesData = Map<String, dynamic>.from(c));
      if (filters.isEmpty &&
          widget.initialQuery['company_domain']?.isNotEmpty == true) {
        filters['company_domain'] = widget.initialQuery['company_domain'];
      }
      if (widget.saved) await load();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Map get cap => (capabilitiesData?['providers'] as List? ?? [])
      .cast<Map>()
      .firstWhere((c) => c['provider'] == provider, orElse: () => {});
  Future<void> load({bool reset = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
      if (reset) page = 1;
      selection.clear();
    });
    try {
      final r = widget.saved
          ? await api.request(
              '$recruiterRoot/prospects',
              query: {
                'q': keyword.text,
                'status': savedStatus,
                'page': page,
                'size': 20,
                'owner_id': filters['owner_id'] ?? '',
                'tag': filters['tag'] ?? '',
                if (widget.initialQuery['company_id'] != null)
                  'company_id': widget.initialQuery['company_id'],
                if (widget.initialQuery['company_prospect_id'] != null)
                  'company_prospect_id':
                      widget.initialQuery['company_prospect_id'],
              },
            )
          : await api.request(
              '$recruiterRoot/search',
              method: 'POST',
              data: {
                'provider': provider,
                'filters': filters,
                'page': page,
                'size': 20,
                if (widget.initialQuery['company_id'] != null)
                  'company_id': widget.initialQuery['company_id'],
                if (widget.initialQuery['company_prospect_id'] != null)
                  'company_prospect_id':
                      widget.initialQuery['company_prospect_id'],
              },
            );
      if (!mounted) return;
      setState(() {
        rows = [
          for (final item in r['items'])
            {
              ...Map<String, dynamic>.from(item),
              'id': item['id'] ?? item['external_id'],
              'name': recruiterProfile(item)['name'],
            },
        ];
        total = r['total'] ?? r['provider_total'] ?? 0;
        nextPage = widget.saved
            ? (page * 20 < total ? page + 1 : null)
            : r['next_page'];
        searched = true;
      });
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<Map?> saveRow(Map row) async {
    if (widget.saved) return row;
    final r = await api.request(
      '$recruiterRoot/prospects',
      method: 'POST',
      data: {
        'token': row['token'],
        if (widget.initialQuery['company_id'] != null)
          'company_id': widget.initialQuery['company_id'],
        if (widget.initialQuery['company_prospect_id'] != null)
          'company_prospect_id': widget.initialQuery['company_prospect_id'],
      },
    );
    if (mounted) setState(() => row['saved_id'] = r['id']);
    return Map.from(r);
  }

  Future<void> manual() async {
    await showEditor(
      context,
      'Manual recruiter prospect',
      recruiterProfileFields,
      {
        'company_name': widget.initialQuery['company_name'],
        'company_domain': filters['company_domain'],
      },
      (v) => api.request(
        '$recruiterRoot/prospects',
        method: 'POST',
        data: {
          'profile': {
            for (final e in v.entries)
              if (e.value != null && e.value != '') e.key: e.value,
          },
          if (widget.initialQuery['company_id'] != null)
            'company_id': widget.initialQuery['company_id'],
          if (widget.initialQuery['company_prospect_id'] != null)
            'company_prospect_id': widget.initialQuery['company_prospect_id'],
        },
      ),
    );
    if (widget.saved) await load();
  }

  Future<void> editFilters() async {
    final supported = Set<String>.from(cap['filters'] ?? []);
    await showEditor(
      context,
      'Recruiter filters · supported by ${cap['label']}',
      [
        for (final entry in {
          'company_name': 'Exact company name',
          'company_domain': 'Company domain',
          'company_location': 'Company location',
          'contact_location': 'Contact city/country',
          'titles': 'Titles (comma separated)',
          'function': 'Department/function',
          'seniority': 'Seniority',
          'employment': 'Employment',
          'email_status': 'Provider email status',
        }.entries)
          if (supported.contains(entry.key))
            FieldSpec(
              entry.key,
              entry.value,
              options: entry.key == 'seniority'
                  ? {
                      for (final v in [
                        '',
                        'owner',
                        'founder',
                        'c_suite',
                        'partner',
                        'vp',
                        'head',
                        'director',
                        'manager',
                        'senior',
                        'entry',
                        'intern',
                      ])
                        v: v.isEmpty ? 'Any' : fieldLabel(v),
                    }
                  : entry.key == 'email_status'
                  ? {
                      '': 'Any',
                      'verified': 'Provider verified',
                      'unverified': 'Provider unverified',
                      'unavailable': 'Unavailable',
                    }
                  : entry.key == 'employment'
                  ? {'': 'Any', 'current': 'Current (demo only)'}
                  : null,
            ),
        for (final k in ['saved', 'linked', 'email_available'])
          if (supported.contains(k))
            FieldSpec(
              k,
              fieldLabel(k),
              options: const {'': 'Any', 'true': 'Yes', 'false': 'No'},
            ),
      ],
      {
        ...filters,
        'titles': (filters['titles'] as List? ?? []).join(', '),
        for (final k in ['saved', 'linked', 'email_available'])
          if (filters[k] != null) k: '${filters[k]}',
      },
      (v) async {
        setState(
          () => filters = {
            for (final e in v.entries)
              if (e.value != null && e.value != '')
                e.key: e.key == 'titles'
                    ? '${e.value}'
                          .split(',')
                          .map((t) => t.trim())
                          .where((t) => t.isNotEmpty)
                          .toList()
                    : ['saved', 'linked', 'email_available'].contains(e.key)
                    ? e.value == 'true'
                    : e.value,
          },
        );
        return {};
      },
    );
  }

  Future<void> ai() async {
    await showEditor(
      context,
      'Interpret recruiter search',
      const [
        FieldSpec(
          'text',
          'Describe companies and recruitment roles',
          required: true,
          type: 'multiline',
        ),
      ],
      {},
      (v) async {
        final r = await api.request(
          '$recruiterRoot/interpret',
          method: 'POST',
          data: {'text': v['text'], 'provider': provider},
        );
        if (mounted) {
          setState(() {
            filters = Map<String, dynamic>.from(r['filters'])
              ..removeWhere(
                (k, v) => v == null || v == '' || (v is List && v.isEmpty),
              );
            warning =
                '${r['unsupported']} · Review the editable filters, then choose Search. No search or paid action has run.';
          });
        }
        return {};
      },
    );
  }

  Future<void> savedSearches() async {
    try {
      final r = await api.request('$recruiterRoot/saved-searches');
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Saved recruiter searches'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if ((r['items'] as List).isEmpty)
                    const Text('No saved searches yet.'),
                  for (final s in r['items'])
                    ListTile(
                      title: Text('${s['name']}'),
                      onTap: () {
                        setState(() {
                          provider = s['query']['provider'];
                          filters = Map<String, dynamic>.from(
                            s['query']['filters'],
                          );
                        });
                        Navigator.pop(d);
                      },
                      trailing: IconButton(
                        tooltip: 'Delete saved search',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          await api.request(
                            '$recruiterRoot/saved-searches/${s['id']}',
                            method: 'DELETE',
                          );
                          if (d.mounted) Navigator.pop(d);
                        },
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> bulk() async {
    final chosen = rows.where((r) => selection.ids.contains(r['id'])).toList();
    await showEditor(
      context,
      'Update selected recruiter prospects',
      [
        const FieldSpec('tags', 'Replace tags (comma separated)'),
        const FieldSpec(
          'status',
          'Status',
          options: {
            'new': 'New',
            'researching': 'Researching',
            'relevant': 'Relevant',
            'archived': 'Archived',
          },
        ),
        if (api.can('admin.write'))
          const FieldSpec('owner_id', 'Owner ID (active placement staff)'),
      ],
      {},
      (v) => api.request(
        '$recruiterRoot/prospects/bulk',
        method: 'POST',
        data: {
          'items': [
            for (final r in chosen)
              {'id': r['id'], 'record_version': r['record_version']},
          ],
          if (v['tags'] != null)
            'tags': '${v['tags']}'
                .split(',')
                .map((t) => t.trim())
                .where((t) => t.isNotEmpty)
                .toList(),
          if (v['status'] != null && v['status'] != '') 'status': v['status'],
          if (v['owner_id'] != null && v['owner_id'] != '')
            'owner_id': v['owner_id'],
        },
      ),
    );
    await load();
  }

  Future<void> preview(Map row) async {
    final p = recruiterProfile(row);
    await discoveryFilterSurface(
      context: context,
      builder: (sheetContext) => Dialog(
        child: SizedBox(
          width: 640,
          height: 560,
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${p['name']}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (row['demo'] == true)
                    const Chip(label: Text('DEMO · fictional contact')),
                  Text(
                    '${p['title'] ?? 'Title not supplied'} · ${p['company_name'] ?? 'Company not supplied'}',
                  ),
                  Text(
                    [
                      p['city'],
                      p['country'],
                    ].where((v) => v != null).join(', '),
                  ),
                  Text(
                    p['work_email'] != null
                        ? 'Business email: ${p['work_email']}'
                        : p['email_available'] == true
                        ? 'Business email available to enrich'
                        : 'Business email not supplied',
                  ),
                  if (p['work_phone'] != null)
                    Text('Business phone: ${p['work_phone']} · not verified'),
                  Text(
                    'Email deliverability: ${row['email_verification'] ?? 'not checked'}',
                  ),
                  Text(
                    'Employment: ${row['employment'] ?? 'provider reported'}',
                  ),
                  Text(
                    'Source: ${row['provider'] ?? row['source_provider'] ?? row['origin']} · fetched ${row['fetched_at'] ?? 'not supplied'}',
                  ),
                  if (p['name_obfuscated'] == true)
                    const Text(
                      'Name is obfuscated by the provider. Review identity before conversion.',
                    ),
                  const Text(
                    'Deliverability does not confirm identity or current employment. No private phone lookup.',
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (p['linkedin_url'] != null)
                        TextButton(
                          onPressed: () =>
                              discoveryOpenUrl(context, p['linkedin_url']),
                          child: const Text('Open supplied LinkedIn'),
                        ),
                      FilledButton(
                        onPressed: () async {
                          try {
                            final r = await saveRow(row);
                            if (!mounted || !context.mounted || r == null) {
                              return;
                            }
                            Navigator.pop(sheetContext);
                            context.go(
                              '/companies/recruiters/prospects/${r['id']}',
                            );
                          } catch (e) {
                            if (mounted) toast(context, errorText(e));
                          }
                        },
                        child: Text(
                          widget.saved
                              ? 'Open Details'
                              : 'Save Prospect & open',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<GridColumnDefinition<Map<String, dynamic>>> get columns => [
    for (final e in {
      'name': 'Recruiter',
      'title': 'Job title',
      'company_name': 'Company',
      'city': 'Location',
      'email': 'Business email',
      'phone': 'Mobile / business phone',
      'verification': 'Email deliverability',
      'source': 'Origin/source',
      'employment': 'Employment evidence',
      'fetched_at': 'Last fetched',
      'linkedin_url': 'Supplied LinkedIn',
      'saved': 'Saved / linked',
    }.entries)
      if (!hidden.contains(e.key))
        GridColumnDefinition(
          field: e.key,
          title: e.value,
          width: e.key == 'name' ? 230 : 190,
          sortable: false,
          value: (r) {
            final p = recruiterProfile(r);
            return switch (e.key) {
              'name' => p['name'],
              'email' =>
                p['work_email'] ??
                    (p['email_available'] == true
                        ? 'Available to enrich'
                        : 'Not supplied'),
              'phone' => p['work_phone'] ?? 'Not supplied',
              'verification' => r['email_verification'] ?? 'Not checked',
              'source' =>
                r['demo'] == true
                    ? 'DEMO'
                    : r['provider'] ?? r['source_provider'] ?? r['origin'],
              'employment' => r['employment'] ?? 'Provider reported',
              'fetched_at' =>
                r['fetched_at'] == null
                    ? 'Not supplied'
                    : localTime(r['fetched_at']),
              'saved' =>
                r['contact_id'] != null || r['linked'] == true
                    ? 'Linked'
                    : r['in_contacts'] == true
                    ? 'Existing HR match · review'
                    : widget.saved || r['saved_id'] != null
                    ? 'Saved'
                    : 'Not saved',
              _ => p[e.key] ?? 'Not supplied',
            };
          },
        ),
  ];
  @override
  Widget build(BuildContext context) {
    if (!api.can('companies.read')) {
      return const Center(child: Text('Placement staff access required.'));
    }
    final narrow = MediaQuery.sizeOf(context).width < 760;
    return PageContent(
      children: [
        Heading(
          widget.saved ? 'Saved Recruiter Prospects' : 'Discover Recruiters',
          'Professional profiles, sources and deliberate HR contact conversion',
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            TextButton.icon(
              onPressed: () => context.go(
                widget.initialQuery['returnTo']?.startsWith('/companies') ==
                        true
                    ? widget.initialQuery['returnTo']!
                    : '/companies',
              ),
              icon: const Icon(Icons.arrow_back),
              label: const Text('Back to Companies'),
            ),
            OutlinedButton(
              onPressed: () => context.go(
                widget.saved
                    ? '/companies/recruiters/discover'
                    : '/companies/recruiters/prospects',
              ),
              child: Text(
                widget.saved ? 'Discover Recruiters' : 'Saved Prospects',
              ),
            ),
            OutlinedButton.icon(
              onPressed: busy ? null : manual,
              icon: const Icon(Icons.person_add_outlined),
              label: const Text('Manual prospect'),
            ),
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      await showDialog<bool>(
                        context: context,
                        builder: (_) => const RecruiterImportDialog(),
                      );
                      if (widget.saved) await load();
                    },
              icon: const Icon(Icons.upload_file),
              label: const Text('Import CSV/XLSX'),
            ),
            if (api.can('admin.write'))
              TextButton(
                onPressed: () =>
                    context.go('/settings/integrations/contact-discovery'),
                child: const Text('Integration settings'),
              ),
          ],
        ),
        if (widget.initialQuery['company_name'] != null)
          Text(
            'Company context: ${widget.initialQuery['company_name']} · domain is the supported live search criterion.',
          ),
        const SizedBox(height: 12),
        if (!widget.saved) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownButton<String>(
                value: provider,
                items: [
                  for (final c in capabilitiesData?['providers'] ?? [])
                    DropdownMenuItem(
                      value: '${c['provider']}',
                      child: Text('${c['label']}'),
                    ),
                ],
                onChanged: busy
                    ? null
                    : (v) => setState(() {
                        provider = v!;
                        filters.removeWhere(
                          (k, v) =>
                              !(cap['filters'] as List? ?? []).contains(k),
                        );
                        rows = [];
                        searched = false;
                      }),
              ),
              OutlinedButton.icon(
                onPressed: busy ? null : editFilters,
                icon: const Icon(Icons.filter_alt_outlined),
                label: const Text('Edit filters'),
              ),
              FilledButton.icon(
                onPressed: busy ? null : () => load(reset: true),
                icon: const Icon(Icons.search),
                label: const Text('Search profiles'),
              ),
              if (capabilitiesData?['ai_configured'] == true)
                TextButton(
                  onPressed: ai,
                  child: const Text('AI filter assistant'),
                ),
              TextButton(
                onPressed: savedSearches,
                child: const Text('Saved searches'),
              ),
              TextButton(
                onPressed: () => showEditor(
                  context,
                  'Save current search',
                  const [FieldSpec('name', 'Search name', required: true)],
                  {},
                  (v) => api.request(
                    '$recruiterRoot/saved-searches',
                    method: 'POST',
                    data: {
                      'name': v['name'],
                      'query': {'provider': provider, 'filters': filters},
                    },
                  ),
                ),
                child: const Text('Save search'),
              ),
            ],
          ),
          if (cap['configured'] != true)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'Integration not configured. Manual prospects and imports remain available. Enable the local demo explicitly for fictional examples.',
              ),
            ),
          Text('${cap['notes'] ?? 'Loading provider capabilities…'}'),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final entry
                  in (capabilitiesData?['presets'] as Map? ?? {}).entries)
                ActionChip(
                  label: Text('${entry.key}'),
                  onPressed: () =>
                      setState(() => filters['titles'] = entry.value),
                ),
            ],
          ),
          const Text(
            'Role presets are editable title criteria, not confirmed responsibilities.',
          ),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final e in filters.entries)
                InputChip(
                  label: Text(
                    '${fieldLabel(e.key)}: ${e.value is List ? (e.value as List).join(', ') : e.value}',
                  ),
                  onDeleted: () => setState(() => filters.remove(e.key)),
                ),
            ],
          ),
        ] else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SizedBox(
                width: narrow ? double.infinity : 320,
                child: TextField(
                  controller: keyword,
                  decoration: const InputDecoration(
                    labelText: 'Search saved professionals',
                  ),
                  onSubmitted: (_) => load(reset: true),
                ),
              ),
              DropdownButton<String>(
                value: savedStatus,
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('Active prospects'),
                  ),
                  for (final e in recruiterStatuses.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) {
                  savedStatus = v!;
                  load(reset: true);
                },
              ),
              FilledButton(
                onPressed: () => load(reset: true),
                child: const Text('Search'),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  final catalog = await api.request('/v1/operations/catalog');
                  if (!mounted) return;
                  if (!context.mounted) return;
                  await showEditor(
                    context,
                    'Filter saved recruiters',
                    [
                      FieldSpec(
                        'owner_id',
                        'Owner',
                        options: {
                          '': 'Any owner',
                          for (final u in catalog['users'])
                            '${u['id']}': '${u['name']}',
                        },
                      ),
                      const FieldSpec('tag', 'Exact tag'),
                    ],
                    filters,
                    (v) async {
                      setState(
                        () => filters = {
                          for (final e in v.entries)
                            if (e.value != null && e.value != '')
                              e.key: e.value,
                        },
                      );
                      return {};
                    },
                  );
                  await load(reset: true);
                },
                icon: const Icon(Icons.filter_alt_outlined),
                label: const Text('Owner / tag filters'),
              ),
            ],
          ),
        if (warning.isNotEmpty) Text(warning),
        if (busy) const LinearProgressIndicator(),
        if (error != null)
          Panel(
            'Request could not complete',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(error!),
                TextButton(
                  onPressed: () => load(),
                  child: const Text('Retry search'),
                ),
              ],
            ),
          ),
        if (!busy && searched && rows.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'No profiles on this page. Refine filters or try another page.',
            ),
          ),
        if (rows.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '$total ${widget.saved ? 'saved' : 'provider'} records · page $page',
              ),
              IconButton(
                tooltip: 'Table view',
                onPressed: () => setState(() => view = 'table'),
                icon: const Icon(Icons.table_rows_outlined),
              ),
              IconButton(
                tooltip: 'Card view',
                onPressed: () => setState(() => view = 'cards'),
                icon: const Icon(Icons.grid_view_outlined),
              ),
              PopupMenuButton<String>(
                tooltip: 'Column visibility',
                onSelected: (v) => setState(
                  () => hidden.contains(v) ? hidden.remove(v) : hidden.add(v),
                ),
                itemBuilder: (_) => [
                  for (final k in [
                    'name',
                    'title',
                    'company_name',
                    'city',
                    'email',
                    'phone',
                    'verification',
                    'source',
                    'employment',
                    'fetched_at',
                    'linkedin_url',
                    'saved',
                  ])
                    CheckedPopupMenuItem(
                      value: k,
                      checked: !hidden.contains(k),
                      child: Text(fieldLabel(k)),
                    ),
                ],
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('Columns'),
                ),
              ),
              if (selection.count > 0)
                Text('${selection.count} selected on this page'),
              if (selection.count > 0 && widget.saved)
                TextButton(
                  onPressed: bulk,
                  child: const Text('Update selected'),
                ),
              for (final operation in ['enrich', 'verify'])
                if (widget.saved &&
                    selection.count > 0 &&
                    api.can('contacts.$operation'))
                  TextButton(
                    onPressed: selection.count > 5
                        ? null
                        : () => recruiterBillable(
                            context,
                            selection.ids.toList(),
                            operation,
                          ),
                    child: Text('${fieldLabel(operation)} selected (max 5)'),
                  ),
            ],
          ),
          if (view == 'table' && !narrow)
            PlacementDataGrid<Map<String, dynamic>>(
              adapter: HttpGridDataSourceAdapter('recruiter-discovery'),
              embedded: true,
              columns: columns,
              selectionController: selection,
              permissions: const GridPermissionPolicy(),
              controlledPage: GridPage(
                rows: rows,
                columns: columns,
                total: rows.length,
                population: rows.length,
                title: 'Recruiter profiles',
                exportAllowed: false,
              ),
              onPreview: preview,
              onControlledReload: () => load(),
            )
          else
            for (final row in rows)
              ProfileListCard(
                title:
                    '${row['demo'] == true ? 'DEMO · ' : ''}${recruiterProfile(row)['name']}',
                location: [
                  recruiterProfile(row)['city'],
                  recruiterProfile(row)['country'],
                ].where((v) => v != null && '$v'.isNotEmpty).join(', '),
                subtitle: [
                  recruiterProfile(row)['title'],
                  recruiterProfile(row)['company_name'],
                ].where((v) => v != null && '$v'.isNotEmpty).join(' · '),
                avatar: CircleAvatar(
                  backgroundColor: const Color(0xFFEAF0FF),
                  child: Text(crmInitials('${recruiterProfile(row)['name']}')),
                ),
                selected: selection.ids.contains(row['id']),
                selection: Checkbox(
                  semanticLabel: 'Select ${recruiterProfile(row)['name']}',
                  value: selection.ids.contains(row['id']),
                  onChanged: (v) {
                    selection.toggle(row['id'], v ?? false, rows.indexOf(row), [
                      for (final r in rows) '${r['id']}',
                    ]);
                    setState(() {});
                  },
                ),
                onTap: () => preview(row),
                tags: [
                  ProfileTag('Open profile', onTap: () => preview(row)),
                  if (recruiterProfile(row)['linkedin_url'] != null)
                    ProfileTag(
                      'LinkedIn',
                      onTap: () => discoveryOpenUrl(
                        context,
                        recruiterProfile(row)['linkedin_url'],
                      ),
                    ),
                  ProfileTag(
                    'Email: ${row['email_verification'] ?? 'not checked'}',
                  ),
                ],
              ),
          Wrap(
            spacing: 12,
            children: [
              TextButton(
                onPressed: page > 1 && !busy
                    ? () {
                        page--;
                        load();
                      }
                    : null,
                child: const Text('Previous'),
              ),
              TextButton(
                onPressed: nextPage != null && !busy
                    ? () {
                        page = nextPage!;
                        load();
                      }
                    : null,
                child: const Text('Next'),
              ),
            ],
          ),
          if (!widget.saved)
            const Text(
              'Saved/linked filters apply to this provider page. Search never retrieves paid email or phone fields.',
            ),
        ],
      ],
    );
  }
}

class RecruiterProspectPage extends StatefulWidget {
  final String id;
  const RecruiterProspectPage({super.key, required this.id});
  @override
  State<RecruiterProspectPage> createState() => _RecruiterProspectPageState();
}

class _RecruiterProspectPageState extends State<RecruiterProspectPage> {
  Map<String, dynamic>? data;
  String? error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final r = await api.request('$recruiterRoot/prospects/${widget.id}');
      if (mounted) {
        setState(() {
          data = Map<String, dynamic>.from(r);
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> act(Future<void> Function() fn) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await fn();
      await load();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit() async {
    final catalog = await api.request('/v1/operations/catalog');
    if (!mounted) return;
    await showEditor(
      context,
      'Recruiter research',
      [
        const FieldSpec(
          'notes',
          'Research and relationship notes',
          type: 'multiline',
        ),
        const FieldSpec('tags', 'Tags (comma separated)'),
        const FieldSpec(
          'status',
          'Status',
          options: {
            'new': 'New',
            'researching': 'Researching',
            'relevant': 'Relevant',
            'archived': 'Archived',
          },
        ),
        if (api.can('admin.write'))
          FieldSpec(
            'owner_id',
            'Owner',
            options: {
              for (final u in catalog['users']) '${u['id']}': '${u['name']}',
            },
          ),
        const FieldSpec('company_id', 'Company'),
        const FieldSpec('company_prospect_id', 'Saved company prospect ID'),
        const FieldSpec(
          'employment',
          'Employment evidence',
          options: {
            'unknown': 'Unknown',
            'provider_reported': 'Provider reported',
            'officer_confirmed': 'Officer confirmed',
            'potentially_outdated': 'Potentially outdated',
            'conflicting': 'Conflicting',
          },
        ),
        const FieldSpec(
          'relationship',
          'Officer-recorded LinkedIn relationship',
          options: {
            'not_recorded': 'Not recorded',
            'request_recorded': 'Connection request recorded',
            'connected': 'Connected',
            'no_response': 'No response',
            'unknown': 'Unknown',
          },
        ),
        const FieldSpec(
          'do_not_contact',
          'Do not contact',
          options: {'true': 'Yes', 'false': 'No'},
        ),
      ],
      {
        ...data!,
        'tags': (data!['tags'] as List).join(', '),
        'status': data!['status'] == 'added' ? null : data!['status'],
        'do_not_contact': '${data!['do_not_contact']}',
      },
      (v) => api.request(
        '$recruiterRoot/prospects/${widget.id}',
        method: 'PATCH',
        data: {
          'expected_version': data!['record_version'],
          for (final k in [
            'notes',
            'status',
            'owner_id',
            'company_id',
            'company_prospect_id',
            'employment',
            'relationship',
          ])
            if (v[k] != null && v[k] != '') k: v[k],
          'tags': '${v['tags'] ?? ''}'
              .split(',')
              .map((t) => t.trim())
              .where((t) => t.isNotEmpty)
              .toList(),
          'do_not_contact': v['do_not_contact'] == 'true',
        },
      ),
    );
  }

  Future<void> correct() async {
    final p = recruiterProfile(data!);
    await showEditor(
      context,
      'Officer-corrected professional facts',
      recruiterProfileFields,
      p,
      (v) => api.request(
        '$recruiterRoot/prospects/${widget.id}',
        method: 'PATCH',
        data: {
          'expected_version': data!['record_version'],
          'overrides': {
            for (final f in recruiterProfileFields)
              f.key: v[f.key] == '' ? null : v[f.key],
            'name_obfuscated': false,
          },
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!api.can('companies.read')) {
      return const Center(child: Text('Placement staff access required.'));
    }
    if (error != null) {
      return PageContent(
        children: [
          Text(error!),
          TextButton(onPressed: load, child: const Text('Retry')),
        ],
      );
    }
    if (data == null) return const ContentSkeleton();
    final r = data!, p = recruiterProfile(r);
    return DefaultTabController(
      length: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Heading(
                  '${p['name']}',
                  '${p['title'] ?? 'Title not supplied'} · ${p['company_name'] ?? 'Company not supplied'}',
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    TextButton(
                      onPressed: () =>
                          context.go('/companies/recruiters/prospects'),
                      child: const Text('Saved Recruiters'),
                    ),
                    OutlinedButton(
                      onPressed: busy ? null : () => act(edit),
                      child: const Text('Update research'),
                    ),
                    OutlinedButton(
                      onPressed: busy ? null : () => act(correct),
                      child: const Text('Correct professional facts'),
                    ),
                    if (api.can('companies.write'))
                      FilledButton(
                        onPressed: busy
                            ? null
                            : () => act(
                                () => recruiterConvert(context, widget.id),
                              ),
                        child: Text(
                          r['contact_id'] == null
                              ? 'Add / Link to HR Contacts'
                              : 'Review linked HR Contact',
                        ),
                      ),
                    if (api.can('companies.write') && r['contact_id'] != null)
                      OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => act(
                                () =>
                                    recruiterUpdateContact(context, widget.id),
                              ),
                        child: const Text('Review source → HR update'),
                      ),
                    for (final op in ['enrich', 'verify'])
                      if (api.can('contacts.$op'))
                        TextButton(
                          onPressed: busy || r['demo'] == true
                              ? null
                              : () => act(
                                  () => recruiterBillable(
                                    context,
                                    [widget.id],
                                    op,
                                    refresh: true,
                                  ),
                                ),
                          child: Text(
                            op == 'enrich'
                                ? 'Enrich / refresh · review cost'
                                : 'Check email · review cost',
                          ),
                        ),
                  ],
                ),
                if (busy) const LinearProgressIndicator(),
              ],
            ),
          ),
          const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Overview'),
              Tab(text: 'Sources & Verification'),
              Tab(text: 'Notes & Activity'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                PageContent(
                  children: [
                    if (r['demo'] == true)
                      const Chip(
                        label: Text(
                          'DEMO · fictional contact · external verification blocked',
                        ),
                      ),
                    Panel(
                      'Professional profile',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final k in [
                            'name',
                            'title',
                            'company_name',
                            'company_domain',
                            'city',
                            'country',
                            'work_email',
                            'work_phone',
                          ])
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: SelectableText(
                                '${fieldLabel(k)}: ${discoveryValue(p[k])}',
                              ),
                            ),
                          Text(
                            'Origin: ${r['origin']} · ${recruiterStatuses[r['status']]}',
                          ),
                          Text('Owner: ${r['owner_name'] ?? r['owner_id']}'),
                          Text('Tags: ${(r['tags'] as List).join(', ')}'),
                          Text('Do not contact: ${r['do_not_contact']}'),
                          Text('Employment: ${r['employment']}'),
                          Text(
                            'Email deliverability: ${r['email_verification']}',
                          ),
                          const Text(
                            'Email delivery does not confirm identity/employment. Phone numbers have not been verified.',
                          ),
                          if (p['name_obfuscated'] == true)
                            const Text(
                              'Name obfuscated; confirm the full name before conversion.',
                            ),
                        ],
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (r['company_id'] != null)
                          TextButton(
                            onPressed: () =>
                                context.go('/companies/${r['company_id']}'),
                            child: const Text('Open Company'),
                          ),
                        if (r['company_prospect_id'] != null)
                          TextButton(
                            onPressed: () => context.go(
                              '/companies/prospects/${r['company_prospect_id']}',
                            ),
                            child: const Text('Open Company Prospect'),
                          ),
                        if (r['contact_id'] != null)
                          TextButton(
                            onPressed: () => context.go(
                              '/contacts?selected=${r['contact_id']}',
                            ),
                            child: const Text('Open linked HR Contact'),
                          ),
                        if (p['linkedin_url'] != null)
                          TextButton(
                            onPressed: () =>
                                discoveryOpenUrl(context, p['linkedin_url']),
                            child: const Text('Open supplied LinkedIn profile'),
                          ),
                        if (p['company_linkedin_url'] != null)
                          TextButton(
                            onPressed: () => discoveryOpenUrl(
                              context,
                              p['company_linkedin_url'],
                            ),
                            child: const Text('Open supplied company LinkedIn'),
                          ),
                        if (p['company_name'] != null)
                          TextButton(
                            onPressed: () => discoveryOpenUrl(
                              context,
                              Uri.https(
                                'www.linkedin.com',
                                '/search/results/people/',
                                {
                                  'keywords':
                                      '${p['company_name']} ${p['title'] ?? 'recruiter'}',
                                },
                              ).toString(),
                            ),
                            child: const Text('Open LinkedIn people search'),
                          ),
                      ],
                    ),
                    Text(
                      'LinkedIn relationship: ${r['relationship']} · officer-recorded, not live status',
                    ),
                  ],
                ),
                PageContent(
                  children: [
                    for (final s in r['sources'])
                      Panel(
                        'Source · ${s['provider']}',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SelectableText('Provider ID: ${s['external_id']}'),
                            Text('Retrieved: ${localTime(s['fetched_at'])}'),
                            if (s['facts']['source_url'] != null)
                              TextButton(
                                onPressed: () => discoveryOpenUrl(
                                  context,
                                  s['facts']['source_url'],
                                ),
                                child: const Text('Open attributed source'),
                              ),
                          ],
                        ),
                      ),
                    if ((r['sources'] as List).isEmpty)
                      Text(
                        'Origin: ${r['origin']} · no provider verification.',
                      ),
                    if (p['source_url'] != null)
                      TextButton(
                        onPressed: () =>
                            discoveryOpenUrl(context, p['source_url']),
                        child: const Text('Open supplied research source'),
                      ),
                    Text('Employment: ${r['employment']}'),
                    for (final e in (r['conflicts'] as Map).entries)
                      Text(
                        '${fieldLabel('${e.key}')}: officer ${e.value['officer']} · provider ${e.value['provider']}',
                      ),
                    for (final v in r['verification_history'])
                      ListTile(
                        title: Text('${v['method']}: ${v['result']}'),
                        subtitle: Text(
                          'Provider outcome: ${v['provider_result']}\nChecked: ${v['checked_at'] == null ? 'Not supplied by provider' : localTime(v['checked_at'])} · retrieved ${localTime(v['created_at'])}',
                        ),
                      ),
                    if ((r['verification_history'] as List).isEmpty)
                      const Text(
                        'No independent email check or officer employment confirmation recorded.',
                      ),
                    for (final a in r['attempts'])
                      ListTile(
                        title: Text('${a['operation']} · ${a['status']}'),
                        subtitle: Text(
                          '${a['units']} estimated credits · ${localTime(a['created_at'])}',
                        ),
                        trailing:
                            a['status'] == 'pending' &&
                                api.can('contacts.verify')
                            ? TextButton(
                                onPressed: busy
                                    ? null
                                    : () => act(() async {
                                        await api.request(
                                          '$recruiterRoot/attempts/${a['id']}/check-pending',
                                          method: 'POST',
                                        );
                                      }),
                                child: const Text('Check pending result'),
                              )
                            : api.can('admin.write') &&
                                  [
                                    'uncertain',
                                    'pending',
                                    'rate_limited',
                                    'submitting',
                                  ].contains(a['status'])
                            ? TextButton(
                                onPressed: () => act(() async {
                                  await showEditor(
                                    context,
                                    'Reconcile with provider records',
                                    const [
                                      FieldSpec(
                                        'resolution',
                                        'Provider outcome',
                                        required: true,
                                        options: {
                                          'not_sent':
                                              'Confirmed not sent / rejected',
                                          'completed': 'Confirmed completed',
                                        },
                                      ),
                                      FieldSpec(
                                        'evidence',
                                        'Provider evidence / reference (no secrets)',
                                        required: true,
                                        type: 'multiline',
                                      ),
                                    ],
                                    {},
                                    (v) => api.request(
                                      '$recruiterRoot/attempts/${a['id']}/reconcile',
                                      method: 'POST',
                                      data: v,
                                    ),
                                  );
                                }),
                                child: const Text('Reconcile'),
                              )
                            : null,
                      ),
                  ],
                ),
                PageContent(
                  children: [
                    Panel('Notes', child: SelectableText('${r['notes']}')),
                    for (final a in r['activity'])
                      ListTile(
                        title: Text(fieldLabel('${a['kind']}')),
                        subtitle: Text(
                          '${localTime(a['created_at'])} · actor ${a['actor_id']} · ${a['detail']}',
                        ),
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
}

class RecruiterIntegrationsPage extends StatelessWidget {
  const RecruiterIntegrationsPage({super.key});
  @override
  Widget build(BuildContext context) {
    if (!api.can('admin.write')) {
      return const Center(child: Text('Administrator access required.'));
    }
    return Remote(
      path: '$recruiterRoot/integration',
      builder: (r, reload) => PageContent(
        children: [
          Heading(
            'Contact Discovery Integrations',
            'Server-managed credentials and plan-dependent permissions',
          ),
          for (final p in r['providers'])
            Panel(
              '${p['label']}',
              child: Text(
                '${p['configured'] == true ? 'Configured' : 'Not configured'} · retention ${p['retention_allowed']} · export disabled',
              ),
            ),
          for (final line in r['setup'])
            Padding(
              padding: const EdgeInsets.all(8),
              child: SelectableText('$line'),
            ),
          Text('${r['retention']}'),
          for (final url in r['documentation'])
            TextButton(
              onPressed: () => discoveryOpenUrl(context, url),
              child: Text('$url'),
            ),
          Remote(
            path: '$recruiterRoot/usage',
            builder: (u, _) => Panel(
              'Usage · estimated credits, last 30 days',
              child: Column(
                children: [
                  for (final i in u['items'])
                    ListTile(
                      title: Text('${i['operation']} · ${i['status']}'),
                      trailing: Text('${i['estimated_units']}'),
                    ),
                ],
              ),
            ),
          ),
          TextButton(onPressed: reload, child: const Text('Refresh status')),
        ],
      ),
    );
  }
}

class RecruiterImportDialog extends StatefulWidget {
  const RecruiterImportDialog({super.key});
  @override
  State<RecruiterImportDialog> createState() => _RecruiterImportDialogState();
}

class _RecruiterImportDialogState extends State<RecruiterImportDialog> {
  final columnMapping = <String, String>{};
  final targetLabels = <String, String>{};
  Map<String, dynamic>? preview;
  String? error, name;
  List<int>? bytes;
  bool busy = false, committed = false;

  Future<void> act(Future<void> Function() fn) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await fn();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Import recruiter prospects'),
    content: SizedBox(
      width: 680,
      height: 520,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'CSV/XLSX · up to 2 MB and 500 rows. Import creates saved prospects only. Review all rows before committing.',
            ),
            Wrap(
              spacing: 8,
              children: [
                for (final format in ['csv', 'xlsx'])
                  TextButton.icon(
                    onPressed: busy
                        ? null
                        : () => act(() async {
                            final data = await api.request(
                              '$recruiterRoot/import/template',
                              query: {'format': format},
                              responseType: ResponseType.bytes,
                            );
                            await saveDownload(
                              List<int>.from(data),
                              'company-prospects.$format',
                            );
                          }),
                    icon: const Icon(Icons.download_outlined),
                    label: Text('Download ${format.toUpperCase()} template'),
                  ),
              ],
            ),
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () => act(() async {
                      final file = await FilePicker.pickFile(
                        type: FileType.custom,
                        allowedExtensions: ['csv', 'xlsx'],
                      );
                      if (file == null) return;
                      final content = await file.readAsBytes();
                      if (content.length > 2000000) {
                        throw Exception('Choose a file up to 2 MB');
                      }
                      final columns = await api.request(
                        '$recruiterRoot/import/columns',
                        method: 'POST',
                        data: FormData.fromMap({
                          'file': MultipartFile.fromBytes(
                            content,
                            filename: file.name,
                          ),
                        }),
                      );
                      if (mounted) {
                        setState(() {
                          name = file.name;
                          columnMapping
                            ..clear()
                            ..addAll(
                              Map<String, String>.from(columns['suggested']),
                            );
                          targetLabels
                            ..clear()
                            ..addAll(
                              Map<String, String>.from(
                                (columns['targets'] as Map).map(
                                  (k, v) => MapEntry('$v', '$k'),
                                ),
                              ),
                            );
                          bytes = content;
                          preview = null;
                          committed = false;
                        });
                      }
                    }),
              icon: const Icon(Icons.upload_file),
              label: Text(name ?? 'Choose CSV or XLSX'),
            ),
            const SizedBox(height: 12),
            for (final entry in columnMapping.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: DropdownButtonFormField<String>(
                  key: ValueKey('mapping:${entry.key}:${entry.value}'),
                  initialValue: entry.value,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Map column: ${entry.key}',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('Choose a target field'),
                    ),
                    for (final t in targetLabels.entries)
                      DropdownMenuItem(value: t.key, child: Text(t.value)),
                  ],
                  onChanged: busy
                      ? null
                      : (v) => setState(() {
                          columnMapping[entry.key] = v ?? '';
                          preview = null;
                        }),
                ),
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: busy || bytes == null
                  ? null
                  : () => act(() async {
                      if (columnMapping.values.any((v) => v.isEmpty)) {
                        throw Exception(
                          'Map every source column before previewing.',
                        );
                      }
                      final data = await api.request(
                        '$recruiterRoot/import/preview',
                        method: 'POST',
                        data: FormData.fromMap({
                          'file': MultipartFile.fromBytes(
                            bytes!,
                            filename: name,
                          ),
                          'mapping': jsonEncode(columnMapping),
                        }),
                      );
                      if (mounted) {
                        setState(
                          () => preview = Map<String, dynamic>.from(data),
                        );
                      }
                    }),
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('Validate & preview'),
            ),
            if (busy) const LinearProgressIndicator(),
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (preview != null) ...[
              Text(
                '${(preview!['rows'] as List).length} rows · ${preview!['can_commit'] == true ? 'Ready for explicit commit' : 'Fix row errors and upload again'}',
              ),
              for (final row in preview!['rows'])
                ListTile(
                  dense: true,
                  title: Text(
                    'Row ${row['row']}: ${row['profile']?['name'] ?? 'Invalid row'}',
                  ),
                  subtitle: Text(
                    (row['errors'] as List).isNotEmpty
                        ? (row['errors'] as List).join('; ')
                        : row['duplicate_id'] != null
                        ? 'Existing prospect; will reuse without overwriting officer values'
                        : (row['company_matches'] as List? ?? []).isNotEmpty
                        ? 'Possible existing Company; import as prospect for review'
                        : 'Valid · manual import attribution',
                  ),
                ),
            ],
            if (committed)
              const Text(
                'Import committed successfully. Saved prospects are ready to research.',
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context, committed),
        child: const Text('Close'),
      ),
      FilledButton.icon(
        onPressed: busy || preview?['can_commit'] != true || committed
            ? null
            : () => act(() async {
                await api.request(
                  '$recruiterRoot/import/${preview!['id']}/commit',
                  method: 'POST',
                  data: {},
                );
                if (mounted) setState(() => committed = true);
              }),
        icon: const Icon(Icons.check),
        label: const Text('Commit import'),
      ),
    ],
  );
}
