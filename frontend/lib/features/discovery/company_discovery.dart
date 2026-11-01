part of '../../main.dart';

const discoveryRoot = '/v1/company-discovery';
// Transient UI state only: no provider data in URLs, browser storage or disk.
final discoveryWorkspaceCache = <String, Map<String, dynamic>>{};
const discoveryStatuses = {
  'new': 'New',
  'researching': 'Researching',
  'shortlisted': 'Shortlisted',
  'converted': 'Converted to Company',
  'archived': 'Archived',
};
const discoveryFilterLabels = {
  'country': 'Country',
  'region': 'State / region',
  'city': 'City',
  'industry': 'Industry',
  'company_type': 'Company type',
  'employee_range': 'Employee range',
  'founded_min': 'Founded from year',
  'founded_max': 'Founded to year',
  'funding_stage': 'Funding stage',
  'funding_from': 'Funding from date',
  'funding_to': 'Funding to date',
  'funding_min': 'Funding from amount (USD)',
  'funding_max': 'Funding to amount (USD)',
  'operating_status': 'Operating status',
  'has_website': 'Website available',
  'saved': 'Already saved',
  'in_companies': 'Already in Companies',
};
Widget discoveryLogo(Map profile) => SizedBox(
  width: 38,
  height: 38,
  child: profile['logo_url'] != null
      ? Image.network(
          '${profile['logo_url']}',
          fit: BoxFit.contain,
          errorBuilder: (_, error, stack) =>
              const Icon(Icons.business_outlined),
        )
      : const CircleAvatar(child: Icon(Icons.business_outlined, size: 20)),
);
String discoveryValue(dynamic value) =>
    value == null || value == '' ? 'Not available' : '$value';
String discoveryActivitySummary(Map event) {
  final detail = Map<String, dynamic>.from(event['detail'] ?? {});
  return switch (event['kind']) {
    'saved' => 'Saved from ${detail['provider'] ?? 'a source'}.',
    'imported' => 'Added by manual import.',
    'updated' =>
      'Updated ${(detail['fields'] as List? ?? []).map((f) => fieldLabel('$f')).join(', ')}${detail['status'] != null ? ' · ${discoveryStatuses[detail['status']] ?? detail['status']}' : ''}.',
    'converted' =>
      detail['linked_existing'] == true
          ? 'Linked to an existing company.'
          : 'Added to the Companies directory.',
    'refreshed' => 'Source refreshed; officer-edited values preserved.',
    'restored' => 'Restored to the research queue.',
    _ => fieldLabel('${event['kind']}'),
  };
}

String discoveryLocation(Map profile) => [
  'city',
  'region',
  'country',
].map((k) => profile[k]).where((v) => v != null && v != '').join(', ');
Widget discoveryBreadcrumb(BuildContext context, String current) =>
    SharedWorkspaceShell.contains(context)
    ? const SizedBox.shrink()
    : Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton(
            onPressed: () => context.go('/companies'),
            child: const Text('Companies'),
          ),
          const Icon(Icons.chevron_right, size: 16),
          TextButton(
            onPressed: () => context.go('/companies/discover'),
            child: const Text('Discovery'),
          ),
          const Icon(Icons.chevron_right, size: 16),
          TextButton(
            onPressed: () => context.go('/companies/prospects'),
            child: const Text('Saved Prospects'),
          ),
          Text(' / $current'),
        ],
      );
Future<void> discoveryOpenUrl(BuildContext c, dynamic value) async {
  final uri = Uri.tryParse('$value');
  if (uri == null ||
      !['https', 'http'].contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    toast(c, 'A valid public HTTP(S) URL is required');
    return;
  }
  try {
    await openCrmLink(uri.toString());
  } catch (e) {
    if (c.mounted) toast(c, errorText(e));
  }
}

Future<void> discoveryFilterSurface({
  required BuildContext context,
  required WidgetBuilder builder,
}) async {
  if (MediaQuery.sizeOf(context).width < 760) {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: builder,
    );
  } else {
    await showDialog<void>(context: context, builder: builder);
  }
}

class CompanyDiscoveryPage extends StatefulWidget {
  final bool saved;
  final Map<String, String> initialQuery;
  const CompanyDiscoveryPage({
    super.key,
    this.saved = false,
    this.initialQuery = const {},
  });
  @override
  State<CompanyDiscoveryPage> createState() => _CompanyDiscoveryPageState();
}

class _CompanyDiscoveryPageState extends State<CompanyDiscoveryPage> {
  final keyword = TextEditingController();
  final selection = GridSelectionController();
  final hidden = <String>{};
  Map<String, dynamic> filters = {}, capabilities = {}, labels = {};
  List<Map<String, dynamic>> rows = [];
  List<String?> cursors = [null];
  String provider = 'crunchbase', view = 'table', sort = 'relevance';
  String? error, nextCursor;
  List<dynamic> warnings = [];
  int page = 1, total = 0, generation = 0;
  bool busy = false, loaded = false, ready = false, partial = false;
  Map get cap => (capabilities['providers'] as List? ?? [])
      .cast<Map>()
      .firstWhere((c) => c['provider'] == provider, orElse: () => {});
  String cacheKey(String location) =>
      '${api.user?['id']}:${api.token.hashCode}:$location';
  String get route =>
      widget.saved ? '/companies/prospects' : '/companies/discover';
  @override
  void initState() {
    super.initState();
    restoreQuery();
    selection.addListener(selectionChanged);
    initialize();
  }

  @override
  void didUpdateWidget(covariant CompanyDiscoveryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final current = Uri.parse(currentUrl()).queryParameters;
    final incoming = widget.initialQuery;
    final same =
        incoming.length == current.length &&
        incoming.entries.every((e) => current[e.key] == e.value);
    if (oldWidget.saved != widget.saved ||
        (!same && jsonEncode(oldWidget.initialQuery) != jsonEncode(incoming))) {
      generation++;
      busy = false;
      loaded = false;
      rows = [];
      warnings = [];
      error = null;
      page = 1;
      cursors = [null];
      restoreQuery();
      selection.clear();
      initialize();
    }
  }

  void restoreQuery() {
    provider = widget.initialQuery['provider'] ?? 'crunchbase';
    if (!['demo', 'crunchbase'].contains(provider)) provider = 'crunchbase';
    view = widget.initialQuery['view'] ?? 'table';
    sort =
        widget.initialQuery['sort'] ?? (widget.saved ? '-saved' : 'relevance');
    try {
      filters = Map<String, dynamic>.from(
        jsonDecode(widget.initialQuery['filters'] ?? '{}'),
      );
    } catch (_) {
      filters = {};
    }
    keyword.text = '${filters['keyword'] ?? ''}';
  }

  @override
  void dispose() {
    keyword.dispose();
    selection.removeListener(selectionChanged);
    selection.dispose();
    generation++;
    super.dispose();
  }

  void selectionChanged() {
    if (mounted) setState(() {});
  }

