part of '../../main.dart';

const outreachRoot = '/v1/outreach';
final outreachNavigationState = <String, Map<String, dynamic>>{};
bool get canUseOutreach => api.can('companies.read');
String outreachId() =>
    'ui-${DateTime.now().microsecondsSinceEpoch}-${math.Random.secure().nextInt(1 << 30)}';
Map<String, String> outreachOptions(List rows, {String label = 'name'}) => {
  for (final r in rows) '${r['id']}': '${r[label] ?? r['title'] ?? r['id']}',
};

Future<void> prepareOutreach(
  BuildContext context, {
  String? companyId,
  String? contactId,
  String? requirementId,
  String? shortlistId,
  bool meeting = false,
}) async {
  if (!api.can('companies.write')) return;
  try {
    final catalog = await api.request('$outreachRoot/catalog');
    if (!context.mounted) return;
    String? chosen = companyId;
    if (chosen == null) {
      await showEditor(
        context,
        'Choose the company',
        [
          FieldSpec(
            'company_id',
            'Company',
            required: true,
            options: outreachOptions(catalog['companies']),
          ),
        ],
        {},
        (v) async {
          chosen = v['company_id'];
          return {};
        },
      );
      if (chosen == null || !context.mounted) return;
    }
    final relatedContacts = (catalog['contacts'] as List)
        .where((c) => c['company_id'] == chosen)
        .toList();
    final relatedRequirements = (catalog['requirements'] as List)
        .where((r) => r['company_id'] == chosen)
        .toList();
    String? result;
    await showEditor(
      context,
      'Prepare placement outreach',
      [
        const FieldSpec('title', 'Opportunity title', required: true),
        FieldSpec(
          'contact_id',
          'Primary business contact',
          options: outreachOptions(relatedContacts),
        ),
        FieldSpec(
          'requirement_id',
          'Hiring requirement',
          options: outreachOptions(relatedRequirements),
        ),
        FieldSpec(
          'shortlist_id',
          'Saved candidate shortlist',
          options: outreachOptions(catalog['shortlists']),
        ),
        FieldSpec(
          'owner_id',
          'Owner',
          options: outreachOptions(catalog['users']),
        ),
        const FieldSpec('next_action', 'Next action'),
        const FieldSpec('due_at', 'Due time with UTC offset (optional)'),
        const FieldSpec('notes', 'Internal notes', type: 'multiline'),
        const FieldSpec(
          'acknowledge_duplicate',
          'Separate opportunity if one is already active',
          options: {
            'false': 'Review duplicate warning first',
            'true': 'I reviewed existing opportunities; this is separate',
          },
        ),
      ],
      {
        'title': shortlistId == null
            ? 'Placement discussion'
            : 'Candidate submission review',
        'contact_id': contactId,
        'requirement_id': requirementId,
        'shortlist_id': shortlistId,
        'owner_id': api.user?['id'],
        'acknowledge_duplicate': 'false',
      },
      (v) async {
        final response = await api.request(
          '$outreachRoot/opportunities',
          method: 'POST',
          data: {
            'company_id': chosen,
            'title': v['title'],
            'contact_ids': v['contact_id'] == null || v['contact_id'] == ''
                ? []
                : [v['contact_id']],
            'owner_id': v['owner_id'],
            'requirement_id': v['requirement_id'] == ''
                ? null
                : v['requirement_id'],
            'shortlist_id': v['shortlist_id'] == '' ? null : v['shortlist_id'],
            'next_action': v['next_action'] ?? '',
            if (v['due_at'] != null && v['due_at'] != '') 'due_at': v['due_at'],
            'notes': v['notes'] ?? '',
            'acknowledge_duplicate': v['acknowledge_duplicate'] == 'true',
          },
        );
        result = response['id'];
        return response;
      },
    );
    if (context.mounted && result != null) {
      context.go(
        '/placement/outreach/$result${meeting
            ? '?tab=meetings'
            : shortlistId != null
            ? '?tab=candidates'
            : ''}',
      );
    }
  } catch (e) {
    if (context.mounted) toast(context, errorText(e));
  }
}

Future<void> watchPlacementRecord(
  BuildContext context,
  String kind,
  String id,
) async {
  try {
    await api.request(
      '$outreachRoot/watchlists',
      method: 'POST',
      data: {
        'kind': kind,
        'target_id': id,
        'frequency_hours': 24,
        'in_app': true,
      },
    );
    if (context.mounted) {
      toast(
        context,
        'Watch saved. Checks use recorded sources and configured provider limits.',
      );
    }
  } catch (e) {
    if (context.mounted) toast(context, errorText(e));
  }
}

class OutreachMark {
  int start, end;
  final String kind;
  final String? url;
  OutreachMark(this.start, this.end, this.kind, [this.url]);
}

String outreachDecode(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#x27;', "'")
    .replaceAll('&#39;', "'")
    .replaceAll('&amp;', '&');

class OutreachRichController extends TextEditingController {
  final marks = <OutreachMark>[];
  String previous = '';
  OutreachRichController(String source) {
    final output = StringBuffer();
    final stack = <String, List<(int, String?)>>{};
    for (final token in RegExp(r'<[^>]*>|[^<]+').allMatches(source)) {
      final value = token.group(0)!;
      if (!value.startsWith('<')) {
        output.write(outreachDecode(value));
        continue;
      }
      final tag = RegExp(r'^</?([a-zA-Z]+)')
          .firstMatch(value)
          ?.group(1)
          ?.toLowerCase();
      if (tag == null) continue;
      if (tag == 'br' || value.startsWith('</p') || value.startsWith('</li')) {
        output.write('\n');
        continue;
      }
      final kind = {
        'strong': 'bold',
        'b': 'bold',
        'em': 'italic',
        'i': 'italic',
        'u': 'underline',
        'a': 'link',
      }[tag];
      if (kind == null) continue;
      if (value.startsWith('</')) {
        final list = stack[kind];
        if (list != null && list.isNotEmpty) {
          final start = list.removeLast();
          if (output.length > start.$1) {
            marks.add(OutreachMark(start.$1, output.length, kind, start.$2));
          }
        }
      } else {
        final url = RegExp(r'href="([^"]+)"').firstMatch(value)?.group(1);
        stack.putIfAbsent(kind, () => []).add((output.length, url));
      }
    }
    text = output.toString().replaceFirst(RegExp(r'\n+$'), '');
    previous = text;
    addListener(track);
  }
  void track() {
    if (text == previous) return;
    int prefix = 0, suffix = 0;
    while (prefix < text.length &&
        prefix < previous.length &&
        text[prefix] == previous[prefix]) {
      prefix++;
    }
    while (suffix < text.length - prefix &&
        suffix < previous.length - prefix &&
        text[text.length - 1 - suffix] ==
            previous[previous.length - 1 - suffix]) {
      suffix++;
    }
    final oldEnd = previous.length - suffix,
        delta = text.length - previous.length,
        newEnd = text.length - suffix;
    for (final mark in marks) {
      if (mark.start >= oldEnd) {
        mark.start += delta;
        mark.end += delta;
      } else if (mark.end > prefix) {
        mark.start = math.min(mark.start, prefix);
        mark.end = mark.end >= oldEnd ? mark.end + delta : newEnd;
      }
      mark.start = mark.start.clamp(0, text.length);
      mark.end = mark.end.clamp(mark.start, text.length);
    }
    marks.removeWhere((m) => m.end <= m.start);
    previous = text;
  }

  void refreshFormatting() => notifyListeners();

  void apply(String kind, [String? url]) {
    final selected = selection;
    if (!selected.isValid || selected.isCollapsed) return;
    marks.add(OutreachMark(selected.start, selected.end, kind, url));
    notifyListeners();
  }

  List<int> boundaries() => {
    0,
    text.length,
    for (final m in marks) ...[m.start, m.end],
  }.toList()..sort();
  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final points = boundaries();
    final children = <TextSpan>[];
    for (int i = 0; i < points.length - 1; i++) {
      final a = points[i], b = points[i + 1];
      final active = marks
          .where((m) => m.start <= a && m.end >= b)
          .map((m) => m.kind)
          .toSet();
      children.add(
        TextSpan(
          text: text.substring(a, b),
          style: style?.copyWith(
            fontWeight: active.contains('bold')
                ? FontWeight.bold
                : style.fontWeight,
            fontStyle: active.contains('italic')
                ? FontStyle.italic
                : style.fontStyle,
            decoration: active.contains('underline') || active.contains('link')
                ? TextDecoration.underline
                : style.decoration,
            color: active.contains('link') ? Colors.blue : style.color,
          ),
        ),
      );
    }
    return TextSpan(style: style, children: children);
  }

  String toHtml() {
    final points = boundaries();
    final output = StringBuffer('<p>');
    for (int i = 0; i < points.length - 1; i++) {
      final a = points[i], b = points[i + 1];
      String value = const HtmlEscape()
          .convert(text.substring(a, b))
          .replaceAll('\n', '<br>');
      for (final mark in marks.where((m) => m.start <= a && m.end >= b)) {
        value = switch (mark.kind) {
          'bold' => '<strong>$value</strong>',
          'italic' => '<em>$value</em>',
          'underline' => '<u>$value</u>',
          'link' =>
            '<a href="${const HtmlEscape().convert(mark.url ?? '')}">$value</a>',
          _ => value,
        };
      }
      output.write(value);
    }
    output.write('</p>');
    return output.toString();
  }
}

Widget outreachRichPreview(BuildContext context, String body) {
  final controller = OutreachRichController(body);
  final span = controller.buildTextSpan(
    context: context,
    style: Theme.of(context).textTheme.bodyMedium,
    withComposing: false,
  );
  controller.dispose();
  return SelectableText.rich(span);
}

