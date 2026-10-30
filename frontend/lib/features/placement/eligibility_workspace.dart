part of '../../main.dart';

const matchInk = Color(0xFF101638),
    matchBlue = Color(0xFF2C59ED),
    matchMuted = Color(0xFF596984),
    matchLine = Color(0xFFE5EAF5);

class CriteriaPage extends StatefulWidget {
  final String? id;
  const CriteriaPage({super.key, this.id});
  @override
  State<CriteriaPage> createState() => _MatchingWorkspaceState();
}

class _MatchingWorkspaceState extends State<CriteriaPage> {
  final scaffold = GlobalKey<ScaffoldState>();
  final search = TextEditingController();
  List<dynamic> sets = [], versions = [], departments = [];
  Map<String, dynamic>? ruleset, current, expression, results;
  String? setId, error;
  String outcome = 'eligible';
  bool loading = true,
      evaluating = false,
      saving = false,
      advanced = false,
      cards = false;
  int page = 1, generation = 0;
  int formEpoch = 0;
  final selection = <String>{};
  Timer? debounce;
  CancelToken? pending;
  bool get dirty =>
      current != null &&
      jsonEncode(normalized(expression!)) !=
          jsonEncode(normalized(current!['expression']));
  Map<String, dynamic> normalized(dynamic value) {
    final result = copy(value);
    if (result['op'] != null) {
      final nodes = <Map<String, dynamic>>[];
      for (final child in result['children'] as List) {
        final item = normalized(child);
        if (result['op'] == 'and' && item['op'] == 'and') {
          nodes.addAll(List<Map<String, dynamic>>.from(item['children']));
        } else {
          nodes.add(item);
        }
      }
      final seen = <String>{};
      result['children'] = result['op'] == 'and'
          ? nodes.where((n) => seen.add(jsonEncode(n))).toList()
          : nodes;
    }
    return result;
  }

  bool basicCondition(dynamic node) {
    if (node['op'] != null) return false;
    if (node['field'] == 'department') {
      return node['operator'] == 'in' && node['value'] is List;
    }
    if (node['field'] == 'graduation_year') return node['operator'] == 'eq';
    return [
          'class10_percentage',
          'class12_percentage',
          'degree_cgpa',
          'active_backlogs',
        ].contains(node['field']) &&
        ['eq', 'gte', 'gt', 'lte', 'lt'].contains(node['operator']);
  }

  @override
  void initState() {
    super.initState();
    workspaceDrafts[this] = (dirty: () => dirty, busy: () => saving);
    load();
  }

