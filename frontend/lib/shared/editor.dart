part of '../main.dart';

class FieldSpec {
  final String key, label;
  final bool required;
  final String type;
  final Map<String, String>? options;
  final String? dependsOn;
  final Map<String, String> Function(Map<String, dynamic>)? choicesBuilder;
  final Map<String, Map<String, String>>? selectionValues;
  final Map<String, Map<String, String>>? optionGroups;
  const FieldSpec(
    this.key,
    this.label, {
    this.required = false,
    this.type = 'text',
    this.options,
    this.dependsOn,
    this.choicesBuilder,
    this.selectionValues,
    this.optionGroups,
  });
}

List<FieldSpec> studentFields(dynamic catalog) => [
  const FieldSpec('full_name', 'Full name', required: true),
  const FieldSpec('roll_number', 'Roll number', required: true),
  const FieldSpec('registration_number', 'Registration number', required: true),
  FieldSpec(
    'department_id',
    'Department',
    options: {for (final r in catalog['departments']) r['id']: r['name']},
  ),
  FieldSpec(
    'course_id',
    'Course',
    options: {for (final r in catalog['courses']) r['id']: r['name']},
  ),
  FieldSpec(
    'batch_id',
    'Academic batch',
    options: {for (final r in catalog['batches']) r['id']: r['name']},
  ),
];
const companyFields = [
  FieldSpec('name', 'Company name', required: true),
  FieldSpec('website', 'Website'),
  FieldSpec('industry', 'Industry'),
  FieldSpec(
    'status',
    'Relationship status',
    options: {
      'prospect': 'Prospect',
      'contacted': 'Contacted',
      'interested': 'Interested',
      'confirmed': 'Confirmed',
      'active': 'Active',
      'completed': 'Completed',
      'archived': 'Archived',
    },
  ),
];
Future<bool> showEditor(
  BuildContext context,
  String title,
  List<FieldSpec> fields,
  Map initial,
  Future<dynamic> Function(Map<String, dynamic>) save,
) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          Editor(title: title, fields: fields, initial: initial, save: save),
    ) ??
    false;

class Editor extends StatefulWidget {
  final String title;
  final List<FieldSpec> fields;
  final Map initial;
  final Future<dynamic> Function(Map<String, dynamic>) save;
  const Editor({
    super.key,
    required this.title,
    required this.fields,
    required this.initial,
    required this.save,
  });
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  final form = GlobalKey<FormState>();
  final Map<String, TextEditingController> controllers = {};
  final Map<String, String?> choices = {};
  final Map<String, Set<String>> multiple = {};
  bool busy = false;
  bool closing = false;
  late String initialValues;
  String? error;
  final serverErrors = <String, String>{};
  @override
  void initState() {
    super.initState();
    for (final f in widget.fields) {
      if (['multiselect', 'tags'].contains(f.type)) {
        multiple[f.key] = Set<String>.from(
          f.type == 'tags'
              ? '${widget.initial[f.key] ?? ''}'
                    .split(',')
                    .map((v) => v.trim())
                    .where((v) => v.isNotEmpty)
              : widget.initial[f.key] as List? ?? [],
        );
      } else if (f.options != null) {
        choices[f.key] =
            widget.initial[f.key]?.toString() ??
            (f.key == 'status' ? 'prospect' : null);
      } else {
        controllers[f.key] = TextEditingController(
          text: widget.initial[f.key]?.toString() ?? '',
        );
      }
    }
    initialValues = jsonEncode(values);
  }

