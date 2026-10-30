part of '../../main.dart';

class PoolBuilderEntry extends StatefulWidget {
  const PoolBuilderEntry({super.key});
  @override
  State<PoolBuilderEntry> createState() => _PoolBuilderEntryState();
}

class _PoolBuilderEntryState extends State<PoolBuilderEntry> {
  late final Future<dynamic> catalog = api.request('$poolRoot/catalog');
  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: catalog,
    builder: (context, snapshot) {
      if (snapshot.hasError) return Center(child: Text('${snapshot.error}'));
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      return PoolFormBuilder(catalog: Map<String, dynamic>.from(snapshot.data));
    },
  );
}

class PoolFormBuilder extends StatefulWidget {
  final Map<String, dynamic> catalog;
  final Map? existing, template;
  const PoolFormBuilder({
    super.key,
    required this.catalog,
    this.existing,
    this.template,
  });
  @override
  State<PoolFormBuilder> createState() => _PoolFormBuilderState();
}

class _PoolFormBuilderState extends State<PoolFormBuilder> {
  late final TextEditingController title;
  late List<Map<String, dynamic>> fields;
  final history = <String>[], future = <String>[];
  String? identity;
  int? revision;
  int selected = -1, sequence = 0;
  bool busy = false, dirty = false, preview = false;
  Map<String, dynamic> settings = {};
  @override
  void initState() {
    super.initState();
    workspaceDrafts[this] = (dirty: () => dirty, busy: () => busy);
    title = TextEditingController(
      text:
          '${widget.existing?['title'] ?? widget.template?['title'] ?? 'Untitled form'}',
    );
    fields = [
      for (final f
          in widget.existing?['draft'] ?? widget.template?['fields'] ?? [])
        Map<String, dynamic>.from(f),
    ];
    identity = widget.existing?['id'];
    revision = widget.existing?['record_version'];
    settings = Map<String, dynamic>.from(widget.existing?['settings'] ?? {});
    title.addListener(() => dirty = true);
  }

  @override
  void dispose() {
    workspaceDrafts.remove(this);
    title.dispose();
    super.dispose();
  }

  void edit(VoidCallback action) {
    history.add(jsonEncode(fields));
    future.clear();
    setState(() {
      action();
      dirty = true;
    });
  }

  void undo(bool redo) {
    final from = redo ? future : history, to = redo ? history : future;
    if (from.isEmpty) return;
    to.add(jsonEncode(fields));
    setState(() {
      fields = (jsonDecode(from.removeLast()) as List)
          .map((f) => Map<String, dynamic>.from(f))
          .toList();
      selected = -1;
      dirty = true;
    });
  }