  Future<void> initialize() async {
    if (!api.can('companies.read')) return;
    try {
      final c = await api.request('$discoveryRoot/capabilities');
      if (!mounted) return;
      setState(() {
        capabilities = Map<String, dynamic>.from(c);
        ready = true;
      });
      final cached =
          discoveryWorkspaceCache[cacheKey(
            Uri(
              path: route,
              queryParameters: {
                'provider': provider,
                'sort': sort,
                'view': view,
                'filters': jsonEncode(filters),
                'run': widget.initialQuery['run'] ?? '0',
              },
            ).toString(),
          )];
      if (!widget.saved &&
          cap['configured'] == true &&
          widget.initialQuery['run'] == '1' &&
          cached != null &&
          DateTime.now().difference(cached['at'] as DateTime) <
              const Duration(minutes: 10)) {
        setState(() {
          rows = List<Map<String, dynamic>>.from(cached['rows']);
          page = cached['page'];
          total = cached['total'];
          nextCursor = cached['next'];
          cursors = List<String?>.from(cached['cursors']);
          warnings = List<dynamic>.from(cached['warnings']);
          partial = cached['partial'];
          loaded = true;
        });
      } else if (widget.saved || widget.initialQuery['run'] == '1') {
        await load(reset: true);
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  void writeUrl() {
    if (loaded && !widget.saved) {
      discoveryWorkspaceCache[cacheKey(currentUrl())] = {
        'at': DateTime.now(),
        'rows': rows,
        'page': page,
        'total': total,
        'next': nextCursor,
        'cursors': cursors,
        'warnings': warnings,
        'partial': partial,
      };
      while (discoveryWorkspaceCache.length > 10) {
        discoveryWorkspaceCache.remove(discoveryWorkspaceCache.keys.first);
      }
    }
    final router = GoRouter.maybeOf(context);
    router?.replace(
      Uri(
        path: route,
        queryParameters: {
          'provider': provider,
          'view': view,
          'sort': sort,
          'filters': jsonEncode(filters),
          'run': loaded ? '1' : '0',
        },
      ).toString(),
    );
  }

  Future<void> load({bool reset = false, int? toPage}) async {
    if (busy) return;
    if (reset) {
      page = 1;
      cursors = [null];
    }
    if (toPage != null) page = toPage;
    final ticket = ++generation;
    selection.clear();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      dynamic data;
      if (widget.saved) {
        data = await api.request(
          '$discoveryRoot/prospects',
          query: {
            'q': keyword.text,
            'page': page,
            'size': 20,
            'sort': sort,
            ...{
              for (final k in ['status', 'owner_id', 'tag', 'provider_name'])
                if (filters[k] != null) k: filters[k],
            },
          },
        );
      } else {
        data = await api.request(
          '$discoveryRoot/search',
          method: 'POST',
          data: {
            'provider': provider,
            'filters': filters,
            'sort': sort,
            'size': 20,
            'cursor': cursors[page - 1],
          },
        );
      }
      if (!mounted || ticket != generation) return;
      setState(() {
        rows = [
          for (final r in data['items'])
            {
              ...Map<String, dynamic>.from(r),
              'id': r['id'] ?? r['external_id'],
              'name': r['name'] ?? r['profile']?['name'],
            },
        ];
        total = data['total'] ?? rows.length;
        nextCursor = data['next_cursor'];
        warnings = data['warnings'] ?? [];
        partial = data['partial'] == true;
        if (data['page_limit_reached'] == true) {
          warnings = [...warnings, 'Page limit reached. Refine the search.'];
        }
        loaded = true;
      });
      writeUrl();
    } catch (e) {
      if (mounted && ticket == generation) {
        setState(() {
          error = errorText(e);
          rows = [];
        });
      }
    } finally {
      if (mounted && ticket == generation) setState(() => busy = false);
    }
  }

  Future<Map<String, dynamic>?> saveRow(Map<String, dynamic> row) async {
    if (row['prospect_id'] != null || widget.saved) {
      return widget.saved ? row : {'id': row['prospect_id']};
    }
    try {
      final saved = Map<String, dynamic>.from(
        await api.request(
          '$discoveryRoot/prospects',
          method: 'POST',
          data: {'token': row['token']},
        ),
      );
      if (mounted) setState(() => row['prospect_id'] = saved['id']);
      return saved;
    } catch (e) {
      if (mounted) toast(context, errorText(e));
      return null;
    }
  }

  Map profile(Map row) => Map<String, dynamic>.from(
    row['effective_profile'] ?? row['profile'] ?? {},
  );
  Future<void> preview(Map<String, dynamic> row) async {
    await showDialog<void>(
      context: context,
      builder: (c) => Dialog(
        alignment: Alignment.centerRight,
        insetPadding: const EdgeInsets.all(12),
        child: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Company preview',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close preview',
                      onPressed: () => Navigator.pop(c),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                DiscoveryProfile(
                  profile: profile(row),
                  demo: row['demo'] == true,
                ),
                Text(
                  'Source: ${row['provider'] ?? row['identity']?.toString().split(':').first ?? 'Saved prospect'} · Fetched: ${discoveryValue(row['fetched_at'] ?? row['updated_at'])}',
                ),
                const SizedBox(height: 12),
                Text(
                  'Data gaps: ${(row['data_gaps'] as List? ?? []).map((k) => fieldLabel('$k')).join(', ')}',
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (!widget.saved)
                      FilledButton.icon(
                        onPressed: () async {
                          final saved = await saveRow(row);
                          if (saved != null && c.mounted && mounted) {
                            Navigator.pop(c);
                            toast(context, 'Prospect saved');
                          }
                        },
                        icon: const Icon(Icons.bookmark_add_outlined),
                        label: const Text('Save Prospect'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final saved = await saveRow(row);
                        if (saved != null && c.mounted && mounted) {
                          Navigator.pop(c);
                          context.go(
                            '/companies/prospects/${saved['id']}?returnTo=${Uri.encodeComponent(currentUrl())}',
                          );
                        }
                      },
                      icon: const Icon(Icons.open_in_new),
                      label: const Text('Open Details'),
                    ),
                    if (profile(row)['website'] != null)
                      TextButton.icon(
                        onPressed: () =>
                            discoveryOpenUrl(c, profile(row)['website']),
                        icon: const Icon(Icons.language),
                        label: const Text('Open Website'),
                      ),
                    if (api.can('companies.write'))
                      OutlinedButton.icon(
                        onPressed: () async {
                          final saved = await saveRow(row);
                          if (saved != null && c.mounted && mounted) {
                            Navigator.pop(c);
                            await discoveryConvert(context, saved['id']);
                          }
                        },
                        icon: const Icon(Icons.add_business_outlined),
                        label: const Text('Add to Companies'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String currentUrl() => Uri(
    path: route,
    queryParameters: {
      'provider': provider,
      'sort': sort,
      'view': view,
      'filters': jsonEncode(filters),
      'run': loaded ? '1' : '0',
    },
  ).toString();
  Future<void> editFilters() async {
    final values = Map<String, dynamic>.from(filters);
    final mobile = MediaQuery.sizeOf(context).width < 760;
    await discoveryFilterSurface(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => Dialog(
          insetPadding: mobile
              ? EdgeInsets.zero
              : const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
          child: SizedBox(
            height: mobile ? MediaQuery.sizeOf(c).height * 0.85 : null,
            width: 580,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Discovery filters',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 18,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close filters',
                        onPressed: () => Navigator.pop(c),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                ),
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      children: [
                        if (!widget.saved) Text('${cap['notes'] ?? ''}'),
                        for (final entry
                            in (widget.saved
                                    ? {
                                        'status': 'Status',
                                        'owner_id': 'Assigned owner',
                                        'tag': 'Tag',
                                        'provider_name': 'Source / provider',
                                      }
                                    : discoveryFilterLabels)
                                .entries)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: discoveryFilterField(
                              c,
                              entry.key,
                              entry.value,
                              values,
                              update,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () {
                          update(() => values.clear());
                        },
                        child: const Text('Clear all'),
                      ),
                      FilledButton.icon(
                        onPressed: () {
                          setState(() {
                            filters = values;
                            if (keyword.text.isNotEmpty) {
                              filters['keyword'] = keyword.text;
                            }
                          });
                          selection.clear();
                          Navigator.pop(c);
                          load(reset: true);
                        },
                        icon: const Icon(Icons.check),
                        label: const Text('Apply filters'),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget discoveryFilterField(
    BuildContext c,
    String key,
    String label,
    Map<String, dynamic> values,
    StateSetter update,
  ) {
    final supported =
        widget.saved || (cap['filters'] as List? ?? []).contains(key);
    final reference =
        !widget.saved &&
        (cap['reference_filters'] as List? ?? []).contains(key);
    if (reference) {
      return OutlinedButton.icon(
        onPressed: () => discoveryReference(c, key, (id, name) {
          update(() => values[key] = id);
          setState(() => labels[id] = name);
        }),
        icon: const Icon(Icons.search),
        label: Text(
          '$label: ${labels[values[key]] ?? values[key] ?? 'Select provider value'}',
        ),
      );
    }
    Map<String, String>? options;
    if (key == 'status') options = discoveryStatuses;
    if (key == 'provider_name') {
      options = {
        'manual': 'Manual import',
        'demo': 'Demo',
        'crunchbase': 'Crunchbase',
      };
    }
    if (key == 'company_type') {
      options = {
        'startup': 'Startup',
        'sme': 'SME',
        'enterprise': 'Enterprise',
        'unknown': 'Unknown',
      };
    }
    if (key == 'employee_range') {
      options = {
        for (final e in (cap['employee_ranges'] as Map? ?? {}).entries)
          (provider == 'demo' ? '${e.value}' : '${e.key}'): '${e.value}',
      };
    }
    if (key == 'operating_status') {
      options = {'active': 'Active', 'closed': 'Closed'};
    }
    if (['saved', 'has_website', 'in_companies'].contains(key)) {
      options = {'true': 'Yes', 'false': 'No'};
    }
    if (key == 'owner_id') {
      return TextButton.icon(
        onPressed: () async {
          final staff = await api.request('/v1/operations/catalog');
          if (!c.mounted) return;
          await showEditor(
            c,
            'Assigned owner',
            [
              FieldSpec(
                'owner_id',
                'Staff',
                options: {for (final u in staff['users']) u['id']: u['name']},
              ),
            ],
            {},
            (v) async {
              update(() => values[key] = v['owner_id']);
              return {};
            },
          );
        },
        icon: const Icon(Icons.person_outline),
        label: Text('$label: ${values[key] ?? 'Any'}'),
      );
    }
    if (options != null) {
      return DropdownButtonFormField<String>(
        key: ValueKey('$key:${values[key]}'),
        initialValue: values[key]?.toString(),
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          helperText: supported ? null : 'Unavailable for this provider',
        ),
        items: [
          const DropdownMenuItem(value: '', child: Text('Any')),
          for (final e in options.entries)
            DropdownMenuItem(value: e.key, child: Text(e.value)),
        ],
        onChanged: !supported
            ? null
            : (v) => update(() {
                if (v == null || v == '') {
                  values.remove(key);
                } else {
                  values[key] =
                      ['saved', 'has_website', 'in_companies'].contains(key)
                      ? v == 'true'
                      : v;
                }
              }),
      );
    }
    return TextFormField(
      key: ValueKey('$key:${values[key]}'),
      initialValue: '${values[key] ?? ''}',
      enabled: supported,
      decoration: InputDecoration(
        labelText: label,
        helperText: !supported
            ? 'Unavailable for this provider'
            : key.contains('funding_') &&
                  (key.endsWith('from') || key.endsWith('to'))
            ? 'YYYY-MM-DD'
            : null,
      ),
      keyboardType: key.contains('_min') || key.contains('_max')
          ? TextInputType.number
          : TextInputType.text,
      onChanged: (v) {
        if (v.trim().isEmpty) {
          values.remove(key);
        } else {
          values[key] = key.startsWith('founded_')
              ? int.tryParse(v) ?? v
              : key.endsWith('_min') || key.endsWith('_max')
              ? num.tryParse(v) ?? v
              : v;
        }
      },
    );
  }

  Future<void> savedSearches() async {
    try {
      final data = await api.request('$discoveryRoot/saved-searches');
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Saved searches'),
          content: SizedBox(
            width: 520,
            height: 380,
            child: ListView(
              children: [
                if ((data['items'] as List).isEmpty)
                  const Text('Save your current filters to reuse them here.'),
                for (final r in data['items'])
                  ListTile(
                    title: Text(r['name']),
                    subtitle: Text('${r['query']['provider']}'),
                    onTap: () {
                      final q = r['query'];
                      setState(() {
                        provider = q['provider'];
                        sort = q['sort'];
                        filters = Map<String, dynamic>.from(q['filters']);
                        keyword.text = filters['keyword'] ?? '';
                        loaded = false;
                        rows = [];
                      });
                      Navigator.pop(c);
                      writeUrl();
                    },
                    trailing: PopupMenuButton<String>(
                      tooltip: 'Saved search actions',
                      onSelected: (a) async {
                        try {
                          if (a == 'delete') {
                            await api.request(
                              '$discoveryRoot/saved-searches/${r['id']}',
                              method: 'DELETE',
                            );
                          } else {
                            await showEditor(
                              c,
                              'Update saved search',
                              const [
                                FieldSpec(
                                  'name',
                                  'Search name',
                                  required: true,
                                ),
                              ],
                              {'name': r['name']},
                              (v) => api.request(
                                '$discoveryRoot/saved-searches/${r['id']}',
                                method: 'PATCH',
                                data: {
                                  'name': v['name'],
                                  'query': queryDefinition(),
                                  'expected_version': r['record_version'],
                                },
                              ),
                            );
                          }
                          if (c.mounted) Navigator.pop(c);
                        } catch (e) {
                          if (c.mounted) toast(c, errorText(e));
                        }
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'update',
                          child: Text('Replace with current filters'),
                        ),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text('Delete saved search'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Map<String, dynamic> queryDefinition() => {
    'provider': provider,
    'filters': filters,
    'sort': sort,
    'size': 20,
  };
  Future<void> saveSearch() async {
    await showEditor(
      context,
      'Save search',
      const [FieldSpec('name', 'Search name', required: true)],
      {},
      (v) => api.request(
        '$discoveryRoot/saved-searches',
        method: 'POST',
        data: {'name': v['name'], 'query': queryDefinition()},
      ),
    );
  }

  Future<void> ai() async {
    await showEditor(
      context,
      'Interpret company search',
      const [
        FieldSpec(
          'text',
          'What companies are you looking for?',
          type: 'multiline',
          required: true,
        ),
      ],
      {},
      (v) async {
        final result = await api.request(
          '$discoveryRoot/interpret',
          method: 'POST',
          data: {'text': v['text'], 'provider': provider},
        );
        if (mounted) {
          setState(() {
            filters = Map<String, dynamic>.from(result['filters'])
              ..removeWhere((k, v) => v == null || v == '');
            keyword.text = filters['keyword'] ?? '';
            warnings = [
              for (final criterion in result['unsupported'] ?? [])
                'Unsupported criterion: $criterion',
              'Review the editable filter chips, then choose Search. Nothing has been searched or saved.',
            ];
          });
        }
        return {};
      },
    );
  }

  Future<void> bulk() async {
    try {
      final staff = await api.request('/v1/operations/catalog');
      if (!mounted) return;
      await showEditor(
        context,
        'Update selected prospects',
        [
          if (api.can('admin.write'))
            FieldSpec(
              'owner_id',
              'Assigned owner',
              options: {for (final u in staff['users']) u['id']: u['name']},
            ),
          const FieldSpec('tags', 'Replace tags (comma separated)'),
        ],
        {},
        (v) async {
          await api.request(
            '$discoveryRoot/prospects/bulk',
            method: 'POST',
            data: {
              'items': [
                for (final r in rows.where(
                  (r) => selection.ids.contains(r['id']),
                ))
                  {'id': r['id'], 'record_version': r['record_version']},
              ],
              if (v['owner_id'] != null && v['owner_id'] != '')
                'owner_id': v['owner_id'],
              if (v['tags'] != null)
                'tags': '${v['tags']}'
                    .split(',')
                    .map((v) => v.trim())
                    .where((v) => v.isNotEmpty)
                    .toList(),
            },
          );
          return {};
        },
      );
      if (mounted) await load();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  List<GridColumnDefinition<Map<String, dynamic>>> get columns => [
    for (final e in {
      'name': 'Company',
      'industry': 'Industry',
      'location': 'Location',
      'employee_range': 'Employees',
      'founded_year': 'Founded',
      'funding_stage': 'Funding stage',
      'source': 'Source',
      'fetched': 'Last fetched',
      'status': 'Prospect / directory',
      'owner_id': 'Assigned owner',
      'tags': 'Tags',
      'saved_at': 'Saved date',
    }.entries)
      if (!hidden.contains(e.key) &&
          (widget.saved || !['owner_id', 'tags', 'saved_at'].contains(e.key)))
        GridColumnDefinition(
          field: e.key,
          title: e.value,
          sortable:
              e.key == 'name' && (widget.saved || provider == 'demo') ||
              e.key == 'saved_at' && widget.saved,
          width: e.key == 'name' ? 260 : 160,
          cellBuilder: e.key == 'name'
              ? (_, r) => InkWell(
                  onTap: () => preview(r),
                  child: Row(
                    children: [
                      discoveryLogo(profile(r)),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${profile(r)['name']}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                )
              : null,
          value: (r) {
            final p = profile(r);
            return switch (e.key) {
              'name' => p['name'],
              'location' => discoveryLocation(p),
              'source' =>
                r['provider'] ?? r['identity']?.toString().split(':').first,
              'fetched' => r['fetched_at'] ?? r['updated_at'],
              'saved_at' => r['created_at'],
              'status' =>
                widget.saved
                    ? discoveryStatuses[r['status']]
                    : r['in_companies'] == true
                    ? 'In Companies'
                    : r['prospect_id'] != null
                    ? 'Saved prospect'
                    : 'Not saved',
              'tags' => (r['tags'] as List? ?? []).join(', '),
              'owner_id' => r['owner_name'] ?? r['owner_id'],
              _ => discoveryValue(p[e.key]),
            };
          },
        ),
  ];
  @override
  Widget build(BuildContext context) {
    if (!api.can('companies.read')) {
      return const Center(
        child: Text(
          'Company discovery is available to authorized placement staff only.',
        ),
      );
    }
    final narrow = MediaQuery.sizeOf(context).width < 760;
    return PageContent(
      children: [
        discoveryBreadcrumb(
          context,
          widget.saved ? 'Saved prospects' : 'Discover companies',
        ),
        Heading(
          widget.saved ? 'Saved Prospects' : 'Company Discovery',
          widget.saved
              ? 'Research and deliberately convert company prospects.'
              : 'Source-backed company research. Save prospects before adding selected companies.',
          action: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => context.go(
                  widget.saved ? '/companies/discover' : '/companies/prospects',
                ),
                icon: Icon(
                  widget.saved
                      ? Icons.travel_explore
                      : Icons.bookmarks_outlined,
                ),
                label: Text(
                  widget.saved ? 'Discover Companies' : 'Saved Prospects',
                ),
              ),
              if (!widget.saved)
                OutlinedButton.icon(
                  onPressed: ready && !busy ? savedSearches : null,
                  icon: const Icon(Icons.manage_search),
                  label: const Text('Saved Searches'),
                ),
              OutlinedButton.icon(
                onPressed: () async {
                  await showDialog<bool>(
                    context: context,
                    builder: (_) => const DiscoveryImportDialog(),
                  );
                  if (widget.saved && mounted) await load(reset: true);
                },
                icon: const Icon(Icons.upload_file),
                label: const Text('Import Prospects'),
              ),
              if (api.can('admin.write'))
                TextButton.icon(
                  onPressed: () =>
                      context.go('/settings/integrations/company-discovery'),
                  icon: const Icon(Icons.settings_outlined),
                  label: const Text('Integrations'),
                ),
            ],
          ),
        ),
        if (!ready) const LinearProgressIndicator(),
        if (!widget.saved && ready && cap['configured'] != true)
          Panel(
            'Provider not configured',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Saved prospects and manual imports remain available. A failed live search never falls back to demo data.',
                ),
                if ((capabilities['providers'] as List? ?? []).any(
                  (c) => c['provider'] == 'demo' && c['configured'] == true,
                ))
                  TextButton.icon(
                    onPressed: () => setState(() {
                      provider = 'demo';
                      filters = {};
                      keyword.clear();
                      sort = 'relevance';
                    }),
                    icon: const Icon(Icons.science_outlined),
                    label: const Text('Use labeled local demo'),
                  ),
              ],
            ),
          ),
        if (provider == 'demo' && !widget.saved)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'LOCAL DEMO · Fictional companies and example.test websites. Not live API results.',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: Colors.deepOrange,
              ),
            ),
          ),
        Panel(
          'Search & filters',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: narrow ? double.infinity : 330,
                    child: TextField(
                      controller: keyword,
                      decoration: InputDecoration(
                        labelText: widget.saved
                            ? 'Search saved prospects'
                            : 'Company name / keyword',
                        prefixIcon: const Icon(Icons.search),
                      ),
                      onSubmitted: (_) {
                        filters['keyword'] = keyword.text;
                        load(reset: true);
                      },
                    ),
                  ),
                  if (!widget.saved)
                    SizedBox(
                      width: 180,
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: provider,
                        key: ValueKey(provider),
                        decoration: const InputDecoration(
                          labelText: 'Source / provider',
                        ),
                        items: [
                          for (final c in capabilities['providers'] ?? [])
                            DropdownMenuItem(
                              value: '${c['provider']}',
                              child: Text(
                                c['provider'] == 'demo'
                                    ? 'Local demo'
                                    : 'Crunchbase',
                              ),
                            ),
                        ],
                        onChanged: busy
                            ? null
                            : (v) => setState(() {
                                provider = v!;
                                filters = {};
                                keyword.clear();
                                sort = 'relevance';
                                rows = [];
                                loaded = false;
                              }),
                      ),
                    ),
                  FilledButton.icon(
                    onPressed: busy || !ready
                        ? null
                        : () {
                            filters['keyword'] = keyword.text;
                            if (keyword.text.isEmpty) filters.remove('keyword');
                            load(reset: true);
                          },
                    icon: const Icon(Icons.search),
                    label: const Text('Search'),
                  ),
                  OutlinedButton.icon(
                    onPressed: ready && !busy ? editFilters : null,
                    icon: const Icon(Icons.tune),
                    label: const Text('Filters'),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      filters = {};
                      keyword.clear();
                      warnings = [];
                      rows = [];
                      loaded = false;
                      nextCursor = null;
                      error = null;
                      selection.clear();
                      writeUrl();
                    }),
                    child: const Text('Clear all'),
                  ),
                  if (!widget.saved)
                    Tooltip(
                      message: capabilities['ai_configured'] == true
                          ? 'Interpret into editable filters; review before searching.'
                          : 'AI is not configured. Standard filters remain available.',
                      child: OutlinedButton.icon(
                        onPressed: capabilities['ai_configured'] == true
                            ? ai
                            : null,
                        icon: const Icon(Icons.auto_awesome_outlined),
                        label: const Text('AI query assistant'),
                      ),
                    ),
                  TextButton.icon(
                    onPressed: () => context.go('/companies/watchlists'),
                    icon: const Icon(Icons.visibility_outlined),
                    label: const Text('Watchlists & Alerts'),
                  ),
                  if (!widget.saved)
                    TextButton.icon(
                      onPressed: saveSearch,
                      icon: const Icon(Icons.bookmark_add_outlined),
                      label: const Text('Save search'),
                    ),
                  if (loaded)
                    IconButton(
                      tooltip: widget.saved
                          ? 'Refresh saved prospects'
                          : 'Refresh Results (uses provider request budget)',
                      onPressed: busy ? null : () => load(reset: true),
                      icon: const Icon(Icons.refresh),
                    ),
                ],
              ),
              if (!widget.saved && capabilities['ai_configured'] != true)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'AI is not configured. Use keyword search and supported filters.',
                  ),
                ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final e in filters.entries.where(
                    (e) => e.value != null && e.value != '',
                  ))
                    InputChip(
                      label: Text(
                        '${discoveryFilterLabels[e.key] ?? fieldLabel(e.key)}: ${labels[e.value] ?? e.value}',
                      ),
                      onPressed: editFilters,
                      onDeleted: () => setState(() {
                        filters.remove(e.key);
                        if (e.key == 'keyword') keyword.clear();
                        rows = [];
                        loaded = false;
                        selection.clear();
                        writeUrl();
                      }),
                    ),
                ],
              ),
            ],
          ),
        ),
        for (final w in warnings)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text('$w', style: const TextStyle(color: muted)),
          ),
        if (partial)
          const Text(
            'Partial result page · local saved/directory filters or missing provider records may reduce this page.',
          ),
        if (error != null)
          Panel(
            'Search could not complete',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(error!),
                TextButton.icon(
                  onPressed: busy ? null : () => load(),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Retry search'),
                ),
              ],
            ),
          ),
        if (busy)
          const Padding(
            padding: EdgeInsets.all(12),
            child: LinearProgressIndicator(),
          ),
        if (!busy && rows.isEmpty && error == null)
          Panel(
            loaded ? 'No matching companies' : 'Start your company research',
            child: Text(
              loaded
                  ? 'Try fewer filters, check the selected provider, or continue to the next provider page when available.'
                  : 'Select a configured provider or labeled local demo, enter criteria, then Search. Saved prospects and manual import work without a live provider.',
            ),
          ),
        if (rows.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${rows.length} records on this page${widget.saved ? ' · $total total' : ''}',
              ),
              ChoiceChip(
                label: const Text('Table'),
                selected: view == 'table',
                onSelected: (_) => setState(() {
                  view = 'table';
                  writeUrl();
                }),
              ),
              ChoiceChip(
                label: const Text('Cards'),
                selected: view == 'cards',
                onSelected: (_) => setState(() {
                  view = 'cards';
                  writeUrl();
                }),
              ),
              SizedBox(
                width: 190,
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  key: ValueKey('sort:$sort'),
                  initialValue: sort,
                  decoration: const InputDecoration(labelText: 'Sort'),
                  items: [
                    for (final s
                        in widget.saved
                            ? ['-saved', 'saved', 'name', '-name']
                            : List<String>.from(cap['sorts'] ?? ['relevance']))
                      DropdownMenuItem(
                        value: s,
                        child: Text(
                          {
                                'relevance': provider == 'demo'
                                    ? 'Fixture order'
                                    : 'Provider order',
                                '-saved': 'Newest saved',
                                'saved': 'Oldest saved',
                                'name': 'Name A–Z',
                                '-name': 'Name Z–A',
                                'rank': 'Organization rank',
                              }[s] ??
                              s,
                        ),
                      ),
                  ],
                  onChanged: busy
                      ? null
                      : (v) {
                          setState(() => sort = v!);
                          load(reset: true);
                        },
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Column visibility',
                onSelected: (field) => setState(
                  () => hidden.contains(field)
                      ? hidden.remove(field)
                      : hidden.add(field),
                ),
                itemBuilder: (_) => [
                  for (final field in [
                    'industry',
                    'location',
                    'employee_range',
                    'founded_year',
                    'funding_stage',
                    'source',
                    'fetched',
                    'status',
                  ])
                    CheckedPopupMenuItem(
                      value: field,
                      checked: !hidden.contains(field),
                      child: Text(fieldLabel(field)),
                    ),
                ],
                child: const Padding(
                  padding: EdgeInsets.all(10),
                  child: Text('Columns'),
                ),
              ),
              if (selection.count > 0)
                Text('${selection.count} selected · this page only'),
              if (selection.count > 0 && widget.saved)
                OutlinedButton.icon(
                  onPressed: bulk,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Update selected'),
                ),
              if (selection.count > 0 && !widget.saved)
                OutlinedButton.icon(
                  onPressed: () async {
                    for (final row in rows.where(
                      (r) => selection.ids.contains(r['id']),
                    )) {
                      if (await saveRow(row) == null || !context.mounted) {
                        return;
                      }
                    }
                    if (context.mounted) {
                      toast(context, 'Selected prospects saved');
                    }
                  },
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: const Text('Save selected'),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (view == 'table' && !narrow)
            PlacementDataGrid<Map<String, dynamic>>(
              adapter: HttpGridDataSourceAdapter('company-discovery'),
              embedded: true,
              showColumnGroups: false,
              columns: columns,
              selectionController: selection,
              permissions: const GridPermissionPolicy(),
              controlledPage: GridPage(
                rows: rows,
                columns: columns,
                total: rows.length,
                population: rows.length,
                title: 'Company discovery',
              ),
              onPreview: preview,
              onControlledSort: (field, direction) {
                if (field == 'name' && (widget.saved || provider == 'demo')) {
                  sort = direction == 'desc' ? '-name' : 'name';
                  load(reset: true);
                } else if (field == 'saved_at' && widget.saved) {
                  sort = direction == 'desc' ? '-saved' : 'saved';
                  load(reset: true);
                } else {
                  toast(context, 'Use the supported Sort control above.');
                }
              },
              onControlledReload: () => load(),
            )
          else ...[
            for (final row in rows)
              ProfileListCard(
                title: '${profile(row)['name']}',
                location: discoveryLocation(profile(row)),
                subtitle:
                    '${discoveryValue(profile(row)['industry'])} · ${discoveryValue(profile(row)['employee_range'])} employees',
                avatar: discoveryLogo(profile(row)),
                selected: selection.ids.contains(row['id']),
                selection: Checkbox(
                  semanticLabel: 'Select ${profile(row)['name']}',
                  value: selection.ids.contains(row['id']),
                  onChanged: (v) => selection.toggle(
                    row['id'],
                    v == true,
                    rows.indexOf(row),
                    rows.map((r) => '${r['id']}').toList(),
                  ),
                ),
                onTap: () => preview(row),
                tags: [
                  ProfileTag('Preview company', onTap: () => preview(row)),
                  if (profile(row)['website'] != null)
                    ProfileTag(
                      'Website',
                      onTap: () =>
                          discoveryOpenUrl(context, profile(row)['website']),
                    ),
                  if (profile(row)['linkedin_url'] != null)
                    ProfileTag(
                      'LinkedIn',
                      onTap: () => discoveryOpenUrl(
                        context,
                        profile(row)['linkedin_url'],
                      ),
                    ),
                  ProfileTag(
                    widget.saved
                        ? '${discoveryStatuses[row['status']]}'
                        : row['prospect_id'] != null
                        ? 'Saved prospect'
                        : '${row['provider']} · Not saved',
                  ),
                ],
              ),
          ],
        ],
        if (loaded)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: busy || page == 1
                      ? null
                      : () => load(toPage: page - 1),
                  icon: const Icon(Icons.chevron_left),
                  label: const Text('Previous'),
                ),
                Text('Page $page'),
                OutlinedButton.icon(
                  onPressed:
                      busy ||
                          (widget.saved
                              ? page * 20 >= total
                              : nextCursor == null)
                      ? null
                      : () {
                          if (!widget.saved) {
                            if (cursors.length == page) {
                              cursors.add(nextCursor);
                            } else {
                              cursors[page] = nextCursor;
                            }
                          }
                          load(toPage: page + 1);
                        },
                  icon: const Icon(Icons.chevron_right),
                  label: const Text('Next'),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class DiscoveryProfile extends StatelessWidget {
  final Map profile;
  final bool demo;
  const DiscoveryProfile({super.key, required this.profile, this.demo = false});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          discoveryLogo(profile),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              discoveryValue(profile['name']),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 20),
            ),
          ),
        ],
      ),
      if (demo)
        const Text(
          'LOCAL DEMO · fictional company',
          style: TextStyle(
            color: Colors.deepOrange,
            fontWeight: FontWeight.w700,
          ),
        ),
      const SizedBox(height: 12),
      Text(discoveryValue(profile['description'])),
      for (final key in [
        'industry',
        'country',
        'region',
        'city',
        'company_type',
        'employee_range',
        'founded_year',
        'funding_stage',
        'funding_date',
        'funding_amount',
        'funding_currency',
        'operating_status',
      ])
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Text('${fieldLabel(key)}: ${discoveryValue(profile[key])}'),
        ),
      for (final key in ['website', 'linkedin_url', 'source_url'])
        if (profile[key] != null)
          TextButton.icon(
            onPressed: () => discoveryOpenUrl(context, profile[key]),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: Text('${fieldLabel(key)}: ${profile[key]}'),
          ),
      const Text(
        'Funding is not evidence of hiring. No hiring claim is inferred.',
        style: TextStyle(color: muted),
      ),
    ],
  );
}

