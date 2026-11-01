part of '../../main.dart';

String gridFieldLabel(String field) =>
    const {
      'cgpa': 'CGPA',
      'sgpa': 'SGPA',
      'annual_ctc': 'Annual CTC',
      'roll_number': 'Roll no.',
      'registration_number': 'Registration no.',
      'class10_percentage': 'Class 10 %',
      'class12_percentage': 'Class 12 %',
      'diploma_percentage': 'Diploma %',
      'active_backlogs': 'Active backlogs',
    }[field] ??
    fieldLabel(field);
String gridOperatorLabel(String op) =>
    const {
      'eq': 'Equals',
      'ne': 'Not equal',
      'gt': 'Greater than',
      'gte': 'At least',
      'lt': 'Less than',
      'lte': 'At most',
      'empty': 'Is empty',
      'not_empty': 'Is not empty',
      'between': 'Between',
      'top_n': 'Top N',
      'in': 'One of',
      'not_in': 'Not one of',
      'starts_with': 'Starts with',
      'ends_with': 'Ends with',
      'this_week': 'This week',
      'this_month': 'This month',
    }[op] ??
    fieldLabel(op);

Widget gridHighlighted(String value, String query) {
  final index = query.isEmpty
      ? -1
      : value.toLowerCase().indexOf(query.toLowerCase());
  return Text.rich(
    TextSpan(
      children: index < 0
          ? [TextSpan(text: value)]
          : [
              TextSpan(text: value.substring(0, index)),
              TextSpan(
                text: value.substring(index, index + query.length),
                style: const TextStyle(
                  backgroundColor: Color(0xFFFFEDB3),
                  fontWeight: FontWeight.w700,
                ),
              ),
              TextSpan(text: value.substring(index + query.length)),
            ],
    ),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );
}

Future<bool> gridConfirm(
  BuildContext context,
  String title,
  String message,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    ) ??
    false;