  Future<void> save() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final row = await api.request(
        '$poolRoot/forms${identity == null ? '' : '/$identity'}',
        method: identity == null ? 'POST' : 'PUT',
        data: {
          'title': title.text,
          'description': widget.existing?['description'] ?? '',
          'fields': fields,
          'settings': settings,
          if (revision != null) 'expected_version': revision,
        },
      );
      if (!mounted) return;
      setState(() {
        identity = '${row['id']}';
        revision = row['record_version'];
        dirty = false;
      });
      toast(context, 'Draft saved. Published versions remain unchanged.');
    } catch (e) {
      if (mounted) toast(context, '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> formSettings() async {
    final confirmation = TextEditingController(
      text:
          '${settings['confirmation'] ?? 'Thank you. Your response has been received.'}',
    );
    final consent = TextEditingController(
      text:
          '${settings['consent'] ?? 'I consent to processing my information for this recruitment process.'}',
    );
    final limit = TextEditingController(
      text: '${settings['response_limit'] ?? 10000}',
    );
    final retention = TextEditingController(
      text: '${settings['retention_days'] ?? 365}',
    );
    final expires = TextEditingController(
      text: '${settings['expires_at'] ?? ''}',
    );
    var policy = '${settings['duplicate_policy'] ?? 'exact'}',
        theme = '${settings['theme'] ?? 'indigo'}';
    final chosen = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Form settings'),
        content: SizedBox(
          width: 560,
          height: 500,
          child: ListView(
            children: [
              TextField(
                controller: confirmation,
                decoration: const InputDecoration(
                  labelText: 'Confirmation message',
                ),
              ),
              TextField(
                controller: consent,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Consent and privacy notice',
                ),
              ),
              TextField(
                controller: limit,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Response limit'),
              ),
              TextField(
                controller: retention,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Retention policy (days)',
                ),
              ),
              TextField(
                controller: expires,
                decoration: const InputDecoration(
                  labelText: 'Expiration (ISO date/time with offset, optional)',
                ),
              ),
              DropdownButtonFormField<String>(
                initialValue: policy,
                decoration: const InputDecoration(
                  labelText: 'Duplicate submissions',
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'exact',
                    child: Text('Block identical responses'),
                  ),
                  DropdownMenuItem(
                    value: 'email',
                    child: Text('One response per email'),
                  ),
                  DropdownMenuItem(
                    value: 'allow',
                    child: Text('Allow repeated responses'),
                  ),
                ],
                onChanged: (v) => policy = v!,
              ),
              DropdownButtonFormField<String>(
                initialValue: theme,
                decoration: const InputDecoration(labelText: 'Theme'),
                items: [
                  for (final t in ['indigo', 'teal', 'violet'])
                    DropdownMenuItem(value: t, child: Text(fieldLabel(t))),
                ],
                onChanged: (v) => theme = v!,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Apply'),
          ),
        ],
      ),
    );
    if (chosen == true) {
      setState(() {
        settings = {
          ...settings,
          'confirmation': confirmation.text,
          'consent': consent.text,
          'response_limit': int.tryParse(limit.text) ?? 10000,
          'retention_days': int.tryParse(retention.text) ?? 365,
          'expires_at': expires.text.trim().isEmpty
              ? null
              : expires.text.trim(),
          'duplicate_policy': policy,
          'theme': theme,
        };
        dirty = true;
      });
    }
    for (final c in [confirmation, consent, limit, retention, expires]) {
      c.dispose();
    }
  }

  Widget palette() {
    var search = '';
    return StatefulBuilder(
      builder: (panel, refresh) => ListView(
        padding: const EdgeInsets.all(12),
        children: [
          TextField(
            decoration: const InputDecoration(
              labelText: 'Find question type',
              prefixIcon: Icon(Icons.search, size: 20),
            ),
            onChanged: (value) => refresh(() => search = value.toLowerCase()),
          ),
          const SizedBox(height: 8),
          for (final type
              in (widget.catalog['field_types'] as List? ??
                      ['short_text', 'email', 'number', 'consent'])
                  .where(
                    (type) =>
                        fieldLabel('$type').toLowerCase().contains(search),
                  ))
            ListTile(
              dense: true,
              leading: Icon(
                type == 'consent'
                    ? Icons.verified_user_outlined
                    : Icons.add_circle_outline,
                size: 20,
              ),
              title: Text(fieldLabel('$type')),
              onTap: () {
                edit(() {
                  fields.add({
                    'id':
                        'field_${DateTime.now().microsecondsSinceEpoch}_${sequence++}',
                    'type': type,
                    'label': fieldLabel('$type'),
                    'required': false,
                    'page': 0,
                    if ([
                      'dropdown',
                      'radio',
                      'checkboxes',
                      'multi_select',
                    ].contains(type))
                      'options': ['Option 1', 'Option 2'],
                  });
                  selected = fields.length - 1;
                });
                if (UiLayout.mobile(panel)) Navigator.pop(panel);
              },
            ),
        ],
      ),
    );
  }

  Widget properties() {
    if (selected < 0 || selected >= fields.length) {
      return const Center(
        child: Text('Select a question to edit its properties.'),
      );
    }
    final f = fields[selected];
    return ListView(
      key: ValueKey('${f['id']}-$selected'),
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'FIELD PROPERTIES',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 20),
        TextFormField(
          initialValue: '${f['label']}',
          decoration: const InputDecoration(labelText: 'Label'),
          onChanged: (v) {
            f['label'] = v;
            dirty = true;
          },
        ),
        const SizedBox(height: 12),
        TextFormField(
          initialValue: '${f['description'] ?? ''}',
          decoration: const InputDecoration(labelText: 'Description'),
          onChanged: (v) {
            f['description'] = v;
            dirty = true;
          },
        ),
        TextFormField(
          initialValue: '${f['placeholder'] ?? ''}',
          decoration: const InputDecoration(labelText: 'Placeholder'),
          onChanged: (v) {
            f['placeholder'] = v;
            dirty = true;
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Required'),
          value: f['required'] == true,
          onChanged: (v) => edit(() => f['required'] = v),
        ),
        TextFormField(
          initialValue: '${f['page'] ?? 0}',
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Page (0–19)'),
          onChanged: (v) {
            f['page'] = int.tryParse(v) ?? 0;
            dirty = true;
          },
        ),
        const SizedBox(height: 12),
        if ([
          'dropdown',
          'radio',
          'checkboxes',
          'multi_select',
        ].contains(f['type']))
          TextFormField(
            initialValue: (f['options'] as List? ?? []).join('\n'),
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: 'Options, one per line',
            ),
            onChanged: (v) {
              f['options'] = v
                  .split('\n')
                  .where((s) => s.trim().isNotEmpty)
                  .toList();
              dirty = true;
            },
          ),
        if (['number', 'rating', 'linear_scale'].contains(f['type'])) ...[
          TextFormField(
            initialValue: '${f['minimum'] ?? ''}',
            decoration: const InputDecoration(labelText: 'Minimum'),
            onChanged: (v) {
              f['minimum'] = num.tryParse(v);
              dirty = true;
            },
          ),
          TextFormField(
            initialValue: '${f['maximum'] ?? ''}',
            decoration: const InputDecoration(labelText: 'Maximum'),
            onChanged: (v) {
              f['maximum'] = num.tryParse(v);
              dirty = true;
            },
          ),
        ],
        const SizedBox(height: 16),
        TextFormField(
          initialValue: '${f['mapping'] ?? ''}',
          decoration: const InputDecoration(
            labelText: 'Canonical attribute mapping',
          ),
          onChanged: (v) {
            f['mapping'] = v.isEmpty ? null : v;
            dirty = true;
          },
        ),
        const SizedBox(height: 16),
        const Text('Conditional visibility'),
        DropdownButtonFormField<String>(
          initialValue: (f['visible_when'] as Map?)?['field'],
          decoration: const InputDecoration(
            labelText: 'Show when preceding field',
          ),
          items: [
            const DropdownMenuItem(value: null, child: Text('Always visible')),
            for (final prior in fields.take(selected))
              DropdownMenuItem(
                value: '${prior['id']}',
                child: Text(
                  '${prior['label']}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (v) => edit(
            () => f['visible_when'] = v == null
                ? null
                : {'field': v, 'equals': ''},
          ),
        ),
        if (f['visible_when'] != null)
          TextFormField(
            initialValue: '${f['visible_when']['equals']}',
            decoration: const InputDecoration(labelText: 'Equals (text)'),
            onChanged: (v) {
              f['visible_when']['equals'] = v;
              dirty = true;
            },
          ),
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: () => edit(() {
            final copy = Map<String, dynamic>.from(jsonDecode(jsonEncode(f)));
            copy['id'] =
                'field_${DateTime.now().microsecondsSinceEpoch}_${sequence++}';
            fields.insert(selected + 1, copy);
            selected++;
          }),
          icon: const Icon(Icons.copy),
          label: const Text('Copy question'),
        ),
        TextButton.icon(
          onPressed: () => edit(() {
            fields.removeAt(selected);
            selected = -1;
          }),
          icon: const Icon(Icons.delete_outline),
          label: const Text('Delete question'),
        ),
      ],
    );
  }

  Widget canvas() => preview
      ? PoolFormRenderer(fields: fields, settings: settings, onSubmit: null)
      : ReorderableListView.builder(
          padding: const EdgeInsets.all(24),
          itemCount: fields.length,
          onReorderItem: (oldIndex, newIndex) => edit(() {
            final f = fields.removeAt(oldIndex);
            fields.insert(newIndex, f);
            selected = newIndex;
          }),
          itemBuilder: (context, index) {
            final f = fields[index];
            return Card(
              key: ValueKey(f['id']),
              color: selected == index ? const Color(0xFFF0F4FF) : Colors.white,
              child: ListTile(
                contentPadding: const EdgeInsets.all(18),
                leading: CircleAvatar(child: Text('${index + 1}')),
                title: Text(
                  '${f['label']}${f['required'] == true ? ' *' : ''}',
                ),
                subtitle: Text(
                  '${fieldLabel('${f['type']}')} · Page ${(f['page'] ?? 0) + 1}${f['visible_when'] == null ? '' : ' · Conditional'}',
                ),
                onTap: () => setState(() => selected = index),
              ),
            );
          },
        );

  Widget mobileSettings() => ListView(
    padding: const EdgeInsets.all(12),
    children: [
      TextFormField(
        initialValue:
            '${settings['confirmation'] ?? 'Thank you. Your response has been received.'}',
        decoration: const InputDecoration(labelText: 'Confirmation message'),
        onChanged: (v) {
          settings['confirmation'] = v;
          dirty = true;
        },
      ),
      const SizedBox(height: 12),
      TextFormField(
        initialValue:
            '${settings['consent'] ?? 'I consent to processing my information for this recruitment process.'}',
        maxLines: 3,
        decoration: const InputDecoration(
          labelText: 'Consent and privacy notice',
        ),
        onChanged: (v) {
          settings['consent'] = v;
          dirty = true;
        },
      ),
      const SizedBox(height: 12),
      for (final field in [
        ('response_limit', 'Response limit', 10000),
        ('retention_days', 'Retention policy (days)', 365),
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextFormField(
            initialValue: '${settings[field.$1] ?? field.$3}',
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: field.$2),
            onChanged: (v) {
              settings[field.$1] = int.tryParse(v) ?? field.$3;
              dirty = true;
            },
          ),
        ),
      DropdownButtonFormField<String>(
        initialValue: '${settings['duplicate_policy'] ?? 'exact'}',
        decoration: const InputDecoration(labelText: 'Duplicate responses'),
        items: const [
          DropdownMenuItem(
            value: 'exact',
            child: Text('Block identical responses'),
          ),
          DropdownMenuItem(value: 'email', child: Text('One per email')),
          DropdownMenuItem(
            value: 'allow',
            child: Text('Allow repeated responses'),
          ),
        ],
        onChanged: (v) {
          settings['duplicate_policy'] = v;
          dirty = true;
        },
      ),
    ],
  );

  Widget mobileEditor() => DefaultTabController(
    length: 5,
    child: Builder(
      builder: (context) => Column(
        children: [
          const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'Questions'),
              Tab(text: 'Design'),
              Tab(text: 'Rules'),
              Tab(text: 'Preview'),
              Tab(text: 'Settings'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${fields.length} questions',
                              style: const TextStyle(
                                color: muted,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => showResponsivePanel<void>(
                              context: context,
                              title: 'Add question',
                              body: (_) => palette(),
                              actions: (_) => [],
                            ),
                            icon: const Icon(Icons.add),
                            label: const Text('Add question'),
                          ),
                        ],
                      ),
                    ),
                    Expanded(child: canvas()),
                  ],
                ),
                ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    TextField(
                      controller: title,
                      decoration: const InputDecoration(
                        labelText: 'Form title',
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text('Theme'),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final theme in ['indigo', 'teal', 'violet'])
                          ChoiceChip(
                            label: Text(fieldLabel(theme)),
                            selected: (settings['theme'] ?? 'indigo') == theme,
                            onSelected: (_) => setState(() {
                              settings['theme'] = theme;
                              dirty = true;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Select a question in Questions, then open Rules to edit its label, validation and visibility.',
                    ),
                  ],
                ),
                properties(),
                PoolFormRenderer(
                  fields: fields,
                  settings: settings,
                  onSubmit: null,
                ),
                mobileSettings(),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          DefaultTabController.of(context).animateTo(3),
                      icon: const Icon(Icons.visibility_outlined),
                      label: const Text('Preview'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: busy ? null : save,
                      icon: const Icon(Icons.save_outlined),
                      label: const Text('Save draft'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !dirty && !busy,
    onPopInvokedWithResult: (popped, _) async {
      if (!popped &&
          !busy &&
          await confirmDiscardChanges(context) &&
          context.mounted) {
        setState(() => dirty = false);
        Navigator.pop(context);
      }
    },
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Form Builder'),
        actions: [
          if (UiLayout.mobile(context))
            PopupMenuButton<String>(
              tooltip: 'Editor actions',
              onSelected: (v) => undo(v == 'redo'),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'undo',
                  enabled: history.isNotEmpty,
                  child: const Text('Undo'),
                ),
                PopupMenuItem(
                  value: 'redo',
                  enabled: future.isNotEmpty,
                  child: const Text('Redo'),
                ),
              ],
            ),
          if (!UiLayout.mobile(context)) ...[
            IconButton(
              tooltip: 'Form settings',
              onPressed: busy ? null : formSettings,
              icon: const Icon(Icons.tune),
            ),
            IconButton(
              tooltip: 'Undo',
              onPressed: history.isEmpty ? null : () => undo(false),
              icon: const Icon(Icons.undo),
            ),
            IconButton(
              tooltip: 'Redo',
              onPressed: future.isEmpty ? null : () => undo(true),
              icon: const Icon(Icons.redo),
            ),
            IconButton(
              tooltip: preview ? 'Edit' : 'Preview',
              onPressed: () => setState(() => preview = !preview),
              icon: Icon(
                preview ? Icons.edit_outlined : Icons.visibility_outlined,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: FilledButton.icon(
                onPressed: busy ? null : save,
                icon: const Icon(Icons.save_outlined),
                label: const Text('Save draft'),
              ),
            ),
          ],
        ],
      ),
      body: UiLayout.mobile(context)
          ? mobileEditor()
          : Column(
              children: [
                if (busy) const LinearProgressIndicator(),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    controller: title,
                    decoration: const InputDecoration(
                      labelText: 'Form title',
                      prefixIcon: Icon(Icons.dynamic_form_outlined),
                    ),
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) =>
                        constraints.maxWidth >= 1050
                        ? Row(
                            children: [
                              SizedBox(width: 230, child: palette()),
                              Expanded(
                                child: ColoredBox(
                                  color: workspaceSurface,
                                  child: canvas(),
                                ),
                              ),
                              SizedBox(width: 300, child: properties()),
                            ],
                          )
                        : DefaultTabController(
                            length: 3,
                            child: Column(
                              children: [
                                const TabBar(
                                  tabs: [
                                    Tab(text: 'Components'),
                                    Tab(text: 'Canvas'),
                                    Tab(text: 'Properties'),
                                  ],
                                ),
                                Expanded(
                                  child: TabBarView(
                                    children: [
                                      palette(),
                                      canvas(),
                                      properties(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                ),
              ],
            ),
    ),
  );
}

class PoolResponses extends StatefulWidget {
  final String formId, title;
  const PoolResponses({super.key, required this.formId, required this.title});
  @override
  State<PoolResponses> createState() => _PoolResponsesState();
}

class _PoolResponsesState extends State<PoolResponses> {
  List items = [];
  String? error;
  int page = 1, total = 0;
  bool loading = true;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => loading = true);
    try {
      final data = await api.request(
        '$poolRoot/forms/${widget.formId}/responses',
        query: {'page': page},
      );
      if (mounted) {
        setState(() {
          items = data['items'];
          total = data['total'];
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text('${widget.title} / Responses'),
      actions: [
        if (api.can('reports.read'))
          PopupMenuButton<String>(
            icon: const Icon(Icons.download_outlined),
            tooltip: 'Export responses',
            onSelected: (format) async {
              try {
                final result = await api.request(
                  '$poolRoot/forms/${widget.formId}/export',
                  query: {'format': format},
                  responseType: ResponseType.bytes,
                );
                await saveDownload(
                  List<int>.from(result),
                  'form-responses.$format',
                );
              } catch (e) {
                if (context.mounted) toast(context, '$e');
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'csv', child: Text('CSV')),
              PopupMenuItem(value: 'xlsx', child: Text('Excel')),
            ],
          ),
      ],
    ),
    body: Column(
      children: [
        if (loading) const LinearProgressIndicator(),
        if (error != null) Text(error!),
        Expanded(
          child: ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, i) {
              final r = items[i];
              return ExpansionTile(
                title: Text('Response ${r['id']}'),
                subtitle: Text('${r['status']} · ${r['created_at']}'),
                children: [poolDetails(Map<String, dynamic>.from(r['values']))],
              );
            },
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text('$total responses · Page $page'),
            IconButton(
              tooltip: 'Previous response page',
              onPressed: page > 1
                  ? () {
                      page--;
                      load();
                    }
                  : null,
              icon: const Icon(Icons.chevron_left),
            ),
            IconButton(
              tooltip: 'Next response page',
              onPressed: page * 25 < total
                  ? () {
                      page++;
                      load();
                    }
                  : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ],
    ),
  );
}