  Map<String, dynamic> get values => {
    for (final field in widget.fields)
      field.key: ['multiselect', 'tags'].contains(field.type)
          ? (multiple[field.key]!.toList()..sort())
          : field.options != null
          ? choices[field.key]
          : controllers[field.key]?.text.trim(),
  };
  bool get dirty => jsonEncode(values) != initialValues;
  bool dateField(FieldSpec field) =>
      field.type == 'date' || field.label.contains('YYYY-MM-DD');
  Future<void> close([bool saved = false]) async {
    if (busy && !saved) return;
    if (!saved && dirty && !await confirmDiscardChanges(context)) return;
    if (!mounted) return;
    setState(() => closing = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.pop(context, saved);
  }

  @override
  void dispose() {
    for (final c in controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void applyChoice(FieldSpec field, String? value) {
    choices[field.key] = value;
    clearDependentChoices(field.key);
    for (final e
        in field.selectionValues?[value]?.entries ??
            <MapEntry<String, String>>[]) {
      controllers[e.key]?.text = e.value;
      if (choices.containsKey(e.key)) choices[e.key] = e.value;
    }
  }

  void clearDependentChoices(String key) {
    for (final field in widget.fields.where(
      (field) => field.dependsOn == key,
    )) {
      choices[field.key] = null;
      controllers[field.key]?.clear();
      clearDependentChoices(field.key);
    }
  }

  Map<String, String> effectiveOptions(FieldSpec field) {
    if (field.choicesBuilder != null) {
      return field.choicesBuilder!({
        ...widget.initial,
        for (final entry in controllers.entries) entry.key: entry.value.text,
        ...choices,
      });
    }
    if (field.optionGroups == null) {
      return {
        ...field.options ?? {},
        for (final value in multiple[field.key] ?? <String>{})
          if (!(field.options ?? {}).containsKey(value))
            value: '$value (existing value)',
      };
    }
    final parent =
        choices[field.dependsOn] ?? widget.initial[field.dependsOn] ?? 'India';
    final result = Map<String, String>.from(field.optionGroups![parent] ?? {});
    final current = choices[field.key];
    if (current != null && widget.initial[field.dependsOn] == parent) {
      result.putIfAbsent(current, () => '$current (existing value)');
    }
    return result;
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: closing,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) close();
    },
    child: AlertDialog(
      title: Row(
        children: [
          Expanded(child: Text(widget.title)),
          IconButton(
            tooltip: 'Close editor',
            onPressed: busy ? null : close,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            onChanged: () => setState(serverErrors.clear),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final field in widget.fields)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: ['multiselect', 'tags'].contains(field.type)
                        ? FormField<List<String>>(
                            initialValue: multiple[field.key]!.toList(),
                            validator: (value) =>
                                serverErrors[field.key] ??
                                (field.required &&
                                        (value == null || value.isEmpty)
                                    ? 'Select at least one'
                                    : null),
                            builder: (state) => Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  field.label,
                                  style: const TextStyle(color: muted),
                                ),
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final entry in effectiveOptions(
                                      field,
                                    ).entries)
                                      FilterChip(
                                        label: Text(entry.value),
                                        selected: multiple[field.key]!.contains(
                                          entry.key,
                                        ),
                                        onSelected: busy
                                            ? null
                                            : (value) => setState(() {
                                                value
                                                    ? multiple[field.key]!.add(
                                                        entry.key,
                                                      )
                                                    : multiple[field.key]!
                                                          .remove(entry.key);
                                                state.didChange(
                                                  multiple[field.key]!.toList(),
                                                );
                                              }),
                                      ),
                                  ],
                                ),
                                if (state.errorText != null)
                                  Text(
                                    state.errorText!,
                                    style: const TextStyle(color: Colors.red),
                                  ),
                              ],
                            ),
                          )
                        : field.options != null
                        ? field.key == 'company_id' && api.can('companies.read')
                              ? RemoteCompanyOptionField(
                                  label: field.label,
                                  value: choices[field.key],
                                  options: effectiveOptions(field),
                                  required: field.required,
                                  enabled: !busy,
                                  errorText: serverErrors[field.key],
                                  onChanged: (value) =>
                                      setState(() => applyChoice(field, value)),
                                )
                              : effectiveOptions(field).length > 12
                              ? SearchableOptionField(
                                  key: ValueKey(
                                    '${field.key}:${choices[field.dependsOn]}',
                                  ),
                                  label: field.label,
                                  errorText: serverErrors[field.key],
                                  value: choices[field.key],
                                  options: effectiveOptions(field),
                                  required: field.required,
                                  enabled: !busy,
                                  onChanged: (value) =>
                                      setState(() => applyChoice(field, value)),
                                )
                              : DropdownButtonFormField<String>(
                                  key: ValueKey(
                                    '${field.key}:${choices[field.key]}:${field.dependsOn == null ? "" : choices[field.dependsOn]}',
                                  ),
                                  initialValue:
                                      effectiveOptions(field)
                                          .containsKey(choices[field.key])
                                      ? choices[field.key]
                                      : null,
                                  isExpanded: true,
                                  decoration: InputDecoration(
                                    labelText: field.label,
                                    helperText: field.required
                                        ? 'Required field'
                                        : null,
                                  ),
                                  items: [
                                    const DropdownMenuItem<String>(
                                      value: null,
                                      child: Text('Select…'),
                                    ),
                                    ...effectiveOptions(field).entries.map(
                                      (e) => DropdownMenuItem(
                                        value: e.key,
                                        child: Text(e.value),
                                      ),
                                    ),
                                  ],
                                  onChanged: busy
                                      ? null
                                      : (v) => setState(
                                          () => applyChoice(field, v),
                                        ),
                                  validator: (v) =>
                                      serverErrors[field.key] ??
                                      (field.required && v == null
                                          ? 'Required'
                                          : null),
                                )
                        : TextFormField(
                            controller: controllers[field.key],
                            enabled: !busy,
                            obscureText: field.type == 'password',
                            maxLines: field.type == 'multiline' ? 3 : 1,
                            keyboardType: field.type == 'number'
                                ? const TextInputType.numberWithOptions(
                                    decimal: true,
                                  )
                                : field.key.contains('email')
                                ? TextInputType.emailAddress
                                : field.key.contains('phone') ||
                                      field.key.contains('mobile')
                                ? TextInputType.phone
                                : TextInputType.text,
                            decoration: InputDecoration(
                              labelText: field.label,
                              hintText: dateField(field) ? 'YYYY-MM-DD' : null,
                              suffixIcon: !dateField(field)
                                  ? null
                                  : IconButton(
                                      tooltip: 'Choose ${field.label}',
                                      icon: const Icon(
                                        Icons.calendar_today_outlined,
                                      ),
                                      onPressed: busy
                                          ? null
                                          : () async {
                                              final initial =
                                                  DateTime.tryParse(
                                                    controllers[field.key]!
                                                        .text,
                                                  ) ??
                                                  DateTime.now();
                                              final picked =
                                                  await showDatePicker(
                                                    context: context,
                                                    initialDate: initial,
                                                    firstDate: DateTime(
                                                      math.min(
                                                        1900,
                                                        initial.year,
                                                      ),
                                                    ),
                                                    lastDate: DateTime(
                                                      math.max(
                                                        2100,
                                                        initial.year + 1,
                                                      ),
                                                    ),
                                                  );
                                              if (picked != null && mounted) {
                                                controllers[field.key]!.text =
                                                    '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
                                              }
                                            },
                                    ),
                              helperText: field.required
                                  ? 'Required field'
                                  : null,
                            ),
                            validator: (v) {
                              if (serverErrors.containsKey(field.key)) {
                                return serverErrors[field.key];
                              }
                              if (field.required &&
                                  (v == null || v.trim().isEmpty)) {
                                return 'Required';
                              }
                              if (field.type == 'number' &&
                                  v!.isNotEmpty &&
                                  num.tryParse(v) == null) {
                                return 'Enter a number';
                              }
                              if (dateField(field) &&
                                  v != null &&
                                  v.isNotEmpty) {
                                final parsed = DateTime.tryParse(v);
                                if (!RegExp(r'^\d{4}-\d{2}-\d{2}$')
                                        .hasMatch(v) ||
                                    parsed == null ||
                                    parsed.toIso8601String().split('T').first !=
                                        v) {
                                  return 'Enter a valid date as YYYY-MM-DD';
                                }
                              }
                              return null;
                            },
                          ),
                  ),
                if (error != null)
                  Text(error!, style: const TextStyle(color: Colors.red)),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: busy ? null : close,
          icon: const Icon(Icons.close, size: 18),
          label: const Text('Cancel'),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.save_outlined, size: 18),
          onPressed: busy
              ? null
              : () async {
                  if (!form.currentState!.validate()) {
                    return;
                  }
                  setState(() {
                    busy = true;
                    error = null;
                    serverErrors.clear();
                  });
                  final values = <String, dynamic>{};
                  for (final field in widget.fields) {
                    final value = controllers[field.key]?.text.trim();
                    values[field.key] =
                        ['multiselect', 'tags'].contains(field.type)
                        ? field.type == 'tags'
                              ? multiple[field.key]!.join(', ')
                              : multiple[field.key]!.toList()
                        : field.options != null
                        ? choices[field.key]
                        : field.type == 'number'
                        ? (value!.isEmpty ? null : num.parse(value))
                        : value;
                  }
                  try {
                    await widget.save(values);
                    if (context.mounted) {
                      toast(context, 'Changes saved');
                      await close(true);
                    }
                  } catch (e) {
                    if (mounted) {
                      setState(() {
                        error = errorText(e);
                        busy = false;
                        if (e is DioException && e.response?.data is Map) {
                          final details = e.response?.data['detail'];
                          if (details is List) {
                            for (final detail in details.whereType<Map>()) {
                              final location = detail['loc'];
                              final field =
                                  detail['field'] ??
                                  (location is List && location.isNotEmpty
                                      ? location.last
                                      : null);
                              if (field is String) {
                                serverErrors[field] =
                                    '${detail['message'] ?? detail['msg'] ?? 'Check this value'}';
                              }
                            }
                          }
                        }
                      });
                      form.currentState?.validate();
                    }
                  }
                },
          label: Text(busy ? 'Saving…' : 'Save changes'),
        ),
      ],
    ),
  );
}

