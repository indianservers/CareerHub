part of '../../main.dart';

const eligibilityFieldTypes = {
  'department': 'text',
  'department_id': 'text',
  'course_id': 'text',
  'specialization_id': 'text',
  'graduation_year': 'number',
  'class10_percentage': 'number',
  'class12_percentage': 'number',
  'diploma_percentage': 'number',
  'degree_cgpa': 'number',
  'degree_percentage': 'number',
  'active_backlogs': 'number',
  'historical_backlogs': 'number',
  'backlog_attempts': 'number',
  'education_gap_months': 'number',
  'skills': 'list',
  'certifications': 'list',
  'internship_months': 'number',
  'placed': 'bool',
  'previous_participation': 'number',
  'previous_rejections': 'number',
  'existing_offers': 'number',
  'accepted_offers': 'number',
  'application_count': 'number',
  'application_status': 'text',
};
const eligibilityOperators = {
  'eq': 'Equals',
  'ne': 'Not equals',
  'gt': 'Greater than',
  'gte': 'At least',
  'lt': 'Less than',
  'lte': 'At most',
  'between': 'Between',
  'in': 'In list',
  'not_in': 'Not in list',
  'contains': 'Contains',
  'exists': 'Exists',
  'not_exists': 'Does not exist',
};
Map<String, dynamic> newEligibilityCondition() => {
  'field': 'degree_cgpa',
  'operator': 'gte',
  'value': '7.0',
};
String describeRule(dynamic node, {int depth = 0}) => node['op'] != null
    ? '${'  ' * depth}${node['op'].toString().toUpperCase()}\n${(node['children'] as List).map((n) => describeRule(n, depth: depth + 1)).join('\n')}'
    : '${'  ' * depth}${fieldLabel(node['field'])} ${eligibilityOperators[node['operator']]} ${node['value'] ?? ''}';

class EligibilityBuilder extends StatefulWidget {
  final Map<String, dynamic> expression;
  final ValueChanged<Map<String, dynamic>> onChanged;
  const EligibilityBuilder({
    super.key,
    required this.expression,
    required this.onChanged,
  });
  @override
  State<EligibilityBuilder> createState() => _EligibilityBuilderState();
}

