part of '../../main.dart';

class OperationalImportsPage extends StatefulWidget {
  const OperationalImportsPage({super.key});
  @override
  State<OperationalImportsPage> createState() => _OperationalImportsPageState();
}

class _OperationalImportsPageState extends State<OperationalImportsPage> {
  String kind = 'contacts';
  final drive = TextEditingController(), round = TextEditingController();
  dynamic preview, columnInfo;
  List<int>? fileBytes;
  String? fileName;
  Map<String, dynamic> columnMapping = {};
  bool busy = false;
  String? error;
  @override
  void dispose() {
    drive.dispose();
    round.dispose();
    super.dispose();
  }

  Future<void> upload() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv', 'xlsx'],
    );
    if (picked.isEmpty || !mounted) return;
    final file = picked.single;
    setState(() {
      busy = true;
      error = null;
      preview = null;
      columnInfo = null;
    });
    try {
      fileBytes = await file.readAsBytes();
      fileName = file.name;
      if (kind != 'results') {
        final result = await api.request(
          '/v1/exchange/$kind/columns',
          method: 'POST',
          data: FormData.fromMap({
            'file': MultipartFile.fromBytes(fileBytes!, filename: fileName),
          }),
        );
        if (mounted) {
          setState(() {
            columnInfo = result;
            columnMapping = Map<String, dynamic>.from(result['mapping']);
          });
        }
        return;
      }
      final form = FormData.fromMap({
        'file': MultipartFile.fromBytes(fileBytes!, filename: fileName),
        if (kind != 'contacts') 'drive_id': drive.text.trim(),
      });
      final path = kind == 'results'
          ? '$lifecycleRoot/results/import-preview'
          : '/v1/exchange/$kind/preview';
      final data = await api.request(path, method: 'POST', data: form);
      if (mounted) setState(() => preview = data);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> validateMapping() async {
    setState(() {
      busy = true;
      error = null;
      preview = null;
    });
    try {
      final data = await api.request(
        '/v1/exchange/$kind/preview',
        method: 'POST',
        data: FormData.fromMap({
          'file': MultipartFile.fromBytes(fileBytes!, filename: fileName),
          'mapping': jsonEncode(columnMapping),
          if (kind != 'contacts') 'drive_id': drive.text.trim(),
        }),
      );
      if (mounted) setState(() => preview = data);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> confirm() async {
    setState(() => busy = true);
    try {
      final operation = preview['operation'] ?? preview;
      final path = kind == 'contacts'
          ? '/v1/exchange/contacts/${preview['token']}/confirm'
          : '$lifecycleRoot/bulk/${operation['id']}/confirm';
      final result = await api.request(path, method: 'POST', data: {});
      if (mounted) {
        setState(() => preview = null);
        toast(context, 'Import committed: ${result['status']}.');
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PageContent(
    children: [
      Heading(
        'Operational imports',
        'Review validated rows before an atomic commit. Existing records are never silently overwritten.',
      ),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          if (api.can('admin.write'))
            OutlinedButton(
              onPressed: () => context.go('/settings/student360'),
              child: const Text('Student / academic workbook tools'),
            ),
          OutlinedButton(
            onPressed: () => context.go('/workflows/companies'),
            child: const Text('Company import tools'),
          ),
        ],
      ),
      const SizedBox(height: 16),
      DropdownButtonFormField<String>(
        isExpanded: true,
        initialValue: kind,
        decoration: const InputDecoration(labelText: 'Import dataset'),
        items: const [
          DropdownMenuItem(value: 'contacts', child: Text('HR contacts')),
          DropdownMenuItem(value: 'results', child: Text('Interview results')),
          DropdownMenuItem(value: 'offers', child: Text('Offer drafts')),
        ],
        onChanged: busy
            ? null
            : (v) => setState(() {
                kind = v!;
                preview = null;
                columnInfo = null;
                fileBytes = null;
                error = null;
              }),
      ),
      if (kind != 'contacts')
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: TextField(
            controller: drive,
            enabled: !busy,
            onChanged: (_) => setState(() => preview = null),
            decoration: const InputDecoration(
              labelText: 'Recruitment drive ID',
              helperText: 'Copy the drive ID from the drive workspace.',
            ),
          ),
        ),
      if (kind == 'results')
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: TextField(
            controller: round,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Round ID for template download',
            ),
          ),
        ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          ImportTemplateButtons(
            path: kind == 'results'
                ? '$lifecycleRoot/results/template'
                : '/v1/exchange/$kind/template',
            query: kind == 'results' ? {'round_id': round.text.trim()} : {},
            filename: '$kind-import-template',
            enabled:
                !busy && (kind != 'results' || round.text.trim().isNotEmpty),
          ),
          FilledButton(
            onPressed: busy ? null : upload,
            child: Text(
              kind == 'results'
                  ? 'Upload and preview CSV/XLSX'
                  : 'Choose Excel / CSV file',
            ),
          ),
        ],
      ),
      if (columnInfo != null)
        Panel(
          'Match uploaded columns',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(fileName ?? ''),
              ImportColumnMapper(
                columns: columnInfo['columns'],
                fields: columnInfo['template_fields'],
                requiredFields: columnInfo['required_fields'],
                samples: Map<String, dynamic>.from(columnInfo['sample']),
                mapping: columnMapping,
                enabled: !busy,
                onChanged: (source, target) => setState(() {
                  columnMapping[source] = target;
                  preview = null;
                }),
              ),
              FilledButton.icon(
                onPressed:
                    busy ||
                        !ImportColumnMapper.isValid(
                          columnMapping,
                          columnInfo['required_fields'],
                        ) ||
                        (kind != 'contacts' && drive.text.trim().isEmpty)
                    ? null
                    : validateMapping,
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Validate mapped data & preview'),
              ),
            ],
          ),
        ),
      if (busy)
        const Padding(
          padding: EdgeInsets.all(16),
          child: LinearProgressIndicator(),
        ),
      if (error != null)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      if (preview != null)
        Panel(
          preview['valid'] == false
              ? 'Validation errors — nothing saved'
              : 'Import review — not committed',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final row in (preview['errors'] ?? []))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Row ${row['row']}: ${row['message']} ${row['fields'] ?? ''}',
                  ),
                ),
              if ((preview['errors'] as List? ?? []).isNotEmpty)
                ImportErrorDownload(
                  errors: List<dynamic>.from(preview['errors']),
                  filename: 'import-errors-$kind.json',
                ),
              for (final row
                  in ((preview['operation'] ?? preview)['preview'] ?? []))
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    (row as Map).entries
                        .map((e) => '${fieldLabel(e.key)}: ${e.value}')
                        .join('\n'),
                  ),
                ),
              if (preview['valid'] != false)
                FilledButton(
                  onPressed: busy ? null : confirm,
                  child: const Text('Confirm reviewed import'),
                ),
            ],
          ),
        ),
      const SizedBox(height: 16),
      const Text(
        'Contacts/offers: maximum 500 rows and 2 MB. Results: maximum 2,000 rows and 5 MB. Reviews expire after five minutes. Offer imports create drafts and retain the existing approval/release workflow.',
      ),
    ],
  );
}
