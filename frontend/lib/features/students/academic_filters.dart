part of '../../main.dart';

List<GridColumnDefinition<Map<String, dynamic>>> academicFilterColumns({
  bool external = false,
}) => [
  for (final entry in {
    'department': 'Department',
    'course': 'Course / degree',
    'batch': 'Academic batch',
    'branch': 'Branch / specialization',
    'graduation_year': 'Graduation year',
    'current_semester': 'Current semester',
    'class10_percentage': '10th percentage',
    'class12_percentage': '12th / intermediate %',
    'diploma_percentage': 'Diploma percentage',
    'cgpa': 'Current cumulative CGPA / 10',
    'active_backlogs': 'Active backlogs',
    'historical_backlogs': 'Historical backlogs',
    'recorded_semesters': 'Semesters with results',
    'all_semesters_min_sgpa': 'Lowest recorded semester SGPA / 10',
    if (!external) 'semester_verification': 'Latest semester verification',
    for (var n = 1; n <= 20; n++) ...{
      'semester_${n}_sgpa': 'Semester $n · SGPA / 10',
      'semester_${n}_cgpa': 'Semester $n · cumulative CGPA / 10',
    },
  }.entries)
    GridColumnDefinition(
      field: entry.key,
      title: entry.value,
      type:
          [
            'department',
            'course',
            'batch',
            'branch',
            'semester_verification',
          ].contains(entry.key)
          ? 'text'
          : 'number',
      value: (row) => row[entry.key],
    ),
];

Map<String, dynamic>? academicExpression(dynamic value) {
  if (value == null || value == '') return null;
  try {
    return Map<String, dynamic>.from(
      value is String ? jsonDecode(value) : value,
    );
  } catch (_) {
    return null;
  }
}

int academicRuleCount(dynamic value) {
  final node = academicExpression(value);
  if (node == null) return 0;
  if (node['op'] != null) {
    return (node['children'] as List? ?? []).fold<int>(
      0,
      (sum, child) => sum + academicRuleCount(child),
    );
  }
  return 1;
}

String academicRuleSummary(dynamic value) =>
    'Academic rules · ${academicRuleCount(value)} conditions';

Future<Map<String, dynamic>?> showAcademicFilters(
  BuildContext context,
  dynamic current, {
  bool external = false,
  required Future<int> Function(Map<String, dynamic>, CancelToken) count,
}) => showDialog<Map<String, dynamic>>(
  context: context,
  builder: (_) => AcademicFilterDialog(
    initial: academicExpression(current),
    external: external,
    count: count,
  ),
);

class AcademicFilterDialog extends StatefulWidget {
  final Map<String, dynamic>? initial;
  final bool external;
  final Future<int> Function(Map<String, dynamic>, CancelToken) count;
  const AcademicFilterDialog({
    super.key,
    this.initial,
    this.external = false,
    required this.count,
  });
  @override
  State<AcademicFilterDialog> createState() => _AcademicFilterDialogState();
}

class _AcademicFilterDialogState extends State<AcademicFilterDialog> {
  late Map<String, dynamic> expression;
  Timer? timer;
  CancelToken? cancellation;
  int revision = 0;
  int? total;
  String? error;
  bool counting = true;
  @override
  void initState() {
    super.initState();
    expression = widget.initial == null
        ? {'op': 'and', 'children': <dynamic>[]}
        : Map<String, dynamic>.from(jsonDecode(jsonEncode(widget.initial)));
    if (!expression.containsKey('op')) {
      expression = {
        'op': 'and',
        'children': [expression],
      };
    }
    preview();
  }

  @override
  void dispose() {
    timer?.cancel();
    cancellation?.cancel();
    super.dispose();
  }

  void preview() {
    timer?.cancel();
    cancellation?.cancel();
    final ticket = ++revision;
    counting = true;
    error = null;
    timer = Timer(const Duration(milliseconds: 350), () async {
      final token = CancelToken();
      cancellation = token;
      try {
        final value = await widget.count(expression, token);
        if (mounted && ticket == revision) {
          setState(() {
            total = value;
            counting = false;
          });
        }
      } catch (e) {
        if (mounted && ticket == revision) {
          setState(() {
            error = errorText(e);
            counting = false;
          });
        }
      }
    });
  }

  void preset(List<Map<String, dynamic>> conditions) => setState(() {
    (expression['children'] as List).add(
      conditions.length == 1
          ? conditions.single
          : {'op': 'and', 'children': conditions},
    );
    preview();
  });
  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
    title: Row(
      children: [
        const Icon(Icons.school_outlined, color: Color(0xFF1760FF)),
        const SizedBox(width: 12),
        const Expanded(child: Text('Academic filters')),
        IconButton(
          tooltip: 'Close academic filters',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close),
        ),
      ],
    ),
    content: SizedBox(
      width: 960,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Build a precise student cohort',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'AND matches every condition. OR matches any condition. Add groups to combine them. Percentages use 0–100; CGPA and SGPA use 0–10.',
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.add, size: 16),
                  label: const Text('10th & 12th ≥ 60%'),
                  onPressed: () => preset([
                    {
                      'field': 'class10_percentage',
                      'operator': 'gte',
                      'value': 60,
                    },
                    {
                      'field': 'class12_percentage',
                      'operator': 'gte',
                      'value': 60,
                    },
                  ]),
                ),
                ActionChip(
                  label: const Text('No active backlogs'),
                  onPressed: () => preset([
                    {'field': 'active_backlogs', 'operator': 'eq', 'value': 0},
                  ]),
                ),
                ActionChip(
                  label: const Text('Every semester ≥ 7'),
                  onPressed: () => preset([
                    {
                      'field': 'all_semesters_min_sgpa',
                      'operator': 'gte',
                      'value': 7,
                    },
                  ]),
                ),
              ],
            ),
            const SizedBox(height: 12),
            GridFilterCanvas<Map<String, dynamic>>(
              key: ValueKey(identityHashCode(expression)),
              expression: expression,
              columns: academicFilterColumns(external: widget.external),
              onChanged: (_) => setState(preview),
            ),
            const SizedBox(height: 10),
            const Text(
              'Semester conditions use recorded results for the current degree. Missing marks do not satisfy numeric conditions; use “Is empty” to find missing records.',
              style: TextStyle(fontSize: 12, color: Color(0xFF60718C)),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: error == null
                    ? const Color(0xFFEDF5FF)
                    : const Color(0xFFFFEEEE),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  if (counting)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Icon(
                      error == null
                          ? Icons.people_outline
                          : Icons.error_outline,
                      color: error == null
                          ? const Color(0xFF1760FF)
                          : Colors.red,
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      counting
                          ? 'Checking matching students…'
                          : error ??
                                '$total ${total == 1 ? 'student matches' : 'students match'}',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => setState(() {
          expression = {'op': 'and', 'children': <dynamic>[]};
          preview();
        }),
        child: const Text('Clear rules'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton.icon(
        onPressed: counting || error != null
            ? null
            : () => Navigator.pop(context, expression),
        icon: const Icon(Icons.check),
        label: const Text('Apply filters'),
      ),
    ],
  );
}