  @override
  void didUpdateWidget(CriteriaPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) load();
  }

  @override
  void dispose() {
    workspaceDrafts.remove(this);
    debounce?.cancel();
    pending?.cancel();
    search.dispose();
    super.dispose();
  }

  Map<String, dynamic> copy(dynamic value) =>
      Map<String, dynamic>.from(jsonDecode(jsonEncode(value)));
  Future<void> load([String? id]) async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final all = await api.request('$operationsRoot/rule-sets');
      final catalog = await api.request('/catalog');
      sets = List<dynamic>.from(all['items']);
      departments = List<dynamic>.from(catalog['departments'] ?? []);
      setId =
          id ??
          widget.id ??
          (sets
              .where(
                (s) => s['archived_at'] == null && s['is_template'] != true,
              )
              .firstOrNull?['id']) ??
          sets.firstOrNull?['id'];
      if (setId != null) {
        final data = await api.request(
          '$operationsRoot/rule-sets/$setId/versions',
        );
        ruleset = copy(data['rule_set']);
        versions = List<dynamic>.from(data['items']);
        current = versions.isEmpty ? null : copy(versions.first);
        expression = current == null
            ? null
            : normalized(current!['expression']);
      }
      if (!mounted) return;
      setState(() {
        loading = false;
        page = 1;
        selection.clear();
      });
      if (current != null) evaluate();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = errorText(e);
          loading = false;
        });
      }
    }
  }

  Future<void> evaluate() async {
    if (expression == null || current == null) return;
    debounce?.cancel();
    pending?.cancel();
    final ticket = ++generation;
    pending = CancelToken();
    setState(() {
      evaluating = true;
      error = null;
      results = null;
    });
    try {
      final data = await api.request(
        '$operationsRoot/rule-sets/$setId/preview',
        method: 'POST',
        cancelToken: pending,
        data: {
          'expression': copy(expression),
          'baseline_version_id': current!['id'],
          'page': page,
          'size': 5,
          'q': search.text,
          'outcome': outcome,
        },
      );
      if (mounted && ticket == generation) {
        setState(() {
          results = copy(data);
          evaluating = false;
        });
      }
    } catch (e) {
      if (mounted &&
          ticket == generation &&
          !(e is DioException && CancelToken.isCancel(e))) {
        setState(() {
          error = errorText(e);
          evaluating = false;
        });
      }
    }
  }

  void changed() {
    pending?.cancel();
    generation++;
    debounce?.cancel();
    setState(() {
      page = 1;
      selection.clear();
      results = null;
      evaluating = true;
    });
    debounce = Timer(const Duration(milliseconds: 550), evaluate);
  }

  List<dynamic> get children =>
      expression?['children'] is List ? expression!['children'] : [];
  Map<String, dynamic>? condition(String field) {
    for (final node in children) {
      if (node['field'] == field && basicCondition(node)) {
        return node as Map<String, dynamic>;
      }
    }
    return null;
  }

  void setCondition(String field, dynamic value, [String operator = 'gte']) {
    if (expression?['op'] == null) {
      expression = {
        'op': 'and',
        'children': [if (expression != null) expression],
      };
    }
    (expression!['children'] as List).removeWhere(
      (n) => n['field'] == field && basicCondition(n),
    );
    if (value != null && '$value'.trim().isNotEmpty) {
      (expression!['children'] as List).add({
        'field': field,
        'operator': operator,
        'value': value,
      });
    }
    changed();
  }

  Future<void> save() async {
    if (expression == null || saving) return;
    setState(() => saving = true);
    try {
      await api.request(
        '$operationsRoot/rule-sets/$setId/versions',
        method: 'POST',
        data: {'expression': expression, 'draft': false},
      );
      await load(setId);
      if (mounted) toast(context, 'Criteria saved as a new version.');
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> templates() async {
    final chosen = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Saved templates'),
        children: [
          for (final row in sets.where(
            (s) => s['is_template'] == true && s['archived_at'] == null,
          ))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, row['id']),
              child: Text(row['name']),
            ),
          if (!sets.any(
            (s) => s['is_template'] == true && s['archived_at'] == null,
          ))
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No saved templates yet.'),
            ),
          if (setId != null)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, 'save'),
              child: const Text('Save current criteria as template…'),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(c, 'manage'),
            child: const Text('Manage / create templates…'),
          ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    try {
      if (chosen == 'manage') {
        await showDialog<void>(
          context: context,
          builder: (c) => Dialog(
            child: SizedBox(
              width: 1000,
              height: 750,
              child: Scaffold(
                appBar: AppBar(
                  title: const Text('Eligibility templates'),
                  actions: [
                    IconButton(
                      tooltip: 'Close dialog',
                      onPressed: () => Navigator.pop(c),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                body: const CriteriaDirectory(),
              ),
            ),
          ),
        );
        if (mounted && !dirty) await load(setId);
      } else if (chosen == 'save') {
        await showEditor(
          context,
          'Save criteria template',
          const [FieldSpec('name', 'Template name', required: true)],
          {},
          (v) => api.request(
            '$operationsRoot/rule-sets/$setId/clone',
            method: 'POST',
            data: {
              'name': v['name'],
              'version_id': current!['id'],
              'expression': expression,
            },
          ),
        );
        final all = await api.request('$operationsRoot/rule-sets');
        sets = List<dynamic>.from(all['items']);
      } else {
        final data = await api.request(
          '$operationsRoot/rule-sets/$chosen/versions',
        );
        if (mounted && (data['items'] as List).isNotEmpty) {
          expression = normalized(data['items'][0]['expression']);
          formEpoch++;
          changed();
        }
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> reuseOnlyTemplate() async {
    final available = sets
        .where((s) => s['is_template'] == true && s['archived_at'] == null)
        .toList();
    if (available.length != 1 || current == null) return;
    try {
      final data = await api.request(
        '$operationsRoot/rule-sets/${available.single['id']}/versions',
      );
      if (mounted && (data['items'] as List).isNotEmpty) {
        expression = normalized(data['items'][0]['expression']);
        formEpoch++;
        changed();
      }
    } catch (error) {
      if (mounted) toast(context, errorText(error));
    }
  }

  Future<void> shortlist() async {
    if (dirty || ruleset?['job_role_id'] == null) {
      toast(
        context,
        'Save criteria attached to a drive role before creating a shortlist.',
      );
      return;
    }
    await showEditor(
      context,
      'Create shortlist',
      const [FieldSpec('name', 'Shortlist name', required: true)],
      {},
      (values) async {
        await api.request(
          '$operationsRoot/rule-versions/${current!['id']}/evaluate',
          method: 'POST',
          data: {},
        );
        await api.request(
          '$operationsRoot/shortlists',
          method: 'POST',
          data: {
            'name': values['name'],
            'job_role_id': ruleset!['job_role_id'],
            'rule_version_id': current!['id'],
            'student_ids': selection.toList(),
            'finalized': false,
          },
        );
      },
    );
  }

  Future<void> export() async {
    if (dirty || current?['draft'] == true) {
      toast(context, 'Save criteria before exporting the matching students.');
      return;
    }
    try {
      setState(() => saving = true);
      await api.request(
        '$operationsRoot/rule-versions/${current!['id']}/evaluate',
        method: 'POST',
        data: {},
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => Dialog(
          child: SizedBox(
            width: 1100,
            height: 760,
            child: OperationsExportPage(
              ruleId: current!['id'],
              studentIds: selection.toList(),
              filters: {'q': search.text, 'outcome': outcome},
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void history() =>
      showDialog<void>(
        context: context,
        builder: (c) => Dialog(
          child: SizedBox(
            width: 1150,
            height: 800,
            child: Scaffold(
              appBar: AppBar(
                title: const Text('Version history & advanced actions'),
                actions: [
                  IconButton(
                    tooltip: 'Close dialog',
                    onPressed: () => Navigator.pop(c),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              body: LegacyCriteriaPage(id: setId!),
            ),
          ),
        ),
      ).then((_) {
        if (mounted && !dirty) load(setId);
      });
  Widget button(
    String text,
    IconData icon,
    VoidCallback? action, {
    bool primary = false,
  }) => primary
      ? FilledButton.icon(
          onPressed: action,
          icon: Icon(icon, size: 18),
          label: Text(text),
        )
      : OutlinedButton.icon(
          onPressed: action,
          icon: Icon(icon, size: 18),
          label: Text(text),
        );
  Widget box(Widget child, {EdgeInsets padding = const EdgeInsets.all(20)}) =>
      Container(
        padding: padding,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: matchLine),
          borderRadius: BorderRadius.circular(12),
        ),
        child: child,
      );
  Widget title(String text, {double size = 20}) => Text(
    text,
    style: TextStyle(
      fontFamily: 'Segoe UI',
      fontSize: size,
      height: 1.1,
      fontWeight: FontWeight.w700,
      color: matchInk,
      letterSpacing: -.4,
    ),
  );
  String get name => api.user?['name'] ?? 'Placement team';
  String initials(String value) => value
      .trim()
      .split(RegExp(r'\s+'))
      .where((s) => s.isNotEmpty)
      .take(2)
      .map((s) => s[0])
      .join()
      .toUpperCase();
  Widget sidebar() => SizedBox(
    width: 216,
    child: Material(
      color: Colors.white,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 22, 18, 30),
              child: Row(
                children: [
                  const Icon(Icons.school_rounded, color: matchBlue, size: 29),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: title('CampusHub', size: 21),
                    ),
                  ),
                ],
              ),
            ),
            for (final item in [
              ('Overview', Icons.grid_view_rounded, '/'),
              ('Students', Icons.people_outline, '/students'),
              ('Companies', Icons.business_outlined, '/companies'),
              ('Placement drives', Icons.work_outline, '/drives'),
              ('Eligibility', Icons.filter_alt_outlined, '/criteria'),
              ('Reports', Icons.bar_chart_outlined, '/reports'),
            ].where((entry) => canOpenWorkspace(entry.$3)))
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                child: ListTile(
                  dense: true,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  selected: item.$3 == '/criteria',
                  selectedTileColor: const Color(0xFFEAF0FF),
                  selectedColor: matchBlue,
                  leading: Icon(item.$2, size: 21),
                  title: Text(
                    item.$1,
                    style: const TextStyle(
                      fontFamily: 'Segoe UI',
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  onTap: () => context.go(item.$3),
                ),
              ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.all(22),
              child: Row(
                children: [
                  CircleAvatar(
                    backgroundColor: const Color(0xFFE5ECFF),
                    child: Text(
                      initials(name),
                      style: const TextStyle(
                        fontFamily: 'Segoe UI',
                        color: matchBlue,
                        fontSize: 14,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: 'Segoe UI',
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const Text(
                          'Placement workspace',
                          style: TextStyle(
                            fontFamily: 'Segoe UI',
                            fontSize: 11,
                            color: matchMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
  InputDecoration input([String? hint]) => InputDecoration(
    hintText: hint,
    isDense: true,
    filled: true,
    fillColor: Colors.white,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(7),
      borderSide: const BorderSide(color: matchLine),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(7),
      borderSide: const BorderSide(color: matchLine),
    ),
  );
  Widget academic(String field, String label, String suffix) {
    final node = condition(field);
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: const TextStyle(
                fontFamily: 'Segoe UI',
                fontSize: 13,
                color: Color(0xFF3E496A),
              ),
            ),
          ),
          SizedBox(
            width: 88,
            child: DropdownButtonFormField<String>(
              key: ValueKey('$field:${node?['operator']}'),
              iconSize: 16,
              style: const TextStyle(
                fontFamily: 'Segoe UI',
                fontSize: 14,
                height: 1.1,
                color: matchInk,
              ),
              initialValue:
                  ['gte', 'gt', 'eq', 'lte', 'lt'].contains(node?['operator'])
                  ? node!['operator']
                  : 'gte',
              decoration: input(),
              items: [
                for (final op in {
                  'gte': '≥',
                  'gt': '>',
                  'eq': '=',
                  'lte': '≤',
                  'lt': '<',
                }.entries)
                  DropdownMenuItem(value: op.key, child: Text(op.value)),
              ],
              onChanged: (v) => setCondition(field, node?['value'] ?? '', v!),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 5,
            child: TextFormField(
              key: ValueKey('$setId:${current?['id']}:$field:$formEpoch'),
              initialValue: '${node?['value'] ?? ''}',
              style: const TextStyle(
                fontFamily: 'Segoe UI',
                fontSize: 14,
                height: 1.1,
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: input('Any')
                  .copyWith(suffixText: suffix.isEmpty ? null : suffix),
              onFieldSubmitted: (v) =>
                  setCondition(field, v, node?['operator'] ?? 'gte'),
              onChanged: (v) {
                // Keep typing stable; commit value without replacing the focused field.
                if (expression?['op'] == null) return;
                final existing = condition(field);
                if (existing != null) {
                  existing['value'] = v;
                } else {
                  children.add({'field': field, 'operator': 'gte', 'value': v});
                }
                changed();
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget criteria() => box(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: title('Eligibility criteria')),
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: const Color(0xFFF3F6FC),
                borderRadius: BorderRadius.circular(17),
                border: Border.all(color: matchLine),
              ),
              child: Row(
                children: [
                  for (final op in ['and', 'or'])
                    InkWell(
                      onTap: () {
                        if (expression?['op'] == null) {
                          expression = {
                            'op': op,
                            'children': [expression],
                          };
                        } else {
                          expression!['op'] = op;
                        }
                        changed();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 19,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: expression?['op'] == op
                              ? matchBlue
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          op.toUpperCase(),
                          style: TextStyle(
                            fontFamily: 'Segoe UI',
                            fontSize: 12,
                            color: expression?['op'] == op
                                ? Colors.white
                                : matchMuted,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            for (final tab in [false, true])
              Flexible(
                child: InkWell(
                  onTap: () => setState(() => advanced = tab),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: advanced == tab ? matchBlue : matchLine,
                          width: advanced == tab ? 3 : 1,
                        ),
                      ),
                    ),
                    child: Text(
                      tab ? 'Advanced rules' : 'Basic filters',
                      style: TextStyle(
                        fontFamily: 'Segoe UI',
                        fontSize: 13,
                        fontWeight: advanced == tab
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: advanced == tab ? matchBlue : matchMuted,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (advanced || expression?['op'] == null)
          EligibilityBuilder(
            expression: expression!,
            onChanged: (v) {
              expression = v;
              changed();
            },
          )
        else ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Graduation year',
                      style: TextStyle(
                        fontFamily: 'Segoe UI',
                        color: matchMuted,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 4),
                    TextFormField(
                      key: ValueKey('year:$setId:${current?['id']}'),
                      initialValue:
                          '${condition('graduation_year')?['value'] ?? ''}',
                      decoration: input('Any year'),
                      keyboardType: TextInputType.number,
                      onFieldSubmitted: (v) =>
                          setCondition('graduation_year', v, 'eq'),
                      onChanged: (v) =>
                          setCondition('graduation_year', v, 'eq'),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                flex: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Branch',
                      style: TextStyle(
                        fontFamily: 'Segoe UI',
                        color: matchMuted,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 4),
                    InkWell(
                      onTap: chooseBranches,
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          border: Border.all(color: matchLine),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            for (final value
                                in (condition('department')?['value'] is List
                                    ? condition('department')!['value']
                                    : []))
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFEAF0FF),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  '$value  ×',
                                  style: const TextStyle(
                                    fontFamily: 'Segoe UI',
                                    color: matchBlue,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                            if (condition('department') == null)
                              const Text(
                                'All branches',
                                style: TextStyle(
                                  fontFamily: 'Segoe UI',
                                  fontSize: 13,
                                ),
                              ),
                            const Icon(Icons.expand_more, size: 17),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          const Text(
            'Academic performance',
            style: TextStyle(
              fontFamily: 'Segoe UI',
              fontWeight: FontWeight.w600,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 12),
          academic('class10_percentage', 'Class 10', '%'),
          academic('class12_percentage', 'Class 12', '%'),
          academic('degree_cgpa', 'Degree CGPA', '/10'),
          academic('active_backlogs', 'Active backlogs', ''),
          const Divider(height: 26, color: matchLine),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            children: [
              const Text(
                'Additional conditions',
                style: TextStyle(
                  fontFamily: 'Segoe UI',
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                ),
                onPressed: () {
                  children.add(newEligibilityCondition());
                  setState(() => advanced = true);
                  changed();
                },
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add condition'),
              ),
              TextButton.icon(
                style: TextButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 6,
                  ),
                ),
                onPressed: () {
                  children.add({
                    'op': 'or',
                    'children': [
                      {
                        'field': 'skills',
                        'operator': 'contains',
                        'value': 'Python',
                      },
                      {
                        'field': 'skills',
                        'operator': 'contains',
                        'value': 'Java',
                      },
                    ],
                  });
                  changed();
                },
                icon: const Icon(Icons.account_tree_outlined, size: 14),
                label: const Text('Add group'),
              ),
            ],
          ),
          for (final node in children.where((n) => !basicCondition(n)))
            additionalGroup(node as Map<String, dynamic>),
        ],
        const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 10,
            children: [
              OutlinedButton(
                onPressed: () {
                  expression = normalized(current!['expression']);
                  formEpoch++;
                  changed();
                },
                child: const Text('Reset'),
              ),
              button(
                'Apply filters',
                Icons.filter_alt,
                evaluate,
                primary: true,
              ),
            ],
          ),
        ),
        const Divider(height: 32, color: matchLine),
        InkWell(
          onTap: history,
          child: Row(
            children: [
              const Icon(Icons.history, size: 19, color: matchMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Version history · Version ${current?['version'] ?? '—'}${dirty ? ' · Unsaved changes' : ''}',
                  style: const TextStyle(
                    fontFamily: 'Segoe UI',
                    fontSize: 12,
                    color: matchMuted,
                  ),
                ),
              ),
              const Icon(Icons.expand_more, size: 17, color: matchMuted),
            ],
          ),
        ),
      ],
    ),
  );
  Widget additionalGroup(Map<String, dynamic> node) {
    final nodes = node['children'];
    if (nodes is! List ||
        nodes.any(
          (n) =>
              n['op'] != null ||
              !['skills', 'certifications'].contains(n['field']) ||
              n['operator'] != 'contains',
        )) {
      return EligibilityBuilder(expression: node, onChanged: (_) => changed());
    }
    return Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(top: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF4F7FF),
        border: Border.all(color: const Color(0xFFCDDAFF)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.expand_more, size: 17, color: matchMuted),
              const SizedBox(width: 8),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: node['op'] == 'or'
                            ? 'ANY of these '
                            : 'ALL of these ',
                        style: const TextStyle(
                          fontFamily: 'Segoe UI',
                          color: matchBlue,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      TextSpan(
                        text: node['op'] == 'or'
                            ? '(at least one condition must match)'
                            : '(every condition must match)',
                        style: const TextStyle(
                          fontFamily: 'Segoe UI',
                          color: matchMuted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  style: const TextStyle(fontFamily: 'Segoe UI', fontSize: 12),
                ),
              ),
              IconButton(
                tooltip: 'Remove group',
                style: IconButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                ),
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                padding: EdgeInsets.zero,
                onPressed: () {
                  children.remove(node);
                  changed();
                },
                icon: const Icon(
                  Icons.delete_outline,
                  size: 16,
                  color: matchMuted,
                ),
              ),
            ],
          ),
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            itemCount: nodes.length,
            onReorderItem: (old, next) {
              final value = nodes.removeAt(old);
              nodes.insert(next, value);
              changed();
            },
            itemBuilder: (context, index) {
              final item = nodes[index] as Map<String, dynamic>;
              return Padding(
                key: ObjectKey(item),
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  children: [
                    ReorderableDragStartListener(
                      index: index,
                      child: const Icon(
                        Icons.drag_indicator,
                        size: 17,
                        color: matchMuted,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: item['field'],
                        decoration: input(),
                        style: const TextStyle(
                          fontFamily: 'Segoe UI',
                          fontSize: 12,
                          color: matchInk,
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'skills',
                            child: Text('Skill'),
                          ),
                          DropdownMenuItem(
                            value: 'certifications',
                            child: Text('Certificate'),
                          ),
                        ],
                        onChanged: (v) {
                          item['field'] = v;
                          changed();
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          border: Border.all(color: matchLine),
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: const Text(
                          'Includes',
                          style: TextStyle(
                            fontFamily: 'Segoe UI',
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        key: ValueKey(
                          '${current?['id']}:$formEpoch:${identityHashCode(item)}',
                        ),
                        initialValue: '${item['value'] ?? ''}',
                        style: const TextStyle(
                          fontFamily: 'Segoe UI',
                          fontSize: 12,
                          color: matchBlue,
                        ),
                        decoration: input(),
                        onChanged: (v) {
                          item['value'] = v;
                          changed();
                        },
                      ),
                    ),
                    IconButton(
                      tooltip: 'Remove condition',
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () {
                        nodes.removeAt(index);
                        changed();
                      },
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 15,
                        color: matchMuted,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Future<void> chooseBranches() async {
    final chosen = Set<String>.from(
      condition('department')?['value'] is List
          ? condition('department')!['value']
          : [],
    );
    final values = departments
        .map((d) => '${d['code'] ?? d['name']}')
        .toSet()
        .toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: const Text('Choose branches'),
          content: SizedBox(
            width: 300,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final value in values)
                    CheckboxListTile(
                      title: Text(value),
                      value: chosen.contains(value),
                      onChanged: (v) => update(
                        () => v == true
                            ? chosen.add(value)
                            : chosen.remove(value),
                      ),
                    ),
                  if (values.isEmpty)
                    const Text(
                      'No departments configured. Add departments in settings.',
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      setCondition('department', chosen.isEmpty ? null : chosen.toList(), 'in');
    }
  }

  Widget badge(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(24),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontFamily: 'Segoe UI',
        fontSize: 12,
        color: badgeInk(color),
        fontWeight: FontWeight.w600,
      ),
    ),
  );
  Widget metric(String value, String label, IconData icon, Color color) =>
      Expanded(
        child: Row(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: color.withValues(alpha: .1),
              child: Icon(icon, color: color, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  title(value, size: 18),
                  const SizedBox(height: 4),
                  Text(
                    label,
                    style: const TextStyle(
                      fontFamily: 'Segoe UI',
                      fontSize: 12,
                      color: Color(0xFF53607E),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
  Widget matches(double width) {
    final counts = results?['counts'] ?? {};
    final rows = results?['items'] as List? ?? [];
    final total = (results?['matching_total'] ?? 0) as int;
    final pages = math.max(1, (total / 5).ceil());
    return box(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              title('Matching students'),
              badge(
                evaluating
                    ? 'Updating…'
                    : '${counts['eligible'] ?? '—'} eligible',
                const Color(0xFF009D80),
              ),
              Text(
                'of ${results?['total'] ?? '—'} students',
                style: const TextStyle(
                  fontFamily: 'Segoe UI',
                  fontSize: 12,
                  color: matchMuted,
                ),
              ),
              Text(
                evaluating
                    ? 'Evaluating current criteria'
                    : 'Preview updated ${results == null ? '—' : 'just now'}',
                style: const TextStyle(
                  fontFamily: 'Segoe UI',
                  fontSize: 11,
                  color: matchMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          box(
            Row(
              children: [
                metric(
                  '${counts['eligible'] ?? '—'}',
                  'Eligible',
                  Icons.people_outline,
                  const Color(0xFF00A589),
                ),
                const SizedBox(width: 14),
                metric(
                  '${counts['ineligible'] ?? '—'}',
                  'Not matched',
                  Icons.people_outline,
                  const Color(0xFFD43251),
                ),
                if (width > 580) ...[
                  const SizedBox(width: 14),
                  metric(
                    '${results?['eligible_percentage'] ?? '—'}%',
                    'Match rate',
                    Icons.fact_check_outlined,
                    const Color(0xFF7040D5),
                  ),
                ],
              ],
            ),
            padding: const EdgeInsets.all(16),
          ),
          if ((counts['pending'] ?? 0) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextButton(
                onPressed: () {
                  outcome = outcome == 'pending' ? 'eligible' : 'pending';
                  page = 1;
                  selection.clear();
                  evaluate();
                },
                child: Text(
                  '${counts['pending']} Data incomplete · ${outcome == 'pending' ? 'Show eligible' : 'Review'}',
                ),
              ),
            ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: math.max(180, width - 330),
                child: TextField(
                  controller: search,
                  decoration: input('Search name or roll number…')
                      .copyWith(prefixIcon: const Icon(Icons.search, size: 19)),
                  onChanged: (_) {
                    pending?.cancel();
                    generation++;
                    setState(() {
                      results = null;
                      evaluating = true;
                      selection.clear();
                    });
                    page = 1;
                    debounce?.cancel();
                    debounce = Timer(
                      const Duration(milliseconds: 350),
                      evaluate,
                    );
                  },
                ),
              ),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: false,
                    tooltip: 'List view',
                    icon: Icon(Icons.format_list_bulleted, size: 18),
                  ),
                  ButtonSegment(
                    value: true,
                    tooltip: 'Card view',
                    icon: Icon(Icons.grid_view_outlined, size: 17),
                  ),
                ],
                selected: {cards},
                onSelectionChanged: (v) => setState(() => cards = v.first),
              ),
              button(
                'Export',
                Icons.download_outlined,
                saving || results == null ? null : export,
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (evaluating) const LinearProgressIndicator(minHeight: 2),
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                error!,
                style: const TextStyle(
                  fontFamily: 'Segoe UI',
                  color: Colors.red,
                ),
              ),
            ),
          if (!evaluating && rows.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 70),
              child: Center(
                child: Text(
                  'No matching students. Adjust your criteria or search.',
                  style: TextStyle(fontFamily: 'Segoe UI', color: matchMuted),
                ),
              ),
            ),
          if (rows.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: math.max(width, 620),
                child: Column(
                  children: [
                    if (!cards)
                      Container(
                        height: 43,
                        decoration: const BoxDecoration(
                          color: Color(0xFFF5F6FA),
                          borderRadius: BorderRadius.vertical(
                            top: Radius.circular(9),
                          ),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 42,
                              child: Checkbox(
                                semanticLabel:
                                    'Select eligible students on this page',
                                value: rows.every(
                                  (r) => selection.contains(r['student_id']),
                                ),
                                onChanged: (v) => setState(() {
                                  for (final r in rows) {
                                    if (v == true) {
                                      selection.add(r['student_id']);
                                    } else {
                                      selection.remove(r['student_id']);
                                    }
                                  }
                                }),
                              ),
                            ),
                            const Expanded(
                              flex: 4,
                              child: Text(
                                'Student',
                                style: TextStyle(
                                  fontFamily: 'Segoe UI',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            for (final h in [
                              'Branch',
                              'CGPA',
                              'Backlogs',
                              'Match',
                            ])
                              Expanded(
                                flex: h == 'Match' ? 2 : 1,
                                child: Text(
                                  h,
                                  style: const TextStyle(
                                    fontFamily: 'Segoe UI',
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    for (final row in rows) studentRow(row, cards),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF3FF),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: const Color(0xFFE0E9FF)),
            ),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 14,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${selection.length} students selected',
                  style: const TextStyle(
                    fontFamily: 'Segoe UI',
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Wrap(
                  spacing: 10,
                  children: [
                    button(
                      'Create shortlist',
                      Icons.people_outline,
                      selection.isEmpty ||
                              saving ||
                              dirty ||
                              outcome != 'eligible'
                          ? null
                          : shortlist,
                      primary: true,
                    ),
                    OutlinedButton(
                      onPressed: () => setState(selection.clear),
                      child: const Text('Clear'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (dirty)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Save criteria to enable a versioned shortlist or export.',
                style: TextStyle(
                  fontFamily: 'Segoe UI',
                  color: matchMuted,
                  fontSize: 11,
                ),
              ),
            ),
          const SizedBox(height: 14),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Showing ${total == 0 ? 0 : (page - 1) * 5 + 1}–${math.min(page * 5, total)} of $total',
                style: const TextStyle(
                  fontFamily: 'Segoe UI',
                  fontSize: 12,
                  color: matchMuted,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Previous page',
                    onPressed: page > 1 && !evaluating
                        ? () {
                            page--;
                            evaluate();
                          }
                        : null,
                    icon: const Icon(Icons.chevron_left, size: 20),
                  ),
                  for (
                    int p = math.max(1, page - (width < 400 ? 1 : 2));
                    p <=
                        math.min(
                          pages,
                          math.max(
                            width < 400 ? 3 : 5,
                            page + (width < 400 ? 1 : 2),
                          ),
                        );
                    p++
                  )
                    TextButton(
                      onPressed: !evaluating
                          ? () {
                              page = p;
                              evaluate();
                            }
                          : null,
                      style: TextButton.styleFrom(
                        minimumSize: const Size(35, 36),
                        padding: EdgeInsets.zero,
                        backgroundColor: page == p
                            ? const Color(0xFFEAF0FF)
                            : null,
                      ),
                      child: Text('$p'),
                    ),
                  IconButton(
                    tooltip: 'Next page',
                    onPressed: page < pages && !evaluating
                        ? () {
                            page++;
                            evaluate();
                          }
                        : null,
                    icon: const Icon(Icons.chevron_right, size: 20),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget studentRow(dynamic row, bool card) {
    final facts = row['facts'];
    final studentName = '${facts['name'] ?? 'Student'}';
    final status = row['outcome'] == 'pending'
        ? 'Data incomplete'
        : fieldLabel(row['outcome']);
    return Container(
      margin: card ? const EdgeInsets.symmetric(vertical: 5) : EdgeInsets.zero,
      padding: EdgeInsets.symmetric(vertical: card ? 12 : 8),
      decoration: BoxDecoration(
        border: Border(
          bottom: const BorderSide(color: matchLine),
          left: card ? const BorderSide(color: matchLine) : BorderSide.none,
          right: card ? const BorderSide(color: matchLine) : BorderSide.none,
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 42,
            child: Checkbox(
              semanticLabel: 'Select $studentName',
              value: selection.contains(row['student_id']),
              onChanged: row['outcome'] != 'eligible'
                  ? null
                  : (v) => setState(
                      () => v == true
                          ? selection.add(row['student_id'])
                          : selection.remove(row['student_id']),
                    ),
            ),
          ),
          Expanded(
            flex: 4,
            child: Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: [
                    const Color(0xFFEFEBFF),
                    const Color(0xFFE3F0FF),
                    const Color(0xFFFFEEE5),
                    const Color(0xFFE1F5EF),
                  ][studentName.hashCode.abs() % 4],
                  child: Text(
                    initials(studentName),
                    style: const TextStyle(
                      fontFamily: 'Segoe UI',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: matchBlue,
                    ),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        studentName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: 'Segoe UI',
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${facts['roll_number'] ?? '—'}',
                        style: const TextStyle(
                          fontFamily: 'Segoe UI',
                          color: matchMuted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          for (final field in ['department', 'degree_cgpa', 'active_backlogs'])
            Expanded(
              child: Text(
                '${facts[field] ?? '—'}',
                style: const TextStyle(fontFamily: 'Segoe UI', fontSize: 12),
              ),
            ),
          Expanded(
            flex: 2,
            child: Align(
              alignment: Alignment.centerLeft,
              child: badge(
                status,
                row['outcome'] == 'eligible'
                    ? const Color(0xFF009D80)
                    : const Color(0xFFB87912),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Explain eligibility for $studentName',
            icon: const Icon(Icons.info_outline, size: 18),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (dialog) => AlertDialog(
                title: Text('$studentName · $status'),
                content: SizedBox(
                  width: 480,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Missing or unverified required records produce Data incomplete, never an eligible result.',
                        ),
                        const SizedBox(height: 12),
                        for (final reason in row['reasons'] as List? ?? [])
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              reason['outcome'] == 'eligible'
                                  ? Icons.check_circle_outline
                                  : Icons.info_outline,
                            ),
                            title: Text(
                              '${reason['explanation'] ?? 'No explanation recorded'}',
                            ),
                            subtitle: Text(
                              fieldLabel('${reason['outcome'] ?? 'pending'}'),
                            ),
                          ),
                        if ((row['reasons'] as List? ?? []).isEmpty)
                          const Text(
                            'Detailed rule results are unavailable for this preview. Apply the current filters again.',
                          ),
                      ],
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialog),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context).copyWith(
      scaffoldBackgroundColor: const Color(0xFFF5F7FE),
      colorScheme: ColorScheme.fromSeed(seedColor: matchBlue),
      textTheme: Theme.of(context).textTheme
          .apply(bodyColor: matchInk, displayColor: matchInk),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: matchBlue,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: const TextStyle(
            fontFamily: 'Segoe UI',
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: matchInk,
          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 12),
          side: const BorderSide(color: Color(0xFFD9E1F2)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          textStyle: const TextStyle(fontFamily: 'Segoe UI', fontSize: 13),
        ),
      ),
    ),
    child: LayoutBuilder(
      builder: (context, screen) {
        final desktop = screen.maxWidth >= 1100;
        return Scaffold(
          key: scaffold,
          bottomNavigationBar:
              UiLayout.mobile(context) &&
                  MediaQuery.viewInsetsOf(context).bottom == 0
              ? MobileWorkspaceNavigation(
                  path: '/criteria',
                  onMore: () => scaffold.currentState?.openDrawer(),
                )
              : null,
          drawer: desktop ? null : Drawer(child: sidebar()),
          body: SafeArea(
            child: Row(
              children: [
                if (desktop) sidebar(),
                Expanded(
                  child: Column(
                    children: [
                      Container(
                        height: 56,
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          border: Border(bottom: BorderSide(color: matchLine)),
                        ),
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: desktop
                                  ? 'Eligibility workspace'
                                  : 'Open navigation',
                              onPressed: desktop
                                  ? null
                                  : () => scaffold.currentState?.openDrawer(),
                              icon: const Icon(
                                Icons.menu,
                                size: 20,
                                color: Color(0xFF98AFF6),
                              ),
                            ),
                            if (screen.maxWidth > 900)
                              const Text(
                                'Placement drives  /  ',
                                style: TextStyle(
                                  fontFamily: 'Segoe UI',
                                  color: matchMuted,
                                  fontSize: 13,
                                ),
                              ),
                            const Text(
                              'Eligibility',
                              style: TextStyle(
                                fontFamily: 'Segoe UI',
                                fontSize: 13,
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              tooltip: 'Notifications',
                              onPressed: () => context.go('/notifications'),
                              icon: const Icon(
                                Icons.notifications_none,
                                size: 22,
                                color: matchMuted,
                              ),
                            ),
                            if (desktop) ...[
                              const VerticalDivider(
                                width: 30,
                                indent: 17,
                                endIndent: 17,
                              ),
                              CircleAvatar(
                                radius: 18,
                                backgroundColor: const Color(0xFFE9EFFF),
                                child: Text(
                                  initials(name),
                                  style: const TextStyle(
                                    fontFamily: 'Segoe UI',
                                    fontSize: 13,
                                    color: matchBlue,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 11),
                              Flexible(
                                child: Tooltip(
                                  message: name,
                                  child: Text(
                                    name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: 'Segoe UI',
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      Expanded(
                        child: loading
                            ? const Center(child: CircularProgressIndicator())
                            : SingleChildScrollView(
                                padding: EdgeInsets.all(
                                  screen.maxWidth < 600 ? 12 : 20,
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    SizedBox(
                                      width: double.infinity,
                                      child: Wrap(
                                        alignment: WrapAlignment.spaceBetween,
                                        spacing: 24,
                                        runSpacing: 16,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              title(
                                                'Find the right students',
                                                size: UiLayout.title(context),
                                              ),
                                              const SizedBox(height: 5),
                                              const Text(
                                                'Build criteria. Preview matches. Create your shortlist.',
                                                style: TextStyle(
                                                  fontFamily: 'Segoe UI',
                                                  color: matchMuted,
                                                  fontSize: 13,
                                                ),
                                              ),
                                            ],
                                          ),
                                          Wrap(
                                            spacing: 12,
                                            runSpacing: 10,
                                            children: [
                                              button(
                                                'Saved templates',
                                                Icons.description_outlined,
                                                templates,
                                              ),
                                              if (current != null &&
                                                  sets
                                                          .where(
                                                            (s) =>
                                                                s['is_template'] ==
                                                                    true &&
                                                                s['archived_at'] ==
                                                                    null,
                                                          )
                                                          .length ==
                                                      1)
                                                button(
                                                  'Reuse template',
                                                  Icons.copy_outlined,
                                                  reuseOnlyTemplate,
                                                ),
                                              button(
                                                saving
                                                    ? 'Saving…'
                                                    : 'Save criteria',
                                                Icons.save_outlined,
                                                current == null || saving
                                                    ? null
                                                    : save,
                                                primary: true,
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 18),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 22,
                                        vertical: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF0F4FD),
                                        border: Border.all(color: matchLine),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.all(10),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFE5EDFF),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: const Icon(
                                              Icons.domain_outlined,
                                              color: Color(0xFF5A6F9D),
                                            ),
                                          ),
                                          const SizedBox(width: 18),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  ruleset?['name'] ?? 'Choose recruitment criteria',
                                                  style: const TextStyle(
                                                    fontFamily: 'Segoe UI',
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                                const SizedBox(height: 5),
                                                Text(
                                                  ruleset?['is_template'] ==
                                                          true
                                                      ? 'Reusable eligibility template'
                                                      : condition(
                                                              'graduation_year',
                                                            ) ==
                                                            null
                                                      ? 'Recruitment job-role criteria'
                                                      : 'Class of ${condition('graduation_year')?['value']}',
                                                  style: const TextStyle(
                                                    fontFamily: 'Segoe UI',
                                                    color: matchMuted,
                                                    fontSize: 13,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (screen.maxWidth < 600)
                                            IconButton(
                                              tooltip: 'Change drive',
                                              onPressed: changeDrive,
                                              icon: const Icon(
                                                Icons.expand_more,
                                                color: matchBlue,
                                              ),
                                            )
                                          else
                                            TextButton(
                                              onPressed: changeDrive,
                                              child: const Text(
                                                'Change drive ⌄',
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 16),
                                    if (error != null && current == null)
                                      Text(
                                        error!,
                                        style: const TextStyle(
                                          fontFamily: 'Segoe UI',
                                          color: Colors.red,
                                        ),
                                      ),
                                    if (current == null)
                                      box(
                                        Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            title(
                                              'No eligibility criteria yet',
                                            ),
                                            const SizedBox(height: 12),
                                            const Text(
                                              'Create a recruitment drive and job role to configure eligibility.',
                                            ),
                                            const SizedBox(height: 12),
                                            button(
                                              'Placement drives',
                                              Icons.work_outline,
                                              () => context.go('/drives'),
                                            ),
                                          ],
                                        ),
                                      )
                                    else
                                      LayoutBuilder(
                                        builder: (context, area) =>
                                            area.maxWidth >= 900
                                            ? Row(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Expanded(
                                                    flex: 43,
                                                    child: criteria(),
                                                  ),
                                                  const SizedBox(width: 16),
                                                  Expanded(
                                                    flex: 57,
                                                    child: LayoutBuilder(
                                                      builder: (_, c) =>
                                                          matches(
                                                            c.maxWidth - 40,
                                                          ),
                                                    ),
                                                  ),
                                                ],
                                              )
                                            : Column(
                                                children: [
                                                  criteria(),
                                                  const SizedBox(height: 16),
                                                  matches(area.maxWidth - 40),
                                                ],
                                              ),
                                      ),
                                  ],
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  Future<void> changeDrive() async {
    if (dirty && !await confirmDiscardChanges(context)) return;
    if (!mounted) return;
    final id = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Change drive / criteria'),
        children: [
          for (final set in sets.where((s) => s['archived_at'] == null))
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, set['id']),
              child: Text(set['name']),
            ),
        ],
      ),
    );
    if (id != null && mounted) await load(id);
  }
}
