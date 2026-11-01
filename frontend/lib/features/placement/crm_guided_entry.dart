part of '../../main.dart';

Future<bool> showCRMGuidedEditor(
  BuildContext context,
  String title,
  List<FieldSpec> fields,
  Map initial,
  Future<dynamic> Function(Map<String, dynamic>) save, {
  Future<void> Function(Map<String, dynamic>)? onStepSaved,
}) async =>
    await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CRMGuidedEntry(
        title: title,
        fields: fields,
        initial: initial,
        save: save,
        onStepSaved: onStepSaved,
      ),
    ) ??
    false;

class CRMGuidedEntry extends StatefulWidget {
  final String title;
  final List<FieldSpec> fields;
  final Map initial;
  final Future<dynamic> Function(Map<String, dynamic>) save;
  final Future<void> Function(Map<String, dynamic>)? onStepSaved;
  const CRMGuidedEntry({
    super.key,
    required this.title,
    required this.fields,
    required this.initial,
    required this.save,
    this.onStepSaved,
  });
  @override
  State<CRMGuidedEntry> createState() => _CRMGuidedEntryState();
}

class _CRMGuidedEntryState extends State<CRMGuidedEntry> {
  static const ink = Color(0xFF11234D),
      muted = Color(0xFF697CA8),
      blue = Color(0xFF165BFF),
      line = Color(0xFFDFE6F6);
  final controllers = <String, TextEditingController>{};
  final choices = <String, String?>{};
  final form = GlobalKey<FormState>();
  final scroll = ScrollController();
  int step = 0;
  bool busy = false, closing = false;
  String? error;
  final fieldErrors = <String, String>{};
  late String snapshot;
  bool get hr => widget.fields.any((f) => f.key == 'full_name');
  List<String> get allTitles => hr
      ? [
          'Basic Information',
          'Contact Details',
          'Communication Preferences',
          'Additional Information',
        ]
      : [
          'Company Details',
          'Address & Contact',
          'Industry & Business',
          'Recruitment Preferences',
          'Additional Information',
        ];
  List<String> get allSubtitles => hr
      ? [
          'Name, designation & department',
          'Email, phone, office location',
          'Preferred channel & availability',
          'Notes, tags & permissions',
        ]
      : [
          'Basic information',
          'Location & communication',
          'Sector, size, services',
          'Hiring & campus details',
          'Notes & relationship ownership',
        ];
  List<List<String>> get allGroups => hr
      ? [
          [
            'full_name',
            'designation',
            'department',
            'reporting_to',
            'company_id',
            'contact_status',
            'notes',
          ],
          [
            'official_email',
            'alternate_email',
            'business_phone',
            'office_phone',
            'extension',
            'whatsapp_number',
            'linkedin_url',
            'office_location',
          ],
          ['preferred_channel', 'availability', 'is_primary'],
          ['notes', 'tags', 'assigned_owner_id'],
        ]
      : [
          [
            'name',
            'legal_name',
            'trading_name',
            'website',
            'industry',
            'sector',
            'headquarters',
            'company_size',
            'status',
            'hiring_preferences',
            'description',
          ],
          [
            'address',
            'contact_email',
            'contact_phone',
            'city',
            'state',
            'country',
            'postal_code',
            'website',
          ],
          ['industry', 'sector', 'company_size', 'description', 'tags'],
          [
            'hiring_preferences',
            'hiring_status',
            'relationship_owner_id',
            'status',
          ],
          ['notes', 'description', 'tags', 'relationship_owner_id'],
        ];
  List<int> get activeSteps {
    final keys = widget.fields.map((f) => f.key).toSet();
    final found = [
      for (int i = 0; i < allGroups.length; i++)
        if (allGroups[i].any(keys.contains)) i,
    ];
    return found.isEmpty ? [0] : found;
  }

