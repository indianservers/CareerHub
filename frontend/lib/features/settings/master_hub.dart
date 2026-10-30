part of '../../main.dart';

List<Map<String, dynamic>> masterRecords(
  dynamic source,
  String kind, {
  bool active = true,
}) => [
  for (final row in source?['master_hub']?['records']?[kind] ?? [])
    if (!active || row['active'] != false) Map<String, dynamic>.from(row),
];

Map<String, String>? assistedOptions(
  dynamic source,
  String section,
  String key,
  Map values,
) {
  final records = source?['master_hub']?['records'];
  if (records == null) return null;
  List<String>? choices;
  List<Map<String, dynamic>> rows(String kind) => masterRecords(source, kind);
  if (key == 'programme' && values['college_name'] != null) {
    choices = rows('institutions')
        .where((r) => r['name'] == values['college_name'])
        .map((r) => '${r['programme']}')
        .toList();
  }
  if (key == 'branch' && values['college_name'] != null) {
    choices = [
      for (final r in rows('institutions').where(
        (r) =>
            r['name'] == values['college_name'] &&
            (values['programme'] == null ||
                r['programme'] == values['programme']),
      ))
        for (final branch in r['branches'] ?? []) '$branch',
    ];
  }
  if (key == 'university') {
    choices = [
      ...rows('universities').map((r) => '${r['name']}'),
      ...rows('institutions').map((r) => '${r['university']}'),
    ];
  }
  if (key == 'academic_regulation') {
    choices = rows('subjects').map((r) => '${r['regulation']}').toList();
  }
  if (key == 'college_name' ||
      section == 'qualifications' && key == 'institution_name') {
    choices = rows('institutions').map((r) => '${r['name']}').toList();
  }
  if (section == 'certifications' && key == 'title') {
    choices = rows('certifications').map((r) => '${r['name']}').toList();
  }
  if (section == 'certifications' && key == 'issuer') {
    choices = rows('certifications').map((r) => '${r['issuer']}').toList();
  }
  if (section == 'training' && key == 'title') {
    choices = rows('training').map((r) => '${r['name']}').toList();
  }
  if (section == 'training' && key == 'provider') {
    choices = rows('training').map((r) => '${r['provider']}').toList();
  }
  if (['district', 'city'].contains(key)) {
    final matching = rows('locations').where(
      (r) =>
          (values['country'] == null || r['country'] == values['country']) &&
          (values['state'] == null || r['state'] == values['state']) &&
          (key != 'city' ||
              values['district'] == null ||
              r['district'] == values['district']),
    );
    choices = matching
        .map((r) => '${r[key == 'city' ? 'name' : 'district']}')
        .toList();
  }
  if (['hostel_name', 'hostel_block', 'hostel_room'].contains(key)) {
    final matching = rows('hostels').where(
      (r) =>
          (key == 'hostel_name' ||
              values['hostel_name'] == null ||
              r['name'] == values['hostel_name']) &&
          (key != 'hostel_room' ||
              values['hostel_block'] == null ||
              r['block'] == values['hostel_block']),
    );
    choices = matching
        .map(
          (r) =>
              '${r[{'hostel_name': 'name', 'hostel_block': 'block', 'hostel_room': 'room'}[key]]}',
        )
        .toList();
  }
  if (key == 'transport_route' || key == 'boarding_point') {
    choices = rows('transport')
        .where(
          (r) =>
              key == 'transport_route' ||
              values['transport_route'] == null ||
              r['name'] == values['transport_route'],
        )
        .map(
          (r) => '${r[key == 'transport_route' ? 'name' : 'boarding_point']}',
        )
        .toList();
  }
  if (key == 'preferred_roles') {
    choices = rows('roles').map((r) => '${r['name']}').toList();
  }
  if (key == 'preferred_locations') {
    choices = rows('locations').map((r) => '${r['name']}').toList();
  }
  if (choices == null) return null;
  if (choices.isEmpty &&
      ![
        'district',
        'city',
        'hostel_block',
        'hostel_room',
        'boarding_point',
      ].contains(key)) {
    return null;
  }
  if (choices.isEmpty &&
      ['district', 'city'].contains(key) &&
      rows('locations').isEmpty) {
    return null;
  }
  if (choices.isEmpty &&
      ['hostel_block', 'hostel_room'].contains(key) &&
      rows('hostels').isEmpty) {
    return null;
  }
  if (choices.isEmpty && key == 'boarding_point' && rows('transport').isEmpty) {
    return null; // Existing entry remains available until administrators configure a catalog.
  }
  return {
    for (final value in choices.toSet()) value: value,
    for (final value
        in (['preferred_roles', 'preferred_locations'].contains(key)
            ? '${values[key] ?? ''}'
                  .split(',')
                  .map((v) => v.trim())
                  .where((v) => v.isNotEmpty)
            : values[key] == null
            ? <String>[]
            : ['${values[key]}']))
      if (!choices.contains(value)) value: '$value (existing value)',
  };
}