class OutreachRichEditor extends StatelessWidget {
  final OutreachRichController controller;
  const OutreachRichEditor({super.key, required this.controller});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Wrap(
        spacing: 4,
        children: [
          for (final pair in [
            ('bold', Icons.format_bold),
            ('italic', Icons.format_italic),
            ('underline', Icons.format_underlined),
          ])
            IconButton(
              tooltip: 'Format ${pair.$1} selection',
              onPressed: () => controller.apply(pair.$1),
              icon: Icon(pair.$2),
            ),
          IconButton(
            tooltip: 'Add bullet',
            onPressed: () {
              final range = controller.selection;
              final at = range.isValid ? range.start : controller.text.length;
              controller.value = TextEditingValue(
                text: controller.text.replaceRange(at, at, '\n• '),
                selection: TextSelection.collapsed(offset: at + 3),
              );
            },
            icon: const Icon(Icons.format_list_bulleted),
          ),
          IconButton(
            tooltip: 'Link selected text',
            onPressed: () async {
              await showEditor(
                context,
                'Link selected text',
                const [FieldSpec('url', 'HTTPS link', required: true)],
                {},
                (v) async {
                  if (!'${v['url']}'.startsWith('https://')) {
                    throw Exception('Use an HTTPS link');
                  }
                  controller.apply('link', '${v['url']}');
                  return {};
                },
              );
            },
            icon: const Icon(Icons.link),
          ),
        ],
      ),
      TextField(
        controller: controller,
        minLines: 8,
        maxLines: 16,
        decoration: const InputDecoration(
          labelText: 'Message body',
          alignLabelWithHint: true,
        ),
      ),
      const Text(
        'Select text to format it. Merge fields: {company_name}, {college_name}, {contact_name}, {role_title}, {student_strengths}.',
      ),
    ],
  );
}

class OutreachPage extends StatefulWidget {
  final String mode;
  final Map<String, String> query;
  const OutreachPage({
    super.key,
    this.mode = 'workspace',
    this.query = const {},
  });
  @override
  State<OutreachPage> createState() => _OutreachPageState();
}

class _OutreachPageState extends State<OutreachPage> {
  Map<String, dynamic>? data, catalog;
  Map<String, dynamic> filters = {};
  String? error;
  bool busy = false;
  int page = 1;
  String queue = 'today', view = 'table';
  final search = TextEditingController();
  @override
  void initState() {
    super.initState();
    final old = outreachNavigationState['${api.user?['id']}:${widget.mode}'];
    if (old != null) {
      filters = Map.from(old['filters'] ?? {});
      page = old['page'] ?? 1;
      queue = old['queue'] ?? 'today';
      view = old['view'] ?? 'table';
      search.text = old['q'] ?? '';
    }
    if (widget.mode == 'analytics') filters = {...filters, ...widget.query};
    if (canUseOutreach) load();
  }

  @override
  void dispose() {
    outreachNavigationState['${api.user?['id']}:${widget.mode}'] = {
      'filters': filters,
      'page': page,
      'queue': queue,
      'view': view,
      'q': search.text,
    };
    search.dispose();
    super.dispose();
  }

