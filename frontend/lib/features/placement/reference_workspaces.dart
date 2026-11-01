part of '../../main.dart';

Widget referenceCard(
  Widget child, {
  EdgeInsets padding = const EdgeInsets.all(18),
  double? minHeight,
}) => Container(
  constraints: minHeight == null ? null : BoxConstraints(minHeight: minHeight),
  padding: padding,
  decoration: BoxDecoration(
    color: Colors.white,
    border: Border.all(color: const Color(0xFFE4EAF7)),
    borderRadius: BorderRadius.circular(14),
  ),
  child: Material(type: MaterialType.transparency, child: child),
);
Widget referenceMetric(
  String label,
  String value,
  IconData icon,
  Color color,
  String caption,
) => referenceCard(
  Row(
    children: [
      Container(
        width: 54,
        height: 54,
        decoration: BoxDecoration(
          color: color.withValues(alpha: .09),
          borderRadius: BorderRadius.circular(17),
        ),
        child: Icon(icon, color: color, size: 29),
      ),
      const SizedBox(width: 18),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontSize: 13, color: crmMuted)),
            const SizedBox(height: 5),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 27,
                fontWeight: FontWeight.w800,
                color: crmInk,
              ),
            ),
            Text(
              caption,
              style: const TextStyle(fontSize: 12, color: crmMuted),
            ),
          ],
        ),
      ),
    ],
  ),
);

class ReferenceWorkspaceFrame extends StatelessWidget {
  final Widget child;
  const ReferenceWorkspaceFrame({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context).copyWith(
      textTheme: Theme.of(context).textTheme.apply(fontFamily: 'CampusForm'),
      inputDecorationTheme: const InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        contentPadding: EdgeInsets.symmetric(horizontal: 13, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(7)),
          borderSide: BorderSide(color: workspaceLine),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(7)),
          borderSide: BorderSide(color: workspaceLine),
        ),
      ),
    ),
    child: DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'CampusForm'),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFFF0F8FF), Color(0xFFF8F5FF), Color(0xFFF4F9FF)],
          ),
        ),
        child: child,
      ),
    ),
  );
}

Widget referenceBreadcrumb(String label) => Padding(
  padding: const EdgeInsets.only(bottom: 16),
  child: Row(
    children: [
      const Icon(Icons.home_outlined, size: 15, color: crmMuted),
      const SizedBox(width: 12),
      const Icon(Icons.chevron_right, size: 16, color: crmMuted),
      const SizedBox(width: 12),
      Text(label, style: const TextStyle(color: crmMuted, fontSize: 12)),
    ],
  ),
);

class ReferenceReportInsight extends StatelessWidget {
  final List<Map<String, dynamic>> rows;
  final int mode;
  const ReferenceReportInsight({
    super.key,
    required this.rows,
    required this.mode,
  });
  bool isAverage(String field) =>
      field.contains('average') ||
      field.contains('percentage') ||
      field.contains('rate');
  num insightValue(String field) {
    final values = rows.map((r) => r[field]).whereType<num>().toList();
    final sum = values.fold<num>(0, (a, b) => a + b);
    return isAverage(field) && values.isNotEmpty ? sum / values.length : sum;
  }

  @override
  Widget build(BuildContext context) {
    final fields = <String>{
      for (final row in rows)
        for (final entry in row.entries)
          if (entry.value is num) entry.key,
    }.take(5).toList();
    if (rows.isEmpty || fields.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(28),
        child: Text('No numeric report data for this selection.'),
      );
    }
    final field = fields.first;
    final peak = rows
        .map((r) => (r[field] as num?)?.toDouble() ?? 0)
        .fold<double>(1, (a, b) => math.max(a, b));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Summary of the current report page',
          style: TextStyle(color: crmMuted, fontSize: 12),
        ),
        const SizedBox(height: 16),
        if (mode == 1)
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final f in fields)
                SizedBox(
                  width: 220,
                  child: referenceMetric(
                    fieldLabel(f),
                    insightValue(f).toStringAsFixed(1),
                    Icons.insights,
                    crmAccent,
                    '${isAverage(f) ? 'Average' : 'Sum'} across ${rows.length} rows',
                  ),
                ),
            ],
          )
        else if (mode == 2)
          for (final row in rows.take(15))
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${row['group'] ?? row['name'] ?? row.values.first} · ${row[field] ?? 0} ${fieldLabel(field)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: (((row[field] as num?)?.toDouble() ?? 0) / peak)
                        .clamp(0, 1),
                    minHeight: 12,
                    borderRadius: BorderRadius.circular(4),
                    backgroundColor: const Color(0xFFEAF0FF),
                  ),
                ],
              ),
            )
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: [
                const DataColumn(label: Text('Metric')),
                for (final row in rows)
                  DataColumn(
                    label: SizedBox(
                      width: 160,
                      child: Text(
                        '${row['group'] ?? row['name'] ?? row.values.first}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
              ],
              rows: [
                for (final f in fields)
                  DataRow(
                    cells: [
                      DataCell(Text(fieldLabel(f))),
                      for (final row in rows)
                        DataCell(Text('${row[f] ?? '—'}')),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
