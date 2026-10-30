part of '../../main.dart';

class PoolDriveWizard extends StatefulWidget {
  final Map<String, dynamic> catalog;
  final Map? existing;
  const PoolDriveWizard({super.key, required this.catalog, this.existing});
  @override
  State<PoolDriveWizard> createState() => _PoolDriveWizardState();
}

class _PoolDriveWizardState extends State<PoolDriveWizard> {
  final values = <String, String>{};
  String? company;
  String? formVersion;
  bool open = true, busy = false, dirty = false;
  int step = 0;
  final form = GlobalKey<FormState>();
  @override
  void initState() {
    super.initState();
    workspaceDrafts[this] = (dirty: () => dirty, busy: () => busy);
    final row = widget.existing;
    if (row == null) return;
    company = '${row['company_id']}';
    formVersion = row['form_version_id'];
    open = row['open_colleges'] == true;
    for (final key in [
      'title',
      'code',
      'job_title',
      'description',
      'venue',
      'scheduled_at',
      'application_start',
      'application_end',
    ]) {
      values[key] = '${row[key] ?? ''}';
    }
    final eligibility = Map<String, dynamic>.from(row['eligibility'] ?? {});
    for (final e in eligibility.entries) {
      if (e.value != null) {
        values[e.key] = e.value is List
            ? (e.value as List).join(', ')
            : '${e.value}';
      }
    }
    enabled
      ..clear()
      ..addAll(List<String>.from(row['stages'] ?? []));
    stageOrder
      ..clear()
      ..addAll(enabled)
      ..addAll(
        [
          'eligible',
          'shortlisted',
          'assessment',
          'interview',
          'selected',
          'offered',
          'joined',
        ].where((s) => !enabled.contains(s)),
      );
  }

  @override
  void dispose() {
    workspaceDrafts.remove(this);
    super.dispose();
  }