  Future<void> action(Future<void> Function() fn) async {
    if (busy) return;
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

  Future<void> load() async {
    try {
      dynamic result;
      switch (widget.mode) {
        case 'followups':
          result = await api.request(
            '$outreachRoot/follow-ups',
            query: {'view': queue, 'page': page},
          );
        case 'watchlists':
          final watches = await api.request('$outreachRoot/watchlists');
          final alerts = await api.request(
            '$outreachRoot/alerts',
            query: {'unread': queue == 'unread', 'page': page},
          );
          result = {
            'watches': watches['items'],
            'alerts': alerts['items'],
            'total': alerts['total'],
          };
        case 'analytics':
          result = await api.request('$outreachRoot/analytics', query: filters);
        case 'integrations':
          result = await api.request('$outreachRoot/integrations');
        default:
          await getCatalog();
          result = await api.request(
            '$outreachRoot/opportunities',
            query: {
              ...widget.query,
              ...filters,
              'q': search.text,
              'page': page,
              'size': view == 'kanban' ? 100 : 20,
            },
          );
      }
      if (mounted) {
        setState(() {
          data = Map.from(result);
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<Map> getCatalog() async {
    catalog ??= Map.from(await api.request('$outreachRoot/catalog'));
    return catalog!;
  }

  Future<void> chooseFilters() async {
    final c = await getCatalog();
    if (!mounted) return;
    final analytics = widget.mode == 'analytics';
    await showEditor(
      context,
      analytics ? 'Placement analytics filters' : 'Outreach filters',
      [
        FieldSpec(
          'company_id',
          'Company',
          options: outreachOptions(c['companies']),
        ),
        FieldSpec('owner_id', 'Owner', options: outreachOptions(c['users'])),
        if (!analytics)
          FieldSpec(
            'stage',
            'Relationship stage',
            options: {for (final s in c['stages']) '$s': fieldLabel('$s')},
          ),
        if (analytics) ...[
          const FieldSpec('date_from', 'From date YYYY-MM-DD', type: 'date'),
          const FieldSpec('date_to', 'Through date YYYY-MM-DD', type: 'date'),
          const FieldSpec('graduation_year', 'Graduation year'),
          FieldSpec(
            'department_id',
            'Branch',
            options: outreachOptions(c['departments'] ?? []),
          ),
          FieldSpec(
            'drive_id',
            'Drive',
            options: outreachOptions(c['drives'] ?? []),
          ),
          const FieldSpec('industry', 'Industry'),
          const FieldSpec(
            'source',
            'First discovery source (manual/demo/provider)',
          ),
          FieldSpec(
            'requirement_id',
            'Requirement',
            options: outreachOptions(c['requirements']),
          ),
        ],
      ],
      filters,
      (v) async {
        filters = {
          for (final e in v.entries)
            if (e.value != null && e.value != '') e.key: e.value,
        };
        page = 1;
        await load();
        return {};
      },
    );
  }

  Future<void> followAction(Map row, String kind) async {
    final c = await getCatalog();
    if (!mounted) return;
    await showEditor(
      context,
      '${fieldLabel(kind)} follow-up',
      [
        if (kind == 'snooze' || kind == 'reschedule')
          const FieldSpec(
            'due_at',
            'New due time with UTC offset',
            required: true,
          ),
        if (kind == 'reassign')
          FieldSpec(
            'assigned_to',
            'New owner',
            required: true,
            options: outreachOptions(c['users']),
          ),
        const FieldSpec('notes', 'Review notes', type: 'multiline'),
      ],
      {},
      (v) => api.request(
        '$outreachRoot/follow-ups/${row['id']}/action',
        method: 'POST',
        data: {'action': kind, 'expected_version': row['record_version'], ...v},
      ),
    );
    await load();
  }

  Future<void> editWatch([Map? row]) async {
    final c = await getCatalog();
    if (!mounted) return;
    final targets = {
      for (final t in c['watch_targets'])
        '${t['kind']}:${t['id']}': '${fieldLabel(t['kind'])} · ${t['name']}',
    };
    await showEditor(
      context,
      row == null ? 'Watch a source-backed record' : 'Watch preferences',
      [
        if (row == null)
          FieldSpec(
            'target',
            'Record to watch',
            required: true,
            options: targets,
          ),
        const FieldSpec(
          'frequency_hours',
          'Check frequency',
          options: {'6': 'Every 6 hours', '24': 'Daily', '168': 'Weekly'},
        ),
        const FieldSpec(
          'paused',
          'Checks',
          options: {'false': 'Active', 'true': 'Paused'},
        ),
        const FieldSpec(
          'in_app',
          'In-app notifications',
          options: {'true': 'Enabled', 'false': 'History only'},
        ),
        const FieldSpec(
          'digest',
          'Digest review preference',
          options: {
            'false': 'Individual alerts',
            'true': 'Include in internal digest review; no automatic external email',
          },
        ),
      ],
      {
        'target': row == null ? null : '${row['kind']}:${row['target_id']}',
        'frequency_hours': '${row?['frequency_hours'] ?? 24}',
        'paused': '${row?['paused'] ?? false}',
        'in_app': '${row?['in_app'] ?? true}',
        'digest': '${row?['digest'] ?? false}',
      },
      (v) {
        final target = row == null
            ? '${v['target']}'.split(':')
            : ['${row['kind']}', '${row['target_id']}'];
        return api.request(
          '$outreachRoot/watchlists${row == null ? '' : '/${row['id']}'}',
          method: row == null ? 'POST' : 'PUT',
          data: {
            'kind': target[0],
            'target_id': target[1],
            'frequency_hours': int.parse('${v['frequency_hours']}'),
            'paused': v['paused'] == 'true',
            'in_app': v['in_app'] == 'true',
            'digest': v['digest'] == 'true',
            if (row != null) 'expected_version': row['record_version'],
          },
        );
      },
    );
    await load();
  }

  Future<void> configure() async {
    final p = data!['policy'], channel = data!['email'];
    await showEditor(
      context,
      'Communication controls',
      const [
        FieldSpec(
          'mode',
          'Transport',
          options: {
            'local': 'Local test transport',
            'external': 'Configured SMTP (explicit approved sends only)',
          },
        ),
        FieldSpec(
          'enabled',
          'Connection',
          options: {'true': 'Enabled', 'false': 'Disconnected / paused'},
        ),
        FieldSpec('sender', 'Authorized sender identity'),
        FieldSpec(
          'batch_limit',
          'Maximum recipients per approval',
          required: true,
        ),
        FieldSpec('daily_limit', 'College daily limit', required: true),
        FieldSpec('user_daily_limit', 'Per-user daily limit', required: true),
      ],
      {
        ...Map.from(p),
        'mode': channel['mode'],
        'sender': channel['sender'],
        'enabled': '${channel['enabled']}',
      },
      (v) => api.request(
        '$outreachRoot/integrations',
        method: 'PUT',
        data: {
          'expected_version': p['version'],
          'mode': v['mode'],
          'enabled': v['enabled'] == 'true',
          'sender': v['sender'] ?? '',
          'batch_limit': int.parse('${v['batch_limit']}'),
          'daily_limit': int.parse('${v['daily_limit']}'),
          'user_daily_limit': int.parse('${v['user_daily_limit']}'),
        },
      ),
    );
    await load();
  }

  Future<void> drill(
    String metric, {
    Map<String, dynamic> extra = const {},
  }) async {
    await showDialog<void>(
      context: context,
      builder: (_) =>
          OutreachDrillDialog(metric: metric, filters: {...filters, ...extra}),
    );
  }

  final outreachColumns = [
    GridColumnDefinition<Map<String, dynamic>>(
      field: 'title',
      title: 'Opportunity',
      width: 260,
      value: (r) => r['title'],
    ),
    GridColumnDefinition<Map<String, dynamic>>(
      field: 'company_name',
      title: 'Company',
      width: 200,
      value: (r) => r['company_name'],
    ),
    GridColumnDefinition<Map<String, dynamic>>(
      field: 'stage',
      title: 'Relationship stage',
      width: 170,
      value: (r) => fieldLabel(r['stage']),
    ),
    GridColumnDefinition<Map<String, dynamic>>(
      field: 'owner_name',
      title: 'Owner',
      value: (r) => r['owner_name'],
    ),
    GridColumnDefinition<Map<String, dynamic>>(
      field: 'next_action',
      title: 'Next action',
      width: 230,
      value: (r) => r['next_action'],
    ),
    GridColumnDefinition<Map<String, dynamic>>(
      field: 'due_at',
      title: 'Due',
      width: 170,
      value: (r) => localTime(r['due_at']),
    ),
    GridColumnDefinition<Map<String, dynamic>>(
      field: 'last_activity',
      title: 'Last activity',
      width: 180,
      value: (r) => localTime(r['last_activity']),
    ),
  ];
  @override
  Widget build(BuildContext context) {
    if (!canUseOutreach ||
        widget.mode == 'analytics' && !api.can('reports.read') ||
        widget.mode == 'integrations' && !api.can('admin.write')) {
      return const Center(
        child: Text('Authorized placement staff access required.'),
      );
    }
    final title = {
      'workspace': 'Outreach Workspace',
      'followups': 'Follow-up Queue',
      'watchlists': 'Watchlists & Alerts',
      'analytics': 'Placement Analytics',
      'integrations': 'Communication Integrations',
    }[widget.mode]!;
    if (widget.mode == 'workspace') return outreachReference(context);
    return PageContent(
      children: [
        Heading(
          title,
          'Connect placement research with reviewed actions and recorded outcomes.',
        ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final entry in [
              ('Outreach', '/placement/outreach'),
              ('Follow-ups', '/placement/follow-ups'),
              ('Watchlists & Alerts', '/companies/watchlists'),
              if (api.can('reports.read'))
                ('Placement Analytics', '/placement/analytics'),
              if (api.can('admin.write'))
                (
                  'Communication Integrations',
                  '/settings/integrations/communications',
                ),
            ])
              TextButton(
                onPressed: () => context.go(entry.$2),
                child: Text(entry.$1),
              ),
          ],
        ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (busy) const LinearProgressIndicator(),
        if (data == null && error == null) const LinearProgressIndicator(),
        if (data != null && widget.mode == 'workspace') ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              SizedBox(
                width: 280,
                child: TextField(
                  controller: search,
                  decoration: const InputDecoration(
                    labelText: 'Search opportunities / companies',
                  ),
                  onSubmitted: (_) => action(() async {
                    page = 1;
                    await load();
                  }),
                ),
              ),
              OutlinedButton.icon(
                onPressed: () => action(chooseFilters),
                icon: const Icon(Icons.filter_alt_outlined),
                label: Text('Filters (${filters.length})'),
              ),
              if (filters.isNotEmpty)
                TextButton(
                  onPressed: () => action(() async {
                    filters = {};
                    page = 1;
                    await load();
                  }),
                  child: const Text('Clear filters'),
                ),
              for (final mode in ['table', 'kanban'])
                ChoiceChip(
                  label: Text(fieldLabel(mode)),
                  selected: view == mode,
                  onSelected: (_) {
                    setState(() => view = mode);
                    load();
                  },
                ),
              if (api.can('companies.write'))
                FilledButton.icon(
                  onPressed: () => prepareOutreach(
                    context,
                    companyId: widget.query['company_id'],
                    contactId: widget.query['contact_id'],
                    meeting: widget.query['meeting'] == 'true',
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('Prepare Outreach'),
                ),
            ],
          ),
          Text('${data!['total']} opportunities · page $page'),
          if ((data!['items'] as List).isEmpty)
            const Panel(
              'No opportunities yet',
              child: Text(
                'Start from a saved company and its business contacts. Saving or changing a stage never sends a message.',
              ),
            ),
          if (view == 'kanban')
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final stage in data!['stages'])
                    SizedBox(
                      width: 275,
                      child: Panel(
                        fieldLabel(stage),
                        child: Column(
                          children: [
                            for (final o in (data!['items'] as List).where(
                              (x) => x['stage'] == stage,
                            ))
                              Card(
                                child: ListTile(
                                  title: Text(
                                    '${o['demo'] == true ? 'DEMO · ' : ''}${o['title']}',
                                  ),
                                  subtitle: Text(
                                    '${o['company_name']}\n${o['owner_name']} · ${o['next_action']}\nDue: ${localTime(o['due_at'])}',
                                  ),
                                  onTap: () => context.go(
                                    '/placement/outreach/${o['id']}',
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (view == 'table' && (data!['items'] as List).isNotEmpty)
            PlacementDataGrid<Map<String, dynamic>>(
              adapter: HttpGridDataSourceAdapter('outreach-workspace'),
              embedded: true,
              columns: outreachColumns,
              onControlledSort: (field, direction) {
                filters = {...filters, 'sort': field, 'direction': direction};
                page = 1;
                load();
              },
              onControlledReload: load,
              controlledPage: GridPage(
                rows: [
                  for (final r in data!['items']) Map<String, dynamic>.from(r),
                ],
                columns: outreachColumns,
                total: data!['total'],
                population: data!['total'],
                title: 'Placement outreach',
                exportAllowed: false,
              ),
              permissions: const GridPermissionPolicy(),
              onPreview: (r) async {
                context.go('/placement/outreach/${r['id']}');
              },
            ),
        ],
        if (data != null && widget.mode == 'followups') ...[
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final name in [
                'overdue',
                'today',
                'upcoming',
                'unassigned',
                'completed',
              ])
                ChoiceChip(
                  label: Text(fieldLabel(name)),
                  selected: queue == name,
                  onSelected: (_) {
                    setState(() {
                      queue = name;
                      page = 1;
                    });
                    load();
                  },
                ),
              TextButton(
                onPressed: () => context.go('/follow-ups'),
                child: const Text('Existing CRM task tools'),
              ),
            ],
          ),
          if ((data!['items'] as List).isEmpty)
            const Panel(
              'No tasks in this queue',
              child: Text(
                'Create a follow-up from an opportunity or HR contact. Reminders remain internal.',
              ),
            ),
          for (final row in data!['items'])
            Panel(
              '${row['title']} · ${row['company_name']}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Due ${localTime(row['due_at'])} · ${row['priority']} · ${row['status']}',
                  ),
                  Text('${row['notes']}'),
                  for (final event in row['recent_communication'])
                    Text(
                      'Recent: ${fieldLabel(event['event_type'])} · ${localTime(event['occurred_at'])} · ${event['notes']}',
                    ),
                  Wrap(
                    spacing: 8,
                    children: [
                      if (row['opportunity_id'] != null)
                        TextButton(
                          onPressed: () => context.go(
                            '/placement/outreach/${row['opportunity_id']}',
                          ),
                          child: const Text('Open opportunity'),
                        ),
                      if (api.can('companies.write') &&
                          row['status'] == 'pending')
                        for (final kind in [
                          'complete',
                          'snooze',
                          'reschedule',
                          if (api.can('admin.write')) 'reassign',
                          if (api.can('admin.write')) 'unassign',
                        ])
                          TextButton(
                            onPressed: () => followAction(Map.from(row), kind),
                            child: Text(fieldLabel(kind)),
                          ),
                    ],
                  ),
                ],
              ),
            ),
        ],
        if (data != null && widget.mode == 'watchlists') ...[
          Wrap(
            spacing: 8,
            children: [
              FilledButton.icon(
                onPressed: () => editWatch(),
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('Add watch'),
              ),
              ChoiceChip(
                label: const Text('Unread alerts'),
                selected: queue == 'unread',
                onSelected: (_) {
                  queue = 'unread';
                  page = 1;
                  load();
                },
              ),
              ChoiceChip(
                label: const Text('Alert history'),
                selected: queue != 'unread',
                onSelected: (_) {
                  queue = 'all';
                  page = 1;
                  load();
                },
              ),
            ],
          ),
          const Text(
            'Checks use saved evidence or the first bounded page of a configured saved search. Funding never confirms hiring. Digest preference creates internal review items; no automatic external messages.',
          ),
          for (final row in data!['watches'])
            Panel(
              '${row['label']} · ${row['paused'] == true ? 'Paused' : 'Active'}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${fieldLabel(row['kind'])} · every ${row['frequency_hours']} hours · last checked ${localTime(row['checked_at'])}',
                  ),
                  if (row['error'] != null) Text('${row['error']}'),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () => editWatch(Map.from(row)),
                        child: const Text('Preferences / pause'),
                      ),
                      TextButton(
                        onPressed: () => action(() async {
                          await api.request(
                            '$outreachRoot/watchlists/${row['id']}/check',
                            method: 'POST',
                            data: {},
                          );
                          await load();
                        }),
                        child: const Text('Request bounded check'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if ((data!['alerts'] as List).isEmpty)
            const Panel(
              'No source-backed alerts',
              child: Text(
                'Unchanged checks stay quiet. Actual source changes, due tasks and delivery failures appear here.',
              ),
            ),
          for (final row in data!['alerts'])
            Panel(
              '${row['read_at'] == null ? 'Unread · ' : ''}${row['title']}',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Source: ${row['evidence']['source']}'),
                  Text(
                    'Observed ${localTime(row['evidence']['observed_at'])} · last checked ${localTime(row['evidence']['last_checked_at'])}',
                  ),
                  Text(
                    'Changed: ${row['evidence']['what_changed'] ?? row['evidence']['status'] ?? 'Follow-up due'}',
                  ),
                  Text('${row['evidence']['suggested_action']}'),
                  if (row['evidence']['source_url'] != null)
                    TextButton(
                      onPressed: () => discoveryOpenUrl(
                        context,
                        row['evidence']['source_url'],
                      ),
                      child: const Text('Open supporting source'),
                    ),
                  if (row['read_at'] == null)
                    TextButton(
                      onPressed: () => action(() async {
                        await api.request(
                          '$outreachRoot/alerts/${row['id']}/read',
                          method: 'POST',
                          data: {},
                        );
                        await load();
                      }),
                      child: const Text('Mark read'),
                    ),
                ],
              ),
            ),
        ],
        if (data != null && widget.mode == 'analytics') ...[
          OutlinedButton.icon(
            onPressed: chooseFilters,
            icon: const Icon(Icons.filter_alt_outlined),
            label: const Text('Filter analytics'),
          ),
          Text('${data!['filter_notice']}'),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final e in (data!['metrics'] as Map).entries)
                SizedBox(
                  width: 260,
                  child: Card(
                    child: ListTile(
                      title: Text('${e.value} · ${fieldLabel(e.key)}'),
                      subtitle: Text('${data!['definitions'][e.key]}'),
                      onTap: () => drill(e.key),
                    ),
                  ),
                ),
            ],
          ),
          for (final e in (data!['ratios'] as Map).entries)
            Panel(
              fieldLabel(e.key),
              child: Text(
                '${e.value['percent'] ?? 'Undefined'}${e.value['percent'] == null ? '' : '%'} · ${e.value['numerator']} / ${e.value['denominator']}\n${e.value['definition']}',
              ),
            ),
          Panel(
            'Outreach and placement funnel',
            child: Column(
              children: [
                for (final item in data!['charts']['funnel'])
                  ListTile(
                    title: Text(fieldLabel(item['metric'])),
                    trailing: Text('${item['count']}'),
                    onTap: () => drill(item['metric']),
                  ),
              ],
            ),
          ),
          Panel(
            'Outcomes by first recorded source',
            child: Column(
              children: [
                Text('${data!['attribution_notice']}'),
                for (final row in data!['charts']['source_outcomes'])
                  ListTile(
                    title: Text('${row['source']}'),
                    subtitle: Text(
                      '${row['opportunities']} opportunities · ${row['joined_students']} unique joined students',
                    ),
                    onTap: () => drill(
                      'joined_placed_students',
                      extra: {'source': row['source']},
                    ),
                  ),
              ],
            ),
          ),
          Panel(
            'Company engagement over time',
            child: Column(
              children: [
                for (final row in data!['charts']['engagement'])
                  ListTile(
                    title: Text('${row['period']}'),
                    trailing: Text(
                      '${row['events']} recorded accepted/reply events',
                    ),
                    onTap: () => drill(
                      'engagement_events',
                      extra: {'month': row['period']},
                    ),
                  ),
                if ((data!['charts']['engagement'] as List).isEmpty)
                  const Text(
                    'No attributable real outreach events in this cohort. Test captures are excluded.',
                  ),
              ],
            ),
          ),
          Panel(
            'Follow-up aging',
            child: Column(
              children: [
                for (final row in data!['charts']['follow_up_aging'])
                  ListTile(
                    title: Text(row['label']),
                    trailing: Text('${row['count']}'),
                    onTap: () => drill(
                      'followup_aging',
                      extra: {'bucket': row['label']},
                    ),
                  ),
              ],
            ),
          ),
          Panel(
            'Confirmed joining by branch',
            child: Column(
              children: [
                for (final row in data!['charts']['joined_by_branch'])
                  ListTile(
                    title: Text(row['branch']),
                    trailing: Text('${row['joined_students']}'),
                    onTap: () => drill(
                      'joined_branch',
                      extra: {'bucket': row['department_id'] ?? 'unknown'},
                    ),
                  ),
              ],
            ),
          ),
          Panel(
            'Usage and budgets',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${data!['usage_scope']}'),
                for (final row in data!['usage'])
                  Text(
                    '${row['kind']}: ${row['count']} · ${row['cost_label']}',
                  ),
                Text(
                  'Batch ${data!['policy']['batch_limit']} · college daily ${data!['policy']['daily_limit']} · user daily ${data!['policy']['user_daily_limit']}',
                ),
              ],
            ),
          ),
        ],
        if (data != null && widget.mode == 'integrations') ...[
          Panel(
            'Email delivery connection',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data!['email']['mode'] == 'local'
                      ? 'TEST MODE · local capture only'
                      : 'SMTP outbound transport',
                ),
                Text(
                  'Connection ${data!['email']['enabled'] == true ? 'enabled' : 'disconnected'} · authorized sender ${data!['authorized_sender'] ?? 'not configured'}',
                ),
                Text('${data!['notice']}'),
                const Text(
                  'Connected mailbox: unavailable. Reply synchronization: unavailable. Delivery/bounce callbacks: unavailable for SMTP. Manual reply logging is supported. Calendar events remain internal until an invitation draft is explicitly reviewed and sent.',
                ),
                FilledButton.icon(
                  onPressed: configure,
                  icon: const Icon(Icons.settings_outlined),
                  label: const Text('Configure / reconnect / disconnect'),
                ),
              ],
            ),
          ),
          Panel(
            'Approval and usage controls',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Approval is required for every exact recipient/content/attachment snapshot. Editing invalidates approval. Assistants prepare; explicit outreach.approve, outreach.send and outreach.share grants govern approval, sending and candidate exports.',
                ),
                Text(
                  'Batch limit ${data!['policy']['batch_limit']} · daily college limit ${data!['policy']['daily_limit']} · per-user limit ${data!['policy']['user_daily_limit']}',
                ),
                TextButton(
                  onPressed: () => action(() async {
                    await api.request(
                      '$outreachRoot/templates/initialize',
                      method: 'POST',
                      data: {},
                    );
                    if (!context.mounted) return;
                    toast(
                      context,
                      'Reusable templates initialized; individual message approval is still required.',
                    );
                  }),
                  child: const Text('Review / approve starter templates'),
                ),
              ],
            ),
          ),
          const Panel(
            'Server configuration',
            child: Text(
              'Reuse SMTP_HOST, SMTP_PORT, SMTP_TLS, SMTP_SENDER, SMTP_USERNAME and SMTP_PASSWORD. External delivery also requires EXTERNAL_DELIVERY_ENABLED. Secrets stay on the server; this screen never accepts provider passwords or tokens. Optional AI uses the existing structured matching service. See the Phase 4 runbook for configuration and signing of local test events.',
            ),
          ),
          if (data!['demo_enabled'] == true)
            FilledButton.icon(
              onPressed: () => action(() async {
                final r = await api.request(
                  '$outreachRoot/demo',
                  method: 'POST',
                  data: {},
                );
                if (context.mounted) toast(context, r['notice']);
              }),
              icon: const Icon(Icons.science_outlined),
              label: const Text('Create / reuse synthetic local demo'),
            ),
        ],
        if (data != null &&
            ['workspace', 'followups', 'watchlists'].contains(widget.mode))
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                onPressed: page > 1
                    ? () => action(() async {
                        page--;
                        await load();
                      })
                    : null,
                child: const Text('Previous'),
              ),
              Text('Page $page'),
              TextButton(
                onPressed:
                    page *
                            (view == 'kanban' && widget.mode == 'workspace'
                                ? 100
                                : 20) <
                        (data!['total'] ?? 0)
                    ? () => action(() async {
                        page++;
                        await load();
                      })
                    : null,
                child: const Text('Next'),
              ),
            ],
          ),
      ],
    );
  }
}

