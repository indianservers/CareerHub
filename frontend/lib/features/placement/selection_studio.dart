part of '../../main.dart';

class EligibilityStudio extends StatefulWidget {
  final String ruleSetId, baselineId;
  final Map<String, dynamic> expression;
  final ValueChanged<Map<String, dynamic>> onChanged;
  const EligibilityStudio({
    super.key,
    required this.ruleSetId,
    required this.baselineId,
    required this.expression,
    required this.onChanged,
  });
  @override
  State<EligibilityStudio> createState() => _EligibilityStudioState();
}

class _EligibilityStudioState extends State<EligibilityStudio> {
  Timer? timer;
  CancelToken? pending;
  dynamic results;
  String? error;
  bool loading = false;
  int sequence = 0;
  @override
  void initState() {
    super.initState();
    schedule();
  }

  @override
  void dispose() {
    timer?.cancel();
    pending?.cancel();
    super.dispose();
  }

  void schedule() {
    timer?.cancel();
    pending?.cancel('Criteria changed');
    final ticket = ++sequence;
    // Remove obsolete totals immediately; a response may only update its own edit.
    results = null;
    error = null;
    loading = true;
    timer = Timer(const Duration(milliseconds: 550), () async {
      pending = CancelToken();
      try {
        final value = await api.request(
          '$operationsRoot/rule-sets/${widget.ruleSetId}/preview',
          method: 'POST',
          data: {
            'expression': jsonDecode(jsonEncode(widget.expression)),
            'baseline_version_id': widget.baselineId,
          },
          cancelToken: pending,
        );
        if (mounted && ticket == sequence) {
          setState(() {
            results = value;
            loading = false;
          });
        }
      } catch (e) {
        if (mounted &&
            ticket == sequence &&
            !(e is DioException && CancelToken.isCancel(e))) {
          setState(() {
            error = errorText(e);
            loading = false;
          });
        }
      }
    });
  }

  void change(Map<String, dynamic> value) {
    widget.onChanged(value);
    setState(schedule);
  }

  void add(String field) {
    if (widget.expression['op'] == null) {
      final original = Map<String, dynamic>.from(widget.expression);
      widget.expression
        ..clear()
        ..addAll({
          'op': 'and',
          'children': [original],
        });
    }
    (widget.expression['children'] as List).add({
      'field': field,
      'operator': 'exists',
    });
    change(widget.expression);
  }

  @override
  Widget build(BuildContext context) {
    final palette = Panel(
      'Eligibility fields',
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final field in eligibilityFieldTypes.keys)
            Draggable<String>(
              data: field,
              feedback: Material(
                elevation: 5,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(fieldLabel(field)),
                ),
              ),
              child: ActionChip(
                avatar: const Icon(Icons.drag_indicator, size: 16),
                label: Text(fieldLabel(field)),
                onPressed: () => add(field),
              ),
            ),
        ],
      ),
    );
    final canvas = DragTarget<String>(
      onAcceptWithDetails: (details) => add(details.data),
      builder: (context, candidates, rejected) => Container(
        decoration: BoxDecoration(
          border: Border.all(
            color: candidates.isEmpty ? Colors.transparent : blue,
            width: 2,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Drop a field here · drag handles reorder conditions',
              ),
            ),
            EligibilityBuilder(
              expression: widget.expression,
              onChanged: change,
            ),
          ],
        ),
      ),
    );
    final summary = Panel(
      'Live matching',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (loading) const LinearProgressIndicator(),
          if (loading)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: Text('Evaluating current edits…'),
            ),
          if (error != null)
            Text(error!, style: const TextStyle(color: Colors.red)),
          if (results != null) ...[
            Text(
              '${results['eligible_percentage']}%',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: blue,
              ),
            ),
            Text('${results['total']} students in population'),
            const SizedBox(height: 14),
            for (final key in ['eligible', 'ineligible', 'pending'])
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '${key == 'pending' ? 'Data incomplete' : fieldLabel(key)}: ${results['counts'][key]}',
                ),
              ),
            const Divider(),
            const Text(
              'Eligible by department',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            for (final entry in (results['branches'] as Map).entries)
              Text('${entry.key}: ${entry.value}'),
            const Divider(),
            Text('Changes from version ${results['baseline_version']}'),
            if ((results['changes'] as Map).isEmpty)
              const Text('No outcome changes'),
            for (final entry in (results['changes'] as Map).entries)
              Text('${entry.key}: ${entry.value}'),
            const SizedBox(height: 12),
            Text(
              'Preview only · ${results['evaluated_at']}',
              style: const TextStyle(fontSize: 11, color: muted),
            ),
            Tooltip(
              message: results['academic_snapshot_hash'],
              child: const Text(
                'Academic snapshot fingerprint recorded',
                style: TextStyle(fontSize: 11, color: muted),
              ),
            ),
          ],
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth >= 1150
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 210, child: palette),
                const SizedBox(width: 16),
                Expanded(child: canvas),
                const SizedBox(width: 16),
                SizedBox(width: 250, child: summary),
              ],
            )
          : Column(
              children: [
                ExpansionTile(
                  title: const Text('Add eligibility fields'),
                  children: [palette],
                ),
                canvas,
                summary,
              ],
            ),
    );
  }
}