Future<String?> gridChoose(
  BuildContext context,
  String title,
  List<String> options,
) => showDialog<String>(
  context: context,
  builder: (c) => SimpleDialog(
    title: Text(title),
    children: [
      for (final option in options)
        SimpleDialogOption(
          onPressed: () => Navigator.pop(c, option),
          child: Text(fieldLabel(option)),
        ),
    ],
  ),
);
Future<(String, bool)?> gridViewName(BuildContext context) async {
  final controller = TextEditingController();
  bool shared = false;
  final result = await showDialog<(String, bool)>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, change) => AlertDialog(
        title: const Text('Save grid view'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'View name'),
            ),
            if (api.can('admin.write'))
              CheckboxListTile(
                value: shared,
                onChanged: (v) => change(() => shared = v == true),
                title: const Text('Share with institution'),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (controller.text.trim().isNotEmpty) {
                Navigator.pop(c, (controller.text.trim(), shared));
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
  controller.dispose();
  return result;
}

List<String> gridOperators(String type) => type == 'number'
    ? [
        'eq',
        'ne',
        'gt',
        'gte',
        'lt',
        'lte',
        'between',
        'top_n',
        'empty',
        'not_empty',
      ]
    : type == 'date'
    ? [
        'today',
        'yesterday',
        'this_week',
        'this_month',
        'between',
        'before',
        'after',
        'empty',
        'not_empty',
      ]
    : type == 'boolean'
    ? ['eq', 'ne']
    : type == 'enum'
    ? ['in', 'not_in', 'empty', 'not_empty']
    : [
        'contains',
        'starts_with',
        'ends_with',
        'eq',
        'ne',
        'empty',
        'not_empty',
      ];
dynamic gridFilterValue(String text, String type, String operator) {
  if (type == 'boolean') return text.toLowerCase() == 'true';
  if (['in', 'not_in', 'between'].contains(operator)) {
    return text.split(',').map((s) => s.trim()).toList();
  }
  return text;
}

Future<Map<String, dynamic>?> gridFilterPopover<T>(
  BuildContext context,
  GridColumnDefinition<T> column, {
  List<dynamic> choices = const [],
  bool allowTopN = true,
}) async {
  String operator = gridOperators(column.type).first;
  final value = TextEditingController();
  final search = TextEditingController();
  final selected = <String>{};
  String? error;
  Widget content(BuildContext c, StateSetter change) => SingleChildScrollView(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Filter ${column.title}', style: Theme.of(c).textTheme.titleLarge),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: operator,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Condition'),
          items: [
            for (final op in gridOperators(
              column.type,
            ).where((op) => allowTopN || op != 'top_n'))
              DropdownMenuItem(value: op, child: Text(gridOperatorLabel(op))),
          ],
          onChanged: (v) => change(() => operator = v!),
        ),
        const SizedBox(height: 16),
        if (column.type == 'enum' && ['in', 'not_in'].contains(operator)) ...[
          TextField(
            controller: search,
            decoration: const InputDecoration(labelText: 'Find values'),
            onChanged: (_) => change(() {}),
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: () =>
                    change(() => selected.addAll(choices.map((v) => '$v'))),
                child: const Text('Select all'),
              ),
              TextButton(
                onPressed: () => change(selected.clear),
                child: const Text('Clear selection'),
              ),
            ],
          ),
          SizedBox(
            height: 200,
            child: ListView(
              children: [
                for (final item in choices.where(
                  (v) => '$v'.toLowerCase().contains(search.text.toLowerCase()),
                ))
                  CheckboxListTile(
                    dense: true,
                    value: selected.contains('$item'),
                    onChanged: (v) => change(
                      () => v == true
                          ? selected.add('$item')
                          : selected.remove('$item'),
                    ),
                    title: Text(fieldLabel('$item')),
                  ),
              ],
            ),
          ),
        ] else if (![
          'empty',
          'not_empty',
          'today',
          'yesterday',
          'this_week',
          'this_month',
        ].contains(operator))
          TextField(
            controller: value,
            keyboardType: column.type == 'number'
                ? TextInputType.number
                : TextInputType.text,
            decoration: InputDecoration(
              labelText: operator == 'between'
                  ? 'Lower, upper (comma separated)'
                  : column.type == 'date'
                  ? 'ISO date / UTC datetime'
                  : 'Value',
              helperText: column.type == 'date'
                  ? 'Relative periods use UTC.'
                  : null,
            ),
          ),
        if (column.type == 'date' &&
            ['between', 'before', 'after'].contains(operator))
          Wrap(
            spacing: 8,
            children: [
              for (final index in operator == 'between' ? [0, 1] : [0])
                TextButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: c,
                      firstDate: DateTime(2000),
                      lastDate: DateTime(2100),
                      initialDate: DateTime.now(),
                    );
                    if (picked != null) {
                      final parts = value.text
                          .split(',')
                          .map((v) => v.trim())
                          .toList();
                      while (parts.length <= index) {
                        parts.add('');
                      }
                      parts[index] =
                          '${picked.year}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                      change(() => value.text = parts.join(','));
                    }
                  },
                  icon: const Icon(Icons.calendar_today, size: 16),
                  label: Text(index == 0 ? 'Choose date' : 'Choose end date'),
                ),
            ],
          ),
        if (error != null)
          Text(error!, style: const TextStyle(color: Colors.red)),
        const SizedBox(height: 16),
        Row(
          children: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            const Spacer(),
            FilledButton(
              onPressed: () {
                dynamic parsed = column.type == 'enum'
                    ? selected.toList()
                    : gridFilterValue(value.text, column.type, operator);
                if (['between', 'in', 'not_in'].contains(operator) &&
                    (parsed is! List ||
                        operator == 'between' && parsed.length != 2)) {
                  change(() => error = 'Enter the required values.');
                  return;
                }
                Navigator.pop(c, {
                  'field': column.field,
                  'operator': operator,
                  if (![
                    'empty',
                    'not_empty',
                    'today',
                    'yesterday',
                    'this_week',
                    'this_month',
                  ].contains(operator))
                    'value': parsed,
                });
              },
              child: const Text('Apply'),
            ),
          ],
        ),
      ],
    ),
  );
  final result = MediaQuery.sizeOf(context).width < 700
      ? await showModalBottomSheet<Map<String, dynamic>>(
          context: context,
          isScrollControlled: true,
          builder: (c) => StatefulBuilder(
            builder: (c, change) => Padding(
              padding: EdgeInsets.fromLTRB(
                18,
                24,
                18,
                MediaQuery.viewInsetsOf(c).bottom + 24,
              ),
              child: content(c, change),
            ),
          ),
        )
      : await showDialog<Map<String, dynamic>>(
          context: context,
          builder: (c) => StatefulBuilder(
            builder: (c, change) => AlertDialog(
              content: SizedBox(width: 440, child: content(c, change)),
            ),
          ),
        );
  value.dispose();
  search.dispose();
  return result;
}

