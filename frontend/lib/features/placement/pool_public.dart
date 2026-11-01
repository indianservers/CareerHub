part of '../../main.dart';

class PoolFormRenderer extends StatefulWidget {
  final List fields;
  final Map settings;
  final Future<void> Function(Map<String, dynamic>)? onSubmit;
  const PoolFormRenderer({
    super.key,
    required this.fields,
    required this.settings,
    this.onSubmit,
  });
  @override
  State<PoolFormRenderer> createState() => _PoolFormRendererState();
}

class _PoolFormRendererState extends State<PoolFormRenderer> {
  final values = <String, dynamic>{};
  final form = GlobalKey<FormState>();
  int page = 0;
  bool consent = false, busy = false;
  bool visible(Map f) =>
      f['visible_when'] == null ||
      values[f['visible_when']['field']] == f['visible_when']['equals'];
  Widget question(Map f) {
    final id = '${f['id']}',
        label = '${f['label']}${f['required'] == true ? ' *' : ''}';
    final type = f['type'];
    if (type == 'heading' || type == 'description') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(
          label,
          style: type == 'heading'
              ? Theme.of(context).textTheme.titleLarge
              : null,
        ),
      );
    }
    if (type == 'consent') {
      return FormField<bool>(
        validator: (_) =>
            f['required'] == true && values[id] != true ? 'Required' : null,
        builder: (state) => Column(
          children: [
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(label),
              value: values[id] == true,
              onChanged: (v) => setState(() => values[id] = v),
            ),
            if (state.hasError)
              Text(state.errorText!, style: const TextStyle(color: Colors.red)),
          ],
        ),
      );
    }
    if (['checkboxes', 'multi_select'].contains(type)) {
      return FormField<List>(
        validator: (_) =>
            f['required'] == true && (values[id] as List? ?? []).isEmpty
            ? 'Choose at least one'
            : null,
        builder: (state) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label),
            for (final option in f['options'])
              CheckboxListTile(
                title: Text('$option'),
                value: (values[id] as List? ?? []).contains(option),
                onChanged: (v) => setState(() {
                  final list = List.from(values[id] ?? []);
                  if (v == true) {
                    list.add(option);
                  } else {
                    list.remove(option);
                  }
                  values[id] = list;
                }),
              ),
            if (state.hasError)
              Text(state.errorText!, style: const TextStyle(color: Colors.red)),
          ],
        ),
      );
    }
    if (['dropdown', 'radio'].contains(type)) {
      return DropdownButtonFormField<String>(
        initialValue: values[id],
        decoration: InputDecoration(labelText: label),
        items: [
          for (final option in f['options'])
            DropdownMenuItem(value: '$option', child: Text('$option')),
        ],
        validator: (v) =>
            f['required'] == true && v == null ? 'Required' : null,
        onChanged: (v) => setState(() => values[id] = v),
      );
    }
    final number = ['number', 'rating', 'linear_scale'].contains(type);
    return TextFormField(
      key: ValueKey(id),
      initialValue: '${values[id] ?? ''}',
      maxLines: type == 'long_text' || type == 'address' ? 3 : 1,
      keyboardType: number
          ? TextInputType.number
          : type == 'email'
          ? TextInputType.emailAddress
          : type == 'phone'
          ? TextInputType.phone
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        helperText: f['description'],
        hintText: type == 'date'
            ? 'YYYY-MM-DD'
            : type == 'time'
            ? 'HH:MM'
            : f['placeholder'],
      ),
      validator: (v) {
        if (f['required'] == true && (v == null || v.trim().isEmpty)) {
          return 'Required';
        }
        if (v != null && v.isNotEmpty && number && num.tryParse(v) == null) {
          return 'Enter a number';
        }
        return null;
      },
      onChanged: (v) =>
          setState(() => values[id] = number ? num.tryParse(v) : v),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages =
        widget.fields
            .map((f) => (f['page'] as num? ?? 0).toInt())
            .toSet()
            .toList()
          ..sort();
    if (pages.isEmpty) pages.add(0);
    final current = pages[math.min(page, pages.length - 1)];
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: UiLayout.pagePadding(context),
            children: [
              LinearProgressIndicator(
                value: (page + 1) / pages.length,
                color: switch (widget.settings['theme']) {
                  'teal' => Colors.teal,
                  'violet' => Colors.deepPurple,
                  _ => blue,
                },
              ),
              const SizedBox(height: 16),
              Text('Page ${page + 1} of ${pages.length}'),
              Form(
                key: form,
                child: Column(
                  children: [
                    for (final f in widget.fields)
                      if ((f['page'] ?? 0) == current && visible(f))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: question(f),
                        ),
                  ],
                ),
              ),
              if (page == pages.length - 1)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${widget.settings['consent'] ?? 'I consent to processing this response.'}',
                  ),
                  value: consent,
                  onChanged: (v) => setState(() => consent = v == true),
                ),
              const SizedBox(height: 20),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (page > 0)
                  TextButton(
                    onPressed: busy ? null : () => setState(() => page--),
                    child: const Text('Back'),
                  ),
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          if (form.currentState?.validate() != true) return;
                          if (page < pages.length - 1) {
                            setState(() => page++);
                            return;
                          }
                          if (widget.onSubmit == null) {
                            toast(
                              context,
                              'Preview only. Save and publish to collect responses.',
                            );
                            return;
                          }
                          if (!consent) {
                            toast(context, 'Consent is required');
                            return;
                          }
                          setState(() => busy = true);
                          try {
                            await widget.onSubmit!(values);
                          } catch (e) {
                            if (context.mounted) toast(context, '$e');
                          } finally {
                            if (mounted) setState(() => busy = false);
                          }
                        },
                  child: Text(
                    page < pages.length - 1
                        ? 'Continue'
                        : widget.onSubmit == null
                        ? 'Preview complete'
                        : 'Submit',
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class PoolPublicPage extends StatefulWidget {
  final String token;
  final String? campaign;
  final bool isForm;
  final Dio? httpClient;
  const PoolPublicPage({
    super.key,
    required this.token,
    this.isForm = false,
    this.campaign,
    this.httpClient,
  });
  @override
  State<PoolPublicPage> createState() => _PoolPublicPageState();
}

class _PoolPublicPageState extends State<PoolPublicPage> {
  var openedAt = DateTime.now();
  late final client =
      widget.httpClient ?? Dio(BaseOptions(baseUrl: api.dio.options.baseUrl));
  final inputs = <String, String>{};
  Map? data, profile;
  String? error, candidateToken, reference;
  String? college;
  bool busy = false, consent = false, sent = false;
  int registrationStep = 0, loadGeneration = 0;
  final form = GlobalKey<FormState>();
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void didUpdateWidget(covariant PoolPublicPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.token != widget.token ||
        oldWidget.isForm != widget.isForm ||
        oldWidget.campaign != widget.campaign) {
      openedAt = DateTime.now();
      inputs.clear();
      data = profile = null;
      error = candidateToken = reference = college = null;
      busy = consent = sent = false;
      registrationStep = 0;
      client.options.headers.remove('X-Candidate-Token');
      load();
    }
  }

  @override
  void dispose() {
    loadGeneration++;
    if (widget.httpClient == null) client.close(force: true);
    super.dispose();
  }

  Future<void> load() async {
    final ticket = ++loadGeneration;
    if (mounted) setState(() => error = null);
    try {
      final r = await client.get(
        '$poolRoot/public/${widget.isForm ? 'forms' : 'drives'}/${widget.token}',
      );
      if (mounted && ticket == loadGeneration) {
        setState(() => data = Map.from(r.data));
      }
    } catch (e) {
      if (mounted && ticket == loadGeneration) {
        final unavailable =
            e is DioException && [404, 410].contains(e.response?.statusCode);
        setState(
          () => error = unavailable
              ? 'This registration link is unavailable or has expired. Please ask the placement team for a current link.'
              : errorText(e),
        );
      }
    }
  }

  Future<void> act(Future<void> Function() task) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await task();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget input(String key, String label, {bool required = true}) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextFormField(
      key: ValueKey(key),
      initialValue: inputs[key] ?? '',
      keyboardType: key == 'email'
          ? TextInputType.emailAddress
          : key == 'mobile'
          ? TextInputType.phone
          : [
              'graduation_year',
              'tenth',
              'twelfth',
              'cgpa',
              'active_backlogs',
              'historical_backlogs',
            ].contains(key)
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.text,
      decoration: InputDecoration(labelText: label),
      validator: (v) {
        final value = (v ?? '').trim();
        if (value.isEmpty) return required ? 'Required' : null;
        if (key == 'email' &&
            !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value)) {
          return 'Enter a valid email address';
        }
        if (key == 'full_name' && value.length < 2) {
          return 'Enter your full name';
        }
        if ([
          'graduation_year',
          'active_backlogs',
          'historical_backlogs',
        ].contains(key)) {
          final number = int.tryParse(value);
          final minimum = key == 'graduation_year' ? 1950 : 0;
          final maximum = key == 'graduation_year' ? 2100 : 100;
          if (number == null || number < minimum || number > maximum) {
            return 'Enter a whole number from $minimum to $maximum';
          }
        }
        if (['tenth', 'twelfth', 'cgpa'].contains(key)) {
          final number = num.tryParse(value);
          final maximum = key == 'cgpa' ? 10 : 100;
          if (number == null ||
              !number.isFinite ||
              number < 0 ||
              number > maximum) {
            return 'Enter a number from 0 to $maximum';
          }
        }
        return null;
      },
      onChanged: (v) => inputs[key] = v,
    ),
  );

  Future<void> requestVerification() async => act(() async {
    if (form.currentState?.validate() != true || !consent) {
      toast(context, 'Complete the required fields and consent');
      return;
    }
    final academic = <String, dynamic>{
      for (final key in ['degree', 'branch']) key: inputs[key] ?? '',
      for (final key in [
        'graduation_year',
        'active_backlogs',
        'historical_backlogs',
      ])
        if ((inputs[key] ?? '').isNotEmpty) key: int.parse(inputs[key]!),
      for (final key in ['tenth', 'twelfth', 'cgpa'])
        if ((inputs[key] ?? '').isNotEmpty) key: num.parse(inputs[key]!),
      for (final key in ['skills', 'certifications'])
        key: (inputs[key] ?? '')
            .split(',')
            .map((v) => v.trim())
            .where((v) => v.isNotEmpty)
            .toList(),
    };
    await client.post(
      '$poolRoot/public/drives/${widget.token}/register',
      data: {
        'full_name': inputs['full_name'],
        'email': inputs['email'],
        'mobile': inputs['mobile'] ?? '',
        'college_id': college,
        'profile': academic,
        'consent': true,
      },
    );
    if (mounted) setState(() => sent = true);
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: workspaceSurface,
    bottomNavigationBar:
        !widget.isForm &&
            data != null &&
            candidateToken == null &&
            reference == null
        ? SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  if (registrationStep > 0)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => setState(() => registrationStep--),
                      child: const Text('Back'),
                    ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: busy
                          ? null
                          : () {
                              if (registrationStep < 3) {
                                if (form.currentState?.validate() == true) {
                                  setState(() => registrationStep++);
                                }
                              } else {
                                requestVerification();
                              }
                            },
                      child: Text(
                        registrationStep < 3
                            ? 'Continue'
                            : sent
                            ? 'Resend verification'
                            : 'Verify email',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          )
        : null,
    appBar: AppBar(title: const Text('Career Hub / Registration')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: error != null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.link_off, size: 42),
                    const SizedBox(height: 16),
                    const Text(
                      'Registration unavailable',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(error!, textAlign: TextAlign.center),
                    const SizedBox(height: 20),
                    OutlinedButton.icon(
                      onPressed: load,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Try again'),
                    ),
                  ],
                ),
              )
            : data == null
            ? const Center(child: CircularProgressIndicator())
            : reference != null
            ? Center(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.check_circle_outline,
                          color: Colors.teal,
                          size: 64,
                        ),
                        const SizedBox(height: 16),
                        const Text('Submission received'),
                        SelectableText('Reference: $reference'),
                        const Text(
                          'Keep your reference for future correspondence.',
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : widget.isForm
            ? Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      '${data!['settings']['title']}',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  Expanded(
                    child: PoolFormRenderer(
                      fields: data!['fields'],
                      settings: data!['settings'],
                      onSubmit: (values) async {
                        final result = await client.post(
                          '$poolRoot/public/forms/${widget.token}/responses',
                          data: {
                            'values': values,
                            'consent': true,
                            'campaign_token': widget.campaign,
                            'elapsed_seconds': DateTime.now()
                                .difference(openedAt)
                                .inSeconds
                                .clamp(0, 86400),
                          },
                        );
                        if (mounted) {
                          setState(
                            () => reference = '${result.data['reference']}',
                          );
                        }
                      },
                    ),
                  ),
                ],
              )
            : ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  Text(
                    '${data!['title']}',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  Text('${data!['description']}'),
                  const SizedBox(height: 12),
                  Chip(label: Text('${data!['job_title']}')),
                  const SizedBox(height: 20),
                  if (busy) const LinearProgressIndicator(),
                  if (candidateToken == null) ...[
                    LinearProgressIndicator(value: (registrationStep + 1) / 4),
                    const SizedBox(height: 8),
                    Text(
                      '${registrationStep + 1}/4 · ${['Basic details', 'Academic details', 'Skills', 'Review & submit'][registrationStep]}',
                    ),
                    const SizedBox(height: 12),
                    Form(
                      key: form,
                      child: Column(
                        children: [
                          if (registrationStep == 0) ...[
                            input('full_name', 'Full name'),
                            input('email', 'Email address'),
                            input('mobile', 'Mobile', required: false),
                            DropdownButtonFormField<String>(
                              initialValue: college,
                              decoration: const InputDecoration(
                                labelText: 'College',
                              ),
                              items: [
                                for (final c in data!['colleges'])
                                  DropdownMenuItem(
                                    value: '${c['id']}',
                                    child: Text('${c['name']}'),
                                  ),
                              ],
                              validator: (v) =>
                                  v == null ? 'Select a college' : null,
                              onChanged: (v) => college = v,
                            ),
                            const SizedBox(height: 16),
                          ],
                          if (registrationStep == 1) ...[
                            input('degree', 'Degree'),
                            input('branch', 'Branch'),
                            input('graduation_year', 'Graduation year'),
                            input('tenth', '10th percentage', required: false),
                            input(
                              'twelfth',
                              '12th percentage',
                              required: false,
                            ),
                            input(
                              'cgpa',
                              'Overall CGPA (0–10)',
                              required: false,
                            ),
                            input(
                              'active_backlogs',
                              'Active backlogs',
                              required: false,
                            ),
                            input(
                              'historical_backlogs',
                              'Historical backlogs',
                              required: false,
                            ),
                          ],
                          if (registrationStep == 2) ...[
                            input(
                              'skills',
                              'Skills (comma separated)',
                              required: false,
                            ),
                            input(
                              'certifications',
                              'Certifications (comma separated)',
                              required: false,
                            ),
                          ],
                          if (registrationStep == 3)
                            ExpansionTile(
                              initiallyExpanded: false,
                              title: Text(
                                inputs['full_name'] ?? 'Review profile',
                              ),
                              subtitle: Text(inputs['email'] ?? ''),
                              children: [
                                for (final e in inputs.entries)
                                  ListTile(
                                    title: Text(fieldLabel(e.key)),
                                    subtitle: Text(e.value),
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    if (registrationStep == 3)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text(
                          'I consent to processing my information for this recruitment process.',
                        ),
                        value: consent,
                        onChanged: (v) => setState(() => consent = v == true),
                      ),
                    const SizedBox(height: 20),
                    if (sent) ...[
                      const Text(
                        'Check your inbox. Enter the verification code below to continue.',
                      ),
                      input(
                        'verification',
                        'Verification code',
                        required: false,
                      ),
                      OutlinedButton(
                        onPressed: busy
                            ? null
                            : () => act(() async {
                                if ((inputs['verification'] ?? '')
                                    .trim()
                                    .isEmpty) {
                                  toast(
                                    context,
                                    'Enter the verification code from your email.',
                                  );
                                  return;
                                }
                                final result = await client.post(
                                  '$poolRoot/public/verify',
                                  data: {'token': inputs['verification'] ?? ''},
                                );
                                candidateToken = result.data['candidate_token'];
                                client.options.headers['X-Candidate-Token'] =
                                    candidateToken;
                                final me = await client.get(
                                  '$poolRoot/public/me',
                                );
                                if (mounted) {
                                  setState(() => profile = Map.from(me.data));
                                }
                              }),
                        child: const Text('Confirm email'),
                      ),
                    ],
                  ] else ...[
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.verified_user_outlined),
                        title: Text(
                          '${profile?['full_name'] ?? 'Verified candidate'}',
                        ),
                        subtitle: const Text(
                          'Your existing candidate profile will be reused.',
                        ),
                      ),
                    ),
                    if (data!['form'] != null)
                      SizedBox(
                        height: 520,
                        child: PoolFormRenderer(
                          fields: data!['form']['fields'],
                          settings: data!['form']['settings'],
                          onSubmit: (values) async {
                            final result = await client.post(
                              '$poolRoot/public/drives/${widget.token}/apply',
                              data: {
                                'values': values,
                                'consent': true,
                                'elapsed_seconds': DateTime.now()
                                    .difference(openedAt)
                                    .inSeconds
                                    .clamp(0, 86400),
                              },
                            );
                            if (mounted) {
                              setState(
                                () => reference = '${result.data['reference']}',
                              );
                            }
                          },
                        ),
                      ),
                    if (data!['form'] == null)
                      FilledButton.icon(
                        onPressed: busy
                            ? null
                            : () => act(() async {
                                final result = await client.post(
                                  '$poolRoot/public/drives/${widget.token}/apply',
                                  data: {'values': {}, 'consent': true},
                                );
                                if (mounted) {
                                  setState(
                                    () => reference =
                                        '${result.data['reference']}',
                                  );
                                }
                              }),
                        icon: const Icon(Icons.send_outlined),
                        label: const Text('Submit application'),
                      ),
                    for (final application in profile?['applications'] ?? [])
                      ListTile(
                        title: Text('Application ${application['id']}'),
                        subtitle: Text(fieldLabel('${application['stage']}')),
                      ),
                  ],
                ],
              ),
      ),
    ),
  );
}
