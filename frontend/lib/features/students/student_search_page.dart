part of '../../main.dart';

class StudentSearchPage extends StatefulWidget {
  const StudentSearchPage({super.key});
  @override
  State<StudentSearchPage> createState() => _StudentSearchPageState();
}

class _StudentSearchPageState extends State<StudentSearchPage> {
  dynamic catalog, refs, result;
  List<dynamic> drafts = [];
  final filters = <String, String>{};
  final query = TextEditingController();
  bool busy = true, expanded = true;
  int page = 1, generation = 0;
  String sort = 'full_name';
  String? error;
  static const keys = [
    'department_id',
    'course_id',
    'batch_id',
    'campus_id',
    'specialization_id',
    'gender',
    'nationality',
    'admission_year',
    'expected_graduation_year',
    'current_year',
    'current_semester',
    'accommodation_type',
    'admission_mode',
    'enrollment_status',
    'status',
    'verification',
    'branch',
    'city',
    'district',
    'country',
    'state',
    'skill',
    'proficiency',
    'language',
    'certification',
    'issuer',
    'project_technology',
    'internship_employer',
    'preferred_role',
    'preferred_location',
    'placement_opt_in',
    'relocation_willing',
    'work_arrangement',
  ];
  static const academicKeys = [
    'min_class10_percentage',
    'max_class10_percentage',
    'min_class12_percentage',
    'max_class12_percentage',
    'min_diploma_percentage',
    'max_diploma_percentage',
    'min_current_cgpa',
    'max_current_cgpa',
    'min_current_percentage',
    'max_current_percentage',
    'max_backlogs',
  ];
  String filterLabel(String key) =>
      {
        'department_id': 'Department',
        'course_id': 'Programme / course',
        'batch_id': 'Academic batch',
        'campus_id': 'Campus',
        'specialization_id': 'Specialization',
        'placement_opt_in': 'Interested in placements',
        'relocation_willing': 'Willing to relocate',
        'verification': 'Profile verification',
        'min_class10_percentage': '10th minimum %',
        'max_class10_percentage': '10th maximum %',
        'min_class12_percentage': '12th / Intermediate minimum %',
        'max_class12_percentage': '12th / Intermediate maximum %',
        'min_diploma_percentage': 'Diploma minimum %',
        'max_diploma_percentage': 'Diploma maximum %',
        'min_current_cgpa': 'Current degree minimum CGPA',
        'max_current_cgpa': 'Current degree maximum CGPA',
        'min_current_percentage': 'Current degree minimum %',
        'max_current_percentage': 'Current degree maximum %',
        'max_backlogs': 'Maximum active backlogs',
      }[key] ??
      fieldLabel(key);
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    query.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final data = await Future.wait([
        api.request('/catalog'),
        api.request('/v1/student-schema'),
        if (api.can('admin.write')) api.request('/v1/student-intake/drafts'),
      ]);
      if (!mounted) return;
      setState(() {
        catalog = data[0];
        refs = data[1]['references'];
        if (data.length > 2) drafts = data[2]['items'];
      });
      await search();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = errorText(e);
          busy = false;
        });
      }
    }
  }

  Future<void> academicRules() async {
    final result = await showAcademicFilters(
      context,
      filters['academic_filters'],
      count: (expression, token) async {
        final response = await api.request(
          '/v1/student-intake/search',
          query: {
            ...filters,
            'q': query.text,
            'size': 1,
            'academic_filters': jsonEncode(expression),
          },
          cancelToken: token,
        );
        return response['total'];
      },
    );
    if (result != null) {
      setState(() => filters['academic_filters'] = jsonEncode(result));
      await search();
    }
  }

  Future<void> search() async {
    final current = ++generation;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final data = await api.request(
        '/v1/student-intake/search',
        query: {
          'q': query.text,
          'page': page,
          'size': 20,
          'sort': sort,
          ...filters,
        },
      );
      if (mounted && current == generation) setState(() => result = data);
    } catch (e) {
      if (mounted && current == generation) {
        setState(() => error = errorText(e));
      }
    } finally {
      if (mounted && current == generation) setState(() => busy = false);
    }
  }

  Map<String, String>? choices(String key) {
    if (key == 'current_semester') {
      return {
        for (var n = 1; n <= 20; n++) '$n': 'Semester ${semesterRoman(n)}',
      };
    }
    if (key == 'current_year') {
      return {for (var n = 1; n <= 10; n++) '$n': 'Year ${semesterRoman(n)}'};
    }
    if (['admission_year', 'expected_graduation_year'].contains(key)) {
      return {
        for (var n = DateTime.now().year + 10; n >= 1950; n--) '$n': '$n',
      };
    }
    final sources = {
      'department_id': catalog?['departments'],
      'course_id': catalog?['courses'],
      'batch_id': catalog?['batches'],
      'campus_id': refs?['campuses'],
      'specialization_id': refs?['specializations'],
    };
    if (sources[key] != null) {
      return {for (final r in sources[key]) r['id']: r['name']};
    }
    if (key == 'state' &&
        !filters.containsKey('country') &&
        catalog?['entry_choices'] != null) {
      return {
        for (final list
            in (catalog['entry_choices']['states_by_country'] as Map).values)
          for (final v in list) '$v': '$v',
      };
    }
    final managed = studentMasterOptions(catalog, key, filters);
    if (managed != null) return managed;
    final enums = <String, List<String>>{
      'gender': ['female', 'male', 'other', 'prefer_not_to_say'],
      'accommodation_type': ['hosteller', 'day_scholar'],
      'admission_mode': [
        'regular',
        'lateral',
        'transfer',
        'management',
        'other',
      ],
      'enrollment_status': [
        'enrolled',
        'completed',
        'discontinued',
        'suspended',
      ],
      'status': ['active', 'passed', 'discontinued', 'archived'],
      'verification': ['pending', 'verified', 'rejected'],
      'proficiency': ['beginner', 'intermediate', 'advanced', 'expert'],
      'work_arrangement': ['onsite', 'remote', 'hybrid'],
      'qualification_type': [
        'class10',
        'class12',
        'intermediate',
        'iti',
        'diploma',
        'undergraduate',
        'postgraduate',
        'other',
      ],
      'placement_opt_in': ['true', 'false'],
      'relocation_willing': ['true', 'false'],
    };
    return enums[key] == null
        ? null
        : {
            for (final v in enums[key]!)
              v: v == 'true'
                  ? 'Yes'
                  : v == 'false'
                  ? 'No'
                  : fieldLabel(v),
          };
  }

  Widget filter(String key) {
    final options = choices(key);
    if (options != null) {
      return DropdownButtonFormField<String>(
        key: ValueKey(
          '$key:${filters[key]}:${key == 'state' ? filters['country'] : ''}',
        ),
        initialValue: filters[key],
        isExpanded: true,
        decoration: InputDecoration(labelText: filterLabel(key)),
        items: [
          const DropdownMenuItem(value: '', child: Text('Any')),
          for (final e in options.entries)
            DropdownMenuItem(
              value: e.key,
              child: Text(e.value, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => setState(() {
          if (key == 'country') filters.remove('state');
          if (v == null || v.isEmpty) {
            filters.remove(key);
          } else {
            filters[key] = v;
          }
        }),
      );
    }
    return TextFormField(
      key: ValueKey('$key:${filters.containsKey(key)}'),
      initialValue: filters[key],
      decoration: InputDecoration(labelText: filterLabel(key)),
      onChanged: (v) {
        if (v.isEmpty) {
          filters.remove(key);
        } else {
          filters[key] = v;
        }
      },
      onFieldSubmitted: (_) {
        page = 1;
        search();
      },
    );
  }

  Widget filterGrid(List<String> fields) => LayoutBuilder(
    builder: (_, c) {
      final columns = c.maxWidth > 1000
          ? 4
          : c.maxWidth > 650
          ? 3
          : c.maxWidth > 420
          ? 2
          : 1;
      return Wrap(
        spacing: 16,
        runSpacing: 20,
        children: [
          for (final key in fields)
            SizedBox(
              width: (c.maxWidth - (columns - 1) * 16) / columns,
              child: filter(key),
            ),
        ],
      );
    },
  );
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(28),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Heading(
          'Search Students',
          'Search students with separate 10th, 12th, diploma and current degree criteria.',
          action: api.can('admin.write')
              ? FilledButton.icon(
                  onPressed: () => context.go('/students/add'),
                  icon: const Icon(Icons.person_add_alt),
                  label: const Text('Add Student'),
                )
              : null,
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: query,
                decoration: const InputDecoration(
                  labelText: 'Search students',
                  prefixIcon: Icon(Icons.search),
                  hintText:
                      'Search name, student ID, roll or registration number',
                ),
                onSubmitted: (_) {
                  page = 1;
                  search();
                },
              ),
            ),
            const SizedBox(width: 12),
            FilledButton(
              onPressed: busy
                  ? null
                  : () {
                      page = 1;
                      search();
                    },
              child: const Text('Search'),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.tune, color: blue),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Advanced filters',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => expanded = !expanded),
                    child: Text(expanded ? 'Collapse' : 'Expand'),
                  ),
                ],
              ),
              if (expanded && catalog != null) ...[
                const SizedBox(height: 18),
                const Text(
                  'Company academic criteria',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: navy,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  '10th, 12th / Intermediate, Diploma and current degree are checked separately. Company eligibility uses verified academic records.',
                  style: TextStyle(color: muted, height: 1.5),
                ),
                const SizedBox(height: 20),
                filterGrid(academicKeys),
                const Divider(height: 36),
                const Text(
                  'Student, location & career filters',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: navy,
                  ),
                ),
                const SizedBox(height: 20),
                filterGrid(keys),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 12,
                  children: [
                    FilledButton.icon(
                      onPressed: busy
                          ? null
                          : () {
                              page = 1;
                              search();
                            },
                      icon: const Icon(Icons.filter_alt_outlined),
                      label: const Text('Apply Filters'),
                    ),
                    OutlinedButton.icon(
                      onPressed: academicRules,
                      icon: const Icon(Icons.school_outlined),
                      label: const Text('Academic rules · AND / OR'),
                    ),
                    OutlinedButton(
                      onPressed: () {
                        setState(() {
                          filters.clear();
                          query.clear();
                          page = 1;
                        });
                        search();
                      },
                      child: const Text('Reset All'),
                    ),
                    OutlinedButton(
                      onPressed: () => context.go('/grids/students'),
                      child: const Text('Open enterprise grid'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (drafts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                const Text('Resume draft: '),
                for (final draft in drafts)
                  ActionChip(
                    label: Text(draft['name']),
                    avatar: const Icon(Icons.edit_note, size: 18),
                    onPressed: () =>
                        context.go('/students/add?draft=${draft['id']}'),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 18),
        if (busy) const LinearProgressIndicator(),
        if (error != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: SelectableText(
              error!,
              style: const TextStyle(color: Colors.red),
            ),
          ),
        if (result != null) ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  '${result['total']} students · Page $page',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              DropdownButton<String>(
                value: sort,
                items: const [
                  DropdownMenuItem(value: 'full_name', child: Text('Name A–Z')),
                  DropdownMenuItem(
                    value: '-full_name',
                    child: Text('Name Z–A'),
                  ),
                  DropdownMenuItem(
                    value: '-created_at',
                    child: Text('Newest first'),
                  ),
                ],
                onChanged: (v) {
                  sort = v!;
                  page = 1;
                  search();
                },
              ),
            ],
          ),
          if ((result['items'] as List).isEmpty)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Text('No students match these filters.'),
            ),
          for (final row in result['items'])
            Card(
              elevation: 0,
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                leading: CircleAvatar(
                  backgroundColor: const Color(0xFFEDF1FF),
                  child: Text(
                    '${row['full_name']}'.substring(0, 1),
                    style: const TextStyle(color: blue),
                  ),
                ),
                title: Text(
                  row['full_name'],
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${row['student_code'] ?? row['roll_number']} · Roll ${row['roll_number']} · ${row['expected_graduation_year'] ?? 'Graduation not set'}',
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 12,
                      runSpacing: 5,
                      children: [
                        Text(
                          '10th: ${row['academics']?['class10_percentage'] ?? '—'}${row['academics']?['class10_percentage'] != null ? '%' : ''}',
                        ),
                        Text(
                          '12th: ${row['academics']?['class12_percentage'] ?? '—'}${row['academics']?['class12_percentage'] != null ? '%' : ''}',
                        ),
                        Text(
                          'Diploma: ${row['academics']?['diploma_percentage'] ?? '—'}${row['academics']?['diploma_percentage'] != null ? '%' : ''}',
                        ),
                        Text(
                          'Current CGPA: ${row['academics']?['current_cgpa'] ?? '—'}',
                        ),
                      ],
                    ),
                  ],
                ),
                trailing: const Icon(Icons.arrow_forward, size: 20),
                onTap: () => context.go('/students/${row['id']}'),
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: busy || page == 1
                    ? null
                    : () {
                        page--;
                        search();
                      },
                child: const Text('Previous'),
              ),
              const SizedBox(width: 12),
              TextButton(
                onPressed: busy || page * 20 >= result['total']
                    ? null
                    : () {
                        page++;
                        search();
                      },
                child: const Text('Next'),
              ),
            ],
          ),
        ],
      ],
    ),
  );
}
