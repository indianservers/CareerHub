part of '../main.dart';

class FieldSpec {
  final String key, label;
  final bool required;
  final String type;
  final Map<String, String>? options;
  final String? dependsOn;
  final Map<String, Map<String, String>>? optionGroups;
  const FieldSpec(
    this.key,
    this.label, {
    this.required = false,
    this.type = 'text',
    this.options,
    this.dependsOn,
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
  String? error;
  @override
  void initState() {
    super.initState();
    for (final f in widget.fields) {
      if (f.type == 'multiselect') {
        multiple[f.key] = Set<String>.from(
          widget.initial[f.key] as List? ?? [],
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
  }

  @override
  void dispose() {
    for (final c in controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, String> effectiveOptions(FieldSpec field) {
    if (field.optionGroups == null) return field.options ?? {};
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
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SizedBox(
      width: 520,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final field in widget.fields)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: field.type == 'multiselect'
                      ? FormField<List<String>>(
                          initialValue: multiple[field.key]!.toList(),
                          validator: (value) =>
                              field.required && (value == null || value.isEmpty)
                              ? 'Select at least one'
                              : null,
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
                                  for (final entry in field.options!.entries)
                                    FilterChip(
                                      label: Text(entry.value),
                                      selected: multiple[field.key]!.contains(
                                        entry.key,
                                      ),
                                      onSelected: (value) => setState(() {
                                        value
                                            ? multiple[field.key]!.add(
                                                entry.key,
                                              )
                                            : multiple[field.key]!.remove(
                                                entry.key,
                                              );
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
                      ? DropdownButtonFormField<String>(
                          key: ValueKey(
                            '${field.key}:${field.dependsOn == null ? "" : choices[field.dependsOn]}',
                          ),
                          initialValue:
                              effectiveOptions(field)
                                  .containsKey(choices[field.key])
                              ? choices[field.key]
                              : null,
                          isExpanded: true,
                          decoration: InputDecoration(labelText: field.label),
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
                              : (v) => setState(() {
                                  choices[field.key] = v;
                                  for (final dependent in widget.fields.where(
                                    (f) => f.dependsOn == field.key,
                                  )) {
                                    choices[dependent.key] = null;
                                  }
                                }),
                          validator: (v) =>
                              field.required && v == null ? 'Required' : null,
                        )
                      : TextFormField(
                          controller: controllers[field.key],
                          obscureText: field.type == 'password',
                          maxLines: field.type == 'multiline' ? 3 : 1,
                          keyboardType: field.type == 'number'
                              ? const TextInputType.numberWithOptions(
                                  decimal: true,
                                )
                              : TextInputType.text,
                          decoration: InputDecoration(labelText: field.label),
                          validator: (v) {
                            if (field.required &&
                                (v == null || v.trim().isEmpty)) {
                              return 'Required';
                            }
                            if (field.type == 'number' &&
                                v!.isNotEmpty &&
                                num.tryParse(v) == null) {
                              return 'Enter a number';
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
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context, false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: busy
            ? null
            : () async {
                if (!form.currentState!.validate()) {
                  return;
                }
                setState(() {
                  busy = true;
                  error = null;
                });
                final values = <String, dynamic>{};
                for (final field in widget.fields) {
                  final value = controllers[field.key]?.text.trim();
                  values[field.key] = field.type == 'multiselect'
                      ? multiple[field.key]!.toList()
                      : field.options != null
                      ? choices[field.key]
                      : field.type == 'number'
                      ? (value!.isEmpty ? null : num.parse(value))
                      : value;
                }
                try {
                  await widget.save(values);
                  if (context.mounted) {
                    Navigator.pop(context, true);
                  }
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      error = errorText(e);
                      busy = false;
                    });
                  }
                }
              },
        child: Text(busy ? 'Saving…' : 'Save changes'),
      ),
    ],
  );
}