class OutreachDrillDialog extends StatefulWidget {
  final String metric;
  final Map<String, dynamic> filters;
  const OutreachDrillDialog({
    super.key,
    required this.metric,
    required this.filters,
  });
  @override
  State<OutreachDrillDialog> createState() => _OutreachDrillDialogState();
}

class _OutreachDrillDialogState extends State<OutreachDrillDialog> {
  int page = 1;
  Map? data;
  String? error;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final r = await api.request(
        '$outreachRoot/analytics/drilldown',
        query: {...widget.filters, 'metric': widget.metric, 'page': page},
      );
      if (mounted) setState(() => data = Map.from(r));
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(fieldLabel(widget.metric)),
    content: SizedBox(
      width: 680,
      height: MediaQuery.sizeOf(context).height * .6,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (error != null) Text(error!),
            if (data == null && error == null) const LinearProgressIndicator(),
            if (data != null) ...[
              Text('${data!['definition']}'),
              Text('${data!['total']} supporting records · page $page'),
              for (final row in data!['items'])
                ListTile(
                  title: Text('${row['label']}'),
                  subtitle: Text('${row['id']}'),
                ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: page > 1
            ? () {
                page--;
                load();
              }
            : null,
        child: const Text('Previous'),
      ),
      TextButton(
        onPressed: data != null && page * 20 < data!['total']
            ? () {
                page++;
                load();
              }
            : null,
        child: const Text('Next'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}

Future<List<String>?> outreachSelectRecords(
  BuildContext context,
  String title,
  Map<String, String> choices, {
  List<String> initial = const [],
}) async {
  final selected = initial.toSet();
  return showDialog<List<String>>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 600,
          height: MediaQuery.sizeOf(d).height * .55,
          child: ListView(
            children: [
              for (final e in choices.entries)
                CheckboxListTile(
                  title: Text(e.value),
                  value: selected.contains(e.key),
                  onChanged: (v) => set(
                    () => v == true
                        ? selected.add(e.key)
                        : selected.remove(e.key),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, selected.toList()),
            child: const Text('Use selected records'),
          ),
        ],
      ),
    ),
  );
}

class OutreachComposer extends StatefulWidget {
  final Map opportunity;
  final Map? initial;
  const OutreachComposer({super.key, required this.opportunity, this.initial});
  @override
  State<OutreachComposer> createState() => _OutreachComposerState();
}

class _OutreachComposerState extends State<OutreachComposer> {
  Map? catalog;
  String? error, submissionId, meetingId, templateId;
  String purpose = 'introduction';
  bool busy = false;
  late final TextEditingController subject;
  late final OutreachRichController body;
  final recipients = <String>{};
  @override
  void initState() {
    super.initState();
    final initial = widget.initial ?? {};
    purpose = initial['purpose'] ?? 'introduction';
    submissionId = initial['submission_id'];
    meetingId = initial['meeting_id'];
    templateId = initial['template_id'];
    subject = TextEditingController(
      text: initial['subject'] ?? 'Placement discussion with {company_name}',
    );
    body = OutreachRichController(
      initial['body'] ?? '<p>Dear {contact_name},</p><p>We are contacting you from {college_name} to discuss appropriate placement opportunities.</p>',
    );
    recipients.addAll(
      (initial['contact_ids'] as List? ??
              widget.opportunity['contact_ids'] as List? ??
              [])
          .cast<String>(),
    );
    load();
  }

  @override
  void dispose() {
    subject.dispose();
    body.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final r = await api.request('$outreachRoot/catalog');
      if (mounted) setState(() => catalog = Map.from(r));
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> save() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await api.request(
        '$outreachRoot/${widget.initial?['id'] == null ? 'opportunities/${widget.opportunity['id']}/drafts' : 'drafts/${widget.initial!['id']}'}',
        method: widget.initial?['id'] == null ? 'POST' : 'PUT',
        data: {
          'purpose': purpose,
          'subject': subject.text,
          'body': body.toHtml(),
          'contact_ids': recipients.toList(),
          'template_id': templateId,
          'submission_id': submissionId,
          'meeting_id': meetingId,
          if (widget.initial?['id'] != null)
            'expected_version': widget.initial!['record_version'],
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> suggest() async {
    setState(() => busy = true);
    try {
      final result = await api.request(
        '$outreachRoot/opportunities/${widget.opportunity['id']}/suggest-text',
        method: 'POST',
        data: {'purpose': purpose},
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('AI draft proposal · officer review required'),
          content: SizedBox(
            width: 650,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${result['subject']}'),
                  outreachRichPreview(d, '${result['body']}'),
                  for (final u in result['uncertainties'])
                    Text('Uncertain: $u'),
                  Text('${result['notice']}'),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(d),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: () {
                subject.text = result['subject'];
                final proposed = OutreachRichController(result['body']);
                body.text = proposed.text;
                body.marks
                  ..clear()
                  ..addAll(proposed.marks);
                body.refreshFormatting();
                proposed.dispose();
                Navigator.pop(d);
              },
              child: const Text('Apply to editable draft'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Dialog(
    child: SizedBox(
      width: 850,
      height: MediaQuery.sizeOf(context).height * .9,
      child: DefaultTabController(
        length: 3,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.all(14),
              child: Heading(
                'Outreach draft',
                'Drafting never sends. Approval covers exact recipients, content and files.',
              ),
            ),
            const TabBar(
              isScrollable: true,
              tabs: [
                Tab(text: 'Message'),
                Tab(text: 'Audience & Attachments'),
                Tab(text: 'Review'),
              ],
            ),
            Expanded(
              child: TabBarView(
                children: [
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DropdownButtonFormField<String>(
                          initialValue: purpose,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Purpose',
                          ),
                          items: [
                            for (final p in [
                              'introduction',
                              'campus_proposal',
                              'internship_proposal',
                              'follow_up',
                              'meeting_request',
                              'candidate_submission',
                            ])
                              DropdownMenuItem(
                                value: p,
                                child: Text(fieldLabel(p)),
                              ),
                          ],
                          onChanged: busy
                              ? null
                              : (v) => setState(() {
                                  purpose = v!;
                                  templateId = null;
                                }),
                        ),
                        if (catalog != null)
                          DropdownButtonFormField<String>(
                            key: ValueKey('template-$purpose'),
                            initialValue:
                                (catalog!['templates'] as List).any(
                                  (t) =>
                                      t['id'] == templateId &&
                                      t['purpose'] == purpose &&
                                      t['approved'] == true,
                                )
                                ? templateId
                                : null,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Approved reusable template',
                            ),
                            items: [
                              for (final t
                                  in (catalog!['templates'] as List).where(
                                    (t) =>
                                        t['purpose'] == purpose &&
                                        t['approved'] == true,
                                  ))
                                DropdownMenuItem(
                                  value: '${t['id']}',
                                  child: Text('${t['name']}'),
                                ),
                            ],
                            onChanged: busy
                                ? null
                                : (id) {
                                    final t = (catalog!['templates'] as List)
                                        .firstWhere((t) => t['id'] == id);
                                    setState(() => templateId = id);
                                    subject.text = t['subject'];
                                    final fresh = OutreachRichController(
                                      t['body'],
                                    );
                                    body.text = fresh.text;
                                    body.marks
                                      ..clear()
                                      ..addAll(fresh.marks);
                                    body.refreshFormatting();
                                    fresh.dispose();
                                  },
                          ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: subject,
                          decoration: const InputDecoration(
                            labelText: 'Subject',
                          ),
                        ),
                        const SizedBox(height: 12),
                        OutreachRichEditor(controller: body),
                        TextButton.icon(
                          onPressed: busy ? null : suggest,
                          icon: const Icon(Icons.auto_awesome_outlined),
                          label: const Text('Optional AI proposal'),
                        ),
                      ],
                    ),
                  ),
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'All recipients are shown here. Do-not-contact contacts cannot be used. No student personal data or resumes are automatically inserted.',
                        ),
                        if (catalog == null) const LinearProgressIndicator(),
                        if (catalog != null)
                          for (final c in (catalog!['contacts'] as List).where(
                            (c) =>
                                c['company_id'] ==
                                widget.opportunity['company_id'],
                          ))
                            CheckboxListTile(
                              title: Text('${c['name']}'),
                              subtitle: Text(
                                '${c['email'] ?? 'Official email missing'}${c['do_not_contact'] == true ? ' · DO NOT CONTACT' : ''}',
                              ),
                              value: recipients.contains(c['id']),
                              onChanged: c['do_not_contact'] == true
                                  ? null
                                  : (v) => setState(
                                      () => v == true
                                          ? recipients.add(c['id'])
                                          : recipients.remove(c['id']),
                                    ),
                            ),
                        if ((widget.opportunity['submissions'] as List? ?? [])
                            .isNotEmpty)
                          DropdownButtonFormField<String>(
                            initialValue: submissionId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Exact candidate export snapshot',
                            ),
                            items: [
                              for (final s in widget.opportunity['submissions'])
                                DropdownMenuItem(
                                  value: '${s['id']}',
                                  child: Text(
                                    '${s['snapshot']['rows'].length} candidates · ${s['status']} · ${localTime(s['created_at'])}',
                                  ),
                                ),
                            ],
                            onChanged: (v) => setState(() => submissionId = v),
                          ),
                        if ((widget.opportunity['meetings'] as List? ?? [])
                            .isNotEmpty)
                          DropdownButtonFormField<String>(
                            initialValue: meetingId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText:
                                  'Calendar invitation attachment (optional)',
                            ),
                            items: [
                              for (final m in widget.opportunity['meetings'])
                                DropdownMenuItem(
                                  value: '${m['id']}',
                                  child: Text(
                                    '${m['title']} · ${m['timezone']} · ${m['status']}',
                                  ),
                                ),
                            ],
                            onChanged: (v) => setState(() => meetingId = v),
                          ),
                        const SizedBox(height: 12),
                        const Text(
                          'Before sending, the server previews exact files, selected candidate fields, meeting participants/timezone and the authorized sender. Missing consent, stale shortlists or expired files block approval.',
                        ),
                      ],
                    ),
                  ),
                  SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${recipients.length} selected business contacts'),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: subject,
                          builder: (_, v, child) => Text(v.text),
                        ),
                        const Divider(),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: body,
                          builder: (c, v, child) =>
                              outreachRichPreview(c, body.toHtml()),
                        ),
                        const SizedBox(height: 20),
                        const Text(
                          'This is the editable draft. Save it, open its server-validated audience/file preview, request internal review, and approve the exact snapshot. Changes after approval invalidate it. Queueing a test message requires a separate explicit action.',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (error != null)
              Padding(
                padding: const EdgeInsets.all(10),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (busy) const LinearProgressIndicator(),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: busy ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  FilledButton.icon(
                    onPressed: busy ? null : save,
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Save draft'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class OutreachDetailPage extends StatefulWidget {
  final String id;
  final String? tab;
  const OutreachDetailPage({super.key, required this.id, this.tab});
  @override
  State<OutreachDetailPage> createState() => _OutreachDetailPageState();
}

class _OutreachDetailPageState extends State<OutreachDetailPage> {
  Map<String, dynamic>? data, catalog;
  String? error;
  bool busy = false;
  Timer? timer;
  @override
  void initState() {
    super.initState();
    if (canUseOutreach) load();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final r = await api.request('$outreachRoot/opportunities/${widget.id}');
      if (!mounted) return;
      setState(() => data = Map.from(r));
      if ((r['messages'] as List).any(
        (m) => ['queued', 'submitting'].contains(m['status']),
      )) {
        timer ??= Timer.periodic(const Duration(seconds: 2), (_) => load());
      } else {
        timer?.cancel();
        timer = null;
      }
    } catch (e) {
      timer?.cancel();
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> action(Future<void> Function() fn) async {
    if (busy) return;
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

  Future<Map> getCatalog() async {
    catalog ??= Map.from(await api.request('$outreachRoot/catalog'));
    return catalog!;
  }

  Future<void> stage() async {
    final c = await getCatalog();
    if (!mounted) return;
    await showEditor(
      context,
      'Record relationship stage',
      [
        FieldSpec(
          'stage',
          'Stage',
          required: true,
          options: {for (final s in c['stages']) '$s': fieldLabel(s)},
        ),
        const FieldSpec(
          'reason',
          'Reason / closure reason',
          required: true,
          type: 'multiline',
        ),
      ],
      {'stage': data!['stage']},
      (v) => api.request(
        '$outreachRoot/opportunities/${widget.id}/stage',
        method: 'POST',
        data: {...v, 'expected_version': data!['record_version']},
      ),
    );
    await load();
  }

  Future<void> compose([Map? draft]) async {
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => OutreachComposer(opportunity: data!, initial: draft),
    );
    await load();
  }

  Future<void> reviewDraft(Map draft) async {
    final response = await api.request(
      '$outreachRoot/drafts/${draft['id']}/preview',
    );
    if (!mounted) return;
    setState(() => busy = false);
    final p = response['preview'];
    final approved = (response['approvals'] as List).any(
      (a) =>
          a['draft_version'] == draft['record_version'] &&
          a['fingerprint'] == p['fingerprint'],
    );
    await showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(
          p['mode'] == 'local'
              ? 'TEST MODE · audience and attachment preview'
              : 'SMTP outreach audience and attachment preview',
        ),
        content: SizedBox(
          width: 780,
          height: MediaQuery.sizeOf(d).height * .65,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${p['notice']}'),
                Text(
                  'Sender: ${p['sender']['sender'] == '' ? 'Local test capture' : p['sender']['sender']}',
                ),
                for (final r in p['recipients'])
                  ListTile(title: Text(r['name']), subtitle: Text(r['email'])),
                Text('Subject: ${p['subject']}'),
                outreachRichPreview(d, p['body']),
                const Divider(),
                const Text('Exact attachments'),
                if ((p['attachments'] as List).isEmpty)
                  const Text('No attachments'),
                for (final a in p['attachments'])
                  ListTile(
                    title: Text('${a['filename']} · ${a['bytes']} bytes'),
                    subtitle: Text(
                      a['kind'] == 'candidate_export'
                          ? '${a['students']} selected students · fields: ${a['fields']}'
                          : '${a['starts_at']} – ${a['ends_at']} · timezone ${a['timezone']}\nParticipants: ${a['participants']}\nInternal scheduling is distinct from provider confirmation.',
                    ),
                  ),
                Text(
                  approved
                      ? 'Exact snapshot approved.'
                      : 'Officer approval required for this exact snapshot.',
                ),
                if ((data!['duplicate_outreach_warnings'] as List).isNotEmpty)
                  const Text(
                    'Recent outreach exists for this company. Review activity and coordinate before sending.',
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
          TextButton(
            onPressed: () {
              Navigator.pop(d);
              draftAction(draft, 'request_review');
            },
            child: const Text('Request internal review'),
          ),
          if (api.can('outreach.approve'))
            TextButton(
              onPressed: () {
                Navigator.pop(d);
                draftAction(draft, 'approve');
              },
              child: const Text('Approve exact snapshot'),
            ),
          if (api.can('outreach.send') && approved)
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(d);
                action(() async {
                  await api.request(
                    '$outreachRoot/drafts/${draft['id']}/send',
                    method: 'POST',
                    data: {
                      'fingerprint': p['fingerprint'],
                      'idempotency_key': outreachId(),
                      'confirmed': true,
                    },
                  );
                  await load();
                });
              },
              icon: const Icon(Icons.send_outlined),
              label: Text(
                p['mode'] == 'local'
                    ? 'Queue test send'
                    : 'Queue approved send',
              ),
            ),
        ],
      ),
    );
  }

  Future<void> draftAction(Map draft, String kind) async {
    try {
      await showEditor(
        context,
        kind == 'approve'
            ? 'Approve reviewed outreach snapshot'
            : 'Internal outreach review',
        const [
          FieldSpec(
            'reason',
            'Review reason',
            required: true,
            type: 'multiline',
          ),
        ],
        {},
        (v) => api.request(
          '$outreachRoot/drafts/${draft['id']}/review',
          method: 'POST',
          data: {
            'action': kind,
            'expected_version': draft['record_version'],
            'reason': v['reason'],
          },
        ),
      );
      await load();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> recordEvent(String kind) async {
    await showEditor(
      context,
      kind == 'reply_received'
          ? 'Log a manually received reply'
          : kind == 'call'
          ? 'Log a call event'
          : 'Internal note',
      [
        FieldSpec(
          'contact_id',
          'Business contact',
          options: outreachOptions(data!['contacts']),
        ),
        const FieldSpec(
          'occurred_at',
          'Occurred at with UTC offset',
          required: true,
        ),
        const FieldSpec(
          'notes',
          'Factual notes / source evidence',
          required: true,
          type: 'multiline',
        ),
      ],
      {'occurred_at': DateTime.now().toUtc().toIso8601String()},
      (v) => api.request(
        '$outreachRoot/opportunities/${widget.id}/events',
        method: 'POST',
        data: {
          ...v,
          'kind': kind,
          'request_key': outreachId(),
          if (v['contact_id'] == null || v['contact_id'] == '')
            'contact_id': null,
        },
      ),
    );
    await load();
  }

  Future<void> follow() async {
    final c = await getCatalog();
    if (!mounted) return;
    await showEditor(
      context,
      'Prepare internal follow-up',
      [
        const FieldSpec('title', 'Next action', required: true),
        FieldSpec(
          'contact_id',
          'Contact',
          options: outreachOptions(data!['contacts']),
        ),
        FieldSpec(
          'assigned_to',
          'Assigned owner',
          options: outreachOptions(c['users']),
        ),
        const FieldSpec('due_at', 'Due time with UTC offset', required: true),
        const FieldSpec(
          'priority',
          'Priority',
          options: {'low': 'Low', 'normal': 'Normal', 'high': 'High'},
        ),
        const FieldSpec(
          'notes',
          'Reason and notes',
          required: true,
          type: 'multiline',
        ),
      ],
      {'assigned_to': data!['owner_id'], 'priority': 'normal'},
      (v) => api.request(
        '$outreachRoot/opportunities/${widget.id}/follow-ups',
        method: 'POST',
        data: {...v, if (v['contact_id'] == '') 'contact_id': null},
      ),
    );
    await load();
  }

  Future<void> meeting([Map? row]) async {
    final c = await getCatalog();
    if (!mounted) return;
    final contacts = await outreachSelectRecords(
      context,
      'Contact participants',
      outreachOptions(data!['contacts']),
      initial:
          (row?['participants']?['contact_ids'] as List? ??
                  data!['contact_ids'] as List)
              .cast<String>(),
    );
    if (contacts == null || !mounted) return;
    final users = await outreachSelectRecords(
      context,
      'College participants',
      outreachOptions(c['users']),
      initial:
          (row?['participants']?['user_ids'] as List? ?? [data!['owner_id']])
              .cast<String>(),
    );
    if (users == null || !mounted) return;
    final start = DateTime.now().toUtc().add(const Duration(days: 2));
    await showEditor(
      context,
      row == null ? 'Prepare internal meeting' : 'Update internal meeting',
      const [
        FieldSpec('title', 'Meeting purpose', required: true),
        FieldSpec('starts_at', 'Start time with UTC offset', required: true),
        FieldSpec('ends_at', 'End time with UTC offset', required: true),
        FieldSpec('timezone', 'Displayed IANA timezone', required: true),
        FieldSpec('location', 'Location'),
        FieldSpec('meeting_url', 'HTTPS meeting link (optional)'),
        FieldSpec(
          'status',
          'Internal meeting state',
          options: {
            'draft': 'Draft',
            'scheduled': 'Internally scheduled',
            'completed': 'Completed',
            'cancelled': 'Cancelled',
          },
        ),
        FieldSpec('notes', 'Notes', type: 'multiline'),
        FieldSpec(
          'outcome',
          'Actual meeting outcome (if recorded)',
          type: 'multiline',
        ),
      ],
      {
        'title': row?['title'] ?? 'Placement discussion',
        'starts_at': row?['starts_at'] ?? start.toIso8601String(),
        'ends_at':
            row?['ends_at'] ??
            start.add(const Duration(hours: 1)).toIso8601String(),
        'timezone': row?['timezone'] ?? 'Asia/Kolkata',
        'location': row?['location'] ?? '',
        'notes': row?['notes'] ?? '',
        'outcome': row?['outcome'] ?? '',
        'status': row?['status'] ?? 'draft',
      },
      (v) => api.request(
        '$outreachRoot/${row == null ? 'opportunities/${widget.id}/meetings' : 'meetings/${row['id']}'}',
        method: row == null ? 'POST' : 'PUT',
        data: {
          ...v,
          'contact_ids': contacts,
          'user_ids': users,
          'request_key': row?['request_key'] ?? outreachId(),
          if (v['meeting_url'] == null || v['meeting_url'] == '')
            'meeting_url': null,
          if (row != null) 'expected_version': row['record_version'],
        },
      ),
    );
    await load();
  }

  Future<void> prepareCandidates() async {
    final c = await getCatalog();
    if (!mounted) return;
    String? shortlist = data!['shortlist_id'];
    await showEditor(
      context,
      'Choose candidate shortlist',
      [
        FieldSpec(
          'shortlist_id',
          'Saved shortlist',
          required: true,
          options: outreachOptions(
            (c['shortlists'] as List)
                .where(
                  (s) =>
                      s['company_id'] == null ||
                      s['company_id'] == data!['company_id'],
                )
                .toList(),
          ),
        ),
      ],
      {'shortlist_id': shortlist},
      (v) async {
        shortlist = v['shortlist_id'];
        return {};
      },
    );
    if (shortlist == null || !mounted) return;
    final result = await api.request('$intelligenceRoot/shortlists/$shortlist');
    if (!mounted) return;
    final members = (result['members'] as List)
        .where((m) => m['member']['removed'] != true)
        .toList();
    final students = await outreachSelectRecords(
      context,
      'Review exact included students',
      {
        for (final m in members)
          '${m['result']['student_id']}':
              '${m['result']['snapshot']['name']} · ${intelligenceOutcomes[m['result']['outcome']]}${m['member']['override_reason'] != null ? ' · officer override recorded' : ''}',
      },
      initial: [for (final m in members) '${m['result']['student_id']}'],
    );
    if (students == null || !mounted) return;
    final fields = await outreachSelectRecords(
      context,
      'Choose exact candidate fields',
      const {
        'name': 'Student name',
        'student_id': 'Internal student reference',
        'department': 'Branch',
        'graduation_year': 'Graduation year',
        'degree_cgpa': 'Recorded degree CGPA',
        'degree_percentage': 'Configured/native degree percentage',
        'skills': 'Recorded relevant skill names',
        'outcome': 'Calculated eligibility',
        'alignment': 'Skill alignment index',
      },
      initial: [
        'name',
        'department',
        'graduation_year',
        'outcome',
        'alignment',
      ],
    );
    if (fields == null || !mounted) return;
    final response = await api.request(
      '$outreachRoot/opportunities/${widget.id}/submissions',
      method: 'POST',
      data: {
        'shortlist_id': shortlist,
        'student_ids': students,
        'fields': fields,
      },
    );
    await load();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => OutreachSubmissionDialog(id: response['id']),
    );
    await load();
  }

  Future<void> handoff() async {
    if (data!['drive_id'] != null) {
      context.go('/drives/${data!['drive_id']}');
      return;
    }
    final now = DateTime.now().toUtc();
    await showEditor(
      context,
      'Review recruitment drive handoff',
      const [
        FieldSpec('title', 'Drive title', required: true),
        FieldSpec(
          'application_start',
          'Application opens with UTC offset',
          required: true,
        ),
        FieldSpec(
          'application_end',
          'Application closes with UTC offset',
          required: true,
        ),
        FieldSpec(
          'scheduled_at',
          'Proposed drive date/time with UTC offset',
          required: true,
        ),
        FieldSpec(
          'mode',
          'Mode',
          options: {
            'on_campus': 'On campus',
            'off_campus': 'Off campus',
            'online': 'Online',
            'hybrid': 'Hybrid',
          },
        ),
        FieldSpec('venue', 'Venue'),
        FieldSpec(
          'internal_notes',
          'Internal handoff notes',
          type: 'multiline',
        ),
      ],
      {
        'title': '${data!['company_name']} recruitment drive',
        'application_start': now.toIso8601String(),
        'application_end': now.add(const Duration(days: 7)).toIso8601String(),
        'scheduled_at': now.add(const Duration(days: 10)).toIso8601String(),
        'mode': 'on_campus',
        'internal_notes':
            'From outreach opportunity ${data!['title']}. Approved requirement and shortlist links are retained.',
      },
      (v) => api.request(
        '$outreachRoot/opportunities/${widget.id}/drive',
        method: 'POST',
        data: {
          'expected_version': data!['record_version'],
          'drive': {
            'company_id': data!['company_id'],
            'coordinator_id': data!['owner_id'],
            'relationship_owner_id': data!['owner_id'],
            if ((data!['contact_ids'] as List).isNotEmpty)
              'hr_contact_id': data!['contact_ids'][0],
            ...v,
          },
        },
      ),
    );
    await load();
  }

  Future<void> editOpportunity() async {
    final c = await getCatalog();
    if (!mounted) return;
    await showEditor(
      context,
      'Edit outreach opportunity',
      [
        const FieldSpec('title', 'Opportunity title', required: true),
        FieldSpec('owner_id', 'Owner', options: outreachOptions(c['users'])),
        const FieldSpec('next_action', 'Next action'),
        const FieldSpec('due_at', 'Next action due', type: 'datetime'),
        const FieldSpec('notes', 'Notes', type: 'multiline'),
      ],
      Map<String, dynamic>.from(data!),
      (v) => api.request(
        '$outreachRoot/opportunities/${widget.id}',
        method: 'PUT',
        data: {
          for (final key in [
            'company_id',
            'title',
            'requirement_id',
            'shortlist_id',
            'owner_id',
            'next_action',
            'due_at',
            'notes',
            'contact_ids',
          ])
            key: data![key],
          ...v,
          'expected_version': data!['record_version'],
          'acknowledge_duplicate': true,
        },
      ),
    );
    await load();
  }

  Future<void> editLinks() async {
    final c = await getCatalog();
    if (!mounted) return;
    final selected = await outreachSelectRecords(
      context,
      'Linked business contacts',
      outreachOptions(
        (c['contacts'] as List)
            .where((c) => c['company_id'] == data!['company_id'])
            .toList(),
      ),
      initial: (data!['contact_ids'] as List).cast<String>(),
    );
    if (selected == null) return;
    await api.request(
      '$outreachRoot/opportunities/${widget.id}',
      method: 'PUT',
      data: {
        for (final key in [
          'company_id',
          'title',
          'requirement_id',
          'shortlist_id',
          'owner_id',
          'next_action',
          'due_at',
          'notes',
        ])
          key: data![key],
        'contact_ids': selected,
        'expected_version': data!['record_version'],
        'acknowledge_duplicate': true,
      },
    );
    await load();
  }

  @override
  Widget build(BuildContext context) {
    if (!canUseOutreach) {
      return const Center(
        child: Text('Authorized placement staff access required.'),
      );
    }
    if (data == null) {
      return PageContent(
        children: [
          if (error != null) Text(error!) else const LinearProgressIndicator(),
        ],
      );
    }
    final op = data!;
    final initialTab =
        {
          'communications': 1,
          'tasks': 2,
          'meetings': 3,
          'candidates': 4,
          'outcomes': 5,
        }[widget.tab] ??
        0;
    return DefaultTabController(
      length: 6,
      initialIndex: initialTab,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Heading(
                  '${op['demo'] == true ? 'DEMO · ' : ''}${op['title']}',
                  '${op['company_name']} · ${fieldLabel(op['stage'])} · owner ${op['owner_name']}',
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    TextButton(
                      onPressed: () => context.go('/placement/outreach'),
                      child: const Text('Outreach Workspace'),
                    ),
                    TextButton(
                      onPressed: () =>
                          context.go('/companies/${op['company_id']}'),
                      child: const Text('Company'),
                    ),
                    if (api.can('companies.write'))
                      OutlinedButton(
                        onPressed: stage,
                        child: const Text('Record stage'),
                      ),
                    if (api.can('companies.write'))
                      FilledButton.icon(
                        onPressed: () => compose(),
                        icon: const Icon(Icons.edit_outlined),
                        label: const Text('Prepare Outreach'),
                      ),
                    TextButton(
                      onPressed: () => watchPlacementRecord(
                        context,
                        'company',
                        op['company_id'],
                      ),
                      child: const Text('Watch Company'),
                    ),
                  ],
                ),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (busy) const LinearProgressIndicator(),
              ],
            ),
          ),
          const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Overview & People'),
              Tab(text: 'Communications'),
              Tab(text: 'Follow-ups'),
              Tab(text: 'Meetings'),
              Tab(text: 'Candidates'),
              Tab(text: 'Drive & Outcomes'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                PageContent(
                  children: [
                    Text('${op['actual_events_notice']}'),
                    Panel(
                      'Next action',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${op['next_action'] == '' ? 'Choose a next action' : op['next_action']} · due ${localTime(op['due_at'])}',
                          ),
                          Text('${op['notes']}'),
                          if (op['closure_reason'] != null)
                            Text('Closure: ${op['closure_reason']}'),
                        ],
                      ),
                    ),
                    Panel(
                      'Business contacts',
                      child: Column(
                        children: [
                          for (final c in op['contacts'])
                            ListTile(
                              title: Text('${c['full_name']}'),
                              subtitle: Text(
                                '${c['official_email'] ?? 'Official email missing'} · ${c['do_not_contact'] == true ? 'DO NOT CONTACT' : c['contact_status']}',
                              ),
                              trailing: api.can('outreach.approve')
                                  ? TextButton(
                                      onPressed: () => action(() async {
                                        await showEditor(
                                          context,
                                          'Do-not-contact control',
                                          const [
                                            FieldSpec(
                                              'reason',
                                              'Reason',
                                              required: true,
                                              type: 'multiline',
                                            ),
                                          ],
                                          {},
                                          (v) => api.request(
                                            '$outreachRoot/contacts/${c['id']}/suppression',
                                            method: 'POST',
                                            data: {
                                              'do_not_contact':
                                                  c['do_not_contact'] != true,
                                              'reason': v['reason'],
                                            },
                                          ),
                                        );
                                        await load();
                                      }),
                                      child: Text(
                                        c['do_not_contact'] == true
                                            ? 'Release suppression'
                                            : 'Do not contact',
                                      ),
                                    )
                                  : null,
                            ),
                          if (api.can('companies.write'))
                            TextButton(
                              onPressed: () => action(editOpportunity),
                              child: const Text('Edit opportunity'),
                            ),
                          if (api.can('companies.write'))
                            TextButton(
                              onPressed: () => action(editLinks),
                              child: const Text('Edit linked contacts'),
                            ),
                        ],
                      ),
                    ),
                    Panel(
                      'Discovery attribution',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'First recorded source: ${op['attribution']['first_source']}',
                          ),
                          Text('${op['attribution']['notice']}'),
                          for (final source
                              in op['current_sources'] ??
                                  op['attribution']['sources'] ??
                                  [])
                            ListTile(
                              title: Text(
                                '${source['provider']} · ${localTime(source['observed_at'])}',
                              ),
                              onTap: source['url'] == null
                                  ? null
                                  : () => discoveryOpenUrl(
                                      context,
                                      source['url'],
                                    ),
                            ),
                        ],
                      ),
                    ),
                    if ((op['duplicate_outreach_warnings'] as List).isNotEmpty)
                      Panel(
                        'Coordinate recent outreach',
                        child: Column(
                          children: [
                            for (final warning
                                in op['duplicate_outreach_warnings'])
                              Text(
                                '${warning['event']} · ${localTime(warning['at'])} · ${warning['warning']}',
                              ),
                          ],
                        ),
                      ),
                    for (final e in op['history'])
                      ListTile(
                        title: Text(
                          '${fieldLabel(e['event_type'])} · ${localTime(e['occurred_at'])}',
                        ),
                        subtitle: Text('${e['notes']}'),
                      ),
                  ],
                ),
                PageContent(
                  children: [
                    const Text(
                      'Local test capture, SMTP acceptance, delivery, bounce and replies are distinct. Mailbox synchronization is unavailable; log received replies manually.',
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (api.can('companies.write')) ...[
                          TextButton(
                            onPressed: () => recordEvent('reply_received'),
                            child: const Text('Log Reply Received (manual)'),
                          ),
                          TextButton(
                            onPressed: () => recordEvent('call'),
                            child: const Text('Log Call'),
                          ),
                          TextButton(
                            onPressed: () => recordEvent('note'),
                            child: const Text('Add Note'),
                          ),
                        ],
                      ],
                    ),
                    for (final draft in op['drafts'])
                      Panel(
                        '${fieldLabel(draft['purpose'])} · ${draft['status']} · version ${draft['record_version']}',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${draft['subject']}'),
                            outreachRichPreview(context, draft['body']),
                            Wrap(
                              spacing: 8,
                              children: [
                                if (api.can('companies.write'))
                                  TextButton(
                                    onPressed: () => compose(Map.from(draft)),
                                    child: const Text('Edit draft'),
                                  ),
                                TextButton(
                                  onPressed: () => action(
                                    () => reviewDraft(Map.from(draft)),
                                  ),
                                  child: const Text('Preview / review / send'),
                                ),
                                if (api.can('outreach.send'))
                                  TextButton(
                                    onPressed: () => action(() async {
                                      final r = await api.request(
                                        '$outreachRoot/drafts/${draft['id']}/cancel',
                                        method: 'POST',
                                        data: {},
                                      );
                                      if (context.mounted) {
                                        toast(
                                          context,
                                          '${r['cancelled']} unsent messages cancelled',
                                        );
                                      }
                                      await load();
                                    }),
                                    child: const Text('Cancel unsent'),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    for (final message in op['messages'])
                      Panel(
                        '${message['mode'] == 'local' ? 'TEST · ' : ''}${message['status']}',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('${message['subject']}'),
                            Text(
                              'Intended recipient: ${message['recipient']?['email'] ?? 'Unavailable'}',
                            ),
                            Text(
                              'Attempts ${message['attempts']} · ${localTime(message['updated_at'])}',
                            ),
                            if (message['provider_id'] != null)
                              Text(
                                'Provider/test reference: ${message['provider_id']}',
                              ),
                            if (message['error_code'] != null)
                              Text(
                                'Action needed: ${fieldLabel(message['error_code'])}',
                              ),
                            if (message['status'] == 'failed' &&
                                (message['attempts'] as num) < 3 &&
                                api.can('outreach.send'))
                              TextButton(
                                onPressed: () => action(() async {
                                  await api.request(
                                    '/v1/communications/deliveries/${message['id']}/retry',
                                    method: 'POST',
                                    data: {},
                                  );
                                  await load();
                                }),
                                child: const Text('Retry confirmed failure'),
                              ),
                            if (message['status'] == 'reconciliation_required')
                              const Text(
                                'Submission outcome is unknown. Review server/provider evidence before creating another message; automatic retry is blocked.',
                              ),
                            for (final a in message['attachments'])
                              Text(
                                'Attachment: ${a['filename']} · ${a['bytes']} bytes',
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
                PageContent(
                  children: [
                    if (api.can('companies.write'))
                      FilledButton.icon(
                        onPressed: () => action(follow),
                        icon: const Icon(Icons.task_alt),
                        label: const Text('Create follow-up'),
                      ),
                    const Text(
                      'Internal tasks and reminders never send external follow-ups automatically.',
                    ),
                    for (final row in op['follow_ups'])
                      ListTile(
                        title: Text('${row['title']} · ${row['status']}'),
                        subtitle: Text(
                          '${localTime(row['due_at'])} · ${row['priority']}\n${row['notes']}',
                        ),
                      ),
                    TextButton(
                      onPressed: () => context.go('/placement/follow-ups'),
                      child: const Text('Open follow-up queue'),
                    ),
                  ],
                ),
                PageContent(
                  children: [
                    if (api.can('companies.write'))
                      FilledButton.icon(
                        onPressed: () => action(() => meeting()),
                        icon: const Icon(Icons.event_outlined),
                        label: const Text('Schedule Meeting'),
                      ),
                    const Text(
                      'Meetings are internal calendar records. An explicit reviewed invitation draft can be sent separately. SMTP does not confirm provider calendar creation or participant acceptance.',
                    ),
                    for (final row in op['meetings'])
                      Panel(
                        '${row['title']} · ${row['status']}',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${localTime(row['starts_at'])} – ${localTime(row['ends_at'])} · ${row['timezone']}',
                            ),
                            Text(
                              '${row['location']} · ${row['invitation_state']}',
                            ),
                            Text(
                              'Notes: ${row['notes']}\nOutcome: ${row['outcome'] ?? 'Not recorded'}',
                            ),
                            Wrap(
                              spacing: 8,
                              children: [
                                if (api.can('companies.write'))
                                  TextButton(
                                    onPressed: () =>
                                        action(() => meeting(Map.from(row))),
                                    child: const Text(
                                      'Edit / reschedule / cancel',
                                    ),
                                  ),
                                if (api.can('companies.write'))
                                  TextButton(
                                    onPressed: () => compose({
                                      'purpose': 'meeting_request',
                                      'meeting_id': row['id'],
                                      'contact_ids':
                                          row['participants']['contact_ids'],
                                      'subject':
                                          '${row['status'] == 'cancelled' ? 'Meeting cancellation' : 'Meeting request'}: ${row['title']}',
                                      'body':
                                          '<p>Please review the proposed meeting for ${row['title']}. The attached invitation shows the exact participants and times. Attendance is not confirmed.</p>',
                                    }),
                                    child: const Text('Prepare invitation'),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    TextButton(
                      onPressed: () => context.go('/calendar'),
                      child: const Text('Open existing calendar'),
                    ),
                  ],
                ),
                PageContent(
                  children: [
                    if (api.can('companies.write') && api.can('students.read'))
                      FilledButton.icon(
                        onPressed: () => action(prepareCandidates),
                        icon: const Icon(Icons.fact_check_outlined),
                        label: const Text('Prepare Candidate Submission'),
                      ),
                    const Text(
                      'Only included shortlist students and recorded recruiter-sharing consent may be shared. Preview exact fields and files. No public recruiter directory or anonymous student link is created.',
                    ),
                    for (final row in op['submissions'])
                      ListTile(
                        title: Text(
                          '${row['snapshot']['rows'].length} candidates · ${row['status']}',
                        ),
                        subtitle: Text('Fields: ${row['snapshot']['fields']}'),
                        onTap: () => showDialog<void>(
                          context: context,
                          builder: (_) =>
                              OutreachSubmissionDialog(id: row['id']),
                        ),
                      ),
                  ],
                ),
                PageContent(
                  children: [
                    if (api.can('companies.write') || op['drive_id'] != null)
                      FilledButton.icon(
                        onPressed: () => action(handoff),
                        icon: const Icon(Icons.event_available_outlined),
                        label: Text(
                          op['drive_id'] == null
                              ? 'Create Recruitment Drive'
                              : 'Open linked recruitment drive',
                        ),
                      ),
                    const Text(
                      'A drive starts as a draft. Invitations, applications, eligibility, shortlist membership, interviews, offers, acceptance and joining remain separate records in the existing recruitment workflow.',
                    ),
                    if (op['requirement_id'] != null)
                      TextButton(
                        onPressed: () => context.go(
                          '/placement/requirements/${op['requirement_id']}',
                        ),
                        child: const Text(
                          'Open hiring requirement and matching',
                        ),
                      ),
                    if (op['drive_id'] != null)
                      TextButton(
                        onPressed: () => context.go(
                          '/placement/analytics?drive_id=${op['drive_id']}',
                        ),
                        child: const Text('View attributable outcomes'),
                      ),
                    const Text(
                      'Record interview attendance, offers, acceptance and joining through the linked drive. Relationship stages do not fabricate placement outcomes.',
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

class OutreachSubmissionDialog extends StatefulWidget {
  final String id;
  const OutreachSubmissionDialog({super.key, required this.id});
  @override
  State<OutreachSubmissionDialog> createState() =>
      _OutreachSubmissionDialogState();
}

class _OutreachSubmissionDialogState extends State<OutreachSubmissionDialog> {
  Map? data;
  String? error;
  Timer? timer;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final r = await api.request('$outreachRoot/submissions/${widget.id}');
      if (!mounted) return;
      setState(() => data = Map.from(r));
      if (['queued', 'processing'].contains(r['export_status'])) {
        timer ??= Timer.periodic(const Duration(seconds: 2), (_) => load());
      } else {
        timer?.cancel();
        timer = null;
      }
    } catch (e) {
      timer?.cancel();
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> act(String action) async {
    setState(() => busy = true);
    try {
      await api.request(
        '$outreachRoot/submissions/${widget.id}/$action',
        method: 'POST',
        data: {},
      );
      await load();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Exact candidate submission preview'),
    content: SizedBox(
      width: 800,
      height: MediaQuery.sizeOf(context).height * .65,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (error != null)
              Text(
                error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            if (data == null && error == null) const LinearProgressIndicator(),
            if (data != null) ...[
              Text(
                'Status ${data!['status']} · export ${data!['export_status'] ?? 'not prepared'}',
              ),
              Text(
                'Requirement version ${data!['snapshot']['requirement_version']} · ${data!['snapshot']['student_ids'].length} selected students',
              ),
              Text('Exact fields: ${data!['snapshot']['fields']}'),
              Text(
                '${data!['missing_consent_ids'].length} selected students missing recorded recruiter-sharing consent',
              ),
              const Text(
                'Government identifiers, family and health data are excluded. Resumes are not automatically attached. This private export expires after 24 hours; downloaded copies cannot be recalled.',
              ),
              if (data!['export_filename'] != null)
                Text('File: ${data!['export_filename']}'),
              for (final row in data!['snapshot']['rows'])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: SelectableText(
                    (row as Map).entries
                        .map((e) => '${fieldLabel(e.key)}: ${e.value}')
                        .join('\n'),
                  ),
                ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
      if (data != null &&
          api.can('outreach.share') &&
          api.can('matching.export')) ...[
        TextButton(
          onPressed: busy ? null : () => act('revoke'),
          child: const Text('Revoke future access'),
        ),
        FilledButton.icon(
          onPressed:
              busy ||
                  (data!['missing_consent_ids'] as List).isNotEmpty ||
                  data!['status'] == 'revoked'
              ? null
              : () => act('approve'),
          icon: const Icon(Icons.verified_outlined),
          label: const Text('Approve exact private export'),
        ),
      ],
      if (data?['export_status'] == 'ready')
        TextButton.icon(
          onPressed: () async {
            try {
              final bytes = await api.request(
                '/v1/operations/exports/${data!['export_job_id']}/download',
                responseType: ResponseType.bytes,
              );
              await saveDownload(
                List<int>.from(bytes),
                data!['export_filename'],
              );
            } catch (e) {
              if (mounted) setState(() => error = errorText(e));
            }
          },
          icon: const Icon(Icons.download),
          label: const Text('Download approved file'),
        ),
    ],
  );
}