Future<Set<String>?> chooseEntryTags(
  BuildContext context,
  Map<String, String> options,
  Set<String> selected,
  String title,
) async {
  final chosen = Set<String>.from(selected);
  String term = '';
  return showDialog<Set<String>>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (c, update) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 560,
          height: 350,
          child: Column(
            children: [
              TextField(
                decoration: const InputDecoration(labelText: 'Search choices'),
                onChanged: (v) => update(() => term = v.toLowerCase()),
              ),
              Expanded(
                child: ListView(
                  children: [
                    for (final e in options.entries.where(
                      (e) => e.value.toLowerCase().contains(term),
                    ))
                      CheckboxListTile(
                        title: Text(e.value),
                        value: chosen.contains(e.key),
                        onChanged: (v) => update(() {
                          v == true ? chosen.add(e.key) : chosen.remove(e.key);
                        }),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, chosen),
            child: const Text('Use choices'),
          ),
        ],
      ),
    ),
  );
}

Future<Set<String>?> chooseSkillNames(
  BuildContext context,
  dynamic source,
  Set<String> selected,
  dynamic branch,
) async {
  final chosen = Set<String>.from(selected);
  String search = '';
  final records = masterRecords(source, 'skills')
    ..sort((a, b) {
      final aa = (a['branches'] as List? ?? []).contains(branch);
      final bb = (b['branches'] as List? ?? []).contains(branch);
      return aa == bb
          ? '${a['name']}'.compareTo('${b['name']}')
          : aa
          ? -1
          : 1;
    });
  return showDialog<Set<String>>(
    context: context,
    builder: (dialog) => StatefulBuilder(
      builder: (c, update) => AlertDialog(
        title: const Text('Select skills / technologies'),
        content: SizedBox(
          width: 620,
          height: 430,
          child: Column(
            children: [
              const Text(
                'Choose only skills the student has. Set proficiency individually after selection; branch suggestions never assign skills automatically.',
                style: TextStyle(color: muted),
              ),
              TextField(
                decoration: const InputDecoration(
                  labelText: 'Search name, alias or category',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) => update(() => search = v.toLowerCase()),
              ),
              Expanded(
                child: ListView(
                  children: [
                    for (final row in records.where(
                      (r) => '$r'.toLowerCase().contains(search),
                    ))
                      CheckboxListTile(
                        title: Text('${row['name']}'),
                        subtitle: Text(
                          '${row['category']}${(row['branches'] as List? ?? []).contains(branch) ? ' · suggested for $branch' : ''}',
                        ),
                        value: chosen.contains(row['name']),
                        onChanged: (v) => update(() {
                          v == true
                              ? chosen.add(row['name'])
                              : chosen.remove(row['name']);
                        }),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, chosen),
            child: Text('Use ${chosen.length} selections'),
          ),
        ],
      ),
    ),
  );
}

extension _AssistedIntake on _StudentIntakePageState {
  Future<void> batchDefaults() async {
    final fields = <FieldSpec>[
      for (final entry in {
        'department_id': 'departments',
        'course_id': 'courses',
        'academic_batch_id': 'batches',
      }.entries)
        FieldSpec(
          entry.key,
          fieldLabel(entry.key),
          options: {
            for (final row in catalog[entry.value])
              '${row['id']}': '${row['name']}',
          },
        ),
      FieldSpec(
        'branch',
        'Branch',
        options: {
          for (final value
              in catalog?['institution']?['config']?['student_branches'] ?? [])
            '$value': '$value',
        },
      ),
      for (final key in ['admission_year', 'expected_graduation_year'])
        FieldSpec(
          key,
          fieldLabel(key),
          options: {
            for (var n = DateTime.now().year + 10; n >= 1950; n--) '$n': '$n',
          },
        ),
      FieldSpec(
        'current_year',
        'Study year',
        options: {for (var n = 1; n <= 10; n++) '$n': 'Year $n'},
      ),
      FieldSpec(
        'current_semester',
        'Semester',
        options: {for (var n = 1; n <= 20; n++) '$n': semesterRoman(n)},
      ),
      const FieldSpec(
        'clear',
        'Clear saved defaults instead',
        options: {
          'false': 'Keep / update defaults',
          'true': 'Clear this session’s defaults',
        },
      ),
    ];
    await showEditor(
      context,
      'Defaults for this entry session · fills blanks only',
      fields,
      {...api.studentEntryDefaults, 'clear': 'false'},
      (values) async {
        if (values.remove('clear') == 'true') {
          api.studentEntryDefaults.clear();
          return {};
        }
        values.removeWhere((k, v) => v == null || v == '');
        for (final key in [
          'admission_year',
          'expected_graduation_year',
          'current_year',
          'current_semester',
        ]) {
          if (values[key] != null) values[key] = int.parse('${values[key]}');
        }
        api.studentEntryDefaults
          ..clear()
          ..addAll(values);
        if (mounted) {
          updateEntry(() {
            for (final e in values.entries) {
              if (master[e.key] == null || master[e.key] == '') {
                master[e.key] = e.value;
              }
            }
            dirty = true;
          });
        }
        return {};
      },
    );
  }

  Widget curriculumTools() {
    final degree = (sections['degrees'] ?? [])
        .where((d) => d['_key'] == selectedDegreeKey)
        .firstOrNull;
    final templates = masterRecords(catalog, 'subjects')
        .where(
          (r) =>
              r['course_id'] == (degree?['course_id'] ?? master['course_id']) &&
              '${r['branch']}'.toLowerCase() ==
                  '${master['branch']}'.toLowerCase() &&
              r['regulation'] == master['academic_regulation'],
        )
        .toList();
    return card(
      'Curriculum template',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Choose course, branch and regulation under College & Accommodation. Templates add subject codes, names, credits and mark limits. Student scores stay blank.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 12),
          Text('${templates.length} matching subjects'),
          if (templates.isNotEmpty)
            OutlinedButton.icon(
              onPressed: busy
                  ? null
                  : () async {
                      if (degree == null ||
                          degree['start_year'] == null ||
                          degree['grading_scheme_id'] == null) {
                        toast(
                          context,
                          'Complete a degree enrollment with start year and grading scheme first.',
                        );
                        return;
                      }
                      final semesters =
                          templates
                              .map((r) => int.parse('${r['semester']}'))
                              .toSet()
                              .toList()
                            ..sort();
                      int semester =
                          semesters.contains(master['current_semester'])
                          ? master['current_semester']
                          : semesters.first;
                      final accepted = await showDialog<bool>(
                        context: context,
                        builder: (c) => StatefulBuilder(
                          builder: (c, update) => AlertDialog(
                            title: const Text('Load curriculum subjects'),
                            content: SizedBox(
                              width: 500,
                              child: SingleChildScrollView(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    DropdownButtonFormField<int>(
                                      initialValue: semester,
                                      isExpanded: true,
                                      items: [
                                        for (final n in semesters)
                                          DropdownMenuItem(
                                            value: n,
                                            child: Text(
                                              'Semester ${semesterRoman(n)}',
                                            ),
                                          ),
                                      ],
                                      onChanged: (v) =>
                                          update(() => semester = v!),
                                    ),
                                    for (final r in templates.where(
                                      (r) => r['semester'] == semester,
                                    ))
                                      ListTile(
                                        title: Text(
                                          '${r['code']} · ${r['name']}',
                                        ),
                                        subtitle: Text(
                                          '${r['credits']} credits · internal ${r['maximum_internal_marks']} / external ${r['maximum_external_marks']}',
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(c, false),
                                child: const Text('Cancel'),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(c, true),
                                child: const Text(
                                  'Add subjects without scores',
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                      if (accepted != true || !mounted) return;
                      if (semester < (degree['entry_semester'] ?? 1) ||
                          semester > (degree['semester_count'] ?? 8)) {
                        toast(
                          context,
                          'Semester is outside this degree enrollment.',
                        );
                        return;
                      }
                      updateEntry(() {
                        final sems = sections.putIfAbsent(
                          'semesters',
                          () => [],
                        );
                        final sem =
                            sems
                                .where(
                                  (r) =>
                                      r['number'] == semester &&
                                      r['degree_enrollment_id'] ==
                                          '@${degree['_key']}',
                                )
                                .firstOrNull ??
                            semesterPlaceholders.putIfAbsent(
                              '${degree['_key']}:$semester',
                              () => {
                                '_key': intakeUuid(),
                                'number': semester,
                                'degree_enrollment_id': '@${degree['_key']}',
                              },
                            );
                        final year =
                            int.parse('${degree['start_year']}') +
                            ((semester - 1) ~/ 2);
                        sem['academic_year'] =
                            '$year-${(year + 1).toString().substring(2)}';
                        sem['grading_scheme_id'] = degree['grading_scheme_id'];
                        final subjects = sections.putIfAbsent(
                          'subjects',
                          () => [],
                        );
                        for (final r in templates.where(
                          (r) => r['semester'] == semester,
                        )) {
                          if (subjects.any(
                            (s) =>
                                s['semester_id'] == '@${sem['_key']}' &&
                                '${s['subject_code']}'.toLowerCase() ==
                                    '${r['code']}'.toLowerCase(),
                          )) {
                            continue;
                          }
                          subjects.add({
                            '_key': intakeUuid(),
                            'semester_id': '@${sem['_key']}',
                            'subject_code': r['code'],
                            'subject_name': r['name'],
                            'credits': r['credits'],
                            'maximum_internal_marks':
                                r['maximum_internal_marks'],
                            'maximum_external_marks':
                                r['maximum_external_marks'],
                            'category': 'core',
                          });
                        }
                        sem['total_credits'] ??= subjects
                            .where((s) => s['semester_id'] == '@${sem['_key']}')
                            .fold<double>(
                              0,
                              (sum, s) =>
                                  sum +
                                  (double.tryParse('${s['credits']}') ?? 0),
                            );
                        if (!sems.contains(sem)) sems.add(sem);
                        dirty = true;
                      });
                    },
              icon: const Icon(Icons.playlist_add),
              label: const Text('Review & load subjects'),
            ),
        ],
      ),
    );
  }
}

class MasterHubSettings extends StatefulWidget {
  final dynamic catalog;
  final VoidCallback reload;
  const MasterHubSettings({
    super.key,
    required this.catalog,
    required this.reload,
  });
  @override
  State<MasterHubSettings> createState() => _MasterHubSettingsState();
}

class _MasterHubSettingsState extends State<MasterHubSettings> {
  String kind = 'skills', term = '';
  bool inactive = false, busy = false;
  int shown = 30;
  dynamic get hub => widget.catalog?['master_hub'];
  Future<bool> review(dynamic proposal) async {
    final accepted = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Review ${proposal['count']} catalog changes'),
        content: SizedBox(
          width: 650,
          height: 400,
          child: ListView(
            children: [
              if (proposal['merge'] != null)
                Text(
                  'Merge updates ${proposal['merge']['affected_students']} linked student skill records. The source becomes inactive; its name becomes an alias. Conflicting student skills must be resolved first.',
                ),
              for (final row in (proposal['changes'] as List).take(50))
                ListTile(
                  title: Text(
                    '${row['name']} ${row['active'] == false ? '· DISABLED' : ''}',
                  ),
                  subtitle: Text(
                    [
                      for (final e in (row as Map).entries)
                        if (!['id', 'name'].contains(e.key))
                          '${fieldLabel('${e.key}')}: ${e.value}',
                    ].join(' · '),
                  ),
                ),
              if ((proposal['changes'] as List).length > 50)
                const Text(
                  'First 50 shown; applying includes all entries in the displayed count.',
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Apply reviewed changes'),
          ),
        ],
      ),
    );
    if (accepted != true) return false;
    await api.request(
      '/v1/master-hub/confirm/${proposal['token']}',
      method: 'POST',
      data: {},
    );
    widget.reload();
    return true;
  }

  Future<void> run(Future<dynamic> Function() action) async {
    setState(() => busy = true);
    try {
      await review(await action());
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> edit([Map? initial]) async {
    final specs = hub['specs'][kind] as Map;
    final values = <String, dynamic>{
      ...initial ?? {},
      'active': '${initial?['active'] ?? true}',
    };
    for (final e in specs.entries) {
      if (e.value == 'list') {
        values[e.key] = (initial?[e.key] as List? ?? []).join('; ');
      }
    }
    final saved = await showEditor(
      context,
      initial == null
          ? 'Add ${hub['labels'][kind]}'
          : 'Edit ${initial['name']}',
      [
        for (final e in specs.entries)
          FieldSpec(
            '${e.key}',
            fieldLabel('${e.key}') +
                (e.value == 'list' ? ' · separated by semicolons' : ''),
            required: e.value != 'list',
            type: ['positive', 'number'].contains(e.value) ? 'number' : 'text',
            options: e.value == 'course'
                ? {
                    for (final row in widget.catalog['courses'])
                      '${row['id']}': '${row['name']}',
                  }
                : e.value == 'semester'
                ? {for (var n = 1; n <= 20; n++) '$n': semesterRoman(n)}
                : ['country', 'state', 'programme'].contains(e.key)
                ? studentMasterOptions(widget.catalog, '${e.key}', values)
                : null,
            dependsOn: e.key == 'state' ? 'country' : null,
            optionGroups: e.key == 'state'
                ? {
                    for (final entry
                        in (widget.catalog['entry_choices']['states_by_country']
                                as Map)
                            .entries)
                      '${entry.key}': {for (final v in entry.value) '$v': '$v'},
                  }
                : null,
          ),
        const FieldSpec(
          'active',
          'Available for new entries',
          required: true,
          options: {
            'true': 'Active',
            'false': 'Disabled — retain historical data',
          },
        ),
      ],
      values,
      (changed) async {
        final proposal = await api.request(
          '/v1/master-hub/$kind/preview',
          method: 'POST',
          data: {
            'expected_version': hub['record_version'],
            'records': [
              {if (initial != null) 'id': initial['id'], ...changed},
            ],
          },
        );
        if (!await review(proposal)) {
          throw Exception('Review cancelled. No changes saved.');
        }
        return {};
      },
    );
    if (saved && mounted) setState(() {});
  }

  Future<void> merge() async {
    final rows = masterRecords(widget.catalog, 'skills');
    await showEditor(
      context,
      'Merge duplicate skills',
      [
        FieldSpec(
          'source_id',
          'Duplicate skill to retire',
          required: true,
          options: {
            for (final r in rows) r['id']: '${r['name']} · ${r['category']}',
          },
        ),
        FieldSpec(
          'target_id',
          'Canonical skill to retain',
          required: true,
          options: {
            for (final r in rows) r['id']: '${r['name']} · ${r['category']}',
          },
        ),
      ],
      {},
      (values) async {
        await review(
          await api.request(
            '/v1/master-hub/skills/merge',
            method: 'POST',
            data: {...values, 'expected_version': hub['record_version']},
          ),
        );
        return {};
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (hub == null) return const SizedBox.shrink();
    final rows = masterRecords(
      widget.catalog,
      kind,
      active: !inactive,
    ).where((r) => '$r'.toLowerCase().contains(term.toLowerCase())).toList();
    return Panel(
      'Assisted entry catalogs',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Configure once, select repeatedly. Curriculum subjects use course + branch + regulation + semester. Disabled entries remain in historical records. Aliases and branch suggestions use semicolons.',
            style: TextStyle(color: muted),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: kind,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Catalog'),
            items: [
              for (final e in (hub['labels'] as Map).entries)
                DropdownMenuItem(value: '${e.key}', child: Text('${e.value}')),
            ],
            onChanged: busy
                ? null
                : (v) => setState(() {
                    kind = v!;
                    term = '';
                    shown = 30;
                  }),
          ),
          const SizedBox(height: 12),
          TextField(
            key: ValueKey(kind),
            decoration: const InputDecoration(
              labelText: 'Search names, aliases or categories',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => term = v),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Include disabled entries'),
            value: inactive,
            onChanged: (v) => setState(() => inactive = v!),
          ),
          if (api.can('admin.write'))
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: busy ? null : () => edit(),
                  icon: const Icon(Icons.add),
                  label: const Text('Add entry'),
                ),
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          try {
                            final r = await api.dio.get<List<int>>(
                              '/v1/master-hub/$kind/template',
                              options: Options(
                                responseType: ResponseType.bytes,
                              ),
                            );
                            await saveDownload(r.data!, '$kind-template.xlsx');
                          } catch (e) {
                            if (context.mounted) toast(context, errorText(e));
                          }
                        },
                  icon: const Icon(Icons.download),
                  label: const Text('Excel template'),
                ),
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          try {
                            final r = await api.dio.get<List<int>>(
                              '/v1/master-hub/$kind/export',
                              options: Options(
                                responseType: ResponseType.bytes,
                              ),
                            );
                            await saveDownload(r.data!, '$kind-catalog.xlsx');
                          } catch (e) {
                            if (context.mounted) toast(context, errorText(e));
                          }
                        },
                  icon: const Icon(Icons.file_download_outlined),
                  label: const Text('Export catalog'),
                ),
                OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () async {
                          final file = await FilePicker.pickFile(
                            type: FileType.custom,
                            allowedExtensions: ['xlsx', 'csv'],
                          );
                          if (file == null) return;
                          final bytes = await file.readAsBytes();
                          if (bytes.length > 2000000) {
                            if (context.mounted) {
                              toast(context, 'Choose a file up to 2 MB');
                            }
                            return;
                          }
                          await run(
                            () => api.request(
                              '/v1/master-hub/$kind/import',
                              method: 'POST',
                              data: FormData.fromMap({
                                'file': MultipartFile.fromBytes(
                                  bytes,
                                  filename: file.name,
                                ),
                              }),
                            ),
                          );
                        },
                  icon: const Icon(Icons.upload_file),
                  label: const Text('Import & review'),
                ),
                if (kind == 'skills') ...[
                  OutlinedButton(
                    onPressed: busy
                        ? null
                        : () => run(
                            () => api.request(
                              '/v1/master-hub/skills/starters',
                              method: 'POST',
                              data: {'expected_version': hub['record_version']},
                            ),
                          ),
                    child: const Text('Add starter skills'),
                  ),
                  OutlinedButton(
                    onPressed: busy ? null : merge,
                    child: const Text('Merge duplicate skills'),
                  ),
                ],
              ],
            ),
          if (busy) const LinearProgressIndicator(),
          const SizedBox(height: 12),
          Text('${rows.length} matching entries'),
          for (final row in rows.take(shown))
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                '${row['name']} ${row['active'] == false ? '(disabled)' : ''}',
              ),
              subtitle: Text(
                [
                  for (final e in row.entries)
                    if (!['id', 'name', 'active'].contains(e.key))
                      '${fieldLabel(e.key)}: ${e.value}',
                ].join(' · '),
              ),
              trailing: api.can('admin.write')
                  ? IconButton(
                      tooltip: 'Edit or disable',
                      onPressed: busy ? null : () => edit(row),
                      icon: const Icon(Icons.edit_outlined),
                    )
                  : null,
            ),
          if (rows.length > shown)
            TextButton(
              onPressed: () => setState(() => shown += 30),
              child: const Text('Show more'),
            ),
        ],
      ),
    );
  }
}