Future<List<dynamic>?> gridSortBuilder<T>(
  BuildContext context,
  List<GridColumnDefinition<T>> columns,
  List<dynamic> current,
) async {
  final sorts = List<Map<String, dynamic>>.from(
    current.map((v) => Map<String, dynamic>.from(v)),
  );
  return showDialog<List<dynamic>>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, change) => AlertDialog(
        title: const Text('Sort entire result set'),
        content: SizedBox(
          width: 600,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int i = 0; i < sorts.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Text('${i + 1}'),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: sorts[i]['field'],
                            isExpanded: true,
                            items: [
                              for (final col in columns.where(
                                (col) => !col.hidden,
                              ))
                                DropdownMenuItem(
                                  value: col.field,
                                  child: Text(col.title),
                                ),
                            ],
                            onChanged: (value) =>
                                change(() => sorts[i]['field'] = value),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          tooltip: 'Toggle direction',
                          onPressed: () => change(
                            () => sorts[i]['direction'] =
                                sorts[i]['direction'] == 'asc' ? 'desc' : 'asc',
                          ),
                          icon: Icon(
                            sorts[i]['direction'] == 'asc'
                                ? Icons.arrow_upward
                                : Icons.arrow_downward,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove sort',
                          onPressed: () => change(() => sorts.removeAt(i)),
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                  ),
                TextButton.icon(
                  onPressed: sorts.length >= 5 || columns.isEmpty
                      ? null
                      : () => change(
                          () => sorts.add({
                            'field': columns.firstWhere((c) => !c.hidden).field,
                            'direction': 'asc',
                          }),
                        ),
                  icon: const Icon(Icons.add),
                  label: const Text('Add sort priority'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, sorts),
            child: const Text('Apply'),
          ),
        ],
      ),
    ),
  );
}

