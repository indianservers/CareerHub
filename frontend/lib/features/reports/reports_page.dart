part of '../../main.dart';

class ReportsPage extends StatelessWidget {
  const ReportsPage({super.key});
  @override
  Widget build(BuildContext context) => PageContent(
    children: [
      const Heading(
        'Reports & data exchange',
        'Export authorized records and import validated student data.',
      ),
      Panel(
        'Student directory export',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Exports contain name, roll number, registration number and status. Contact and family details are excluded.',
              style: TextStyle(color: muted, height: 1.6),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: () async {
                try {
                  final bytes = await api.request(
                    '/export/students',
                    responseType: ResponseType.bytes,
                  );
                  await saveDownload(List<int>.from(bytes), 'students.csv');
                } catch (e) {
                  if (context.mounted) {
                    toast(context, errorText(e));
                  }
                }
              },
              icon: const Icon(Icons.download),
              label: const Text('Export CSV'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () async {
                try {
                  final bytes = await api.request(
                    '/export/students',
                    query: {'format': 'xlsx'},
                    responseType: ResponseType.bytes,
                  );
                  await saveDownload(List<int>.from(bytes), 'students.xlsx');
                } catch (e) {
                  if (context.mounted) {
                    toast(context, errorText(e));
                  }
                }
              },
              icon: const Icon(Icons.table_view_outlined),
              label: const Text('Export Excel'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 24),
      if (api.can('students.write')) const ImportPanel(),
      const SizedBox(height: 24),
      if (api.can('audit.read'))
        Remote(
          path: '/audit',
          builder: (rows, _) => Panel(
            'Recent audit trail',
            child: (rows as List).isEmpty
                ? const Empty(
                    'No changes recorded',
                    'Important changes and exports will appear here.',
                  )
                : Column(
                    children: rows
                        .map<Widget>(
                          (r) => ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(
                              Icons.history,
                              size: 18,
                              color: muted,
                            ),
                            title: Text(
                              '${r['action']} · ${r['entity']}',
                              style: const TextStyle(fontSize: 13),
                            ),
                            subtitle: SelectableText(
                              '${r['created_at']} · ${r['correlation_id']}',
                              style: const TextStyle(
                                fontSize: 10,
                                color: muted,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
          ),
        ),
    ],
  );
}

class ImportPanel extends StatefulWidget {
  const ImportPanel({super.key});
  @override
  State<ImportPanel> createState() => _ImportPanelState();
}

class _ImportPanelState extends State<ImportPanel> {
  List<int>? fileBytes;
  String? fileName;
  final text = TextEditingController(
    text: 'full_name,roll_number,registration_number\n',
  );
  dynamic result;
  bool busy = false;
  String? validated;
  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> run(bool commit) async {
    setState(() => busy = true);
    try {
      final response = await api.request(
        '/import/students',
        method: 'POST',
        query: {'commit': commit},
        data: FormData.fromMap({
          'file': fileBytes != null
              ? MultipartFile.fromBytes(fileBytes!, filename: fileName)
              : MultipartFile.fromString(text.text, filename: 'students.csv'),
        }),
      );
      if (mounted) {
        setState(() {
          result = response;
          validated = !commit && (response['errors'] as List).isEmpty
              ? text.text
              : null;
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

  @override
  Widget build(BuildContext context) => Panel(
    'Import students',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Paste UTF-8 CSV using these headers. Preview validates every row before committing the entire batch.',
          style: TextStyle(color: muted, height: 1.6),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: text,
          enabled: fileBytes == null,
          minLines: 4,
          maxLines: 10,
          decoration: const InputDecoration(labelText: 'CSV data'),
          onChanged: (_) => setState(() => validated = null),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          children: [
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      final picked = await FilePicker.pickFile(
                        type: FileType.custom,
                        allowedExtensions: ['csv', 'xlsx'],
                      );
                      if (picked == null) {
                        return;
                      }
                      final length = await picked.length();
                      if (!context.mounted) {
                        return;
                      }
                      if (length == null || length > 2000000) {
                        toast(context, 'Choose a file no larger than 2 MB.');
                        return;
                      }
                      final bytes = await picked.readAsBytes();
                      if (!mounted) {
                        return;
                      }
                      setState(() {
                        fileBytes = bytes;
                        fileName = picked.name;
                        validated = null;
                        result = null;
                      });
                    },
              icon: const Icon(Icons.upload_file, size: 16),
              label: Text(fileName ?? 'Choose CSV / Excel'),
            ),
            if (fileBytes != null)
              TextButton(
                onPressed: () => setState(() {
                  fileBytes = null;
                  fileName = null;
                  validated = null;
                  result = null;
                }),
                child: const Text('Use pasted CSV'),
              ),
            OutlinedButton(
              onPressed: busy ? null : () => run(false),
              child: const Text('Validate & preview'),
            ),
            FilledButton(
              onPressed: !busy && validated == text.text
                  ? () => run(true)
                  : null,
              child: const Text('Import validated rows'),
            ),
            TextButton(
              onPressed: () => saveDownload(
                utf8.encode('full_name,roll_number,registration_number\n'),
                'student-import-template.csv',
              ),
              child: const Text('Download template'),
            ),
          ],
        ),
        if (result != null)
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: SelectableText(
              const JsonEncoder.withIndent('  ').convert(result),
              style: const TextStyle(fontSize: 12),
            ),
          ),
      ],
    ),
  );
}
