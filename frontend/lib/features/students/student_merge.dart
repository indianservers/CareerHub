part of '../../main.dart';

Future<void> reviewStudentDuplicates(BuildContext context, String id) async {
  final target = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => StudentMergeReview(sourceId: id),
  );
  if (target != null && context.mounted) {
    directoryReturnStates.remove('${api.user?['id']}');
    context.go('/students/$target');
  }
}

class StudentMergeReview extends StatefulWidget {
  final String sourceId;
  const StudentMergeReview({super.key, required this.sourceId});
  @override
  State<StudentMergeReview> createState() => _StudentMergeReviewState();
}

class _StudentMergeReviewState extends State<StudentMergeReview> {
  final reason = TextEditingController();
  dynamic candidates, preview;
  String? target, error;
  bool busy = false, acknowledged = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    reason.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final data = await api.request(
        '/v1/students/${widget.sourceId}/duplicates',
      );
      if (mounted) setState(() => candidates = data);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> action(bool merge) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (merge) {
        final result = await api.request(
          '/v1/students/merge/${preview['token']}/confirm',
          method: 'POST',
        );
        if (mounted) Navigator.pop(context, '${result['student_id']}');
      } else {
        final result = await api.request(
          '/v1/students/${widget.sourceId}/merge/preview',
          method: 'POST',
          data: {'target_id': target, 'reason': reason.text.trim()},
        );
        if (mounted) {
          setState(() {
            preview = result;
            acknowledged = false;
          });
        }
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Review duplicate student profiles'),
    content: SizedBox(
      width: 650,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (busy || candidates == null && error == null)
              const LinearProgressIndicator(),
            if (error != null)
              Text(error!, style: const TextStyle(color: Colors.red)),
            if (candidates != null) ...[
              Text(
                'Source: ${candidates['source']['name']} · ${candidates['source']['student_code'] ?? ''}',
              ),
              const SizedBox(height: 12),
              const Text(
                'Choose the profile to keep. Matching names or shared contact details are suggestions; review them carefully.',
              ),
              if ((candidates['items'] as List).isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('No matching duplicate profiles found.'),
                ),
              for (final item in candidates['items'])
                ListTile(
                  selected: target == item['id'],
                  leading: Icon(
                    target == item['id']
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
                  title: Text(
                    '${item['name']} · ${item['student_code'] ?? item['roll_number']}',
                  ),
                  subtitle: Text(
                    '${item['reason']} · Roll ${item['roll_number']}',
                  ),
                  onTap: busy
                      ? null
                      : () => setState(() {
                          target = item['id'];
                          preview = null;
                          acknowledged = false;
                        }),
                ),
              TextField(
                controller: reason,
                enabled: !busy,
                decoration: const InputDecoration(
                  labelText: 'Reason for merging',
                  helperText: 'At least 5 characters',
                ),
                onChanged: (_) => setState(() {
                  preview = null;
                  acknowledged = false;
                }),
              ),
              if (preview != null) ...[
                const Divider(),
                Text(
                  'Keep ${preview['target_name']}; archive ${preview['source_name']}.',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                Text('${preview['notice']}'),
                const SizedBox(height: 12),
                const Text(
                  'Conflicting personal details · target values will be kept',
                ),
                for (final field in preview['conflicts'])
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      '${fieldLabel(field['field'])}: source ${field['source']} → keep ${field['target']}',
                    ),
                  ),
                const SizedBox(height: 12),
                const Text('Linked records that will move'),
                for (final entry in (preview['counts'] as Map).entries)
                  Text('${fieldLabel(entry.key)}: ${entry.value}'),
                CheckboxListTile(
                  value: acknowledged,
                  title: const Text(
                    'I reviewed the conflicting details and linked placement history.',
                  ),
                  onChanged: busy
                      ? null
                      : (value) => setState(() => acknowledged = value == true),
                ),
              ],
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      if (preview == null)
        FilledButton(
          onPressed: busy || target == null || reason.text.trim().length < 5
              ? null
              : () => action(false),
          child: const Text('Preview merge'),
        ),
      if (preview != null)
        FilledButton(
          onPressed: busy || !acknowledged ? null : () => action(true),
          child: const Text('Merge reviewed profiles'),
        ),
    ],
  );
}