  List<String> get titles => [for (final i in activeSteps) allTitles[i]];
  List<String> get subtitles => [for (final i in activeSteps) allSubtitles[i]];
  List<List<String>> get groups => [for (final i in activeSteps) allGroups[i]];
  List<FieldSpec> get visibleFields {
    final fields = {for (final f in widget.fields) f.key: f};
    final keys = groups[step];
    return [
      for (final key in keys)
        if (fields.containsKey(key)) fields[key]!,
      if (step == groups.length - 1)
        for (final f in widget.fields)
          if (!groups.expand((x) => x).contains(f.key)) f,
    ];
  }

  Map<String, dynamic> get values => {
    for (final f in widget.fields)
      f.key: options(f) != null
          ? choices[f.key]
          : controllers[f.key]?.text.trim(),
  };
  bool get dirty => jsonEncode(values) != snapshot;
  Map<String, String>? options(FieldSpec f) {
    if (f.options != null) return f.options;
    final defaults = switch (f.key) {
      'industry' => [
        'IT Services',
        'Software',
        'FinTech',
        'Manufacturing',
        'Healthcare',
        'Education',
        'Retail',
        'Consulting',
        'Analytics',
        'Other',
      ],
      'sector' => [
        'Private',
        'Public',
        'Government',
        'Non-profit',
        'Startup',
        'Other',
      ],
      'company_size' => [
        '1–10 employees',
        '11–50 employees',
        '51–200 employees',
        '201–500 employees',
        '501–1,000 employees',
        '1,001–5,000 employees',
        '5,001+ employees',
      ],
      'department' => [
        'Human Resources',
        'Talent Acquisition',
        'Campus Recruitment',
        'Engineering',
        'Operations',
        'Management',
        'Other',
      ],
      _ => <String>[],
    };
    if (defaults.isEmpty) return null;
    return {
      for (final item in defaults) item: item,
      if ('${widget.initial[f.key] ?? ''}'.isNotEmpty)
        '${widget.initial[f.key]}': '${widget.initial[f.key]}',
    };
  }

  @override
  void initState() {
    super.initState();
    for (final f in widget.fields) {
      final opts = options(f);
      final raw = widget.initial[f.key]?.toString();
      if (opts != null) {
        choices[f.key] = raw?.isNotEmpty == true
            ? raw
            : switch (f.key) {
                'status' => 'prospect',
                'contact_status' => 'active',
                'preferred_channel' => 'email',
                'is_primary' => 'false',
                _ => null,
              };
      } else {
        controllers[f.key] = TextEditingController(
          text:
              f.key == 'website' &&
                  raw?.isNotEmpty == true &&
                  !raw!.contains('://')
              ? 'https://$raw'
              : raw ?? '',
        );
      }
    }
    snapshot = jsonEncode(values);
    workspaceDrafts[this] = (dirty: () => dirty, busy: () => busy);
  }

  @override
  void dispose() {
    workspaceDrafts.remove(this);
    for (final c in controllers.values) {
      c.dispose();
    }
    scroll.dispose();
    super.dispose();
  }