class _EligibilityBuilderState extends State<EligibilityBuilder> {
  void changed() => setState(() => widget.onChanged(widget.expression));
  @override
  Widget build(BuildContext context) => node(widget.expression, '0', null);
  Widget node(Map<String, dynamic> item, String path, VoidCallback? remove) {
    if (item.containsKey('op')) {
      final children = item['children'] as List;
      return Container(
        padding: const EdgeInsets.all(14),
        margin: const EdgeInsets.only(bottom: 10),
        decoration: BoxDecoration(
          color: const Color(0xFFF6F8FE),
          border: Border.all(color: const Color(0xFFDCE5FA)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: 200,
                  child: DropdownButtonFormField<String>(
                    initialValue: item['op'],
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Match group'),
                    items: const [
                      DropdownMenuItem(
                        value: 'and',
                        child: Text('ALL conditions · AND'),
                      ),
                      DropdownMenuItem(
                        value: 'or',
                        child: Text('ANY condition · OR'),
                      ),
                    ],
                    onChanged: (v) {
                      item['op'] = v;
                      changed();
                    },
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    children.add(newEligibilityCondition());
                    changed();
                  },
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Condition'),
                ),
                TextButton.icon(
                  onPressed: () {
                    children.add({
                      'op': 'or',
                      'children': [newEligibilityCondition()],
                    });
                    changed();
                  },
                  icon: const Icon(Icons.account_tree_outlined, size: 16),
                  label: const Text('Nested group'),
                ),
                if (remove != null)
                  IconButton(
                    tooltip: 'Remove group',
                    onPressed: remove,
                    icon: const Icon(Icons.close, size: 18),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: children.length,
              onReorderItem: (from, to) {
                final child = children.removeAt(from);
                children.insert(to, child);
                changed();
              },
              itemBuilder: (context, index) => Row(
                key: ValueKey(identityHashCode(children[index])),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ReorderableDragStartListener(
                    index: index,
                    child: const Padding(
                      padding: EdgeInsets.only(top: 20, right: 6),
                      child: Icon(Icons.drag_indicator, color: muted, size: 20),
                    ),
                  ),
                  Expanded(
                    child: node(
                      children[index] as Map<String, dynamic>,
                      '$path.$index',
                      children.length > 1
                          ? () {
                              children.removeAt(index);
                              changed();
                            }
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final field = item['field'] as String;
    final operator = item['operator'] as String;
    final kind = eligibilityFieldTypes[field];
    final operators = eligibilityOperators.keys.where(
      (op) => kind == 'number'
          ? op != 'contains'
          : kind == 'bool'
          ? ['eq', 'ne', 'exists', 'not_exists'].contains(op)
          : !['gt', 'gte', 'lt', 'lte', 'between'].contains(op),
    );
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 210,
              child: DropdownButtonFormField<String>(
                initialValue: field,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Student field'),
                items: eligibilityFieldTypes.keys
                    .map(
                      (key) => DropdownMenuItem(
                        value: key,
                        child: Text(
                          fieldLabel(key),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  item['field'] = v;
                  item['operator'] = 'eq';
                  item['value'] = eligibilityFieldTypes[v] == 'bool'
                      ? false
                      : '';
                  changed();
                },
              ),
            ),
            SizedBox(
              width: 165,
              child: DropdownButtonFormField<String>(
                key: ValueKey('$path:$field:$operator'),
                initialValue: operators.contains(operator) ? operator : 'eq',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Comparison'),
                items: operators
                    .map(
                      (key) => DropdownMenuItem(
                        value: key,
                        child: Text(eligibilityOperators[key]!),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  item['operator'] = v;
                  if (['exists', 'not_exists'].contains(v)) {
                    item.remove('value');
                  } else {
                    item['value'] = '';
                  }
                  changed();
                },
              ),
            ),
            if (!['exists', 'not_exists'].contains(operator))
              SizedBox(
                width: 220,
                child: kind == 'bool'
                    ? DropdownButtonFormField<bool>(
                        initialValue: item['value'] is bool
                            ? item['value']
                            : false,
                        decoration: const InputDecoration(labelText: 'Placed'),
                        items: const [
                          DropdownMenuItem(value: true, child: Text('Yes')),
                          DropdownMenuItem(value: false, child: Text('No')),
                        ],
                        onChanged: (v) {
                          item['value'] = v;
                          changed();
                        },
                      )
                    : TextFormField(
                        key: ValueKey('$path:$field:$operator:value'),
                        initialValue: item['value'] is List
                            ? (item['value'] as List).join(', ')
                            : '${item['value'] ?? ''}',
                        decoration: InputDecoration(
                          labelText:
                              ['in', 'not_in', 'between'].contains(operator) ||
                                  kind == 'list'
                              ? 'Values (comma separated)'
                              : 'Value',
                        ),
                        onChanged: (v) {
                          item['value'] =
                              ['in', 'not_in', 'between'].contains(operator) ||
                                  (kind == 'list' && operator == 'contains')
                              ? v
                                    .split(',')
                                    .map((s) => s.trim())
                                    .where((s) => s.isNotEmpty)
                                    .toList()
                              : v;
                          widget.onChanged(widget.expression);
                        },
                      ),
              ),
            if (remove != null)
              IconButton(
                tooltip: 'Remove condition',
                onPressed: remove,
                icon: const Icon(Icons.delete_outline, size: 18),
              ),
          ],
        ),
      ),
    );
  }
}

class CriteriaDirectory extends StatelessWidget {
  const CriteriaDirectory({super.key});
  @override
  Widget build(BuildContext context) => Remote(
    path: '$operationsRoot/rule-sets',
    builder: (data, reload) => PageContent(
      children: [
        Heading(
          'Eligibility criteria & templates',
          'Deterministic, versioned conditions with explicit verification requirements.',
          action: FilledButton.icon(
            onPressed: () async {
              final expression = {
                'op': 'and',
                'children': [newEligibilityCondition()],
              };
              if (await showEditor(
                context,
                'Create eligibility template',
                const [FieldSpec('name', 'Template name', required: true)],
                {},
                (values) => api.request(
                  '$operationsRoot/rule-sets',
                  method: 'POST',
                  data: {
                    'name': values['name'],
                    'is_template': true,
                    'expression': expression,
                  },
                ),
              )) {
                reload();
              }
            },
            icon: const Icon(Icons.add),
            label: const Text('New template'),
          ),
        ),
        Panel(
          'Rule sets',
          child: Column(
            children: [
              if ((data['items'] as List).isEmpty)
                const Empty(
                  'No criteria yet',
                  'Creating a drive role produces a versioned rule set from the job requirements.',
                ),
              for (final row in data['items'])
                ListTile(
                  leading: Icon(
                    row['is_template'] ? Icons.bookmark_outline : Icons.rule,
                  ),
                  title: Text(row['name']),
                  subtitle: Text(
                    row['is_template']
                        ? (row['archived_at'] != null
                              ? 'Archived template · open to restore'
                              : 'Reusable company / institution template')
                        : 'Recruitment job-role criteria',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => context.go('/criteria/${row['id']}'),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class LegacyCriteriaPage extends StatefulWidget {
  final String id;
  const LegacyCriteriaPage({super.key, required this.id});
  @override
  State<LegacyCriteriaPage> createState() => _CriteriaPageState();
}

class _CriteriaPageState extends State<LegacyCriteriaPage> {
  Map<String, dynamic>? expression;
  String? selected;
  int revision = 0;
  bool busy = false;
  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey(revision),
    path: '$operationsRoot/rule-sets/${widget.id}/versions',
    builder: (data, _) {
      final versions = data['items'] as List;
      if (versions.isEmpty) {
        return const Empty(
          'No criteria versions',
          'Create a rule version before evaluation.',
        );
      }
      expression ??= Map<String, dynamic>.from(
        jsonDecode(jsonEncode(versions.first['expression'])),
      );
      selected ??= versions.first['id'];
      final current = versions.firstWhere(
        (v) => v['id'] == selected,
        orElse: () => versions.first,
      );
      return PageContent(
        children: [
          Heading(
            'Visual eligibility builder',
            'Drag to reorder conditions. Nest AND / OR groups. Every save creates a new version.',
            action: TextButton(
              onPressed: () => context.go('/criteria'),
              child: const Text('All criteria'),
            ),
          ),
          Panel(
            'Version history',
            child: Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Author: ${current['author_name'] ?? 'Legacy record'} · ${current['created_at']}',
                ),
                SizedBox(
                  width: 250,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey(selected),
                    initialValue: selected,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Inspect criteria version',
                    ),
                    items: versions
                        .map(
                          (v) => DropdownMenuItem(
                            value: v['id'] as String,
                            child: Text(
                              'Version ${v['version']} · ${v['draft'] == true ? 'Draft' : 'Finalized'}',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() {
                      selected = v;
                      expression = Map<String, dynamic>.from(
                        jsonDecode(
                          jsonEncode(
                            versions.firstWhere(
                              (r) => r['id'] == v,
                            )['expression'],
                          ),
                        ),
                      );
                    }),
                  ),
                ),
                OutlinedButton(
                  onPressed: versions.length < 2
                      ? null
                      : () => showDialog(
                          context: context,
                          builder: (c) => AlertDialog(
                            title: const Text('Criteria version comparison'),
                            content: SizedBox(
                              width: 700,
                              child: SingleChildScrollView(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Version ${versions[1]['version']}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    SelectableText(
                                      describeRule(versions[1]['expression']),
                                    ),
                                    const Divider(),
                                    Text(
                                      'Version ${versions.first['version']}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    SelectableText(
                                      describeRule(
                                        versions.first['expression'],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(c),
                                child: const Text('Close'),
                              ),
                            ],
                          ),
                        ),
                  child: const Text('Compare latest versions'),
                ),
                OutlinedButton(
                  onPressed: busy
                      ? null
                      : () async {
                          await save({'restore_version_id': selected});
                        },
                  child: const Text('Restore as new version'),
                ),
                TextButton(
                  onPressed: () => cloneTemplate(current),
                  child: const Text('Save as template'),
                ),
                if (data['rule_set']?['is_template'] == true)
                  TextButton(
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: const Text('Archive or restore template'),
                          content: const Text(
                            'Archiving hides reusable templates from pickers and locks new versions. Existing snapshots remain available.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(c, true),
                              child: const Text('Archive'),
                            ),
                            TextButton(
                              onPressed: () => Navigator.pop(c, false),
                              child: const Text('Restore'),
                            ),
                          ],
                        ),
                      );
                      if (ok != null && context.mounted) {
                        try {
                          await api.request(
                            '$operationsRoot/rule-sets/${widget.id}/archive',
                            method: 'POST',
                            data: {'archived': ok},
                          );
                          if (context.mounted) {
                            toast(context, 'Template updated.');
                          }
                        } catch (e) {
                          if (context.mounted) toast(context, errorText(e));
                        }
                      }
                    },
                    child: const Text('Archive / restore template'),
                  ),
                TextButton(
                  onPressed: loadTemplate,
                  child: const Text('Load template'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          EligibilityStudio(
            ruleSetId: widget.id,
            baselineId: selected!,
            key: ValueKey('builder:$selected:$revision'),
            expression: expression!,
            onChanged: (v) => expression = v,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => save({'expression': expression, 'draft': true}),
                child: const Text('Save draft version'),
              ),
              FilledButton.icon(
                onPressed: busy
                    ? null
                    : () => save({'expression': expression, 'draft': false}),
                icon: const Icon(Icons.save_outlined),
                label: Text(busy ? 'Saving…' : 'Finalize new version'),
              ),
              if (current['draft'] != true)
                FilledButton.tonalIcon(
                  onPressed: busy
                      ? null
                      : () async {
                          setState(() => busy = true);
                          try {
                            final response = await api.request(
                              '$operationsRoot/rule-versions/${current['id']}/evaluate',
                              method: 'POST',
                              data: {},
                            );
                            if (context.mounted) {
                              toast(
                                context,
                                '${response['counts']['eligible']} eligible · ${response['counts']['pending']} verification pending',
                              );
                              context.go('/eligibility/${current['id']}');
                            }
                          } catch (e) {
                            if (context.mounted) {
                              toast(context, errorText(e));
                            }
                          } finally {
                            if (mounted) {
                              setState(() => busy = false);
                            }
                          }
                        },
                  icon: const Icon(Icons.people_outline),
                  label: const Text('Calculate eligible students'),
                ),
            ],
          ),
          const SizedBox(height: 20),
          const Text(
            'Previously finalized shortlists retain their original criteria version and student snapshots. Changing rules does not rewrite them.',
            style: TextStyle(color: muted, height: 1.6),
          ),
        ],
      );
    },
  );
  Future<void> save(Map<String, dynamic> payload) async {
    setState(() => busy = true);
    try {
      final row = await api.request(
        '$operationsRoot/rule-sets/${widget.id}/versions',
        method: 'POST',
        data: payload,
      );
      if (mounted) {
        setState(() {
          selected = row['id'];
          expression = Map<String, dynamic>.from(
            jsonDecode(jsonEncode(row['expression'])),
          );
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

  Future<void> cloneTemplate(dynamic current) async {
    await showEditor(
      context,
      'Save reusable eligibility template',
      const [FieldSpec('name', 'Template name', required: true)],
      {},
      (values) => api.request(
        '$operationsRoot/rule-sets/${widget.id}/clone',
        method: 'POST',
        data: {
          'name': values['name'],
          'version_id': current['id'],
          'expression': expression,
        },
      ),
    );
  }

  Future<void> loadTemplate() async {
    try {
      final data = await api.request('$operationsRoot/rule-sets');
      if (!mounted) {
        return;
      }
      final id = await showDialog<String>(
        context: context,
        builder: (c) => SimpleDialog(
          title: const Text('Choose template'),
          children: [
            for (final row in data['items'])
              if (row['is_template'] == true && row['archived_at'] == null)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(c, row['id']),
                  child: Text(row['name']),
                ),
          ],
        ),
      );
      if (id == null) {
        return;
      }
      final versions = await api.request(
        '$operationsRoot/rule-sets/$id/versions',
      );
      if (mounted && (versions['items'] as List).isNotEmpty) {
        setState(
          () => expression = Map<String, dynamic>.from(
            jsonDecode(jsonEncode(versions['items'][0]['expression'])),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        toast(context, errorText(e));
      }
    }
  }
}

class EligibleStudentsPage extends StatefulWidget {
  final String id;
  const EligibleStudentsPage({super.key, required this.id});
  @override
  State<EligibleStudentsPage> createState() => _EligibleStudentsPageState();
}

class _EligibleStudentsPageState extends State<EligibleStudentsPage> {
  bool advancedEnabled = false;
  Map<String, dynamic> advancedExpression = {
    'field': 'degree_cgpa',
    'operator': 'exists',
  };
  final visibleColumns = <String>{
    'department',
    'class10_percentage',
    'class12_percentage',
    'degree_cgpa',
    'active_backlogs',
    'historical_backlogs',
  };
  String outcome = 'eligible',
      q = '',
      department = '',
      batch = '',
      sort = 'name';
  int page = 1;
  final selected = <String>{};
  bool allMatching = false;
  Timer? debounce;
  @override
  void dispose() {
    debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Remote(
    path:
        '$operationsRoot/rule-versions/${widget.id}/students?${Uri(queryParameters: {'outcome': outcome, 'q': q, 'department': department, 'batch': batch, 'sort': sort, 'page': '$page', if (advancedEnabled) 'filter': jsonEncode(advancedExpression)}).query}',
    builder: (data, reload) => PageContent(
      children: [
        Heading(
          'Eligible students',
          'Versioned evaluations with exact eligibility reasons.',
          action: OutlinedButton.icon(
            onPressed: () async {
              await operationAction(
                context,
                '/rule-versions/${widget.id}/evaluate',
                reload: reload,
              );
            },
            icon: const Icon(Icons.refresh),
            label: const Text('Re-evaluate'),
          ),
        ),
        Panel(
          'Filter & select',
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final status in ['', 'eligible', 'ineligible', 'pending'])
                ChoiceChip(
                  label: Text(
                    status.isEmpty ? 'All results' : fieldLabel(status),
                  ),
                  selected: outcome == status,
                  onSelected: (_) => setState(() {
                    outcome = status;
                    page = 1;
                  }),
                ),
              SizedBox(
                width: 240,
                child: TextField(
                  decoration: const InputDecoration(
                    labelText: 'Name or roll number',
                    prefixIcon: Icon(Icons.search),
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
                width: 140,
                child: TextField(
                  decoration: const InputDecoration(
                    labelText: 'Department code',
                  ),
                  onSubmitted: (v) => setState(() => department = v),
                ),
              ),
              SizedBox(
                width: 140,
                child: TextField(
                  decoration: const InputDecoration(
                    labelText: 'Graduation year',
                  ),
                  onSubmitted: (v) => setState(() => batch = v),
                ),
              ),
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<String>(
                  initialValue: sort.split(',').first.replaceFirst('-', ''),
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Sort'),
                  items: ['name', 'roll_number', 'department', 'degree_cgpa']
                      .map(
                        (v) => DropdownMenuItem(
                          value: v,
                          child: Text(fieldLabel(v)),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => sort = v!),
                ),
              ),
              FilterChip(
                label: const Text('Select all matching eligible'),
                selected: allMatching,
                onSelected: (v) => setState(() => allMatching = v),
              ),
              TextButton(
                onPressed: () async {
                  await showEditor(
                    context,
                    'Save eligibility view',
                    const [FieldSpec('name', 'View name', required: true)],
                    {},
                    (values) => api.request(
                      '$operationsRoot/eligibility-views',
                      method: 'POST',
                      data: {
                        'name': values['name'],
                        'rule_version_id': widget.id,
                        'filters': {
                          'q': q,
                          'department': department,
                          'batch': batch,
                          'outcome': outcome,
                          'sort': sort,
                          if (advancedEnabled) 'expression': advancedExpression,
                          'columns': visibleColumns.toList(),
                        },
                      },
                    ),
                  );
                },
                child: const Text('Save view'),
              ),
              TextButton(
                onPressed: () async {
                  final result = await api.request(
                    '$operationsRoot/eligibility-views?rule_version_id=${widget.id}',
                  );
                  if (!context.mounted) return;
                  await showDialog<void>(
                    context: context,
                    builder: (c) => SimpleDialog(
                      title: const Text('Saved eligibility views'),
                      children: [
                        for (final row in result['items'])
                          SimpleDialogOption(
                            child: Text(row['name']),
                            onPressed: () {
                              final filters = row['filters'];
                              setState(() {
                                q = filters['q'] ?? '';
                                department = filters['department'] ?? '';
                                batch = filters['batch'] ?? '';
                                outcome = filters['outcome'] ?? 'eligible';
                                sort = filters['sort'] ?? 'name';
                                advancedEnabled = filters['expression'] != null;
                                if (advancedEnabled) {
                                  advancedExpression =
                                      Map<String, dynamic>.from(
                                        filters['expression'],
                                      );
                                }
                                if (filters['columns'] != null) {
                                  visibleColumns.clear();
                                  visibleColumns.addAll(
                                    List<String>.from(filters['columns']),
                                  );
                                }
                                page = 1;
                                selected.clear();
                                allMatching = false;
                              });
                              Navigator.pop(c);
                            },
                          ),
                        if ((result['items'] as List).isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Text('No saved views yet.'),
                          ),
                      ],
                    ),
                  );
                },
                child: const Text('Load view'),
              ),
              TextButton(
                onPressed: selected.length < 2
                    ? null
                    : () => compare(data['items']),
                child: Text('Compare ${selected.length}'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Panel(
          'Advanced student filters & columns',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Use visual AND / OR filters'),
                subtitle: const Text(
                  'Filter persisted eligibility facts without loading the full student list.',
                ),
                value: advancedEnabled,
                onChanged: (value) => setState(() {
                  advancedEnabled = value;
                  page = 1;
                  selected.clear();
                  allMatching = false;
                }),
              ),
              if (advancedEnabled)
                EligibilityBuilder(
                  expression: advancedExpression,
                  onChanged: (value) => setState(() {
                    advancedExpression = value;
                    page = 1;
                    selected.clear();
                    allMatching = false;
                  }),
                ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final field in [
                    'department',
                    'class10_percentage',
                    'class12_percentage',
                    'diploma_percentage',
                    'degree_cgpa',
                    'degree_percentage',
                    'active_backlogs',
                    'historical_backlogs',
                    'skills',
                    'certifications',
                    'existing_offers',
                    'application_status',
                  ])
                    FilterChip(
                      label: Text(fieldLabel(field)),
                      selected: visibleColumns.contains(field),
                      onSelected: (value) => setState(() {
                        value
                            ? visibleColumns.add(field)
                            : visibleColumns.remove(field);
                      }),
                    ),
                  FilterChip(
                    label: const Text('Primary sort descending'),
                    selected: sort.startsWith('-'),
                    onSelected: (value) => setState(
                      () =>
                          sort = value ? '-$sort' : sort.replaceFirst('-', ''),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: 260,
                child: DropdownButtonFormField<String>(
                  initialValue: sort.contains(',') ? sort.split(',').last : '',
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Secondary sort',
                  ),
                  items:
                      [
                            '',
                            'name',
                            'roll_number',
                            'department',
                            'degree_cgpa',
                            'class10_percentage',
                            'class12_percentage',
                          ]
                          .map(
                            (field) => DropdownMenuItem(
                              value: field,
                              child: Text(
                                field.isEmpty
                                    ? 'No secondary sort'
                                    : fieldLabel(field),
                              ),
                            ),
                          )
                          .toList(),
                  onChanged: (value) => setState(
                    () => sort =
                        '${sort.split(',').first}${value == '' ? '' : ',$value'}',
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            FilledButton.icon(
              onPressed: selected.isNotEmpty || allMatching
                  ? () => shortlist(data)
                  : null,
              icon: const Icon(Icons.checklist),
              label: Text(
                allMatching
                    ? 'Save all matching eligible'
                    : 'Save shortlist (${selected.length})',
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => context.go(
                '/exports?${Uri(queryParameters: {'rule': widget.id, 'students': allMatching ? '' : selected.join(','), 'q': q, 'department': department, 'batch': batch, if (advancedEnabled) 'filter': jsonEncode(advancedExpression)}).query}',
              ),
              icon: const Icon(Icons.download),
              label: const Text('Export builder'),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Panel(
          'Evaluations · ${data['total']}',
          child: Column(
            children: [
              if ((data['items'] as List).isEmpty)
                const Empty(
                  'No matching evaluations',
                  'Calculate this rule version or adjust the filters.',
                ),
              if (MediaQuery.sizeOf(context).width >= 1000)
                EligibilityGrid(
                  rows: List<dynamic>.from(data['items']),
                  columns: visibleColumns.toList(),
                  selected: selected,
                  onSelect: (id, value) => setState(() {
                    value ? selected.add(id) : selected.remove(id);
                  }),
                  onSort: (field) => setState(() {
                    sort = sort == field ? '-$field' : field;
                    page = 1;
                  }),
                ),
              if (MediaQuery.sizeOf(context).width < 1000)
                for (final row in data['items'])
                  ExpansionTile(
                    leading: Checkbox(
                      value: selected.contains(row['student_id']),
                      onChanged: row['outcome'] == 'eligible'
                          ? (v) => setState(() {
                              v == true
                                  ? selected.add(row['student_id'])
                                  : selected.remove(row['student_id']);
                            })
                          : null,
                    ),
                    title: Text(
                      '${row['facts']['name']} · ${row['facts']['roll_number']}',
                    ),
                    subtitle: Text(
                      '${row['facts']['department'] ?? 'Department unknown'} · CGPA ${row['facts']['degree_cgpa'] ?? 'Pending'} · Backlogs ${row['facts']['active_backlogs'] ?? 'Pending'}',
                    ),
                    trailing: Status(
                      row['outcome'] == 'pending'
                          ? 'Data incomplete'
                          : row['outcome'],
                    ),
                    childrenPadding: const EdgeInsets.all(18),
                    children: [
                      Wrap(
                        spacing: 20,
                        runSpacing: 16,
                        children: [
                          for (final field in [
                            'graduation_year',
                            'class10_percentage',
                            'class12_percentage',
                            'diploma_percentage',
                            'degree_cgpa',
                            'active_backlogs',
                            'historical_backlogs',
                            'diploma_percentage',
                            'degree_percentage',
                            'skills',
                            'certifications',
                            'existing_offers',
                            'application_status',
                          ].where(visibleColumns.contains))
                            Info(
                              fieldLabel(field),
                              '${row['facts'][field] ?? 'Missing / unverified'}',
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      for (final reason in row['reasons'])
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            reason['outcome'] == 'eligible'
                                ? Icons.check_circle_outline
                                : Icons.info_outline,
                            size: 18,
                            color: reason['outcome'] == 'eligible'
                                ? Colors.green
                                : muted,
                          ),
                          title: Text(
                            reason['explanation'],
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      TextButton(
                        onPressed: () =>
                            context.go('/students/${row['student_id']}'),
                        child: const Text('Open Student 360'),
                      ),
                    ],
                  ),
              Row(
                children: [
                  Expanded(child: Text('Page $page')),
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
  Future<void> shortlist(dynamic data) async {
    try {
      final sets = await api.request('$operationsRoot/rule-sets');
      String? role;
      for (final set in sets['items']) {
        final versions = await api.request(
          '$operationsRoot/rule-sets/${set['id']}/versions',
        );
        if ((versions['items'] as List).any((v) => v['id'] == widget.id)) {
          role = set['job_role_id'];
          break;
        }
      }
      if (!mounted) {
        return;
      }
      if (role == null) {
        toast(
          context,
          'Attach this template to a drive role before shortlisting.',
        );
        return;
      }
      if (await showEditor(
        context,
        'Save versioned shortlist',
        const [
          FieldSpec('name', 'Shortlist name', required: true),
          FieldSpec(
            'finalized',
            'Freeze shortlist',
            required: true,
            options: {
              'true': 'Finalize immutable snapshot',
              'false': 'Draft shortlist',
            },
          ),
        ],
        {'finalized': 'true'},
        (values) => api.request(
          '$operationsRoot/shortlists',
          method: 'POST',
          data: {
            'name': values['name'],
            'finalized': values['finalized'] == 'true',
            'job_role_id': role,
            'rule_version_id': widget.id,
            if (!allMatching) 'student_ids': selected.toList(),
            'filters': {
              'q': q,
              'department': department,
              'batch': batch,
              if (advancedEnabled) 'expression': advancedExpression,
            },
          },
        ),
      )) {
        if (mounted) {
          context.go('/shortlists');
        }
      }
    } catch (e) {
      if (mounted) {
        toast(context, errorText(e));
      }
    }
  }

  Future<void> compare(List rows) async {
    List matching;
    try {
      final result = await api.request(
        '$operationsRoot/rule-versions/${widget.id}/compare',
        method: 'POST',
        data: {'student_ids': selected.toList()},
      );
      matching = result['items'];
    } catch (e) {
      if (mounted) toast(context, errorText(e));
      return;
    }
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Selected student comparison'),
        content: SizedBox(
          width: 750,
          child: SingleChildScrollView(
            child: Wrap(
              spacing: 24,
              runSpacing: 24,
              children: matching
                  .map<Widget>(
                    (r) => SizedBox(
                      width: 220,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            r['facts']['name'],
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          for (final key in [
                            'department',
                            'class10_percentage',
                            'class12_percentage',
                            'degree_cgpa',
                            'active_backlogs',
                            'historical_backlogs',
                          ])
                            Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Text(
                                '${fieldLabel(key)}: ${r['facts'][key] ?? 'Unknown'}',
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
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}

class ShortlistsPage extends StatefulWidget {
  const ShortlistsPage({super.key});
  @override
  State<ShortlistsPage> createState() => _ShortlistsPageState();
}

class _ShortlistsPageState extends State<ShortlistsPage> {
  int page = 1;
  final memberPages = <String, int>{};
  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey('$page:$memberPages'),
    path: '$operationsRoot/shortlists?page=$page',
    builder: (data, reload) => PageContent(
      children: [
        const Heading(
          'Recruitment shortlists',
          'Frozen eligibility snapshots preserve the rule version used at selection.',
        ),
        if ((data['items'] as List).isEmpty)
          const Panel(
            'Shortlists',
            child: Empty(
              'No shortlists created',
              'Evaluate eligibility and select students to create a shortlist.',
            ),
          ),
        for (final row in data['items'])
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: Panel(
              row['name'],
              trailing: Status(row['finalized'] ? 'Finalized' : 'Draft'),
              child: Remote(
                key: ValueKey('${row['id']}:${row['record_version']}'),
                path:
                    '$operationsRoot/shortlists/${row['id']}?page=${memberPages[row['id']] ?? 1}',
                builder: (detail, _) => Column(
                  children: [
                    ShortlistControls(
                      row: detail,
                      choices: List<dynamic>.from(data['items']),
                      reload: reload,
                    ),
                    for (final member in detail['members'])
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(member['evaluation']['facts']['name']),
                        subtitle: Text(
                          '${member['evaluation']['facts']['roll_number']}\n${listContactText(member['evaluation']['facts'])}\nCGPA ${member['evaluation']['facts']['degree_cgpa']}',
                        ),
                        trailing: member['removed']
                            ? const Status('Removed')
                            : row['finalized']
                            ? const Status('Included')
                            : TextButton(
                                onPressed: () async {
                                  if (await showEditor(
                                    context,
                                    'Remove shortlist member',
                                    const [
                                      FieldSpec(
                                        'reason',
                                        'Reason',
                                        required: true,
                                      ),
                                    ],
                                    {},
                                    (values) => api.request(
                                      '$operationsRoot/shortlists/${row['id']}/members/${member['student_id']}/remove',
                                      method: 'POST',
                                      data: values,
                                    ),
                                  )) {
                                    reload();
                                  }
                                },
                                child: const Text('Remove'),
                              ),
                      ),
                    lifecyclePager(
                      memberPages[row['id']] ?? 1,
                      detail['member_total'] ?? 0,
                      (value) => setState(() => memberPages[row['id']] = value),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: () =>
                          context.go('/exports?shortlist=${row['id']}'),
                      icon: const Icon(Icons.download),
                      label: const Text('Export this snapshot'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        lifecyclePager(
          page,
          data['total'] ?? 0,
          (value) => setState(() => page = value),
        ),
      ],
    ),
  );
}
