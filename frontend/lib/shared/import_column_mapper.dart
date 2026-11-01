part of '../main.dart';

/// Keeps uploaded headings visible alongside their destination and a sample.
class ImportColumnMapper extends StatelessWidget {
  final List<dynamic> columns, fields, requiredFields;
  final Map<String, dynamic> mapping, samples;
  final String skipValue;
  final bool enabled;
  final void Function(String source, String target) onChanged;
  const ImportColumnMapper({
    super.key,
    required this.columns,
    required this.fields,
    required this.mapping,
    required this.onChanged,
    this.requiredFields = const [],
    this.samples = const {},
    this.skipValue = '',
    this.enabled = true,
  });

  static bool isValid(
    Map<dynamic, dynamic> mapping,
    List<dynamic> requiredFields, {
    String skipValue = '',
  }) {
    final targets = mapping.values
        .where((v) => v != skipValue && v != '')
        .toList();
    return targets.isNotEmpty &&
        targets.toSet().length == targets.length &&
        requiredFields.every(targets.contains);
  }

  @override
  Widget build(BuildContext context) {
    final targets = mapping.values
        .where((v) => v != skipValue && v != '')
        .toList();
    final missing = requiredFields.where((v) => !targets.contains(v)).toList();
    final duplicate = targets.toSet().length != targets.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Match your Excel / CSV columns',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 6),
        const Text(
          'We suggested matches from your headings. Check each destination, or ignore columns you do not need. Your file can keep its original headings.',
        ),
        const SizedBox(height: 10),
        Text(
          '${targets.length} of ${columns.length} columns mapped · ${columns.length - targets.length} ignored',
        ),
        if (missing.isNotEmpty)
          Text(
            'Required fields to map: ${missing.map((v) => fieldLabel(v)).join(', ')}',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (duplicate)
          Text(
            'Choose a different destination for duplicate matches.',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        const SizedBox(height: 10),
        for (final source in columns)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: DropdownButtonFormField<String>(
              key: ValueKey('column:$source:${mapping[source]}'),
              initialValue: fields.contains(mapping[source])
                  ? mapping[source] as String
                  : skipValue,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'File column: $source',
                helperText:
                    samples[source] == null || '${samples[source]}'.isEmpty
                    ? 'No sample value'
                    : 'Sample: ${samples[source]}',
                helperMaxLines: 2,
              ),
              items: [
                DropdownMenuItem(
                  value: skipValue,
                  child: const Text('Ignore this column'),
                ),
                for (final field in fields)
                  DropdownMenuItem<String>(
                    value: '$field',
                    enabled:
                        mapping[source] == field || !targets.contains(field),
                    child: Text(
                      '${fieldLabel(field)}${requiredFields.contains(field) ? ' *' : ''}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: enabled
                  ? (value) => onChanged('$source', value ?? skipValue)
                  : null,
            ),
          ),
      ],
    );
  }
}