  Future<void> close() async {
    if (busy) return;
    if (dirty && !await confirmDiscardChanges(context)) return;
    if (!mounted) return;
    setState(() => closing = true);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) Navigator.pop(context, false);
  }

  Future<void> move(int target) async {
    if (busy || target == step) return;
    if (target > step && !(form.currentState?.validate() ?? true)) return;
    setState(() {
      step = target;
      error = null;
    });
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> next() async {
    if (!(form.currentState?.validate() ?? false)) return;
    if (step < titles.length - 1) {
      if (widget.onStepSaved != null) {
        setState(() {
          busy = true;
          error = null;
        });
        try {
          await widget.onStepSaved!(values);
        } catch (e) {
          if (mounted) setState(() => error = errorText(e));
          return;
        } finally {
          if (mounted) setState(() => busy = false);
        }
        if (!mounted) return;
      }
      await move(step + 1);
      return;
    }
    // Validate earlier required fields even when the user navigated with the rail.
    for (final f in widget.fields) {
      final val = '${values[f.key] ?? ''}';
      if (f.required && val.trim().isEmpty) {
        final target = groups.indexWhere((keys) => keys.contains(f.key));
        setState(() => step = target < 0 ? 0 : target);
        await WidgetsBinding.instance.endOfFrame;
        if (mounted) form.currentState?.validate();
        return;
      }
    }
    setState(() {
      busy = true;
      error = null;
      fieldErrors.clear();
    });
    try {
      await widget.save(values);
      if (!mounted) return;
      setState(() => closing = true);
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = errorText(e);
          if (e is DioException) {
            final detail = e.response?.data?['detail'];
            if (detail is List) {
              for (final row in detail) {
                if (row is Map && row['loc'] is List) {
                  fieldErrors['${(row['loc'] as List).last}'] = '${row['msg']}';
                }
              }
              final key = fieldErrors.keys.firstOrNull;
              if (key != null) {
                final target = groups.indexWhere((g) => g.contains(key));
                if (target >= 0) step = target;
              }
            }
          }
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  IconData icon(String key) => switch (key) {
    'name' || 'legal_name' || 'trading_name' || 'company_id' => Icons.apartment,
    'website' || 'linkedin_url' => Icons.link,
    'industry' || 'department' => Icons.domain,
    'sector' || 'tags' => Icons.sell_outlined,
    'headquarters' ||
    'city' ||
    'state' ||
    'country' ||
    'postal_code' ||
    'address' ||
    'office_location' => Icons.location_on_outlined,
    'company_size' || 'reporting_to' => Icons.people_outline,
    'status' || 'contact_status' => Icons.handshake_outlined,
    'full_name' => Icons.person_outline,
    'designation' => Icons.business_center_outlined,
    'official_email' ||
    'alternate_email' ||
    'contact_email' => Icons.mail_outline,
    'business_phone' ||
    'contact_phone' ||
    'office_phone' ||
    'whatsapp_number' ||
    'extension' => Icons.phone_outlined,
    'availability' => Icons.schedule,
    'preferred_channel' => Icons.forum_outlined,
    _ => Icons.description_outlined,
  };
  String hint(FieldSpec f) => switch (f.key) {
    'name' => 'e.g. TCS, Infosys, ABC Technologies',
    'legal_name' => 'e.g. Tata Consultancy Services Limited',
    'trading_name' => 'Brand or trading name',
    'website' => 'https://www.company.com',
    'headquarters' => 'e.g. Bengaluru, Karnataka',
    'full_name' => 'e.g. Meera Sharma',
    'designation' => 'e.g. Campus Recruiter',
    'reporting_to' => 'e.g. HR Head',
    'notes' => 'Add any notes about this ${hr ? 'contact' : 'company'}…',
    'hiring_preferences' =>
      'Preferred branches, skills, eligibility criteria, CTC range, etc.',
    'description' => 'Brief description of the company, products, services, and key information.',
    'availability' => 'e.g. Mon–Fri, 10 AM–5 PM IST',
    'official_email' => 'name@company.com',
    'contact_email' => 'careers@company.com',
    'business_phone' || 'contact_phone' => '+91 98765 43210',
    _ => 'Enter ${f.label.toLowerCase()}',
  };
  String? help(String key) => switch (key) {
    'full_name' => 'Full name of the HR contact',
    'designation' => 'Job title / designation',
    'department' => 'Department this contact belongs to',
    'reporting_to' => 'Direct reporting manager',
    'contact_status' => 'Current status of this contact',
    'is_primary' => 'Primary contact for recruitment coordination',
    _ => null,
  };
  int? limit(String key) => switch (key) {
    'notes' || 'hiring_preferences' => 500,
    'description' => 1000,
    'reporting_to' => 160,
    'availability' => 500,
    _ => null,
  };
  Widget field(FieldSpec f, double width) {
    final opts = options(f);
    final multiline = f.type == 'multiline';
    final cap = limit(f.key);
    final fixedCompany =
        f.key == 'company_id' && choices[f.key]?.isNotEmpty == true;
    final inputStyle = const TextStyle(
      fontFamily: 'CampusForm',
      fontSize: 13,
      color: ink,
    );
    final decoration = InputDecoration(
      hintText: hint(f),
      hintStyle: const TextStyle(
        fontFamily: 'CampusForm',
        fontSize: 12,
        color: muted,
      ),
      isDense: true,
      constraints: BoxConstraints(minHeight: hr ? 46 : 38),
      filled: true,
      fillColor: fixedCompany ? const Color(0xFFF2F4F9) : Colors.white,
      prefixIcon: Padding(
        padding: EdgeInsets.only(bottom: multiline ? 44 : 0),
        child: Icon(icon(f.key), size: 19, color: const Color(0xFF536890)),
      ),
      prefixIconConstraints: const BoxConstraints(minWidth: 40),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: blue, width: 1.4),
      ),
      errorMaxLines: 2,
      counterStyle: const TextStyle(fontSize: 10, color: muted),
    );
    String? validate(String? val) {
      if (f.required && (val == null || val.trim().isEmpty)) return 'Required';
      if (val != null && val.isNotEmpty) {
        if (f.key.contains('email') &&
            !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(val)) {
          return 'Enter a valid email address';
        }
        if (['website', 'linkedin_url'].contains(f.key) &&
            !(Uri.tryParse(val)?.hasAuthority ?? false)) {
          return 'Enter a full URL, e.g. https://company.com';
        }
      }
      return fieldErrors[f.key];
    }

    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                TextSpan(text: f.label),
                if (f.required)
                  const TextSpan(
                    text: ' *',
                    style: TextStyle(color: Color(0xFFED4264)),
                  ),
              ],
            ),
            style: const TextStyle(
              fontFamily: 'CampusForm',
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: ink,
            ),
          ),
          const SizedBox(height: 7),
          if (fixedCompany)
            TextFormField(
              key: ValueKey('fixed-${f.key}'),
              initialValue: opts?[choices[f.key]] ?? '',
              readOnly: true,
              style: inputStyle,
              decoration: decoration,
            )
          else if (opts != null)
            DropdownButtonFormField<String>(
              key: ValueKey('step-$step-${f.key}'),
              initialValue: opts.containsKey(choices[f.key])
                  ? choices[f.key]
                  : null,
              isExpanded: true,
              style: inputStyle,
              decoration: decoration.copyWith(
                hintText: 'Select ${f.label.toLowerCase()}',
              ),
              icon: const Icon(Icons.keyboard_arrow_down, size: 19, color: ink),
              items: [
                for (final e in opts.entries)
                  DropdownMenuItem(
                    value: e.key,
                    child: Text(
                      e.value,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (v) => setState(() {
                      choices[f.key] = v;
                      fieldErrors.remove(f.key);
                    }),
              validator: validate,
            )
          else
            TextFormField(
              key: ValueKey('step-$step-${f.key}'),
              controller: controllers[f.key],
              enabled: !busy,
              style: inputStyle,
              decoration: decoration,
              validator: validate,
              maxLength: multiline ? cap : null,
              maxLines: multiline ? (hr ? 4 : 3) : 1,
              keyboardType: f.key.contains('email')
                  ? TextInputType.emailAddress
                  : f.key.contains('phone')
                  ? TextInputType.phone
                  : TextInputType.text,
              onChanged: (_) {
                if (fieldErrors.containsKey(f.key)) {
                  setState(() => fieldErrors.remove(f.key));
                }
              },
            ),
          if (help(f.key) != null) ...[
            const SizedBox(height: 5),
            Text(
              help(f.key)!,
              style: const TextStyle(
                fontFamily: 'CampusForm',
                fontSize: 11,
                color: muted,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget sidebar(bool compact) => Container(
    width: hr ? 360 : 290,
    padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
    decoration: const BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0xFFF1ECFF), Color(0xFFEDF6FF), Color(0xFFDEF4FF)],
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: hr ? const Color(0xFFE9D9FF) : const Color(0xFFE0E6FF),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                hr ? Icons.people_outline : Icons.apartment,
                color: hr ? const Color(0xFF8744F5) : blue,
                size: 29,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hr ? 'Add HR Contact' : 'Add Company',
                    style: const TextStyle(
                      fontFamily: 'CampusForm',
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    hr
                        ? 'Add a new HR contact for this company'
                        : 'Create a new company profile',
                    style: const TextStyle(
                      fontFamily: 'CampusForm',
                      fontSize: 12,
                      color: muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 26),
        Expanded(
          child: ListView(
            children: [
              for (int i = 0; i < titles.length; i++)
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: busy ? null : () => move(i),
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 9),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: i == step
                          ? const Color(0xFFD8E3FF)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: i == step ? blue : const Color(0xFFDFE3FF),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: i == step
                                  ? Colors.white
                                  : Colors.transparent,
                              width: 2,
                            ),
                          ),
                          child: Center(
                            child: Text(
                              '${i + 1}',
                              style: TextStyle(
                                fontFamily: 'CampusForm',
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                                color: i == step ? Colors.white : ink,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                titles[i],
                                style: TextStyle(
                                  fontFamily: 'CampusForm',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: i == step ? blue : ink,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(
                                subtitles[i],
                                style: const TextStyle(
                                  fontFamily: 'CampusForm',
                                  fontSize: 11,
                                  color: muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (!compact) ...[
          SizedBox(height: 145, child: _CRMEntryArt(hr: hr)),
          const SizedBox(height: 15),
          Text(
            hr
                ? 'Build strong relationships\nwith key recruiters'
                : 'Build lasting partnerships\nwith top companies',
            style: const TextStyle(
              fontFamily: 'CampusForm',
              fontSize: 15,
              height: 1.5,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
          if (hr) ...[
            const SizedBox(height: 9),
            const Text(
              'Keep HR contacts organized and maintain seamless communication for better placement opportunities.',
              style: TextStyle(
                fontFamily: 'CampusForm',
                fontSize: 12,
                height: 1.5,
                color: muted,
              ),
            ),
          ],
          const SizedBox(height: 20),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (step + 1) / titles.length,
              minHeight: 4,
              backgroundColor: Colors.white,
              color: blue,
            ),
          ),
        ],
      ],
    ),
  );
  Widget content(bool desktop) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: EdgeInsets.fromLTRB(desktop ? 24 : 18, 20, 14, hr ? 14 : 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (hr || !desktop) ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Step ${step + 1} of ${titles.length}',
                      style: const TextStyle(
                        fontFamily: 'CampusForm',
                        fontSize: 13,
                        color: muted,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close form',
                    onPressed: busy ? null : close,
                    icon: const Icon(Icons.close, size: 22),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: (step + 1) / titles.length,
                        minHeight: 7,
                        backgroundColor: const Color(0xFFEAF0FB),
                        color: blue,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Text(
                    '${((step + 1) * 100 / titles.length).round()}% Complete',
                    style: const TextStyle(
                      fontFamily: 'CampusForm',
                      fontSize: 11,
                      color: muted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),
            ],
            Row(
              children: [
                Expanded(
                  child: Text(
                    hr ? titles[step] : 'Step ${step + 1}: ${titles[step]}',
                    style: TextStyle(
                      fontFamily: 'CampusForm',
                      fontSize: desktop ? (hr ? 26 : 23) : 20,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                ),
                if (!hr && desktop)
                  IconButton(
                    tooltip: 'Close form',
                    onPressed: busy ? null : close,
                    icon: const Icon(Icons.close, size: 22),
                  ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              hr
                  ? [
                      'Enter the primary details of the HR contact.',
                      'Add work email, phone numbers, and office location.',
                      'Choose communication preferences and availability.',
                      'Add notes, tags, and contact ownership.',
                    ][step]
                  : [
                      'Enter the basic information about the company',
                      'Add company address and contact information',
                      'Describe the company’s business and services',
                      'Set hiring and campus recruitment preferences',
                      'Add notes and ownership details',
                    ][step],
              style: const TextStyle(
                fontFamily: 'CampusForm',
                fontSize: 13,
                color: muted,
              ),
            ),
          ],
        ),
      ),
      Expanded(
        child: SingleChildScrollView(
          controller: scroll,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Form(
              key: form,
              child: LayoutBuilder(
                builder: (context, box) {
                  final two = box.maxWidth >= 490;
                  return Wrap(
                    spacing: 18,
                    runSpacing: hr ? 43 : 12,
                    children: [
                      for (final f in visibleFields)
                        field(
                          f,
                          two && f.type != 'multiline' && !(f.key == 'status')
                              ? (box.maxWidth - 18) / 2
                              : box.maxWidth,
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
      if (error != null)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 8),
          child: Text(
            error!,
            style: const TextStyle(fontSize: 12, color: Colors.red),
          ),
        ),
      if (busy) const LinearProgressIndicator(),
      Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 20),
        child: LayoutBuilder(
          builder: (context, box) {
            final compact = box.maxWidth < 480;
            final cancel = OutlinedButton(
              onPressed: busy ? null : close,
              child: const Text('Cancel'),
            );
            final back = TextButton(
              onPressed: busy ? null : () => move(step - 1),
              child: const Text('Back'),
            );
            final forward = FilledButton.icon(
              onPressed: busy ? null : next,
              icon: Icon(
                step == titles.length - 1 ? Icons.check : Icons.arrow_forward,
                size: 17,
              ),
              iconAlignment: IconAlignment.end,
              label: Text(
                step == titles.length - 1
                    ? 'Save changes'
                    : hr
                    ? 'Next: ${titles[step + 1]}'
                    : 'Save & Next',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            );
            if (compact) {
              return Column(
                children: [
                  Row(
                    children: [
                      cancel,
                      if (step > 0) ...[const SizedBox(width: 10), back],
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(width: double.infinity, child: forward),
                ],
              );
            }
            return Row(
              children: [
                if (!hr) const Spacer(),
                cancel,
                if (step > 0) ...[const SizedBox(width: 10), back],
                if (hr) const Spacer() else const SizedBox(width: 12),
                forward,
              ],
            );
          },
        ),
      ),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final desktop = size.width >= 900;
    final height = math.min(
      hr ? 840.0 : 792.0,
      size.height - (desktop ? 144 : 24),
    );
    return PopScope(
      canPop: closing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy) close();
      },
      child: Transform.translate(
        offset: desktop ? Offset(hr ? 10 : 32, hr ? 40 : 35) : Offset.zero,
        child: Dialog(
          insetPadding: EdgeInsets.symmetric(
            horizontal: desktop ? 32 : 10,
            vertical: desktop ? 32 : 12,
          ),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(desktop ? 20 : 14),
          ),
          child: SizedBox(
            width: hr ? 1174 : 932,
            height: height,
            child: DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFFF8F8FF), Color(0xFFF7FAFF)],
                ),
              ),
              child: Row(
                children: [
                  if (desktop) sidebar(height < 750),
                  Expanded(child: content(desktop)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CRMEntryArt extends StatelessWidget {
  final bool hr;
  const _CRMEntryArt({required this.hr});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final source = hr
          ? const Rect.fromLTWH(246, 630, 270, 170)
          : const Rect.fromLTWH(354, 638, 253, 151);
      final scale = math.min(
        box.maxWidth / source.width,
        box.maxHeight / source.height,
      );
      return Center(
        child: SizedBox(
          width: source.width * scale,
          height: source.height * scale,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: 1536 * scale,
              maxWidth: 1536 * scale,
              minHeight: 1024 * scale,
              maxHeight: 1024 * scale,
              child: Transform.translate(
                offset: Offset(-source.left * scale, -source.top * scale),
                child: Image.asset(
                  'assets/images/${hr ? 'hr' : 'company'}-entry-reference.png',
                  fit: BoxFit.fill,
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