class SearchableOptionField extends StatelessWidget {
  final String label;
  final String? value;
  final String? errorText;
  final Map<String, String> options;
  final bool required, enabled;
  final ValueChanged<String?> onChanged;
  const SearchableOptionField({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.required = false,
    this.enabled = true,
    this.errorText,
  });
  @override
  Widget build(BuildContext context) => FormField<String>(
    initialValue: options.containsKey(value) ? value : null,
    validator: (v) =>
        errorText ?? (required && v == null ? 'Select $label' : null),
    builder: (field) => InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        errorText: field.errorText,
        helperText: required ? 'Required field' : null,
        enabled: enabled,
        suffixIcon: value == null || required
            ? null
            : IconButton(
                tooltip: 'Clear $label',
                icon: const Icon(Icons.close),
                onPressed: !enabled
                    ? null
                    : () {
                        field.didChange(null);
                        onChanged(null);
                      },
              ),
      ),
      child: TextButton.icon(
        style: TextButton.styleFrom(alignment: Alignment.centerLeft),
        onPressed: !enabled
            ? null
            : () async {
                final selected = await showDialog<String>(
                  context: context,
                  builder: (_) => _OptionPicker(label: label, options: options),
                );
                if (selected != null) {
                  field.didChange(selected);
                  onChanged(selected);
                }
              },
        icon: const Icon(Icons.search, size: 18),
        label: Text(
          options[value] ?? 'Select $label',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ),
  );
}