class EligibilityGrid extends StatefulWidget {
  final List<dynamic> rows;
  final List<String> columns;
  final Set<String> selected;
  final void Function(String, bool) onSelect;
  final ValueChanged<String> onSort;
  const EligibilityGrid({
    super.key,
    required this.rows,
    required this.columns,
    required this.selected,
    required this.onSelect,
    required this.onSort,
  });
  @override
  State<EligibilityGrid> createState() => _EligibilityGridState();
}

class _EligibilityGridState extends State<EligibilityGrid> {
  final widths = <String, double>{
    'name': 240,
    'roll_number': 140,
    'status': 130,
    'actions': 150,
  };
  @override
  Widget build(BuildContext context) {
    final fields = [
      'name',
      'roll_number',
      'email',
      'phone',
      ...widget.columns,
      'status',
      'actions',
    ];
    Widget cell(String field, Widget child) => SizedBox(
      width: widths[field] ?? 145,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: child,
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width:
            52 + fields.fold<double>(0, (sum, f) => sum + (widths[f] ?? 145)),
        child: Column(
          children: [
            Container(
              height: 48,
              color: const Color(0xFFEAF0FC),
              child: Row(
                children: [
                  const SizedBox(width: 52),
                  for (final field in fields)
                    cell(
                      field,
                      Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              onTap: () => widget.onSort(
                                [
                                      'name',
                                      'roll_number',
                                      'department',
                                      'degree_cgpa',
                                      'class10_percentage',
                                      'class12_percentage',
                                      'active_backlogs',
                                    ].contains(field)
                                    ? field
                                    : 'name',
                              ),
                              child: Text(
                                field == 'phone' ? 'Mobile' : fieldLabel(field),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                          GestureDetector(
                            onHorizontalDragUpdate: (d) => setState(
                              () => widths[field] =
                                  ((widths[field] ?? 145) + d.delta.dx).clamp(
                                    90,
                                    420,
                                  ),
                            ),
                            child: const MouseRegion(
                              cursor: SystemMouseCursors.resizeColumn,
                              child: Icon(
                                Icons.drag_handle,
                                size: 16,
                                color: muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              height: widget.rows.length.clamp(1, 8) * 56.0,
              child: ListView.builder(
                itemCount: widget.rows.length,
                itemBuilder: (context, index) {
                  final row = widget.rows[index];
                  final facts = row['facts'];
                  return Container(
                    height: 56,
                    decoration: const BoxDecoration(
                      border: Border(
                        bottom: BorderSide(color: Color(0xFFE8EDF5)),
                      ),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 52,
                          child: Checkbox(
                            value: widget.selected.contains(row['student_id']),
                            onChanged: row['outcome'] == 'eligible'
                                ? (v) => widget.onSelect(
                                    row['student_id'],
                                    v == true,
                                  )
                                : null,
                          ),
                        ),
                        for (final field in fields)
                          cell(
                            field,
                            field == 'status'
                                ? Status(
                                    row['outcome'] == 'pending'
                                        ? 'Data incomplete'
                                        : row['outcome'],
                                  )
                                : field == 'actions'
                                ? TextButton(
                                    onPressed: () => showDialog(
                                      context: context,
                                      builder: (c) => AlertDialog(
                                        title: Text(facts['name']),
                                        content: SizedBox(
                                          width: 650,
                                          child: SingleChildScrollView(
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                for (final reason
                                                    in row['reasons'])
                                                  ListTile(
                                                    title: Text(
                                                      reason['explanation'],
                                                    ),
                                                    trailing: Status(
                                                      reason['outcome'],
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
                                          TextButton(
                                            onPressed: () {
                                              Navigator.pop(c);
                                              context.go(
                                                '/students/${row['student_id']}',
                                              );
                                            },
                                            child: const Text('Student 360'),
                                          ),
                                        ],
                                      ),
                                    ),
                                    child: const Text('Explain / profile'),
                                  )
                                : field == 'name'
                                ? Row(
                                    children: [
                                      SizedBox(
                                        width: 32,
                                        height: 32,
                                        child: FittedBox(
                                          child: StudentPhoto(
                                            studentId: row['student_id'],
                                            version:
                                                facts['student_record_version'] ??
                                                1,
                                            hasPhoto:
                                                facts['has_photo'] == true,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          '${facts[field] ?? '—'}',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  )
                                : Text(
                                    '${facts[field] ?? 'Missing / unverified'}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ShortlistControls extends StatelessWidget {
  final dynamic row;
  final List<dynamic> choices;
  final VoidCallback reload;
  const ShortlistControls({
    super.key,
    required this.row,
    required this.choices,
    required this.reload,
  });
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      TextButton(
        onPressed: () async {
          try {
            final preview = await api.request(
              '$operationsRoot/shortlists/${row['id']}/recheck',
              method: 'POST',
            );
            if (!context.mounted) return;
            final approved = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Review refreshed shortlist'),
                content: SizedBox(
                  width: 600,
                  child: SingleChildScrollView(
                    child: Text(
                      'Published criteria v${preview['rule_version']}\n'
                      '${preview['scope']}\n\n'
                      'Retained: ${preview['retained']}\n'
                      'Added: ${(preview['additions'] as List).length}\n'
                      'Removed: ${(preview['removals'] as List).length}\n\n'
                      'Additions:\n${(preview['additions'] as List).map((id) => preview['student_labels'][id] ?? 'Unavailable student').join('\n')}\n\n'
                      'Removals:\n'
                      '${(preview['removals'] as List).map((r) => '${preview['student_labels'][r['student_id']] ?? 'Unavailable student'} · ${r['outcome']}').join('\n')}\n\n'
                      'Saving creates a new draft for approval. The original list is retained.',
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: (preview['student_ids'] as List).isEmpty
                        ? null
                        : () => Navigator.pop(c, true),
                    child: const Text('Save refreshed draft'),
                  ),
                ],
              ),
            );
            if (approved != true || !context.mounted) return;
            await api.request(
              '$operationsRoot/shortlists',
              method: 'POST',
              data: {
                'name': '${row['name']} · refreshed'.substring(
                  0,
                  math.min(160, '${row['name']} · refreshed'.length),
                ),
                'job_role_id': preview['job_role_id'],
                'rule_version_id': preview['rule_version_id'],
                'student_ids': preview['student_ids'],
                'finalized': false,
              },
            );
            reload();
            if (context.mounted) {
              toast(
                context,
                'Refreshed draft saved. Review and approve before submission.',
              );
            }
          } catch (e) {
            if (context.mounted) toast(context, errorText(e));
          }
        },
        child: const Text('Recheck / refresh'),
      ),
      for (final action
          in row['finalized'] == true ? ['reopen'] : ['finalize', 'approve'])
        OutlinedButton(
          onPressed: () async {
            if (await showEditor(
              context,
              '${fieldLabel(action)} shortlist',
              [FieldSpec('reason', 'Reason', required: action == 'reopen')],
              {},
              (values) => api.request(
                '$operationsRoot/shortlists/${row['id']}/action',
                method: 'POST',
                data: {
                  'action': action,
                  'expected_version': row['record_version'] ?? 1,
                  'reason': values['reason'] ?? '',
                },
              ),
            )) {
              reload();
            }
          },
          child: Text(fieldLabel(action)),
        ),
      if (row['approved_at'] != null) const Status('Officer approved'),
      if (row['finalized'] != true)
        TextButton(
          onPressed: () async {
            if (await showEditor(
              context,
              'Add candidates to draft',
              const [
                FieldSpec(
                  'student_ids',
                  'Student IDs (comma separated)',
                  required: true,
                ),
                FieldSpec(
                  'override_reason',
                  'Officer override reason (only for ineligible/incomplete)',
                ),
              ],
              {},
              (values) => api.request(
                '$operationsRoot/shortlists/${row['id']}/add',
                method: 'POST',
                data: {
                  'student_ids': values['student_ids']
                      .toString()
                      .split(',')
                      .map((v) => v.trim())
                      .where((v) => v.isNotEmpty)
                      .toList(),
                  'override_reason': values['override_reason'] ?? '',
                  'expected_version': row['record_version'] ?? 1,
                },
              ),
            )) {
              reload();
            }
          },
          child: const Text('Bulk add / explicit override'),
        ),
      TextButton(
        onPressed: () async {
          try {
            final data = await api.request(
              '$operationsRoot/shortlists/${row['id']}/history',
            );
            if (context.mounted) {
              showDialog(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Shortlist history'),
                  content: SizedBox(
                    width: 650,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final e in data['items'])
                            ListTile(
                              title: Text(fieldLabel(e['action'])),
                              subtitle: Text(
                                '${e['created_at']} · ${e['actor_name'] ?? 'Authorized staff'}\n${e['detail']}',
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
              );
            }
          } catch (e) {
            if (context.mounted) toast(context, errorText(e));
          }
        },
        child: const Text('History'),
      ),
      PopupMenuButton<String>(
        tooltip: 'Compare shortlists',
        itemBuilder: (_) => [
          for (final other in choices)
            if (other['id'] != row['id'])
              PopupMenuItem(value: other['id'], child: Text(other['name'])),
        ],
        onSelected: (id) async {
          try {
            final data = await api.request(
              '$operationsRoot/shortlists/${row['id']}/compare/$id',
            );
            if (context.mounted) {
              showDialog(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Membership comparison'),
                  content: Text(
                    '${data['left']} / ${data['right']}\nShared: ${data['shared']}\nOnly left: ${data['left_only']}\nOnly right: ${data['right_only']}',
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
          } catch (e) {
            if (context.mounted) toast(context, errorText(e));
          }
        },
        child: const Padding(
          padding: EdgeInsets.all(10),
          child: Text('Compare shortlist'),
        ),
      ),
    ],
  );
}