Future<bool?> gridColumnSettings<T>(
  BuildContext context,
  List<GridColumnDefinition<T>> columns,
  Set<String> hiddenInput,
  Map<String, double> widthsInput,
  Map<String, String> pinsInput,
  List<String> orderInput,
) async {
  final hidden = Set<String>.from(hiddenInput);
  final widths = Map<String, double>.from(widthsInput);
  final pins = Map<String, String>.from(pinsInput);
  final fields = <String>{...orderInput, ...columns.map((c) => c.field)}
      .where(
        (field) =>
            columns.any((column) => column.field == field) &&
            ![
              'id',
              'student_id',
              'record_version',
              'updated_at',
              'rule_version_id',
              'drive_id',
              'interview_id',
            ].contains(field),
      )
      .toList();
  void move(int from, int to, StateSetter change) => change(() {
    final field = fields.removeAt(from);
    fields.insert(to, field);
  });
  final accepted = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, change) => AlertDialog(
        title: Row(
          children: [
            const Expanded(child: Text('Column layout')),
            IconButton(
              tooltip: 'Close column layout',
              onPressed: () => Navigator.pop(c, false),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        content: SizedBox(
          width: 680,
          height: 460,
          child: ReorderableListView(
            buildDefaultDragHandles: false,
            onReorderItem: (from, to) => move(from, to, change),
            children: [
              for (var i = 0; i < fields.length; i++)
                Padding(
                  key: ValueKey(fields[i]),
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          ReorderableDragStartListener(
                            index: i,
                            child: const Icon(Icons.drag_indicator, size: 20),
                          ),
                          Checkbox(
                            semanticLabel:
                                'Show ${columns.firstWhere((col) => col.field == fields[i]).title}',
                            value: !hidden.contains(fields[i]),
                            onChanged: (v) => change(
                              () => v == true
                                  ? hidden.remove(fields[i])
                                  : hidden.add(fields[i]),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              columns
                                  .firstWhere((col) => col.field == fields[i])
                                  .title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            tooltip:
                                'Move ${columns.firstWhere((col) => col.field == fields[i]).title} up',
                            onPressed: i == 0
                                ? null
                                : () => move(i, i - 1, change),
                            icon: const Icon(Icons.arrow_upward, size: 18),
                          ),
                          IconButton(
                            tooltip:
                                'Move ${columns.firstWhere((col) => col.field == fields[i]).title} down',
                            onPressed: i == fields.length - 1
                                ? null
                                : () => move(i, i + 1, change),
                            icon: const Icon(Icons.arrow_downward, size: 18),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${(widths[fields[i]] ?? 160).round()} px · drag header edge to resize',
                              style: const TextStyle(
                                fontSize: 12,
                                color: muted,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 140,
                            child: DropdownButtonFormField<String>(
                              key: ValueKey('pin:${fields[i]}'),
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Pin position',
                              ),
                              initialValue: pins[fields[i]] ?? 'none',
                              items: const [
                                DropdownMenuItem(
                                  value: 'none',
                                  child: Text('Unpinned'),
                                ),
                                DropdownMenuItem(
                                  value: 'left',
                                  child: Text('Pin left'),
                                ),
                                DropdownMenuItem(
                                  value: 'right',
                                  child: Text('Pin right'),
                                ),
                              ],
                              onChanged: (v) =>
                                  change(() => pins[fields[i]] = v!),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Apply layout'),
          ),
        ],
      ),
    ),
  );
  if (accepted == true) {
    hiddenInput
      ..clear()
      ..addAll(hidden);
    widthsInput
      ..clear()
      ..addAll(widths);
    pinsInput
      ..clear()
      ..addAll(pins);
    orderInput
      ..clear()
      ..addAll(fields);
  }
  return accepted;
}

class GridFilterCanvas<T> extends StatefulWidget {
  final Map<String, dynamic> expression;
  final List<GridColumnDefinition<T>> columns;
  final ValueChanged<Map<String, dynamic>>? onChanged;
  const GridFilterCanvas({
    super.key,
    required this.expression,
    required this.columns,
    this.onChanged,
  });
  @override
  State<GridFilterCanvas<T>> createState() => _GridFilterCanvasState<T>();
}

class _GridFilterCanvasState<T> extends State<GridFilterCanvas<T>> {
  void edited(VoidCallback action) {
    setState(action);
    widget.onChanged?.call(widget.expression);
  }

  Map<String, dynamic> condition() => {
    'field': widget.columns.firstWhere((c) => !c.hidden).field,
    'operator': gridOperators(widget.columns.firstWhere((c) => !c.hidden).type)
        .first,
    'value': '',
  };
  Widget node(Map<String, dynamic> value, VoidCallback? remove) {
    if (value['op'] != null) {
      final children = value['children'] as List;
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFFF5F7FD),
          border: Border.all(color: const Color(0xFFDFE6F5)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Wrap(
              spacing: 8,
              children: [
                DropdownButton<String>(
                  value: value['op'],
                  items: const [
                    DropdownMenuItem(value: 'and', child: Text('All · AND')),
                    DropdownMenuItem(value: 'or', child: Text('Any · OR')),
                  ],
                  onChanged: (v) => edited(() => value['op'] = v),
                ),
                TextButton(
                  onPressed: () => edited(() => children.add(condition())),
                  child: const Text('+ Condition'),
                ),
                TextButton(
                  onPressed: () => edited(
                    () => children.add({
                      'op': 'or',
                      'children': [condition()],
                    }),
                  ),
                  child: const Text('+ Group'),
                ),
                if (remove != null)
                  IconButton(
                    tooltip: 'Remove group',
                    onPressed: remove,
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: children.length,
              onReorderItem: (from, to) => edited(() {
                final item = children.removeAt(from);
                children.insert(to, item);
              }),
              itemBuilder: (c, index) => Container(
                key: ValueKey(identityHashCode(children[index])),
                child: node(
                  children[index],
                  () => edited(() => children.removeAt(index)),
                ),
              ),
            ),
          ],
        ),
      );
    }
    final col = widget.columns.firstWhere(
      (c) => c.field == value['field'],
      orElse: () => widget.columns.first,
    );
    final ops = gridOperators(col.type).where((op) => op != 'top_n').toList();
    return Padding(
      padding: const EdgeInsets.all(6),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SizedBox(
            width: 180,
            child: DropdownButtonFormField<String>(
              initialValue: col.field,
              isExpanded: true,
              items: [
                for (final column in widget.columns.where((c) => !c.hidden))
                  DropdownMenuItem(
                    value: column.field,
                    child: Tooltip(
                      message: column.title,
                      child: Text(
                        column.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
              ],
              onChanged: (v) => edited(() {
                value['field'] = v;
                value['operator'] = gridOperators(
                  widget.columns.firstWhere((c) => c.field == v).type,
                ).first;
              }),
            ),
          ),
          SizedBox(
            width: 160,
            child: DropdownButtonFormField<String>(
              key: ValueKey('${col.field}:${value['operator']}'),
              initialValue: ops.contains(value['operator'])
                  ? value['operator']
                  : ops.first,
              isExpanded: true,
              items: [
                for (final op in ops)
                  DropdownMenuItem(
                    value: op,
                    child: Text(gridOperatorLabel(op)),
                  ),
              ],
              onChanged: (v) => edited(() => value['operator'] = v),
            ),
          ),
          if (![
            'empty',
            'not_empty',
            'today',
            'yesterday',
            'this_week',
            'this_month',
          ].contains(value['operator']))
            SizedBox(
              width: 190,
              child: TextFormField(
                key: ValueKey('${identityHashCode(value)}:${col.field}'),
                initialValue: value['value'] is List
                    ? (value['value'] as List).join(',')
                    : '${value['value'] ?? ''}',
                decoration: const InputDecoration(
                  labelText: 'Value / comma-separated list',
                  isDense: true,
                ),
                onChanged: (v) => edited(
                  () => value['value'] = gridFilterValue(
                    v,
                    col.type,
                    value['operator'],
                  ),
                ),
              ),
            ),
          if (remove != null)
            IconButton(
              tooltip: 'Remove condition',
              onPressed: remove,
              icon: const Icon(Icons.close, size: 18),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => node(widget.expression, null);
}

Future<Map<String, dynamic>?> gridAdvancedFilters<T>(
  BuildContext context,
  List<GridColumnDefinition<T>> columns,
  dynamic current, {
  Future<int> Function(Map<String, dynamic>, CancelToken)? count,
}) async {
  if (columns.isEmpty) return null;
  final expression = current == null
      ? <String, dynamic>{
          'op': 'and',
          'children': [
            {
              'field': columns.firstWhere((c) => !c.hidden).field,
              'operator': 'contains',
              'value': '',
            },
          ],
        }
      : Map<String, dynamic>.from(jsonDecode(jsonEncode(current)));
  if (!expression.containsKey('op')) {
    final original = Map<String, dynamic>.from(expression);
    expression
      ..clear()
      ..addAll({
        'op': 'and',
        'children': [original],
      });
  }
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (c) => GridAdvancedFilterDialog<T>(
      columns: columns,
      expression: expression,
      count: count,
    ),
  );
}

class GridAdvancedFilterDialog<T> extends StatefulWidget {
  final List<GridColumnDefinition<T>> columns;
  final Map<String, dynamic> expression;
  final Future<int> Function(Map<String, dynamic>, CancelToken)? count;
  const GridAdvancedFilterDialog({
    super.key,
    required this.columns,
    required this.expression,
    this.count,
  });
  @override
  State<GridAdvancedFilterDialog<T>> createState() =>
      _GridAdvancedFilterDialogState<T>();
}

class _GridAdvancedFilterDialogState<T>
    extends State<GridAdvancedFilterDialog<T>> {
  Timer? timer;
  CancelToken? pending;
  int sequence = 0;
  String message = '';
  bool busy = false;
  @override
  void initState() {
    super.initState();
    preview();
  }

  @override
  void dispose() {
    timer?.cancel();
    pending?.cancel();
    super.dispose();
  }

  void preview() {
    if (widget.count == null) return;
    timer?.cancel();
    pending?.cancel();
    final ticket = ++sequence;
    busy = true;
    message = 'Counting matching records…';
    timer = Timer(const Duration(milliseconds: 450), () async {
      pending = CancelToken();
      try {
        final total = await widget.count!(widget.expression, pending!);
        if (mounted && ticket == sequence) {
          setState(() {
            busy = false;
            message = '$total matching records';
          });
        }
      } catch (e) {
        if (mounted && ticket == sequence) {
          setState(() {
            busy = false;
            message = errorText(e);
          });
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Temporary grid filters'),
    content: SizedBox(
      width: 900,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'These filters change this view only. Official company eligibility criteria are unchanged.',
            ),
            const SizedBox(height: 12),
            if (busy) const LinearProgressIndicator(),
            Text(
              message,
              style: const TextStyle(fontWeight: FontWeight.w600, color: blue),
            ),
            GridFilterCanvas<T>(
              expression: widget.expression,
              columns: widget.columns,
              onChanged: (_) => setState(preview),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, widget.expression),
        child: const Text('Apply filter'),
      ),
    ],
  );
}

Future<Map<String, dynamic>?> gridMobileEdit<T>(
  BuildContext context,
  List<GridColumnDefinition<T>> columns,
  T row,
) async {
  final values = <String, dynamic>{};
  final fields = [
    for (final col in columns)
      FieldSpec(
        col.field,
        col.title,
        options: col.options == null
            ? null
            : {
                for (final value in col.options!)
                  '$value': fieldLabel('$value'),
              },
      ),
  ];
  final result = await showEditor(
    context,
    'Edit authorized fields',
    fields,
    {for (final col in columns) col.field: col.value(row)},
    (v) async {
      values.addAll(v);
    },
  );
  return result ? values : null;
}

Future<void> showStudentGridPreview(BuildContext context, String id) async {
  final uri = GoRouterState.of(context).uri;
  context.go(
    Uri(
      path: '/students/$id',
      queryParameters: {
        'section': 'overview',
        if (uri.path == '/students') 'returnTo': uri.toString(),
      },
    ).toString(),
  );
}

Future<void> showGridRecordPreview(
  BuildContext context,
  String title,
  Map<String, dynamic> values,
  String module,
) => showDialog(
  context: context,
  builder: (c) => AlertDialog(
    title: Text(values['name'] ?? values['title'] ?? title),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final e in values.entries.where(
              (e) =>
                  !e.key.endsWith('_id') &&
                  !['id', 'record_version'].contains(e.key),
            ))
              ListTile(
                dense: true,
                title: Text(fieldLabel(e.key)),
                subtitle: Text('${e.value ?? '—'}'),
              ),
          ],
        ),
      ),
    ),
    actions: [
      if (module == 'companies')
        TextButton(
          onPressed: () {
            Navigator.pop(c);
            context.go('/companies/${values['id']}');
          },
          child: const Text('Company 360'),
        ),
      TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close')),
    ],
  ),
);
Future<void> showGridExport(BuildContext context, dynamic job) => showDialog(
  context: context,
  builder: (c) => AlertDialog(
    title: const Text('Private export job'),
    content: SizedBox(
      width: 480,
      child: Remote(
        path: '/v1/operations/exports',
        builder: (data, reload) {
          final jobs = (data['items'] as List).where(
            (r) => r['id'] == job['id'],
          );
          final row = jobs.isEmpty ? null : jobs.first;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(job['filename']),
              Text('${job['count']} records · ${row?['status'] ?? 'queued'}'),
              if (row != null)
                Text('${row['progress_count'] ?? 0} rows processed'),
              TextButton.icon(
                onPressed: reload,
                icon: const Icon(Icons.refresh),
                label: const Text('Refresh progress'),
              ),
              if (row?['status'] == 'ready')
                FilledButton.icon(
                  onPressed: () async {
                    try {
                      final bytes = await api.request(
                        '/v1/operations/exports/${job['id']}/download',
                        responseType: ResponseType.bytes,
                      );
                      await saveDownload(
                        List<int>.from(bytes),
                        job['filename'],
                      );
                    } catch (e) {
                      if (c.mounted) toast(c, errorText(e));
                    }
                  },
                  icon: const Icon(Icons.download),
                  label: const Text('Download secured file'),
                ),
              if (row?['status'] == 'failed')
                Text(row['error'] ?? 'Export failed'),
            ],
          );
        },
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(c), child: const Text('Close')),
    ],
  ),
);

Widget gridActiveFilterChips(
  dynamic root,
  ValueChanged<Map<String, dynamic>?> changed,
) {
  final leaves = <({List<int> path, String label, dynamic node})>[];
  void visit(dynamic node, List<int> path, List<String> logic) {
    if (node['op'] != null) {
      for (int i = 0; i < (node['children'] as List).length; i++) {
        visit(
          node['children'][i],
          [...path, i],
          [...logic, node['op'].toString().toUpperCase()],
        );
      }
    } else {
      final prefix = logic.isEmpty ? '' : '${logic.join(' / ')} · ';
      leaves.add((
        path: path,
        label:
            '$prefix${fieldLabel(node['field'])} ${gridOperatorLabel(node['operator'])} ${node['value'] ?? ''}',
        node: node,
      ));
    }
  }

  visit(root, [], []);
  Map<String, dynamic>? prune(
    Map<String, dynamic> node,
    List<int> target,
    int depth,
  ) {
    if (depth == target.length) return null;
    final children = List<dynamic>.from(node['children']);
    final value = prune(
      Map<String, dynamic>.from(children[target[depth]]),
      target,
      depth + 1,
    );
    if (value == null) {
      children.removeAt(target[depth]);
    } else {
      children[target[depth]] = value;
    }
    if (children.isEmpty) return null;
    if (children.length == 1) return Map<String, dynamic>.from(children.single);
    return {'op': node['op'], 'children': children};
  }

  return Wrap(
    spacing: 6,
    runSpacing: 4,
    children: [
      for (final leaf in leaves)
        InputChip(
          label: Text(leaf.label, maxLines: 1, overflow: TextOverflow.ellipsis),
          tooltip: leaf.label,
          onDeleted: () =>
              changed(prune(Map<String, dynamic>.from(root), leaf.path, 0)),
        ),
    ],
  );
}