  final stageOrder = [
    'eligible',
    'shortlisted',
    'assessment',
    'interview',
    'selected',
    'offered',
    'joined',
  ];
  final enabled = {
    'eligible',
    'shortlisted',
    'interview',
    'selected',
    'offered',
    'joined',
  };
  final tabs = [
    'Basic Information',
    'Eligibility',
    'Participating Colleges',
    'Recruitment Process',
    'Registration',
    'Review & Publish',
  ];
  Widget input(
    String key,
    String label, {
    String? hint,
    bool required = false,
    bool numeric = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextFormField(
      key: ValueKey(key),
      initialValue: values[key] ?? '',
      decoration: InputDecoration(labelText: label, hintText: hint),
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      validator: (v) =>
          required && (v == null || v.trim().isEmpty) ? 'Required' : null,
      onChanged: (v) {
        values[key] = v;
        dirty = true;
      },
    ),
  );
  Future<void> save() async {
    if (busy) return;
    if (company == null) {
      toast(context, 'Select a company under Basic Information');
      return;
    }
    setState(() => busy = true);
    try {
      final eligibility = <String, dynamic>{};
      for (final key in ['degrees', 'branches', 'skills', 'certifications']) {
        if ((values[key] ?? '').isNotEmpty) {
          eligibility[key] = values[key]!
              .split(',')
              .map((v) => v.trim())
              .where((v) => v.isNotEmpty)
              .toList();
        }
      }
      if ((values['graduation_years'] ?? '').isNotEmpty) {
        eligibility['graduation_years'] = values['graduation_years']!
            .split(',')
            .map((v) => int.parse(v.trim()))
            .toList();
      }
      for (final key in [
        'minimum_tenth',
        'minimum_twelfth',
        'minimum_cgpa',
        'maximum_active_backlogs',
        'maximum_historical_backlogs',
      ]) {
        if ((values[key] ?? '').isNotEmpty) {
          eligibility[key] = num.parse(values[key]!);
        }
      }
      final row = await api.request(
        '$poolRoot/drives${widget.existing == null ? '' : '/${widget.existing!['id']}'}',
        method: widget.existing == null ? 'POST' : 'PUT',
        data: {
          'title': values['title'] ?? '',
          'code': values['code'] ?? '',
          'company_id': company,
          'job_title': values['job_title'] ?? '',
          'description': values['description'] ?? '',
          for (final key in [
            'scheduled_at',
            'application_start',
            'application_end',
          ])
            key: DateTime.parse(values[key] ?? '').toUtc().toIso8601String(),
          'venue': values['venue'] ?? '',
          'open_colleges': open,
          if (widget.existing != null)
            'expected_version': widget.existing!['record_version'],
          'form_version_id': formVersion,
          'eligibility': eligibility,
          'stages': stageOrder.where(enabled.contains).toList(),
        },
      );
      if (!mounted) return;
      dirty = false;
      toast(context, 'Pool drive draft saved: ${row['code']}');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) toast(context, '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget body() => switch (step) {
    0 => Column(
      children: [
        input('title', 'Drive name', required: true),
        input('code', 'Drive code', required: true),
        DropdownButtonFormField<String>(
          initialValue: company,
          decoration: const InputDecoration(labelText: 'Company'),
          items: [
            for (final c in widget.catalog['companies'] ?? [])
              DropdownMenuItem(
                value: '${c['id']}',
                child: Text('${c['name']}'),
              ),
          ],
          onChanged: (v) {
            company = v;
            dirty = true;
          },
        ),
        const SizedBox(height: 16),
        input('job_title', 'Job role', required: true),
        input('description', 'Description'),
        input(
          'scheduled_at',
          'Drive date and time',
          hint: '2026-12-10T09:00:00+05:30',
          required: true,
        ),
        input('venue', 'Venue or meeting details'),
      ],
    ),
    1 => Column(
      children: [
        input('degrees', 'Degrees (comma separated)'),
        input('branches', 'Branches (comma separated)'),
        input('graduation_years', 'Graduation years'),
        input('minimum_tenth', 'Minimum 10th percentage', numeric: true),
        input('minimum_twelfth', 'Minimum 12th percentage', numeric: true),
        input('minimum_cgpa', 'Minimum overall CGPA (0–10)', numeric: true),
        input(
          'maximum_active_backlogs',
          'Maximum active backlogs',
          numeric: true,
        ),
        input(
          'maximum_historical_backlogs',
          'Maximum historical backlogs',
          numeric: true,
        ),
        input('skills', 'Required skills (comma separated)'),
        input('certifications', 'Required certifications (comma separated)'),
      ],
    ),
    2 => Column(
      children: [
        SwitchListTile(
          title: const Text('Open registration for listed external colleges'),
          subtitle: const Text(
            'The server validates the college against this host institution’s registry.',
          ),
          value: open,
          onChanged: (v) => setState(() {
            open = v;
            dirty = true;
          }),
        ),
        const Card(
          child: ListTile(
            leading: Icon(Icons.school_outlined),
            title: Text('Host institution owns this drive'),
            subtitle: Text(
              'Closed drives require an approved participating college before publication. College participation is managed through scoped approval records.',
            ),
          ),
        ),
        for (final c in widget.catalog['colleges'] ?? [])
          ListTile(
            leading: const Icon(Icons.account_balance_outlined),
            title: Text('${c['name']}'),
          ),
      ],
    ),
    3 => Column(
      children: [
        const Text(
          'Drag stages to reorder. Assessment stages are workflow placeholders; no assessments are executed.',
        ),
        SizedBox(
          height: 470,
          child: ReorderableListView.builder(
            itemCount: stageOrder.length,
            onReorderItem: (a, b) => setState(() {
              stageOrder.insert(b, stageOrder.removeAt(a));
              dirty = true;
            }),
            itemBuilder: (context, i) {
              final s = stageOrder[i];
              return CheckboxListTile(
                key: ValueKey(s),
                title: Text(fieldLabel(s)),
                value: enabled.contains(s),
                onChanged: s == 'eligible'
                    ? null
                    : (v) => setState(() {
                        if (v == true) {
                          enabled.add(s);
                        } else {
                          enabled.remove(s);
                        }
                        dirty = true;
                      }),
              );
            },
          ),
        ),
      ],
    ),
    4 => Column(
      children: [
        DropdownButtonFormField<String>(
          initialValue: formVersion,
          decoration: const InputDecoration(
            labelText: 'Published registration form (optional)',
          ),
          items: [
            const DropdownMenuItem(
              value: null,
              child: Text('Standard registration'),
            ),
            for (final f in widget.catalog['form_versions'] ?? [])
              DropdownMenuItem(
                value: '${f['id']}',
                child: Text('${f['settings']['title']} · v${f['version']}'),
              ),
          ],
          onChanged: (v) => setState(() {
            formVersion = v;
            dirty = true;
          }),
        ),
        const SizedBox(height: 16),
        input(
          'application_start',
          'Registration opening',
          hint: '2026-11-01T09:00:00+05:30',
          required: true,
        ),
        input(
          'application_end',
          'Application deadline',
          hint: '2026-12-01T18:00:00+05:30',
          required: true,
        ),
        const Card(
          child: ListTile(
            leading: Icon(Icons.verified_user_outlined),
            title: Text('Verified registration'),
            subtitle: Text(
              'Candidates verify email, reuse one external profile, and receive an independent application per drive. Duplicate applications are blocked. A public link is available after publication.',
            ),
          ),
        ),
      ],
    ),
    _ => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Review your drive',
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
        ),
        for (final e in values.entries)
          ListTile(title: Text(fieldLabel(e.key)), subtitle: Text(e.value)),
        const Card(
          child: ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Save draft, then publish'),
            subtitle: Text(
              'An authorized officer can publish from the drive list. Published registration settings are immutable to protect existing applications.',
            ),
          ),
        ),
      ],
    ),
  };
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
      appBar: AppBar(title: const Text('Pool drive')),
      body: Column(
        children: [
          if (busy) const LinearProgressIndicator(),
          if (UiLayout.mobile(context))
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${step + 1}/6 · ${tabs[step]}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      PopupMenuButton<int>(
                        tooltip: 'Go to step',
                        onSelected: (i) => setState(() => step = i),
                        itemBuilder: (_) => [
                          for (var i = 0; i < tabs.length; i++)
                            PopupMenuItem(
                              value: i,
                              child: Text('${i + 1}. ${tabs[i]}'),
                            ),
                        ],
                      ),
                    ],
                  ),
                  LinearProgressIndicator(value: (step + 1) / 6),
                ],
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < tabs.length; i++)
                    Padding(
                      padding: const EdgeInsets.all(6),
                      child: ChoiceChip(
                        label: Text('${i + 1}. ${tabs[i]}'),
                        selected: step == i,
                        onSelected: (_) => setState(() => step = i),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 850),
                child: SingleChildScrollView(
                  padding: UiLayout.pagePadding(context),
                  child: Form(key: form, child: body()),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (step > 0)
                  TextButton(
                    onPressed: busy ? null : () => setState(() => step--),
                    child: const Text('Back'),
                  ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: busy
                      ? null
                      : () {
                          if (step == 5) {
                            save();
                          } else if (form.currentState?.validate() == true) {
                            setState(() => step++);
                          }
                        },
                  icon: Icon(
                    step == 5 ? Icons.save_outlined : Icons.arrow_forward,
                  ),
                  label: Text(step == 5 ? 'Save draft' : 'Continue'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