class _OptionPicker extends StatefulWidget {
  final String label;
  final Map<String, String> options;
  const _OptionPicker({required this.label, required this.options});
  @override
  State<_OptionPicker> createState() => _OptionPickerState();
}

class _OptionPickerState extends State<_OptionPicker> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final matches = widget.options.entries
        .where(
          (entry) => entry.value.toLowerCase().contains(query.toLowerCase()),
        )
        .toList();
    return AlertDialog(
      title: Row(
        children: [
          Expanded(child: Text('Select ${widget.label}')),
          IconButton(
            tooltip: 'Close choices',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        height: math.min(420, MediaQuery.sizeOf(context).height * .5),
        child: Column(
          children: [
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Search options',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => query = v),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: matches.isEmpty
                  ? const Empty(
                      'No matching choices',
                      'Try a different search.',
                    )
                  : ListView.builder(
                      itemCount: matches.length,
                      itemBuilder: (_, i) => ListTile(
                        title: Text(matches[i].value),
                        onTap: () => Navigator.pop(context, matches[i].key),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class RemoteCompanyOptionField extends StatefulWidget {
  final String label;
  final String? value, errorText;
  final Map<String, String> options;
  final bool required, enabled;
  final ValueChanged<String?> onChanged;
  const RemoteCompanyOptionField({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.required,
    this.enabled = true,
    required this.onChanged,
    this.errorText,
  });
  @override
  State<RemoteCompanyOptionField> createState() =>
      _RemoteCompanyOptionFieldState();
}

class _RemoteCompanyOptionFieldState extends State<RemoteCompanyOptionField> {
  String? selectedId, selectedName;
  @override
  Widget build(BuildContext context) => FormField<String>(
    key: ValueKey(widget.value),
    initialValue: widget.value,
    validator: (v) =>
        widget.errorText ?? (widget.required && v == null ? 'Required' : null),
    builder: (field) => InputDecorator(
      decoration: InputDecoration(
        labelText: widget.label,
        errorText: field.errorText,
      ),
      child: TextButton.icon(
        onPressed: !widget.enabled
            ? null
            : () async {
                final selected = await showDialog<Map<String, dynamic>>(
                  context: context,
                  builder: (_) => const _RemoteCompanyPicker(),
                );
                if (selected != null && mounted) {
                  setState(() {
                    selectedId = selected['id'];
                    selectedName = selected['name'];
                  });
                  field.didChange(selected['id']);
                  widget.onChanged(selected['id']);
                }
              },
        icon: const Icon(Icons.search),
        label: Text(
          widget.options[widget.value] ??
              (selectedId == widget.value ? selectedName : null) ??
              widget.value ??
              'Search companies',
        ),
      ),
    ),
  );
}

class _RemoteCompanyPicker extends StatefulWidget {
  const _RemoteCompanyPicker();
  @override
  State<_RemoteCompanyPicker> createState() => _RemoteCompanyPickerState();
}

class _RemoteCompanyPickerState extends State<_RemoteCompanyPicker> {
  final search = TextEditingController();
  List<dynamic> rows = [];
  int page = 1, total = 0, generation = 0;
  bool busy = true;
  String? error;
  Timer? debounce;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    search.dispose();
    debounce?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    final ticket = ++generation;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await api.request(
        '$crmRoot/company-options',
        query: {'q': search.text, 'page': page},
      );
      if (mounted && ticket == generation) {
        setState(() {
          rows = data['items'];
          total = data['total'];
          busy = false;
        });
      }
    } catch (e) {
      if (mounted && ticket == generation) {
        setState(() {
          error = errorText(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Search companies'),
    content: SizedBox(
      width: 440,
      height: 420,
      child: Column(
        children: [
          TextField(
            controller: search,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Company name'),
            onChanged: (_) {
              debounce?.cancel();
              generation++;
              setState(() => busy = true);
              debounce = Timer(const Duration(milliseconds: 300), () {
                page = 1;
                load();
              });
            },
          ),
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            TextButton(onPressed: load, child: Text('Retry: $error')),
          Expanded(
            child: ListView(
              children: [
                for (final row in rows)
                  ListTile(
                    title: Text(row['name']),
                    onTap: busy
                        ? null
                        : () => Navigator.pop(
                            context,
                            Map<String, dynamic>.from(row),
                          ),
                  ),
              ],
            ),
          ),
          Row(
            children: [
              Expanded(child: Text('$total companies')),
              IconButton(
                tooltip: 'Previous companies',
                onPressed: busy || page == 1
                    ? null
                    : () {
                        page--;
                        load();
                      },
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: 'Next companies',
                onPressed: busy || page * 30 >= total
                    ? null
                    : () {
                        page++;
                        load();
                      },
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
    ],
  );
}