Future<void> discoveryReference(
  BuildContext context,
  String kind,
  void Function(String, String) selected,
) async {
  final text = TextEditingController();
  List<dynamic> items = [];
  String? error;
  bool busy = false;
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, update) => AlertDialog(
        title: Text('Select ${discoveryFilterLabels[kind]}'),
        content: SizedBox(
          width: 450,
          height: 400,
          child: Column(
            children: [
              TextField(
                controller: text,
                decoration: const InputDecoration(
                  labelText: 'Search provider values',
                ),
              ),
              TextButton.icon(
                onPressed: busy
                    ? null
                    : () async {
                        update(() => busy = true);
                        try {
                          final response = await api.request(
                            '$discoveryRoot/references/$kind',
                            query: {'q': text.text},
                          );
                          if (c.mounted) {
                            update(() => items = response['items']);
                          }
                        } catch (e) {
                          if (c.mounted) update(() => error = errorText(e));
                        } finally {
                          if (c.mounted) update(() => busy = false);
                        }
                      },
                icon: const Icon(Icons.search),
                label: const Text('Search provider (uses request budget)'),
              ),
              if (error != null) Text(error!),
              if (busy) const LinearProgressIndicator(),
              Expanded(
                child: ListView(
                  children: [
                    for (final item in items)
                      ListTile(
                        title: Text('${item['name']}'),
                        subtitle: Text('${item['description'] ?? item['id']}'),
                        onTap: () {
                          selected(item['id'], item['name']);
                          Navigator.pop(c);
                        },
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
        ],
      ),
    ),
  );
  text.dispose();
}

Future<void> discoveryConvert(BuildContext context, String id) async {
  try {
    final data = await api.request('$discoveryRoot/prospects/$id');
    if (!context.mounted) return;
    if (data['company_id'] != null) {
      context.go('/companies/${data['company_id']}');
      return;
    }
    final profile = Map<String, dynamic>.from(data['effective_profile']);
    final matches = List<Map<String, dynamic>>.from(
      data['possible_matches'] ?? [],
    );
    final initial = {
      'name': profile['name'],
      'website': profile['website'] ?? '',
      'industry': profile['industry'] ?? '',
      'headquarters': discoveryLocation(profile),
      'description': profile['description'] ?? '',
      'company_size': profile['employee_range'] ?? '',
      'company_id': '',
      'confirm_possible_duplicates': 'false',
    };
    final fields = [
      const FieldSpec('name', 'Company name', required: true),
      const FieldSpec('website', 'Website'),
      const FieldSpec('industry', 'Industry'),
      const FieldSpec('headquarters', 'Location'),
      const FieldSpec('company_size', 'Employee range'),
      const FieldSpec('description', 'Description', type: 'multiline'),
      FieldSpec(
        'company_id',
        matches.isEmpty
            ? 'Link an existing company (optional)'
            : 'Possible duplicates · link existing company',
        options: {
          '': 'Create a new company',
          for (final m in matches)
            m['id']:
                '${m['name']} · ${m['location'] ?? 'Location unknown'} · ${m['match']}',
        },
      ),
      const FieldSpec(
        'confirm_possible_duplicates',
        'I reviewed possible duplicates',
        options: {'false': 'No', 'true': 'Yes'},
      ),
    ];
    String? companyId;
    await showEditor(
      context,
      'Review: Add to Companies${data['demo'] == true ? ' · DEMO' : ''}',
      fields,
      initial,
      (v) async {
        final response = await api.request(
          '$discoveryRoot/prospects/$id/convert',
          method: 'POST',
          data: {
            'expected_version': data['record_version'],
            'company_id': v['company_id'] == '' ? null : v['company_id'],
            'confirm_possible_duplicates':
                v['confirm_possible_duplicates'] == 'true',
            'fields': {
              for (final k in [
                'name',
                'website',
                'industry',
                'headquarters',
                'description',
                'company_size',
              ])
                if (v[k] != null) k: v[k],
            },
          },
        );
        companyId = response['company_id'];
        return response;
      },
    );
    if (companyId != null && context.mounted) {
      context.go('/companies/$companyId');
    }
  } catch (e) {
    if (context.mounted) toast(context, errorText(e));
  }
}

class ProspectDetailsPage extends StatefulWidget {
  final String id;
  final String? returnTo;
  const ProspectDetailsPage({super.key, required this.id, this.returnTo});
  @override
  State<ProspectDetailsPage> createState() => _ProspectDetailsPageState();
}

class _ProspectDetailsPageState extends State<ProspectDetailsPage> {
  Map<String, dynamic>? data;
  String? error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (!api.can('companies.read')) return;
    try {
      final r = await api.request('$discoveryRoot/prospects/${widget.id}');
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
      'Prospect research',
      [
        FieldSpec(
          'status',
          'Research status',
          options: data!['company_id'] != null
              ? {'archived': 'Archived'}
              : {
                  'new': 'New',
                  'researching': 'Researching',
                  'shortlisted': 'Shortlisted',
                  'archived': 'Archived',
                },
        ),
        if (api.can('admin.write'))
          FieldSpec(
            'owner_id',
            'Assigned owner',
            options: {for (final u in catalog['users']) u['id']: u['name']},
          ),
        const FieldSpec('tags', 'Tags (comma separated)'),
        const FieldSpec(
          'notes',
          'Officer notes (separate from source facts)',
          type: 'multiline',
        ),
      ],
      {
        'status': data!['status'] == 'converted' ? null : data!['status'],
        'owner_id': data!['owner_id'],
        'tags': (data!['tags'] as List).join(', '),
        'notes': data!['notes'],
      },
      (v) => api.request(
        '$discoveryRoot/prospects/${widget.id}',
        method: 'PATCH',
        data: {
          'expected_version': data!['record_version'],
          if (v['status'] != null && v['status'] != '') 'status': v['status'],
          if (api.can('admin.write') &&
              v['owner_id'] != null &&
              v['owner_id'] != '')
            'owner_id': v['owner_id'],
          'notes': v['notes'] ?? '',
          'tags': '${v['tags'] ?? ''}'
              .split(',')
              .map((t) => t.trim())
              .where((t) => t.isNotEmpty)
              .toList(),
        },
      ),
    );
    await load();
  }

  Future<void> overrides() async {
    await showEditor(
      context,
      'Officer-edited company values',
      const [
        FieldSpec('name', 'Company name', required: true),
        FieldSpec('website', 'Website'),
        FieldSpec('industry', 'Industry'),
        FieldSpec('city', 'City'),
        FieldSpec('description', 'Description', type: 'multiline'),
      ],
      Map<String, dynamic>.from(data!['effective_profile']),
      (v) => api.request(
        '$discoveryRoot/prospects/${widget.id}',
        method: 'PATCH',
        data: {
          'expected_version': data!['record_version'],
          'overrides': {
            ...Map<String, dynamic>.from(data!['overrides']),
            for (final k in [
              'name',
              'website',
              'industry',
              'city',
              'description',
            ])
              k: v[k] == '' ? null : v[k],
          },
        },
      ),
    );
    await load();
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
    final r = data!;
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
                discoveryBreadcrumb(context, 'Prospect details'),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Text(
                      '${r['name']}',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => context.go(
                        widget.returnTo != null &&
                                widget.returnTo!.startsWith('/companies/')
                            ? widget.returnTo!
                            : '/companies/prospects',
                      ),
                      icon: const Icon(Icons.arrow_back),
                      label: const Text('Back to results'),
                    ),
                    TextButton.icon(
                      onPressed: () => context.go(
                        recruiterSearchLink(
                          Map.from(r['effective_profile']),
                          prospectId: widget.id,
                          returnTo: '/companies/prospects/${widget.id}',
                        ),
                      ),
                      icon: const Icon(Icons.person_search_outlined),
                      label: const Text('Find HR Contacts'),
                    ),
                    TextButton.icon(
                      onPressed: () =>
                          watchPlacementRecord(context, 'prospect', widget.id),
                      icon: const Icon(Icons.visibility_outlined),
                      label: const Text('Watch Company'),
                    ),
                    if (r['company_id'] != null && api.can('companies.write'))
                      TextButton.icon(
                        onPressed: () => prepareOutreach(
                          context,
                          companyId: r['company_id'],
                        ),
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Prepare Outreach'),
                      ),
                    if (canUseIntelligence)
                      TextButton.icon(
                        onPressed: () =>
                            context.go(intelligenceLink(prospectId: widget.id)),
                        icon: const Icon(Icons.people_outline),
                        label: const Text('Match Students'),
                      ),
                    if (api.can('companies.write'))
                      FilledButton.icon(
                        onPressed: busy
                            ? null
                            : () => discoveryConvert(context, widget.id),
                        icon: const Icon(Icons.add_business_outlined),
                        label: Text(
                          r['company_id'] == null
                              ? 'Add to Companies'
                              : 'Open linked Company',
                        ),
                      ),
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => act(edit),
                      icon: const Icon(Icons.edit_note),
                      label: const Text('Update research'),
                    ),
                    if (r['status'] == 'archived')
                      TextButton.icon(
                        onPressed: busy
                            ? null
                            : () => act(() async {
                                await api.request(
                                  '$discoveryRoot/prospects/${widget.id}/restore',
                                  method: 'POST',
                                  data: {
                                    'expected_version': r['record_version'],
                                  },
                                );
                              }),
                        icon: const Icon(Icons.restore),
                        label: const Text('Restore'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Overview'),
              Tab(text: 'Sources & Data'),
              Tab(text: 'Notes & Activity'),
            ],
          ),
          if (busy) const LinearProgressIndicator(),
          Expanded(
            child: TabBarView(
              children: [
                PageContent(
                  children: [
                    DiscoveryProfile(
                      profile: r['effective_profile'],
                      demo: r['demo'] == true,
                    ),
                    const Divider(),
                    Text('Status: ${discoveryStatuses[r['status']]}'),
                    Text('Owner: ${r['owner_name'] ?? r['owner_id']}'),
                    Text('Tags: ${(r['tags'] as List).join(', ')}'),
                    Text('Saved: ${r['created_at']}'),
                    TextButton.icon(
                      onPressed: busy ? null : () => act(overrides),
                      icon: const Icon(Icons.edit_outlined),
                      label: const Text('Edit officer values'),
                    ),
                  ],
                ),
                PageContent(
                  children: [
                    const Text(
                      'Source facts and officer edits are stored separately. Refresh preserves officer values and shows differences below.',
                    ),
                    if ((r['sources'] as List).any(
                      (s) => s['provider'] != 'manual',
                    ))
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () => act(() async {
                                await api.request(
                                  '$discoveryRoot/prospects/${widget.id}/refresh',
                                  method: 'POST',
                                  data: {
                                    'expected_version': r['record_version'],
                                  },
                                );
                              }),
                        icon: const Icon(Icons.refresh),
                        label: const Text(
                          'Refresh source data (uses request budget)',
                        ),
                      ),
                    for (final source in r['sources'])
                      Panel(
                        '${source['provider']}',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SelectableText(
                              'Provider ID: ${source['external_id']}',
                            ),
                            Text('Fetched: ${source['fetched_at']}'),
                            if (source['source_url'] != null)
                              TextButton(
                                onPressed: () => discoveryOpenUrl(
                                  context,
                                  source['source_url'],
                                ),
                                child: Text('${source['source_url']}'),
                              ),
                            for (final e in (source['facts'] as Map).entries)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                ),
                                child: Text(
                                  '${fieldLabel(e.key)}: ${discoveryValue(e.value)} · source: ${source['provider']}',
                                ),
                              ),
                          ],
                        ),
                      ),
                    for (final e in (r['conflicts'] as Map).entries)
                      Panel(
                        'Difference: ${fieldLabel(e.key)}',
                        child: Text(
                          'Source: ${discoveryValue(e.value['source'])}\nOfficer value: ${discoveryValue(e.value['officer'])}',
                        ),
                      ),
                  ],
                ),
                PageContent(
                  children: [
                    Panel(
                      'Officer notes',
                      child: SelectableText(discoveryValue(r['notes'])),
                    ),
                    for (final event in r['activity'])
                      ListTile(
                        leading: const Icon(Icons.history),
                        title: Text(fieldLabel(event['kind'])),
                        subtitle: Text(
                          '${localTime(event['created_at'])} · ${event['actor_name'] ?? 'Placement staff'}\n${discoveryActivitySummary(Map<String, dynamic>.from(event))}',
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

class DiscoveryIntegrationsPage extends StatelessWidget {
  const DiscoveryIntegrationsPage({super.key});
  @override
  Widget build(BuildContext context) {
    if (!api.can('admin.write')) {
      return const Center(child: Text('Administrator permission required.'));
    }
    return Remote(
      path: '$discoveryRoot/integration',
      builder: (data, reload) => PageContent(
        children: [
          discoveryBreadcrumb(context, 'Discovery integrations'),
          const Heading(
            'Discovery Integrations',
            'Backend credentials, licensed capabilities and request budgets.',
          ),
          for (final provider in data['providers'])
            Panel(
              '${provider['label']}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Status: ${provider['configured'] == true ? 'Configured' : 'Provider not configured'}',
                  ),
                  Text(
                    'Saving allowed: ${provider['retention_allowed'] == true ? 'Yes' : 'No — retention permission required'}',
                  ),
                  Text('${provider['notes']}'),
                  Text(
                    'Supported filters: ${(provider['filters'] as List).map((f) => fieldLabel('$f')).join(', ')}',
                  ),
                ],
              ),
            ),
          Panel(
            'Setup instructions',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final line in data['setup'])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: SelectableText('$line'),
                  ),
                Text('${data['cache']}'),
                Text(
                  'AI: ${data['ai_configured'] == true ? 'Configured' : 'Not configured; standard filters remain available'}',
                ),
                Text(
                  'Request budgets: ${data['limits']} · Maximum pages: ${data['max_pages']}',
                ),
                TextButton.icon(
                  onPressed: () =>
                      discoveryOpenUrl(context, data['documentation']),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Official Crunchbase setup documentation'),
                ),
              ],
            ),
          ),
          Remote(
            path: '$discoveryRoot/usage',
            builder: (usage, _) => Panel(
              'Usage · last 30 days',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if ((usage['items'] as List).isEmpty)
                    const Text('No provider requests recorded.'),
                  for (final u in usage['items'])
                    ListTile(
                      title: Text('${u['provider']} · ${u['operation']}'),
                      subtitle: Text(
                        '${u['attempts']} attempted requests · ${u['status']}',
                      ),
                    ),
                ],
              ),
            ),
          ),
          TextButton.icon(
            onPressed: reload,
            icon: const Icon(Icons.refresh),
            label: const Text('Refresh integration status'),
          ),
        ],
      ),
    );
  }
}

class DiscoveryImportDialog extends StatefulWidget {
  const DiscoveryImportDialog({super.key});
  @override
  State<DiscoveryImportDialog> createState() => _DiscoveryImportDialogState();
}

class _DiscoveryImportDialogState extends State<DiscoveryImportDialog> {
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
    title: const Text('Import company prospects'),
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
                              '$discoveryRoot/import/template',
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
                        '$discoveryRoot/import/columns',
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
                        '$discoveryRoot/import/preview',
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
                  '$discoveryRoot/import/${preview!['id']}/commit',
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
