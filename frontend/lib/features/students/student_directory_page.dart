part of '../../main.dart';

const directoryInk = Color(0xFF102448),
    directoryAccent = Color(0xFF0860FF),
    directoryLine = Color(0xFFE2EAF5);
const directoryApi = '/v1/student-directory';
final directoryScrollPositions = <String, double>{};
final directoryReturnStates = <String, Map<String, dynamic>>{};

class StudentDirectoryPage extends StatefulWidget {
  final String? urlState;
  final String initialView;
  final String routePath;
  const StudentDirectoryPage({
    super.key,
    this.urlState,
    this.initialView = 'grid',
    this.routePath = '/students',
  });
  @override
  State<StudentDirectoryPage> createState() => _StudentDirectoryPageState();
}

class _StudentDirectoryPageState extends State<StudentDirectoryPage> {
  Map<String, dynamic> state = {
    'page': 1,
    'size': 25,
    'sort': 'name',
    'view': 'list',
    'columns': [
      'student',
      'academics',
      'skills',
      'placement',
      'linkedin',
      'projects',
    ],
  };
  final search = TextEditingController();
  final directorySearchFocus = FocusNode();
  late final ScrollController resultsScroll;
  String get scrollKey => '${api.user?['id']}:${jsonEncode(state)}';
  final scaffold = GlobalKey<ScaffoldState>();
  final directoryGridKey =
      GlobalKey<_PlacementDataGridState<Map<String, dynamic>>>();
  dynamic data, catalog, refs, options;
  String? focusedStudent;
  String? error, snapshotId, lastUrl;
  int generation = 0, snapshotCount = 0;
  int controlRevision = 0;
  bool loading = true, actionBusy = false, filtersVisible = false;
  bool editingFilters = false;
  StateSetter? refreshFilterPanel;
  String category = 'All';
  bool showInsights = false;
  Map<String, dynamic> queueCounts = {};
  int filterPreviewGeneration = 0;
  int? filterPreviewCount;
  final filterCountSignal = ValueNotifier<int?>(null);
  String? filterPreviewError;
  final workspaceSelection = GridSelectionController();
  Set<String> get selected => workspaceSelection.ids;
  Set<String> get excluded => workspaceSelection.excluded;
  Timer? debounce;
  CancelToken? requestToken;
  static const labels = {
    'needs_verification': 'Pending verification',
    'academic_filters': 'Academic rules · AND / OR',
    'missing_fields': 'Missing information',
    'department_ids': 'Department',
    'course_ids': 'Degree / programme',
    'branches': 'Branch',
    'batch_ids': 'Batch',
    'graduation_years': 'Graduation year',
    'study_years': 'Study year',
    'semesters': 'Semester',
    'min_cgpa': 'CGPA min',
    'max_cgpa': 'CGPA max',
    'min_class10': '10th % min',
    'min_class12': '12th % min',
    'min_diploma': 'Diploma % min',
    'backlogs_min': 'Backlogs min',
    'backlogs_max': 'Backlogs max',
    'backlog_state': 'Active backlogs',
    'backlog_history': 'Backlog history',
    'education_gap': 'Education gap',
    'skills': 'Skills',
    'certifications': 'Certifications',
    'student_status': 'Student status',
    'placement_status': 'Placement status',
    'preferred_roles': 'Preferred role',
    'preferred_locations': 'Preferred location',
    'cities': 'Current city',
    'relocation': 'Relocation',
    'internship': 'Internship',
    'min_completion': 'Completion min %',
    'max_completion': 'Completion max %',
    'residence': 'Residence type',
    'documents': 'Documents verified',
    'readiness': 'Readiness',
    'cgpa_band': 'CGPA distribution',
    'filters': 'Custom criteria',
    'rule_version_id': 'Company eligibility rule',
  };
  static const choices = {
    'backlog_state': {
      'any': 'Any',
      'none': 'No active backlogs',
      'active': 'Has active backlogs',
      'unknown': 'Not available',
    },
    'backlog_history': {
      'any': 'Any',
      'none': 'No backlog history',
      'has': 'Has backlog history',
      'unknown': 'Not available',
    },
    'education_gap': {
      'any': 'Any',
      'none': 'No recorded gap',
      'has': 'Has an education gap',
      'unknown': 'Not available',
    },
    'relocation': {
      'any': 'Any',
      'yes': 'Willing to relocate',
      'no': 'Not willing',
      'unknown': 'Not entered',
    },
    'internship': {
      'any': 'Any',
      'yes': 'Internship recorded',
      'none': 'No internship recorded',
    },
    'documents': {
      'any': 'Any',
      'verified': 'All documents verified',
      'pending': 'Verification pending',
      'rejected': 'Has rejected document',
      'missing': 'No documents',
    },
    'readiness': {
      'any': 'Any',
      'ready': 'Placement ready',
      'not_ready': 'Not ready',
      'unknown': 'Not assessed',
    },
  };
  static const statusOptions = {
    'eligible': 'Eligible',
    'not_assessed': 'Not assessed',
    'not_ready': 'Not ready',
    'shortlisted': 'Shortlisted',
    'interview': 'Interview',
    'offered': 'Offered',
    'placed': 'Placed',
  };
  int get page => (state['page'] as num?)?.toInt() ?? 1;
  int get pageSize => (state['size'] as num?)?.toInt() ?? 25;
  int get selectionCount =>
      snapshotId == null ? selected.length : snapshotCount - excluded.length;
  List<dynamic> get rows => data?['items'] ?? [];
  List<String> get columns => List<String>.from(
    state['columns'] ??
        ['student', 'academics', 'skills', 'placement', 'linkedin', 'projects'],
  );
  Map<String, dynamic> get selection => snapshotId == null
      ? {'student_ids': selected.toList()}
      : {'snapshot_id': snapshotId, 'excluded_ids': excluded.toList()};
  bool active(dynamic value) =>
      value != null &&
      value != '' &&
      value != 'any' &&
      !(value is List && value.isEmpty);
  List<String> get activeKeys =>
      labels.keys.where((key) => active(state[key])).toList();
  void refreshDirectory(VoidCallback action) => setState(action);

  @override
  void initState() {
    super.initState();
    workspaceSelection.addListener(selectionUpdated);
    restore(widget.urlState);
    if (widget.urlState == null && !state.containsKey('restored_view')) {
      state['view'] = widget.initialView;
    }
    state.remove('restored_view');
    resultsScroll = ScrollController(
      initialScrollOffset: directoryScrollPositions[scrollKey] ?? 0,
    );
    load();
    loadWorkQueues();
    WidgetsBinding.instance.addPostFrameCallback((_) => writeUrl());
  }

  @override
  void dispose() {
    if (resultsScroll.hasClients) {
      if (directoryScrollPositions.length > 100) {
        directoryScrollPositions.clear();
      }
      directoryScrollPositions[scrollKey] = resultsScroll.offset;
    }
    filterCountSignal.dispose();
    resultsScroll.dispose();
    workspaceSelection.removeListener(selectionUpdated);
    workspaceSelection.dispose();
    debounce?.cancel();
    requestToken?.cancel();
    directorySearchFocus.dispose();
    search.dispose();
    super.dispose();
  }

  void selectionUpdated() {
    snapshotId = workspaceSelection.token;
    snapshotCount = workspaceSelection.matchingCount;
    if (mounted) setState(() {});
  }

  Future<void> switchDirectoryView(String value) async {
    if (directoryGridKey.currentState != null &&
        !await directoryGridKey.currentState!.guard()) {
      return;
    }
    if (!mounted) return;
    captureDirectoryGrid();
    setState(() => state['view'] = value);
    writeUrl();
    fetch();
  }

  void updateGridLayout(Map<String, dynamic> layout) {
    setState(() => state['grid_layout'] = layout);
  }

  void updateBoardScope(String? drive, String? role) {
    setState(() {
      drive == null
          ? state.remove('board_drive_id')
          : state['board_drive_id'] = drive;
      role == null
          ? state.remove('board_role_id')
          : state['board_role_id'] = role;
    });
    writeUrl();
  }

  void captureDirectoryGrid() {
    final grid = directoryGridKey.currentState;
    if (grid != null) {
      grid.captureLayout();
      state['grid_layout'] = grid.layout();
    }
  }

  void directorySort(String field, String direction) {
    final keep =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isShiftPressed;
    final sorts = keep
        ? List<Map<String, dynamic>>.from(state['sorts'] ?? [])
        : <Map<String, dynamic>>[];
    sorts.removeWhere((sort) => sort['field'] == field);
    if (direction != 'none') {
      sorts.add({'field': field, 'direction': direction});
    }
    setState(() {
      state['sorts'] = sorts.take(5).toList();
      state['page'] = 1;
    });
    writeUrl();
    fetch();
  }

  void previewStudent(String id) {
    if (state['view'] == '360' && MediaQuery.sizeOf(context).width >= 1000) {
      setState(() => focusedStudent = id);
    } else {
      showResponsivePanel<void>(
        context: context,
        title: 'Student quick preview',
        body: (panel) => StudentWorkspacePreview(
          studentId: id,
          onOpenFull: () {
            Navigator.pop(panel);
            profile(id, 'overview');
          },
          onOpenSection: (section) {
            Navigator.pop(panel);
            profile(id, section);
          },
        ),
        actions: (panel) => [
          TextButton(
            onPressed: () => Navigator.pop(panel),
            child: const Text('Back to students'),
          ),
        ],
      );
    }
  }

  void restore(String? value) {
    controlRevision++;
    state = {'page': 1, 'size': 25, 'sort': 'name', 'view': 'list'};
    try {
      if (value == null &&
          directoryReturnStates.containsKey('${api.user?['id']}')) {
        state = directoryReturnStates.remove('${api.user?['id']}')!;
        state['restored_view'] = true;
      }
      if (value != null) {
        final parsed = jsonDecode(value);
        if (parsed is Map) {
          state = Map<String, dynamic>.from(parsed);
        }
      }
      search.text = state['q'] ?? '';
    } catch (_) {
      state = {'page': 1, 'size': 25, 'sort': 'name', 'view': 'list'};
      error = 'This directory link is invalid. Reset the filters to continue.';
    }
  }

  void writeUrl() {
    if (!mounted) return;
    final router = GoRouter.maybeOf(context);
    if (router != null && router.routeInformationProvider.value.uri.hasQuery) {
      router.replace(widget.routePath);
    }
  }

  void clearSelection() {
    workspaceSelection.anchor = null;
    workspaceSelection.token = null;
    workspaceSelection.matchingCount = 0;
    selected.clear();
    excluded.clear();
    snapshotId = null;
    snapshotCount = 0;
  }

  Future<void> load() async {
    if (!api.can('students.read')) {
      setState(() => loading = false);
      return;
    }
    try {
      final results = await Future.wait([
        api.request('/catalog'),
        api.request('/v1/student-schema'),
        api.request('$directoryApi/options'),
      ]);
      if (!mounted) return;
      setState(() {
        catalog = results[0];
        refs = results[1]['references'];
        options = results[2];
      });
      await fetch();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = errorText(e);
          loading = false;
        });
      }
    }
  }

  Future<void> fetch() async {
    final current = ++generation;
    requestToken?.cancel();
    requestToken = CancelToken();
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final response = await api.request(
        '$directoryApi/query',
        method: 'POST',
        data: state,
        cancelToken: requestToken,
      );
      if (!mounted || current != generation) return;
      setState(() => data = response);
      final maxPage = math.max(
        1,
        ((response['total'] as num) / pageSize).ceil(),
      );
      if (page > maxPage) {
        state['page'] = maxPage;
        writeUrl();
        await fetch();
      }
    } catch (e) {
      if (mounted &&
          current == generation &&
          !(e is DioException && CancelToken.isCancel(e))) {
        setState(() => error = errorText(e));
      }
    } finally {
      if (mounted && current == generation) setState(() => loading = false);
    }
  }

  void change(String key, dynamic value, {bool immediate = false}) {
    if (editingFilters) {
      setState(() {
        if (!active(value)) {
          state.remove(key);
        } else {
          state[key] = value;
        }
        if (value == null) controlRevision++;
      });
      previewFilterCount();
      refreshFilterPanel?.call(() {});
      return;
    }
    debounce?.cancel();
    generation++;
    requestToken?.cancel();
    setState(() {
      if (value == null) controlRevision++;
      if (!active(value)) {
        state.remove(key);
      } else {
        state[key] = value;
      }
      if (key == 'sort') state.remove('sorts');
      state['page'] = 1;
      if (!['sort', 'size'].contains(key)) clearSelection();
      loading = true;
    });
    writeUrl();
    if (immediate) {
      fetch();
    } else {
      debounce = Timer(const Duration(milliseconds: 350), fetch);
    }
  }

  void reset() {
    if (editingFilters) {
      setState(
        () => state = {
          'page': 1,
          'size': pageSize,
          'sort': state['sort'] ?? 'name',
          'view': state['view'] ?? 'list',
          'columns': columns,
          if (search.text.isNotEmpty) 'q': search.text,
        },
      );
      previewFilterCount();
      controlRevision++;
      refreshFilterPanel?.call(() {});
      return;
    }
    debounce?.cancel();
    setState(() {
      controlRevision++;
      state = {
        'page': 1,
        'size': pageSize,
        'sort': 'name',
        'view': state['view'] ?? 'list',
        'columns': columns,
      };
      search.clear();
      clearSelection();
    });
    writeUrl();
    fetch();
  }

  void turnPage(int value) {
    setState(() => state['page'] = value);
    writeUrl();
    fetch();
  }

  Future<void> openMobileFilters() async {
    final original = Map<String, dynamic>.from(jsonDecode(jsonEncode(state)));
    debounce?.cancel();
    editingFilters = true;
    filterPreviewCount = data?['total'];
    filterCountSignal.value = filterPreviewCount;
    final applied = await showResponsivePanel<bool>(
      context: context,
      title: 'Student filters',
      body: (panel) => StatefulBuilder(
        builder: (panel, refresh) {
          refreshFilterPanel = refresh;
          return filters();
        },
      ),
      actions: (panel) => [
        TextButton(onPressed: reset, child: const Text('Clear')),
        ValueListenableBuilder<int?>(
          valueListenable: filterCountSignal,
          builder: (_, count, child) => FilledButton(
            onPressed: count == null ? null : () => Navigator.pop(panel, true),
            child: Text(
              count == null
                  ? (filterPreviewError == null
                        ? 'Counting students…'
                        : 'Correct filter values')
                  : 'Show $count students',
            ),
          ),
        ),
      ],
    );
    editingFilters = false;
    refreshFilterPanel = null;
    if (!mounted) return;
    if (applied == true) {
      clearSelection();
      state['page'] = 1;
      writeUrl();
      await fetch();
    } else {
      setState(() {
        state = original;
        controlRevision++;
      });
    }
  }

  String text(dynamic value, {String missing = 'Not available'}) =>
      value == null || '$value'.isEmpty ? missing : '$value';
  String score(dynamic value) => value == null
      ? 'Not available'
      : (num.tryParse('$value')?.toStringAsFixed(2) ?? '$value');
  bool rowSelected(String id) =>
      snapshotId != null ? !excluded.contains(id) : selected.contains(id);
  void selectRow(String id, bool yes) {
    setState(() {
      if (snapshotId != null) {
        yes ? excluded.remove(id) : excluded.add(id);
      } else {
        yes ? selected.add(id) : selected.remove(id);
      }
    });
  }

  Future<void> selectMatching() async {
    setState(() => actionBusy = true);
    try {
      final result = await api.request(
        '$directoryApi/snapshots',
        method: 'POST',
        data: state,
      );
      if (mounted) {
        setState(() {
          snapshotId = result['id'];
          snapshotCount = result['count'];
          selected.clear();
          excluded.clear();
        });
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => actionBusy = false);
    }
  }

  Future<void> export({bool all = false}) async {
    final exportScope = await chooseExportScope();
    if (exportScope == null || !mounted) return;
    final configuration = await directoryExportOptions(
      exportScope != 'selected',
    );
    if (configuration == null || !mounted) return;
    setState(() => state['export_layout'] = configuration);
    setState(() => actionBusy = true);
    try {
      dynamic scope = selection;
      if (exportScope != 'selected') {
        final snapshot = await api.request(
          '$directoryApi/snapshots',
          method: 'POST',
          data: exportScope == 'institution' ? <String, dynamic>{} : state,
        );
        scope = {'snapshot_id': snapshot['id']};
      }
      await api.request(
        '$directoryApi/export-jobs',
        method: 'POST',
        data: {...Map<String, dynamic>.from(scope), ...configuration},
      );
      if (mounted) {
        toast(
          context,
          'Export queued. Continue working; open Export history to download when ready.',
        );
        showDialog<void>(
          context: context,
          builder: (_) => const DirectoryExportHistory(),
        );
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => actionBusy = false);
    }
  }

  Future<void> compare() async {
    setState(() => actionBusy = true);
    try {
      final result = await api.request(
        '$directoryApi/compare',
        method: 'POST',
        data: selection,
      );
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (_) => DirectoryComparison(
            items: List<Map<String, dynamic>>.from(
              (result['items'] as List).map(
                (r) => Map<String, dynamic>.from(r),
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => actionBusy = false);
    }
  }

  Future<void> shortlist([String? studentId]) async {
    setState(() => actionBusy = true);
    try {
      final available = await api.request('/v1/operations/shortlists?size=100');
      if (!mounted) return;
      final lists = (available['items'] as List)
          .where((r) => r['finalized'] != true)
          .toList();
      String? chosen;
      String reason = '';
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => StatefulBuilder(
          builder: (c, update) => AlertDialog(
            title: const Text('Add to shortlist'),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (lists.isEmpty)
                    const Text(
                      'No draft shortlist is available. Create one linked to a job role in Shortlists first.',
                    ),
                  if (lists.isNotEmpty)
                    DropdownButtonFormField<String>(
                      decoration: const InputDecoration(
                        labelText: 'Draft shortlist',
                      ),
                      items: [
                        for (final r in lists)
                          DropdownMenuItem(
                            value: r['id'],
                            child: Text(r['name']),
                          ),
                      ],
                      onChanged: (v) => update(() => chosen = v),
                    ),
                  const SizedBox(height: 16),
                  const Text(
                    'Eligibility is rechecked. Assistants can include eligible students; officer overrides require a recorded reason.',
                    style: TextStyle(color: muted, fontSize: 12, height: 1.5),
                  ),
                  if (api.can('admin.write'))
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: TextField(
                        decoration: const InputDecoration(
                          labelText: 'Override reason (only if necessary)',
                        ),
                        onChanged: (v) => reason = v,
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog, false),
                child: const Text('Cancel'),
              ),
              if (lists.isEmpty)
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialog, false);
                    context.go('/workflows/shortlists');
                  },
                  child: const Text('Open Shortlists'),
                ),
              FilledButton(
                onPressed: chosen == null
                    ? null
                    : () => Navigator.pop(dialog, true),
                child: const Text('Add students'),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true || chosen == null) return;
      final row = lists.firstWhere((r) => r['id'] == chosen);
      final result = await api.request(
        '$directoryApi/shortlist',
        method: 'POST',
        data: {
          'selection': studentId == null
              ? selection
              : {
                  'student_ids': [studentId],
                },
          'shortlist_id': chosen,
          'expected_version': row['record_version'] ?? 1,
          'override_reason': reason,
        },
      );
      if (mounted) {
        toast(context, '${result['added']} students added to the shortlist.');
        await fetch();
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => actionBusy = false);
    }
  }

  Future<void> saveSearch() async {
    captureDirectoryGrid();
    final name = await gridViewName(context);
    if (name == null) return;
    try {
      await api.request(
        '$directoryApi/saved-searches',
        method: 'POST',
        data: {'name': name.$1, 'shared': name.$2, 'state': state},
      );
      if (mounted) toast(context, 'Workspace view saved.');
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> savedSearches() async {
    try {
      final response = await api.request('$directoryApi/saved-searches');
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => StatefulBuilder(
          builder: (c, update) => AlertDialog(
            title: const Text('Saved Views'),
            content: SizedBox(
              width: 520,
              child: (response['items'] as List).isEmpty
                  ? const Text(
                      'No saved views yet. Save filters, sorting and columns together.',
                    )
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final item in response['items'])
                          ListTile(
                            title: Text(
                              '${item['name']}${item['shared'] == true ? ' (shared)' : ''}',
                            ),
                            onTap: () {
                              Navigator.pop(c);
                              setState(() {
                                state = Map<String, dynamic>.from(
                                  item['state'],
                                );
                                search.text = state['q'] ?? '';
                                clearSelection();
                              });
                              writeUrl();
                              fetch();
                            },
                            trailing: item['owned'] == false
                                ? null
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Rename view',
                                        icon: const Icon(
                                          Icons.edit_outlined,
                                          size: 18,
                                        ),
                                        onPressed: () async {
                                          final ok = await showEditor(
                                            context,
                                            'Rename view',
                                            const [
                                              FieldSpec(
                                                'name',
                                                'Name',
                                                required: true,
                                              ),
                                            ],
                                            {'name': item['name']},
                                            (values) async {
                                              await api.request(
                                                '$directoryApi/saved-searches/${item['id']}',
                                                method: 'PATCH',
                                                data: values,
                                              );
                                              item['name'] = values['name'];
                                            },
                                          );
                                          if (ok && c.mounted) update(() {});
                                        },
                                      ),
                                      IconButton(
                                        tooltip: 'Delete saved view',
                                        icon: const Icon(
                                          Icons.delete_outline,
                                          size: 18,
                                        ),
                                        onPressed: () async {
                                          try {
                                            await api.request(
                                              '$directoryApi/saved-searches/${item['id']}',
                                              method: 'DELETE',
                                            );
                                            if (c.mounted) {
                                              update(
                                                () =>
                                                    (response['items'] as List)
                                                        .remove(item),
                                              );
                                            }
                                          } catch (e) {
                                            if (c.mounted) {
                                              toast(c, errorText(e));
                                            }
                                          }
                                        },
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
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      );
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Map<String, String> optionsFor(String key) {
    if (key == 'student_status') {
      return const {
        'active': 'Active',
        'passed': 'Passed',
        'discontinued': 'Discontinued',
      };
    }
    if (key == 'rule_version_id') {
      return {
        for (final rule in options?['eligibility_rules'] ?? [])
          rule['id']: rule['label'],
      };
    }
    final sources = {
      'department_ids': catalog?['departments'],
      'course_ids': catalog?['courses'],
      'batch_ids': catalog?['batches'],
    };
    if (sources[key] != null) {
      return {
        for (final r in sources[key]) '${r['id']}': '${r['code'] ?? r['name']}',
        '__missing__': 'Not available',
      };
    }
    if (key == 'missing_fields') {
      return const {
        'branch': 'Branch',
        'department_id': 'Department',
        'course_id': 'Course',
        'batch_id': 'Batch',
        'graduation_year': 'Graduation year',
        'study_year': 'Study year',
        'semester': 'Current semester',
        'class10_percentage': '10th percentage',
        'class12_percentage': '12th percentage',
        'diploma_percentage': 'Diploma percentage',
        'cgpa': 'Current CGPA',
        'photo': 'Profile photo',
        'contacts': 'All contacts',
        'guardians': 'Parents / guardians',
        'addresses': 'All addresses',
        'skills': 'Skills',
        'documents': 'All documents',
      };
    }
    if (key == 'branches') {
      return {
        for (final value
            in catalog?['institution']?['config']?['student_branches'] ?? [])
          '$value': '$value',
        for (final r in refs?['specializations'] ?? [])
          '${r['id']}': '${r['name']}',
        for (final value in options?['branches'] ?? []) '$value': '$value',
        '__missing__': 'Not available',
      };
    }
    if (key == 'study_years') {
      return {for (var i = 1; i <= 10; i++) '$i': 'Year $i'};
    }
    if (key == 'semesters') {
      return {for (var i = 1; i <= 20; i++) '$i': semesterRoman(i)};
    }
    if (key == 'placement_status') return statusOptions;
    if (key == 'residence') {
      return {
        'hosteller': 'Hosteller',
        'day_scholar': 'Day Scholar',
        '__missing__': 'Not entered',
      };
    }
    return {for (final value in options?[key] ?? []) '$value': '$value'};
  }

  Future<void> chooseMany(String key) async {
    final values = Set<String>.from(
      (state[key] as List? ?? []).map((v) => '$v'),
    );
    final available = optionsFor(key);
    String term = '';
    final chosen = await showDialog<List<String>>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (c, update) {
          final filtered = available.entries
              .where((e) => e.value.toLowerCase().contains(term.toLowerCase()))
              .toList();
          return AlertDialog(
            title: Text(labels[key]!),
            content: SizedBox(
              width: 420,
              height: 410,
              child: Column(
                children: [
                  TextField(
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Search options',
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search options',
                    ),
                    onChanged: (v) => update(() => term = v),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final option = filtered[i];
                        return CheckboxListTile(
                          dense: true,
                          value: values.contains(option.key),
                          title: Text(option.value),
                          onChanged: (yes) => update(
                            () => yes == true
                                ? values.add(option.key)
                                : values.remove(option.key),
                          ),
                        );
                      },
                    ),
                  ),
                  if (term.trim().isNotEmpty &&
                      [
                        'skills',
                        'certifications',
                        'preferred_roles',
                        'preferred_locations',
                      ].contains(key) &&
                      !available.containsKey(term.trim()))
                    TextButton(
                      onPressed: () => update(() => values.add(term.trim())),
                      child: Text('Use “${term.trim()}”'),
                    ),
                  Text(
                    '${values.length} selected',
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => update(() => values.clear()),
                child: const Text('Clear'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialog, values.toList()),
                child: const Text('Apply'),
              ),
            ],
          );
        },
      ),
    );
    if (chosen != null) {
      change(
        key,
        ['study_years', 'semesters', 'graduation_years'].contains(key)
            ? chosen.map(int.parse).toList()
            : chosen,
        immediate: true,
      );
    }
  }

  Widget multi(String key) {
    final values = state[key] as List? ?? [];
    final choices = optionsFor(key);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          labels[key]!,
          style: const TextStyle(fontSize: 13, color: directoryInk),
        ),
        const SizedBox(height: 5),
        InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => chooseMany(key),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: directoryLine),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    values.isEmpty
                        ? 'Any'
                        : values.map((v) => choices['$v'] ?? '$v').join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: values.isEmpty ? muted : directoryInk,
                    ),
                  ),
                ),
                const Icon(Icons.expand_more, size: 16, color: muted),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget numeric(String key) => SizedBox(
    height: 56,
    child: TextFormField(
      key: ValueKey('$key:$controlRevision'),
      initialValue: state[key]?.toString(),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        labelText: labels[key],
        hintText: 'Any',
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 12,
        ),
      ),
      onChanged: (v) => change(key, v),
      onFieldSubmitted: (_) {
        if (!editingFilters) fetch();
      },
    ),
  );
  Widget single(String key) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        labels[key]!,
        style: const TextStyle(fontSize: 13, color: directoryInk),
      ),
      const SizedBox(height: 5),
      SizedBox(
        height: 44,
        child: DropdownButtonFormField<String>(
          key: ValueKey('$key:${state[key]}'),
          initialValue: state[key] ?? 'any',
          isExpanded: true,
          style: const TextStyle(fontSize: 13, color: directoryInk),
          decoration: const InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          ),
          items: [
            for (final e
                in (key == 'rule_version_id'
                        ? {
                            'any': 'Institution readiness rules',
                            ...optionsFor(key),
                          }
                        : choices[key]!)
                    .entries)
              DropdownMenuItem(
                value: e.key,
                child: Text(e.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) => change(key, v, immediate: true),
        ),
      ),
    ],
  );
  Widget pairs(List<Widget> controls) => LayoutBuilder(
    builder: (_, c) => Wrap(
      spacing: 12,
      runSpacing: 11,
      children: [
        for (final item in controls)
          SizedBox(width: (c.maxWidth - 12) / 2, child: item),
      ],
    ),
  );
  Widget filterGroup(String title, List<Widget> controls) => ExpansionTile(
    initiallyExpanded: !editingFilters || title == 'Department & batch',
    maintainState: true,
    tilePadding: EdgeInsets.zero,
    childrenPadding: const EdgeInsets.only(bottom: 15),
    dense: true,
    title: Text(
      title,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: directoryInk,
      ),
    ),
    children: [pairs(controls)],
  );
  Widget filters() => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(8),
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Advanced filters',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: directoryInk,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: directoryAccent,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${activeKeys.length}',
                  style: const TextStyle(color: Colors.white, fontSize: 11),
                ),
              ),
              TextButton.icon(
                onPressed: reset,
                icon: const Icon(Icons.restart_alt, size: 15),
                label: const Text('Reset', style: TextStyle(fontSize: 11)),
              ),
            ],
          ),
          if (editingFilters) ...[
            if (filterPreviewError != null)
              Text(
                filterPreviewError!,
                style: const TextStyle(color: Colors.red),
              ),
            Text(
              filterPreviewCount == null
                  ? 'Counting matching students…'
                  : '$filterPreviewCount matching students',
            ),
          ],
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 11)),
              ),
              segments: [
                for (final v in ['All', 'Academic', 'Career'])
                  ButtonSegment(value: v, label: Text(v)),
              ],
              selected: {category},
              onSelectionChanged: (v) {
                setState(() => category = v.first);
                refreshFilterPanel?.call(() {});
              },
            ),
          ),
          if (api.can('companies.read'))
            filterGroup('Company eligibility', [
              single('rule_version_id'),
              single('readiness'),
            ]),
          if (category != 'Career')
            filterGroup('Department & batch', [
              multi('department_ids'),
              multi('course_ids'),
              multi('branches'),
              multi('batch_ids'),
              multi('graduation_years'),
              multi('study_years'),
              multi('semesters'),
            ]),
          if (category != 'Career')
            filterGroup('Academic details', [
              numeric('min_cgpa'),
              numeric('max_cgpa'),
              numeric('min_class10'),
              numeric('min_class12'),
              numeric('min_diploma'),
              single('backlog_state'),
              numeric('backlogs_min'),
              numeric('backlogs_max'),
              single('backlog_history'),
              single('education_gap'),
            ]),
          if (category != 'Academic') ...[
            filterGroup('Skills & certifications', [
              multi('skills'),
              multi('certifications'),
            ]),
            if ((state['skills'] as List? ?? []).isNotEmpty)
              DropdownButtonFormField<String>(
                initialValue: state['skill_mode'] ?? 'any',
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Skill matching'),
                items: const [
                  DropdownMenuItem(
                    value: 'any',
                    child: Text(
                      'Match Any skill',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  DropdownMenuItem(
                    value: 'all',
                    child: Text(
                      'Match All skills',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
                onChanged: (v) => change('skill_mode', v, immediate: true),
              ),
            filterGroup('Placement preferences', [
              multi('placement_status'),
              multi('preferred_roles'),
              multi('preferred_locations'),
              single('relocation'),
              single('internship'),
              single('readiness'),
            ]),
          ],
          filterGroup('Missing information', [
            multi('missing_fields'),
            DropdownButtonFormField<String>(
              initialValue: state['missing_mode'] ?? 'any',
              decoration: const InputDecoration(
                labelText: 'Missing-data matching',
              ),
              items: const [
                DropdownMenuItem(
                  value: 'any',
                  child: Text('Any selected field is missing'),
                ),
                DropdownMenuItem(
                  value: 'all',
                  child: Text('All selected fields are missing'),
                ),
              ],
              isExpanded: true,
              onChanged: (v) => change('missing_mode', v, immediate: true),
            ),
            const Text(
              'Missing marks remain unknown, never zero. A missing section means no active records.',
              style: TextStyle(fontSize: 11, color: muted),
            ),
          ]),
          filterGroup('Personal', [multi('cities'), multi('residence')]),
          filterGroup('Verification', [
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Needs profile, academic or document verification',
              ),
              value: state['needs_verification'] == true,
              onChanged: (value) => change(
                'needs_verification',
                value == true ? true : null,
                immediate: true,
              ),
            ),
            numeric('min_completion'),
            numeric('max_completion'),
            single('documents'),
          ]),
          filterGroup('Custom filters', [
            TextButton.icon(
              onPressed: academicDirectoryFilters,
              icon: const Icon(Icons.account_tree_outlined, size: 16),
              label: const Text('Nested AND / OR criteria'),
            ),
            if (state['filters'] != null)
              TextButton(
                onPressed: () => change('filters', null, immediate: true),
                child: const Text('Clear custom criteria'),
              ),
          ]),
          filterGroup('Saved Views', [
            TextButton(
              onPressed: savedSearches,
              child: const Text('Open saved views'),
            ),
            TextButton(
              onPressed: saveSearch,
              child: const Text('Save workspace view'),
            ),
          ]),
          const Text(
            'Missing academic results remain unknown. “No internship recorded” describes the stored profile. Multi-select values use OR; different filters use AND.',
            style: TextStyle(fontSize: 10, color: muted, height: 1.5),
          ),
        ],
      ),
    ),
  );
  Widget pill(String label, Color color, {IconData? icon}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(30),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon != null) ...[
          Icon(icon, size: 13, color: badgeInk(color)),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: badgeInk(color),
              fontSize: 11,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    ),
  );
  Widget summaryCards(double width) {
    final entries = [
      ('Total Students', 'total', Icons.people_outline, directoryAccent),
      (
        'Active Students',
        'active',
        Icons.person_outline,
        const Color(0xFF079669),
      ),
      (
        'Departments',
        'departments',
        Icons.account_balance_outlined,
        const Color(0xFF6941F5),
      ),
      ('Batches', 'batches', Icons.layers_outlined, const Color(0xFFB54708)),
      ('Placement Ready', 'ready', Icons.star_outline, const Color(0xFF008768)),
    ];
    final n = width < 640
        ? 2
        : width < 1000
        ? 3
        : 5;
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final e in entries)
          SizedBox(
            width: (width - (n - 1) * 12) / n,
            child: Tooltip(
              message: e.$2 == 'ready'
                  ? data?['definitions']?['readiness'] ?? readinessLabel
                  : e.$2 == 'placed'
                  ? 'Overall students with released, viewed, accepted or joined offers.'
                  : 'Overall institution total, before directory filters.',
              child: Container(
                constraints: BoxConstraints(minHeight: width < 640 ? 64 : 92),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: e.$4.withValues(alpha: .045),
                  border: Border.all(color: directoryLine),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: width < 640 ? 16 : 25,
                      backgroundColor: e.$4.withValues(alpha: .08),
                      child: Icon(e.$3, color: e.$4, size: 25),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            e.$1,
                            style: const TextStyle(
                              fontSize: 12,
                              color: directoryInk,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            data == null
                                ? '—'
                                : workspaceCount(data['overall'][e.$2]),
                            style: const TextStyle(
                              fontSize: 25,
                              fontWeight: FontWeight.w700,
                              color: directoryInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  static const readinessLabel =
      'Readiness uses current, non-stale saved eligibility evaluations for published job rules. Missing assessments are not marked ready.';
  Widget insightCard(String title, Widget child) => Container(
    height: 156,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: directoryLine),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: directoryInk,
          ),
        ),
        const SizedBox(height: 10),
        Expanded(child: child),
      ],
    ),
  );
  Widget insights(double width) {
    final total = data?['total'] ?? 0;
    final cgpa = data?['insights']?['cgpa'] as List? ?? [];
    final ready =
        data?['insights']?['readiness'] ??
        {'ready': 0, 'not_ready': 0, 'unknown': 0};
    final top = data?['insights']?['skills'] as List? ?? [];
    const names = {
      '9_10': '9 – 10',
      '8_9': '8 – <9',
      '7_5_8': '7.5 – <8',
      'below_7_5': 'Below 7.5',
      'other_scale': 'Other scales',
      'missing': 'Not available',
    };
    Widget bars(List<dynamic> values, {required bool academic}) =>
        SingleChildScrollView(
          child: Column(
            children: [
              for (final item in values)
                InkWell(
                  onTap: () => change(
                    academic ? 'cgpa_band' : 'skills',
                    academic ? item['key'] : [item['name']],
                    immediate: true,
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: academic ? 3 : 5),
                    child: Row(
                      children: [
                        SizedBox(
                          width: academic ? 74 : 64,
                          child: Text(
                            academic ? names[item['key']] ?? '' : item['name'],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 10, color: muted),
                          ),
                        ),
                        Expanded(
                          child: LinearProgressIndicator(
                            value: total == 0 ? 0 : item['count'] / total,
                            minHeight: academic ? 7 : 9,
                            borderRadius: BorderRadius.circular(9),
                            color: directoryAccent,
                            backgroundColor: const Color(0xFFECF1F8),
                          ),
                        ),
                        SizedBox(
                          width: 30,
                          child: Text(
                            '${item['count']}',
                            textAlign: TextAlign.end,
                            style: const TextStyle(
                              fontSize: 10,
                              color: directoryInk,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
    final readyChart = Tooltip(
      message: data?['definitions']?['readiness'] ?? readinessLabel,
      child: Row(
        children: [
          SizedBox(
            width: 86,
            height: 86,
            child: CustomPaint(
              painter: DirectoryRing(
                ready: ready['ready'],
                notReady: ready['not_ready'],
                unknown: ready['unknown'],
              ),
              child: Center(
                child: Text(
                  total == 0
                      ? '—'
                      : '${(100 * ready['ready'] / total).round()}%\nready',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: directoryInk,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (final entry in [
                  ('ready', 'Ready', const Color(0xFF00B795)),
                  ('not_ready', 'Not ready', const Color(0xFF9BB1D3)),
                  ('unknown', 'Not assessed', const Color(0xFFF5AB28)),
                ])
                  InkWell(
                    onTap: () => change('readiness', entry.$1, immediate: true),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Icon(Icons.circle, size: 7, color: entry.$3),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              entry.$2,
                              style: const TextStyle(
                                fontSize: 10,
                                color: muted,
                              ),
                            ),
                          ),
                          Text(
                            '${ready[entry.$1]}',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              color: directoryInk,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    final cards = [
      insightCard(
        'CGPA distribution · $total students',
        bars(cgpa, academic: true),
      ),
      insightCard('Placement readiness', readyChart),
      insightCard(
        'Top skills · matching students',
        top.isEmpty
            ? const Center(
                child: Text(
                  'No skills recorded',
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              )
            : bars(top, academic: false),
      ),
    ];
    return width < 760
        ? Column(
            children: [
              for (final card in cards)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: card,
                ),
            ],
          )
        : Row(
            children: [
              for (final (i, card) in cards.indexed) ...[
                if (i > 0) const SizedBox(width: 12),
                Expanded(child: card),
              ],
            ],
          );
  }

  String directoryLocation() {
    directoryReturnStates['${api.user?['id']}'] = Map<String, dynamic>.from(
      jsonDecode(jsonEncode(state)),
    );
    return widget.routePath;
  }

  void profile(String id, [String section = 'master']) => context.go(
    '/students/$id?${Uri(queryParameters: {'section': section, 'returnTo': directoryLocation()}).query}',
  );
  Widget avatar(dynamic row) => row['has_photo'] == true
      ? SizedBox(
          width: 36,
          height: 36,
          child: StudentPhoto(
            studentId: row['id'],
            version: row['photo_version'] ?? 1,
            hasPhoto: true,
          ),
        )
      : CircleAvatar(
          radius: 18,
          backgroundColor: [
            const Color(0xFFE9E0FF),
            const Color(0xFFD5E6FF),
            const Color(0xFFD3F4E9),
            const Color(0xFFFFEFC1),
          ][row['name'].hashCode.abs() % 4],
          child: Text(
            (row['name'] as String)
                .trim()
                .split(RegExp(r'\s+'))
                .take(2)
                .map((w) => w.isEmpty ? '' : w[0])
                .join()
                .toUpperCase(),
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: directoryInk,
            ),
          ),
        );
  Widget student(dynamic row, {bool contacts = true}) => InkWell(
    onTap: () => previewStudent(row['id']),
    child: Row(
      children: [
        avatar(row),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                row['name'],
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: directoryInk,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (contacts)
                Text(
                  listContactText(row),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10, color: muted),
                ),
              const SizedBox(height: 4),
              Text(
                '${text(row['student_code'], missing: row['roll_number'])}  ·  ${text(row['department'])} · ${text(row['graduation_year'], missing: text(row['batch']))}',
                style: const TextStyle(fontSize: 10, color: muted),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    ),
  );
  Widget academics(dynamic row) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Tooltip(
        message: 'CGPA: ${score(row['cgpa'])} / ${text(row['cgpa_scale'])}',
        child: Text(
          score(row['cgpa']),
          style: const TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 12,
            color: directoryInk,
          ),
        ),
      ),
      const SizedBox(height: 5),
      pill(
        row['active_backlogs'] == null
            ? 'Not available'
            : '${row['active_backlogs']} backlogs',
        row['active_backlogs'] == null
            ? muted
            : row['active_backlogs'] == 0
            ? const Color(0xFF009565)
            : const Color(0xFFE78B00),
        icon: row['active_backlogs'] == 0
            ? Icons.check_circle_outline
            : Icons.schedule,
      ),
    ],
  );
  Widget skillChips(dynamic row) {
    final skills = row['skills'] as List? ?? [];
    return skills.isEmpty
        ? const Text(
            'Not available',
            style: TextStyle(fontSize: 11, color: muted),
          )
        : Wrap(
            spacing: 5,
            runSpacing: 5,
            children: [
              for (final skill in skills.take(2))
                pill('$skill', directoryAccent),
              if (skills.length > 2)
                Tooltip(
                  message: skills.skip(2).join(', '),
                  child: pill('+${skills.length - 2}', muted),
                ),
            ],
          );
  }

  Widget status(dynamic row) {
    final value = row['placement_status'];
    final color =
        {
          'eligible': const Color(0xFF009565),
          'shortlisted': directoryAccent,
          'interview': const Color(0xFFDD8A00),
          'offered': const Color(0xFF00A786),
          'placed': const Color(0xFF6336D9),
        }[value] ??
        muted;
    return pill(
      statusOptions[value] ?? 'Not available',
      color,
      icon:
          {
            'eligible': Icons.check_circle_outline,
            'shortlisted': Icons.people_outline,
            'interview': Icons.calendar_today_outlined,
            'offered': Icons.emoji_events_outlined,
            'placed': Icons.work_outline,
          }[value] ??
          Icons.help_outline,
    );
  }

  Widget rowActions(dynamic row) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'View student profile',
        visualDensity: UiLayout.mobile(context)
            ? VisualDensity.standard
            : VisualDensity.compact,
        icon: const Icon(
          Icons.visibility_outlined,
          size: 18,
          color: directoryInk,
        ),
        onPressed: () => profile(row['id']),
      ),
      if (api.can('companies.write'))
        IconButton(
          tooltip: row['shortlisted'] == true
              ? 'Add to another shortlist'
              : 'Add to shortlist',
          visualDensity: UiLayout.mobile(context)
              ? VisualDensity.standard
              : VisualDensity.compact,
          icon: Icon(
            row['shortlisted'] == true ? Icons.star : Icons.star_outline,
            size: 20,
            color: row['shortlisted'] == true ? directoryAccent : directoryInk,
          ),
          onPressed: actionBusy ? null : () => shortlist(row['id']),
        ),
      PopupMenuButton<String>(
        tooltip: 'More student actions',
        icon: const Icon(Icons.more_horiz, size: 20, color: directoryInk),
        onSelected: (v) {
          if (v == 'projects') {
            final details = projectDetailsCell(row);
            if (details is InkWell) details.onTap?.call();
          } else if (v == 'eligibility') {
            explainEligibility(row['id']);
          } else if (v == 'linkedin') {
            discoveryOpenUrl(context, '${row['linkedin_url']}');
          } else {
            profile(row['id'], v);
          }
        },
        itemBuilder: (_) => [
          if (api.can('companies.read'))
            const PopupMenuItem(
              value: 'eligibility',
              child: Text('Explain eligibility'),
            ),
          if ((row['project_count'] as num? ?? 0) > 0)
            const PopupMenuItem(
              value: 'projects',
              child: Text('Project details'),
            ),
          if (row['linkedin_restricted'] != true &&
              (row['linkedin_url'] ?? '').toString().startsWith('https://'))
            const PopupMenuItem(
              value: 'linkedin',
              child: Text('Open LinkedIn'),
            ),
          PopupMenuItem(
            value: 'academic-overview',
            child: Text('View academics'),
          ),
          PopupMenuItem(value: 'documents', child: Text('View documents')),
          PopupMenuItem(
            value: 'placement-history',
            child: Text('View placement history'),
          ),
        ],
      ),
    ],
  );
  Widget linkedInCell(dynamic row) {
    if (row['linkedin_restricted'] == true) {
      return const Text(
        'Restricted',
        style: TextStyle(fontSize: 11, color: muted),
      );
    }
    final url = Uri.tryParse('${row['linkedin_url'] ?? ''}');
    if (url == null ||
        !['https', 'http'].contains(url.scheme) ||
        url.host.isEmpty) {
      return const Text(
        'Not added',
        style: TextStyle(fontSize: 11, color: muted),
      );
    }
    return ProfileTag(
      'LinkedIn',
      onTap: () => discoveryOpenUrl(context, url.toString()),
    );
  }

  Widget projectDetailsCell(dynamic row, {bool compact = false}) {
    final projects = List<Map<String, dynamic>>.from(
      (row['projects'] as List? ?? []).map((p) => Map<String, dynamic>.from(p)),
    );
    if (row['project_count'] == null) {
      return const Text(
        'Not available',
        style: TextStyle(fontSize: 11, color: muted),
      );
    }
    if (row['project_count'] == 0) {
      return const Text(
        'No projects recorded',
        style: TextStyle(fontSize: 11, color: muted),
      );
    }
    return InkWell(
      onTap: () => showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Project Details'),
          content: SizedBox(
            width: 620,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${row['project_count']} recorded projects · latest ${projects.length} shown',
                  ),
                  for (final project in projects)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${project['title'] ?? 'Restricted project title'}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          for (final key in [
                            'description',
                            'technologies',
                            'contribution',
                          ])
                            if (project[key] != null &&
                                '${project[key]}'.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 5),
                                child: Text(
                                  '${fieldLabel(key)}: ${project[key]}',
                                ),
                              ),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              for (final key in ['repository_url', 'demo_url'])
                                if (project[key] != null &&
                                    Uri.tryParse('${project[key]}')
                                            ?.hasAuthority ==
                                        true &&
                                    ['https', 'http'].contains(
                                      Uri.tryParse('${project[key]}')?.scheme,
                                    ))
                                  ProfileTag(
                                    key == 'repository_url'
                                        ? 'Repository'
                                        : 'Demo',
                                    onTap: () =>
                                        discoveryOpenUrl(context, project[key]),
                                  ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Close'),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(dialog);
                profile(row['id'], 'projects');
              },
              child: const Text('Open all projects'),
            ),
          ],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${row['project_count']} projects · View details',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: directoryAccent, fontSize: 11),
            ),
            if (!compact)
              Text(
                projects
                    .map((p) => p['title'] ?? 'Restricted title')
                    .join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11),
              ),
          ],
        ),
      ),
    );
  }

  Widget resultsTable(double width) {
    final showAcademic = columns.contains('academics'),
        showSkills = columns.contains('skills'),
        showPlacement = columns.contains('placement'),
        showLinkedin = columns.contains('linkedin'),
        showProjects = columns.contains('projects');
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: math.max(width, showLinkedin || showProjects ? 1280.0 : width),
        child: Container(
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: directoryLine),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    Checkbox(
                      semanticLabel: 'Select all students on this page',
                      value:
                          rows.isNotEmpty &&
                          rows.every((r) => rowSelected(r['id'])),
                      onChanged: loading
                          ? null
                          : (yes) => setState(() {
                              for (final r in rows) {
                                if (snapshotId != null) {
                                  yes == true
                                      ? excluded.remove(r['id'])
                                      : excluded.add(r['id']);
                                } else {
                                  yes == true
                                      ? selected.add(r['id'])
                                      : selected.remove(r['id']);
                                }
                              }
                            }),
                    ),
                    const Expanded(
                      child: Text(
                        'Select this page to shortlist or export',
                        style: TextStyle(fontSize: 11, color: muted),
                      ),
                    ),
                    if (data['total'] > rows.length)
                      TextButton(
                        onPressed: actionBusy ? null : selectMatching,
                        child: Text(
                          'Select all ${data['total']} matches',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                color: const Color(0xFFF1F5FB),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    const SizedBox(width: 34),
                    Expanded(flex: 4, child: sortableHeader('Student', 'name')),
                    if (showAcademic)
                      Expanded(
                        flex: 2,
                        child: sortableHeader('Academics', 'cgpa'),
                      ),
                    if (showSkills)
                      const Expanded(
                        flex: 3,
                        child: Text(
                          'Skills',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (showPlacement)
                      const Expanded(
                        flex: 2,
                        child: Text(
                          'Placement',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (showLinkedin)
                      const Expanded(
                        flex: 2,
                        child: Text(
                          'LinkedIn Profile',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    if (showProjects)
                      const Expanded(
                        flex: 3,
                        child: Text(
                          'Project Details',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    const SizedBox(
                      width: 136,
                      child: Text(
                        'Actions',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              for (final (index, row) in rows.indexed)
                Container(
                  constraints: const BoxConstraints(minHeight: 104),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: rowSelected(row['id'])
                        ? const Color(0xFFEDF4FF)
                        : index.isOdd
                        ? const Color(0xFFF8FAFD)
                        : Colors.white,
                    border: const Border(top: BorderSide(color: directoryLine)),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 34,
                        child: Checkbox(
                          semanticLabel:
                              'Select ${row['name'] ?? row['roll_number'] ?? 'student'}',
                          value: rowSelected(row['id']),
                          onChanged: (v) => selectRow(row['id'], v == true),
                        ),
                      ),
                      Expanded(flex: 4, child: student(row)),
                      if (showAcademic)
                        Expanded(flex: 2, child: academics(row)),
                      if (showSkills) Expanded(flex: 3, child: skillChips(row)),
                      if (showPlacement)
                        Expanded(
                          flex: 2,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: status(row),
                          ),
                        ),
                      if (showLinkedin)
                        Expanded(flex: 2, child: linkedInCell(row)),
                      if (showProjects)
                        Expanded(flex: 3, child: projectDetailsCell(row)),
                      SizedBox(width: 136, child: rowActions(row)),
                    ],
                  ),
                ),
              pagination(),
            ],
          ),
        ),
      ),
    );
  }

  Widget mobileStudentRecord(dynamic row) => Card(
    margin: const EdgeInsets.only(bottom: 8),
    child: InkWell(
      onTap: () => previewStudent(row['id']),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Checkbox(
                  semanticLabel: 'Select ${row['name']}',
                  value: rowSelected(row['id']),
                  onChanged: (v) => selectRow(row['id'], v == true),
                ),
                Expanded(
                  child: Text(
                    '${row['name']}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                '${text(row['department'])} · ${text(row['graduation_year'], missing: text(row['batch']))} · ${text(row['roll_number'])}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: muted),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              child: Wrap(
                spacing: 12,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'CGPA ${score(row['cgpa'])}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    'Backlogs ${row['active_backlogs'] ?? 'Unknown'}',
                    style: const TextStyle(fontSize: 12),
                  ),
                  status(row),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: ListContactDetails(row),
            ),
            Align(alignment: Alignment.centerRight, child: rowActions(row)),
          ],
        ),
      ),
    ),
  );
  Widget resultsCards(double width) => width < 700
      ? Column(
          children: [
            for (final row in rows) mobileStudentRecord(row),
            pagination(),
          ],
        )
      : Column(
          children: [
            if (data['total'] > rows.length)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: actionBusy ? null : selectMatching,
                  child: Text('Select all ${data['total']} matching students'),
                ),
              ),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final row in rows)
                  SizedBox(
                    width: width > 720 ? (width - 12) / 2 : width,
                    child: ProfileListCard(
                      title: row['name'],
                      avatar: avatar(row),
                      location: [
                        row['department'],
                        row['graduation_year'] ?? row['batch'],
                      ].where((v) => v != null && '$v'.isNotEmpty).join(' · '),
                      subtitle: text(
                        row['student_code'],
                        missing: row['roll_number'],
                      ),
                      selected: rowSelected(row['id']),
                      selection: Checkbox(
                        semanticLabel:
                            'Select ${row['name'] ?? row['roll_number'] ?? 'student'}',
                        value: rowSelected(row['id']),
                        onChanged: (v) => selectRow(row['id'], v == true),
                      ),
                      onTap: () => previewStudent(row['id']),
                      tags: [
                        if (columns.contains('linkedin')) linkedInCell(row),
                        ProfileTag(
                          'Open profile',
                          onTap: () => profile(row['id']),
                        ),
                        if (columns.contains('skills'))
                          for (final skill
                              in (row['skills'] as List? ?? []).take(3))
                            ProfileTag('$skill'),
                        if (columns.contains('skills') &&
                            (row['skills'] as List? ?? []).length > 3)
                          ProfileTag(
                            '+${(row['skills'] as List).length - 3} skills',
                          ),
                      ],
                      details: [
                        if (columns.contains('projects'))
                          projectDetailsCell(row),
                        if (columns.contains('academics') ||
                            columns.contains('placement'))
                          Wrap(
                            spacing: 18,
                            runSpacing: 10,
                            children: [
                              if (columns.contains('academics')) academics(row),
                              if (columns.contains('placement')) status(row),
                            ],
                          ),
                      ],
                      trailing: rowActions(row),
                    ),
                  ),
              ],
            ),
            pagination(),
          ],
        );
  Widget pagination() {
    final total = data?['total'] ?? 0;
    final pages = math.max(1, (total / pageSize).ceil());
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 14,
        runSpacing: 8,
        children: [
          Text(
            total == 0
                ? 'No results'
                : 'Showing ${(page - 1) * pageSize + 1}–${math.min(page * pageSize, total)} of $total',
            style: const TextStyle(fontSize: 11, color: muted),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Rows ', style: TextStyle(fontSize: 11, color: muted)),
              DropdownButton<int>(
                value: [10, 25, 50, 100].contains(pageSize) ? pageSize : 25,
                items: [
                  for (final n in [10, 25, 50, 100])
                    DropdownMenuItem(
                      value: n,
                      child: Text('$n', style: const TextStyle(fontSize: 11)),
                    ),
                ],
                onChanged: (v) => change('size', v, immediate: true),
              ),
              IconButton(
                tooltip: 'Previous page',
                onPressed: loading || page <= 1
                    ? null
                    : () => turnPage(page - 1),
                icon: const Icon(Icons.chevron_left, size: 19),
              ),
              Text(
                '$page / $pages',
                style: const TextStyle(fontSize: 11, color: directoryInk),
              ),
              IconButton(
                tooltip: 'Next page',
                onPressed: loading || page >= pages
                    ? null
                    : () => turnPage(page + 1),
                icon: const Icon(Icons.chevron_right, size: 19),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget bulkToolbar() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: directoryLine),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 10,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Clear selection',
              onPressed: () => setState(clearSelection),
              icon: const Icon(Icons.close, size: 18, color: directoryAccent),
            ),
            Flexible(
              child: Text(
                '$selectionCount students selected · ${snapshotId != null ? 'all matching results${excluded.isEmpty ? '' : ', ${excluded.length} excluded'}' : 'individual selection across pages'}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                  color: directoryInk,
                ),
              ),
            ),
          ],
        ),
        SizedBox(
          width: MediaQuery.sizeOf(context).width,
          height: 48,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              spacing: 10,
              children: [
                OutlinedButton.icon(
                  onPressed:
                      actionBusy || selectionCount < 2 || selectionCount > 6
                      ? null
                      : compare,
                  icon: const Icon(Icons.compare_arrows, size: 17),
                  label: const Text('Compare'),
                ),
                if (api.can('companies.write'))
                  FilledButton.icon(
                    onPressed: actionBusy ? null : () => shortlist(),
                    icon: const Icon(Icons.star_outline, size: 17),
                    label: const Text('Shortlist'),
                  ),
                OutlinedButton.icon(
                  onPressed: reviewStudentSelection,
                  icon: const Icon(Icons.checklist),
                  label: const Text('Review selection'),
                ),
                if (api.can('reports.read'))
                  OutlinedButton.icon(
                    onPressed: actionBusy ? null : () => export(),
                    icon: const Icon(Icons.file_download_outlined, size: 17),
                    label: const Text('Export selected'),
                  ),
                if (api.can('admin.write'))
                  OutlinedButton.icon(
                    onPressed: actionBusy || selectionCount > 50
                        ? null
                        : verifySelectedRecords,
                    icon: const Icon(Icons.verified_outlined, size: 17),
                    label: const Text('Verify records'),
                  ),
                if (api.can('admin.write'))
                  OutlinedButton.icon(
                    onPressed: actionBusy || selectionCount > 500
                        ? null
                        : bulkEntryEdit,
                    icon: const Icon(Icons.edit_outlined, size: 17),
                    label: const Text('Bulk edit details'),
                  ),
                if (api.can('admin.write'))
                  OutlinedButton.icon(
                    onPressed: actionBusy || selectionCount > 500
                        ? null
                        : bulkStudentStatus,
                    icon: const Icon(Icons.edit_note, size: 17),
                    label: const Text('Update status'),
                  ),
                if (api.can('companies.write'))
                  OutlinedButton.icon(
                    onPressed: actionBusy || selectionCount > 2000
                        ? null
                        : notifySelectedStudents,
                    icon: const Icon(Icons.notifications_outlined, size: 17),
                    label: const Text('Notify selected'),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
  Future<void> columnsDialog() async {
    final chosen = columns.toSet();
    await showDialog<void>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, update) => AlertDialog(
          title: const Text('Visible columns'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in [
                    'Contact details',
                    'Academic review',
                    'Placement readiness',
                  ])
                    ActionChip(
                      label: Text(preset),
                      onPressed: () {
                        applyColumnPreset(preset);
                        Navigator.pop(c);
                      },
                    ),
                ],
              ),
              for (final key in [
                'student',
                'academics',
                'skills',
                'placement',
                'linkedin',
                'projects',
              ])
                CheckboxListTile(
                  value: chosen.contains(key),
                  title: Text(
                    key == 'linkedin'
                        ? 'LinkedIn Profile'
                        : key == 'projects'
                        ? 'Project Details'
                        : fieldLabel(key),
                  ),
                  onChanged: key == 'student'
                      ? null
                      : (v) => update(
                          () =>
                              v == true ? chosen.add(key) : chosen.remove(key),
                        ),
                ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                setState(() => state['columns'] = chosen.toList());
                writeUrl();
                Navigator.pop(c);
              },
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );
  }

  Widget sortableHeader(String title, String field) => InkWell(
    onTap: () => change(
      'sort',
      state['sort'] == field ? '-$field' : field,
      immediate: true,
    ),
    child: Row(
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
        ),
        Icon(
          state['sort'] == '-$field'
              ? Icons.arrow_downward
              : Icons.arrow_upward,
          size: 12,
          color: muted,
        ),
      ],
    ),
  );
  Widget activeChip(String key, dynamic value) => InputChip(
    backgroundColor: const Color(0xFFDDEBFF),
    side: BorderSide.none,
    label: Text(
      filterChipLabel(key, value),
      style: const TextStyle(fontSize: 11, color: directoryAccent),
    ),
    onDeleted: () {
      if (state[key] is List) {
        final next = List<dynamic>.from(state[key])..remove(value);
        change(key, next, immediate: true);
      } else {
        change(key, null, immediate: true);
      }
    },
  );
  Widget results(double width) => SingleChildScrollView(
    controller: width < 700 ? null : resultsScroll,
    primary: false,
    physics: width < 700 ? const NeverScrollableScrollPhysics() : null,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (selectionCount > 0 && MediaQuery.sizeOf(context).width < 700)
          bulkToolbar(),
        directoryToolbar(width),
        if (activeKeys.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Wrap(
              spacing: 7,
              runSpacing: 6,
              children: [
                for (final key in activeKeys)
                  if (state[key] is List) ...[
                    for (final value in state[key]) activeChip(key, value),
                  ] else
                    activeChip(key, state[key]),
              ],
            ),
          ),
        const SizedBox(height: 14),
        ExpansionTile(
          dense: true,
          tilePadding: EdgeInsets.zero,
          title: Text(
            '${data?['total'] ?? 0} students · Directory tools',
            style: const TextStyle(fontSize: 12, color: muted),
          ),
          children: [
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              dense: true,
              title: const Text('Work queues', style: TextStyle(fontSize: 12)),
              children: [workQueueStrip()],
            ),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                RichText(
                  text: TextSpan(
                    style: const TextStyle(color: directoryInk, fontSize: 12),
                    children: [
                      TextSpan(
                        text: loading
                            ? 'Updating results…'
                            : '${workspaceCount(data?['total'] ?? 0)} matching students ',
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextSpan(
                        text: data == null
                            ? ''
                            : 'of ${workspaceCount(data['overall']['total'])} students',
                        style: const TextStyle(color: muted, fontSize: 11),
                      ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SegmentedButton<String>(
                      showSelectedIcon: false,
                      emptySelectionAllowed: true,
                      style: const ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        textStyle: WidgetStatePropertyAll(
                          TextStyle(fontSize: 11),
                        ),
                      ),
                      segments: const [
                        ButtonSegment(
                          value: 'grid',
                          icon: Icon(Icons.format_list_bulleted, size: 15),
                          label: Text('Grid'),
                        ),
                        ButtonSegment(
                          value: 'cards',
                          icon: Icon(Icons.grid_view_outlined, size: 15),
                          label: Text('Cards'),
                        ),
                      ],
                      selected:
                          [
                            'grid',
                            'cards',
                            'list',
                          ].contains(state['view'] ?? 'grid')
                          ? {
                              state['view'] == 'list'
                                  ? 'grid'
                                  : state['view'] ?? 'grid',
                            }
                          : <String>{},
                      onSelectionChanged: (values) {
                        if (values.isNotEmpty) {
                          switchDirectoryView(values.first);
                        }
                      },
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Additional workspace views',
                      icon: const Icon(
                        Icons.dashboard_customize_outlined,
                        size: 18,
                      ),
                      onSelected: (value) {
                        switchDirectoryView(value);
                      },
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'compact',
                          child: Text('Compact list'),
                        ),
                        PopupMenuItem(
                          value: 'board',
                          child: Text('Recruitment board'),
                        ),
                        PopupMenuItem(
                          value: 'analytics',
                          child: Text('Analytics'),
                        ),
                        PopupMenuItem(value: '360', child: Text('Student 360')),
                      ],
                    ),
                    SizedBox(
                      width: 145,
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(state['sort']),
                        initialValue: state['sort'] ?? 'name',
                        isExpanded: true,
                        style: const TextStyle(
                          fontSize: 11,
                          color: directoryInk,
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 9,
                          ),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'name',
                            child: Text('Name: A to Z'),
                          ),
                          DropdownMenuItem(
                            value: '-name',
                            child: Text('Name: Z to A'),
                          ),
                          DropdownMenuItem(
                            value: '-cgpa',
                            child: Text('CGPA: High to low'),
                          ),
                          DropdownMenuItem(
                            value: 'cgpa',
                            child: Text('CGPA: Low to high'),
                          ),
                          DropdownMenuItem(
                            value: 'backlogs',
                            child: Text('Backlogs: Low first'),
                          ),
                          DropdownMenuItem(
                            value: '-completion',
                            child: Text('Completion: High first'),
                          ),
                          DropdownMenuItem(
                            value: '-created_at',
                            child: Text('Newest first'),
                          ),
                          DropdownMenuItem(
                            value: 'student_code',
                            child: Text('Student ID'),
                          ),
                        ],
                        onChanged: (v) => change('sort', v, immediate: true),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () =>
                          setState(() => showInsights = !showInsights),
                      icon: const Icon(Icons.insights_outlined),
                      label: Text(
                        showInsights ? 'Hide insights' : 'Show insights',
                      ),
                    ),
                    IconButton(
                      tooltip: 'Configure columns',
                      onPressed: columnsDialog,
                      icon: const Icon(Icons.view_column_outlined, size: 19),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (state['view'] == 'grid') directoryGridTools(),
          ],
        ),
        if (loading) ...[
          Semantics(
            label: 'Searching students',
            child: const LinearProgressIndicator(minHeight: 3),
          ),
          const SizedBox(height: 6),
          const Text(
            'Searching students…',
            style: TextStyle(color: directoryAccent, fontSize: 12),
          ),
          const SizedBox(height: 10),
        ],
        if (error != null)
          Container(
            padding: const EdgeInsets.all(24),
            color: Colors.white,
            child: Column(
              children: [
                const Icon(Icons.error_outline, color: Colors.red),
                const SizedBox(height: 12),
                SelectableText(error!),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  children: [
                    OutlinedButton(
                      onPressed: fetch,
                      child: const Text('Retry'),
                    ),
                    TextButton(
                      onPressed: reset,
                      child: const Text('Clear Filters'),
                    ),
                  ],
                ),
              ],
            ),
          )
        else if (loading && data == null) ...[
          for (var i = 0; i < 4; i++)
            Container(
              height: 86,
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFE8EEF7),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
        ] else if (data != null) ...[
          if ([
            'list',
            'cards',
            'analytics',
          ].contains(state['view'] ?? 'list')) ...[
            if (showInsights || state['view'] == 'analytics') insights(width),
            if (state['view'] == 'analytics') directoryBreakdowns(width),
          ],
          const SizedBox(height: 14),

          if (state['view'] == 'board')
            DirectoryRecruitmentBoard(
              query: Map<String, dynamic>.from(state),
              initialDrive: state['board_drive_id'],
              initialRole: state['board_role_id'],
              onScopeChanged: updateBoardScope,
              isSelected: rowSelected,
              onSelect: selectRow,
              onPreview: (id) => showStudentGridPreview(context, id),
            )
          else if (state['view'] == 'analytics')
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'Charts reflect the full filtered population. Click a bar to filter all views.',
              ),
            )
          else if (rows.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(40),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                children: [
                  const Icon(
                    Icons.person_search_outlined,
                    size: 38,
                    color: muted,
                  ),
                  const SizedBox(height: 15),
                  Text(
                    data['overall']['total'] == 0
                        ? 'No students yet'
                        : 'No students match these filters',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (data['overall']['total'] == 0 && api.can('admin.write'))
                    FilledButton(
                      onPressed: () => context.go('/students/add'),
                      child: const Text('Add your first student'),
                    )
                  else
                    TextButton(
                      onPressed: reset,
                      child: const Text('Clear Filters'),
                    ),
                ],
              ),
            )
          else
            state['view'] == 'compact' || state['view'] == '360'
                ? compactResults(width)
                : width <
                          (state['view'] == 'grid'
                              ? 700
                              : columns.contains('linkedin') ||
                                    columns.contains('projects')
                              ? 1100
                              : 760) ||
                      state['view'] == 'cards'
                ? resultsCards(width)
                : state['view'] == 'grid'
                ? enterpriseResults(width)
                : resultsTable(width),
        ],
        const SizedBox(height: 18),
      ],
    ),
  );
  Widget sidebar() => WorkspaceRail(
    selected: '/students',
    destinations: const [
      ('Overview', Icons.dashboard_outlined, '/'),
      ('Students', Icons.people_outline, '/students'),
      ('Companies', Icons.business_outlined, '/companies'),
      ('Placement drives', Icons.work_outline, '/drives'),
      ('Interviews', Icons.forum_outlined, '/interviews'),
      ('Reports', Icons.bar_chart_outlined, '/reports'),
      ('Settings', Icons.settings_outlined, '/settings'),
    ],
  );
  Future<void> importStudents({bool history = false}) async {
    await showDialog<void>(
      context: context,
      builder: (_) => DirectoryImportDialog(initialHistory: history),
    );
    if (!mounted) return;
    await fetch();
    await loadWorkQueues();
  }

  @override
  Widget build(BuildContext context) {
    if (!api.can('students.read')) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline, size: 40),
              SizedBox(height: 14),
              Text(
                'Staff directory access is required. Students can open only their own profile.',
              ),
            ],
          ),
        ),
      );
    }
    return Theme(
      data: Theme.of(context).copyWith(
        scaffoldBackgroundColor: workspaceSurface,
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: directoryLine),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: directoryLine),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.all(Radius.circular(10)),
            borderSide: BorderSide(color: directoryAccent),
          ),
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        ),
      ),
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyK, control: true):
              directorySearchFocus.requestFocus,
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true):
              directorySearchFocus.requestFocus,
        },
        child: LayoutBuilder(
          builder: (context, box) {
            final desktop = box.maxWidth >= 1100;
            return Scaffold(
              key: scaffold,
              drawer: desktop || SharedWorkspaceShell.contains(context)
                  ? null
                  : Drawer(child: sidebar()),
              bottomNavigationBar:
                  desktop ||
                      SharedWorkspaceShell.contains(context) ||
                      MediaQuery.viewInsetsOf(context).bottom > 0
                  ? null
                  : MobileWorkspaceNavigation(
                      path: '/students',
                      onMore: () => scaffold.currentState?.openDrawer(),
                    ),
              endDrawer: Drawer(
                width: box.maxWidth < 700
                    ? box.maxWidth
                    : math.min(700, box.maxWidth * .65),
                child: SafeArea(child: filters()),
              ),
              body: SafeArea(
                child: Row(
                  children: [
                    if (desktop && !SharedWorkspaceShell.contains(context))
                      sidebar(),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.all(box.maxWidth < 600 ? 14 : 24),
                        child: LayoutBuilder(
                          builder: (context, workspace) {
                            final content = Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: double.infinity,
                                  child: Wrap(
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    spacing: 24,
                                    runSpacing: 12,
                                    children: [
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (!desktop &&
                                              !SharedWorkspaceShell.contains(
                                                context,
                                              ))
                                            IconButton(
                                              tooltip: 'Open navigation',
                                              onPressed: () => scaffold
                                                  .currentState
                                                  ?.openDrawer(),
                                              icon: const Icon(Icons.menu),
                                            ),
                                          Flexible(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'Student Directory',
                                                  style: TextStyle(
                                                    fontSize: 30,
                                                    fontWeight: FontWeight.w800,
                                                    color: directoryInk,
                                                  ),
                                                ),
                                                if (workspace.maxWidth >= 700)
                                                  Text(
                                                    "Manage every student's academic and career journey in one place.",
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      color: muted,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (workspace.maxWidth < 700)
                                        PopupMenuButton<String>(
                                          tooltip: 'Student actions',
                                          onSelected: (v) {
                                            if (v == 'exports') {
                                              showDialog<void>(
                                                context: context,
                                                builder: (_) =>
                                                    const DirectoryExportHistory(),
                                              );
                                            } else if (v == 'add') {
                                              context.go('/students/add');
                                            } else if (v == 'import') {
                                              importStudents();
                                            } else if (v == 'export') {
                                              export(all: true);
                                            } else {
                                              intelligenceState['cohort-navigation:${api.user?['id']}'] =
                                                  {
                                                    'cohort':
                                                        selected.isNotEmpty &&
                                                            snapshotId == null
                                                        ? {
                                                            'student_ids':
                                                                selected
                                                                    .toList(),
                                                          }
                                                        : <String, dynamic>{},
                                                  };
                                              context.go(
                                                '/companies/fit?cohort=selected',
                                              );
                                            }
                                          },
                                          itemBuilder: (_) => [
                                            if (api.can(
                                              'admin.write',
                                            )) ...const [
                                              PopupMenuItem(
                                                value: 'add',
                                                child: Text('Add student'),
                                              ),
                                              PopupMenuItem(
                                                value: 'import',
                                                child: Text('Import'),
                                              ),
                                            ],
                                            if (api.can('reports.read'))
                                              const PopupMenuItem(
                                                value: 'export',
                                                child: Text('Export'),
                                              ),
                                            if (api.can('reports.read'))
                                              const PopupMenuItem(
                                                value: 'exports',
                                                child: Text('Export history'),
                                              ),
                                            if (canUseIntelligence)
                                              const PopupMenuItem(
                                                value: 'fit',
                                                child: Text(
                                                  'Find suitable companies',
                                                ),
                                              ),
                                          ],
                                        )
                                      else
                                        Wrap(
                                          spacing: 10,
                                          runSpacing: 8,
                                          children: [
                                            PopupMenuButton<String>(
                                              tooltip: 'More student tools',
                                              onSelected: (value) {
                                                if (value == 'exports') {
                                                  showDialog<void>(
                                                    context: context,
                                                    builder: (_) =>
                                                        const DirectoryExportHistory(),
                                                  );
                                                } else if (value == 'imports') {
                                                  importStudents(history: true);
                                                } else {
                                                  context.go('/companies/fit');
                                                }
                                              },
                                              itemBuilder: (_) => [
                                                if (api.can('reports.read'))
                                                  const PopupMenuItem(
                                                    value: 'exports',
                                                    child: Text(
                                                      'Export history',
                                                    ),
                                                  ),
                                                if (api.can('admin.write'))
                                                  const PopupMenuItem(
                                                    value: 'imports',
                                                    child: Text(
                                                      'Import history',
                                                    ),
                                                  ),
                                                if (canUseIntelligence)
                                                  const PopupMenuItem(
                                                    value: 'fit',
                                                    child: Text(
                                                      'Find suitable companies',
                                                    ),
                                                  ),
                                              ],
                                              child: const Padding(
                                                padding: EdgeInsets.all(12),
                                                child: Text('More tools ▾'),
                                              ),
                                            ),
                                            if (api.can('admin.write'))
                                              OutlinedButton.icon(
                                                onPressed: importStudents,
                                                icon: const Icon(
                                                  Icons.file_upload_outlined,
                                                  size: 17,
                                                ),
                                                label: const Text('Import'),
                                              ),
                                            if (api.can('reports.read'))
                                              OutlinedButton.icon(
                                                onPressed: actionBusy
                                                    ? null
                                                    : () => export(all: true),
                                                icon: const Icon(
                                                  Icons.file_download_outlined,
                                                  size: 17,
                                                ),
                                                label: const Text('Export'),
                                              ),
                                            if (api.can('students.write'))
                                              FilledButton.icon(
                                                onPressed: () =>
                                                    context.go('/students/add'),
                                                icon: const Icon(
                                                  Icons.add,
                                                  size: 18,
                                                ),
                                                label: const Text(
                                                  'Add Student',
                                                ),
                                              ),
                                          ],
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 8),
                                if (workspace.maxWidth >= 700)
                                  const Text(
                                    'Overall institution totals',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: muted,
                                    ),
                                  ),
                                const SizedBox(height: 8),
                                summaryCards(workspace.maxWidth),
                                const SizedBox(height: 8),
                                if (workspace.maxWidth < 700)
                                  results(workspace.maxWidth)
                                else
                                  Expanded(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        if (desktop && filtersVisible) ...[
                                          SizedBox(
                                            width: 280,
                                            child: filters(),
                                          ),
                                          const SizedBox(width: 14),
                                        ],
                                        Expanded(
                                          child: LayoutBuilder(
                                            builder: (_, c) =>
                                                results(c.maxWidth),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                if (selectionCount > 0 && box.maxWidth >= 700)
                                  bulkToolbar(),
                                if (actionBusy)
                                  const LinearProgressIndicator(minHeight: 2),
                              ],
                            );
                            return workspace.maxWidth < 700
                                ? SingleChildScrollView(
                                    controller: resultsScroll,
                                    child: content,
                                  )
                                : content;
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class DirectoryRing extends CustomPainter {
  final int ready, notReady, unknown;
  DirectoryRing({
    required this.ready,
    required this.notReady,
    required this.unknown,
  });
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(6, 6, size.width - 12, size.height - 12);
    final total = ready + notReady + unknown;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10;
    canvas.drawOval(rect, paint..color = const Color(0xFFEDF2F8));
    if (total == 0) return;
    var angle = -math.pi / 2;
    for (final part in [
      (ready, const Color(0xFF00B795)),
      (notReady, const Color(0xFF9BB1D3)),
      (unknown, const Color(0xFFF5AB28)),
    ]) {
      final sweep = 2 * math.pi * part.$1 / total;
      canvas.drawArc(rect, angle, sweep, false, paint..color = part.$2);
      angle += sweep;
    }
  }

  @override
  bool shouldRepaint(DirectoryRing old) =>
      ready != old.ready || notReady != old.notReady || unknown != old.unknown;
}

class DirectoryComparison extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  const DirectoryComparison({super.key, required this.items});
  String describe(dynamic value) {
    if (value == null) return 'Not available';
    if (value is List) {
      if (value.isEmpty) return 'Not recorded';
      return value.map(describe).join('\n\n');
    }
    if (value is Map) {
      return value.entries
          .where(
            (e) =>
                !e.key.toString().endsWith('_id') &&
                ![
                  'id',
                  'record_version',
                  'created_at',
                  'updated_at',
                  'institution_id',
                ].contains(e.key),
          )
          .map((e) => '${fieldLabel(e.key.toString())}: ${describe(e.value)}')
          .join('\n');
    }
    return '$value';
  }

  @override
  Widget build(BuildContext context) {
    final sections = {
      'cgpa': 'Current CGPA',
      'class10_percentage': '10th percentage',
      'class12_percentage': '12th / Intermediate percentage',
      'diploma_percentage': 'Diploma percentage',
      'active_backlogs': 'Active backlogs',
      'historical_backlogs': 'Historical backlogs',
      'semesters': 'Semester results',
      'backlog_history': 'Backlog attempts & clearances',
      'skills': 'Skills',
      'certifications': 'Certifications',
      'projects': 'Projects',
      'internships': 'Internships',
      'placement-preferences': 'Placement preferences',
    };
    return Dialog(
      child: SizedBox(
        width: 1200,
        height: 700,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(18),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Compare students',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close comparison',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Table(
                    defaultColumnWidth: const FixedColumnWidth(250),
                    border: TableBorder.all(color: directoryLine),
                    children: [
                      TableRow(
                        decoration: const BoxDecoration(
                          color: Color(0xFFEDF4FF),
                        ),
                        children: [
                          const Padding(
                            padding: EdgeInsets.all(14),
                            child: Text('Student'),
                          ),
                          for (final item in items)
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: Text(
                                item['name'],
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                        ],
                      ),
                      for (final entry in sections.entries)
                        TableRow(
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(14),
                              child: Text(
                                entry.value,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            for (final item in items)
                              Padding(
                                padding: const EdgeInsets.all(14),
                                child: SelectableText(
                                  describe(item[entry.key]),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    height: 1.5,
                                  ),
                                ),
                              ),
                          ],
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
}

class DirectoryImportDialog extends StatefulWidget {
  final bool initialHistory;
  const DirectoryImportDialog({super.key, this.initialHistory = false});
  @override
  State<DirectoryImportDialog> createState() => _DirectoryImportDialogState();
}

class _DirectoryImportDialogState extends State<DirectoryImportDialog> {
  @override
  void initState() {
    super.initState();
    if (widget.initialHistory) {
      WidgetsBinding.instance.addPostFrameCallback((_) => importHistory());
    }
  }

  dynamic job;
  bool busy = false;
  String? error;
  String sheet = 'Student master';
  final Map<String, dynamic> decisions = {};
  List<dynamic> get conflicts => job?['summary']?['conflicts'] ?? [];
  void choose(String key, String field, dynamic value) => setState(() {
    decisions.putIfAbsent(key, () => <String, dynamic>{});
    decisions[key][field] = value;
  });
  Future<void> reviewDuplicates() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await api.request(
        '/v1/students/import/review',
        method: 'POST',
        data: {'job_id': job['id'], 'decisions': decisions},
      );
      if (mounted) setState(() => job = result);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget duplicateReview(dynamic conflict) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${conflict['student_code']} · ${conflict['sheet']} row ${conflict['row']}',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          Text('${conflict['message']}'),
          if (conflict['candidates'] != null)
            DropdownButtonFormField<String>(
              initialValue: decisions[conflict['key']]?['target_id'],
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Matching student'),
              items: [
                for (final c in conflict['candidates'])
                  DropdownMenuItem(
                    value: c['id'],
                    child: Text('${c['student_code']} · ${c['name']}'),
                  ),
              ],
              onChanged: busy
                  ? null
                  : (v) => choose(conflict['key'], 'target_id', v),
            ),
          if ((conflict['fields'] as List).isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columns: const [
                  DataColumn(label: Text('Field')),
                  DataColumn(label: Text('Existing')),
                  DataColumn(label: Text('From Excel')),
                ],
                rows: [
                  for (final f in conflict['fields'])
                    DataRow(
                      cells: [
                        DataCell(Text(fieldLabel(f['field']))),
                        DataCell(Text('${f['existing'] ?? 'Empty'}')),
                        DataCell(
                          Text(
                            '${f['incoming'] ?? 'Empty'}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              color: directoryAccent,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          DropdownButtonFormField<String>(
            initialValue: decisions[conflict['key']]?['action'],
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Your decision (required)',
            ),
            items: [
              const DropdownMenuItem(
                value: 'skip',
                child: Text('Skip row (master: skip student)'),
              ),
              if (conflict['immutable'] != true) ...[
                const DropdownMenuItem(
                  value: 'fill_empty',
                  child: Text('Merge: fill empty fields only'),
                ),
                const DropdownMenuItem(
                  value: 'overwrite',
                  child: Text('Merge: replace supplied values'),
                ),
              ],
            ],
            onChanged: busy
                ? null
                : (v) => choose(conflict['key'], 'action', v),
          ),
        ],
      ),
    ),
  );
  int step = 0;
  String purpose = 'Complete profiles';
  List<int>? uploadBytes;
  String uploadName = '';
  List<dynamic> mappingSheets = [];
  final Map<String, dynamic> columnMapping = {};

  Future<void> preview() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'csv'],
    );
    if (file == null) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final bytes = await file.readAsBytes();
      final result = await api.request(
        '/v1/students/import/columns',
        method: 'POST',
        data: FormData.fromMap({
          'csv_sheet': sheet,
          'file': MultipartFile.fromBytes(bytes, filename: file.name),
        }),
      );
      if (mounted) {
        setState(() {
          uploadBytes = bytes;
          uploadName = file.name;
          mappingSheets = result['sheets'];
          columnMapping.clear();
          for (final entry in mappingSheets) {
            columnMapping[entry['sheet']] = Map<String, dynamic>.from(
              entry['suggestions'],
            );
          }
          job = null;
          decisions.clear();
          step = 1;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> validateMappedImport() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await api.request(
        '/v1/students/import/preview',
        method: 'POST',
        data: FormData.fromMap({
          'partial_success': false,
          'csv_sheet': sheet,
          'mapping': jsonEncode(columnMapping),
          'file': MultipartFile.fromBytes(uploadBytes!, filename: uploadName),
        }),
      );
      if (mounted) {
        setState(() {
          job = result;
          decisions.clear();
          step = job['status'] == 'committed' ? 4 : 2;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> importHistory() async {
    try {
      final response = await api.request('/v1/students/import/history');
      if (!mounted) return;
      final chosen = await showDialog<dynamic>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Import history · your uploads'),
          content: SizedBox(
            width: 650,
            height: 400,
            child: ListView(
              children: [
                if ((response['items'] as List).isEmpty)
                  const Text('No imports yet.'),
                for (final item in response['items'])
                  ListTile(
                    title: Text(
                      item['summary']?['filename'] ?? 'Student import',
                    ),
                    subtitle: Text(
                      'Uploaded by ${api.user?['name'] ?? 'you'} · ${item['created_at']} · ${item['status']} · ${item['summary']?['committed_rows'] ?? 0} saved · ${(item['errors'] as List).length} errors',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.pop(dialog, item),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      if (chosen != null && mounted) {
        setState(() {
          job = chosen;
          decisions.clear();
          step = chosen['status'] == 'committed' ? 4 : 2;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> commitImport() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await api.request(
        '/v1/students/import/commit',
        method: 'POST',
        data: {'job_id': job['id']},
      );
      if (mounted) {
        setState(() {
          job = result;
          step = result['status'] == 'committed' ? 4 : 2;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String importIssueText(dynamic issue) {
    if (issue is List) return issue.map(importIssueText).join('\n');
    if (issue is Map) {
      return '${fieldLabel('${issue['field'] ?? 'Record'}')}: ${issue['message'] ?? issue['msg'] ?? issue}';
    }
    return '$issue';
  }

  Widget importIssues() {
    final groups = <String, List<dynamic>>{};
    for (final issue in job?['errors'] ?? []) {
      final message = importIssueText(issue['error']);
      final category = message.toLowerCase().contains('required')
          ? 'Missing required values'
          : message.toLowerCase().contains('reference')
          ? 'Invalid references'
          : 'Invalid values';
      groups.putIfAbsent(category, () => []).add(issue);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in groups.entries)
          ExpansionTile(
            initiallyExpanded: true,
            title: Text('${entry.key} (${entry.value.length})'),
            children: [
              for (final issue in entry.value)
                ListTile(
                  title: Text('${issue['sheet']} · row ${issue['row']}'),
                  subtitle: Text(
                    '${importIssueText(issue['error'])}\nCorrect the indicated field in your source file, then upload it again.',
                  ),
                ),
            ],
          ),
        if (groups.isNotEmpty) ...[
          ImportErrorDownload(errors: List<dynamic>.from(job['errors'])),
          TextButton(
            onPressed: () async {
              try {
                final bytes = await api.request(
                  '/v1/students/import/${job['id']}/failed-rows',
                  responseType: ResponseType.bytes,
                );
                await saveDownload(
                  List<int>.from(bytes),
                  'student-failed-rows.xlsx',
                );
              } catch (e) {
                if (mounted) setState(() => error = errorText(e));
              }
            },
            child: const Text('Download failed rows to correct and retry'),
          ),
          const Text(
            'Uncommitted imports save no rows. Retry the full file when linked parent records have not yet been saved.',
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Import students'),
    content: SizedBox(
      width: 760,
      height: math.min(560, MediaQuery.sizeOf(context).height * .65),
      child: Column(
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (index, title) in [
                'Upload',
                'Map columns',
                'Review issues',
                'Confirm',
                'Results',
              ].indexed)
                ChoiceChip(
                  label: Text('${index + 1}. $title'),
                  selected: step == index,
                  onSelected:
                      busy ||
                          index > step ||
                          (index == 1 && uploadBytes == null)
                      ? null
                      : (_) => setState(() => step = index),
                ),
            ],
          ),
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(error!, style: const TextStyle(color: Colors.red)),
            ),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (step == 0) ...[
                    const Text(
                      'Choose the task, download a template if needed, then upload Excel or CSV. Nothing is saved until you confirm.',
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: purpose,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Import purpose',
                      ),
                      items: [
                        for (final title in [
                          'Add students',
                          'Update contacts',
                          'Update academics',
                          'Complete profiles',
                        ])
                          DropdownMenuItem(value: title, child: Text(title)),
                      ],
                      onChanged: busy
                          ? null
                          : (value) => setState(() {
                              purpose = value!;
                              sheet = value == 'Update contacts'
                                  ? 'Contacts'
                                  : value == 'Update academics'
                                  ? 'Degree'
                                  : 'Student master';
                            }),
                    ),
                    DropdownButtonFormField<String>(
                      key: ValueKey(sheet),
                      initialValue: sheet,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'CSV target section',
                      ),
                      items: [
                        for (final title in [
                          'Student master',
                          'Contacts',
                          'Guardians',
                          'Class 10',
                          'Class 12',
                          'Diploma',
                          'Degree',
                          'Semesters',
                          'Subjects',
                          'Backlogs',
                          'Skills',
                          'Certifications',
                          'Addresses',
                          'Emergency contacts',
                          'Identity',
                          'Academic gaps',
                          'Languages',
                          'Training',
                          'Achievements',
                          'Activities',
                          'Projects',
                          'Project members',
                          'Internships',
                          'Work experience',
                          'Placement preferences',
                          'Consent',
                        ])
                          DropdownMenuItem(value: title, child: Text(title)),
                      ],
                      onChanged: busy
                          ? null
                          : (value) => setState(() => sheet = value!),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () async {
                                  try {
                                    final bytes = await api.request(
                                      '/v1/students/import/template',
                                      query: {
                                        'sheet': sheet,
                                        'purpose': purpose,
                                      },
                                      responseType: ResponseType.bytes,
                                    );
                                    await saveDownload(
                                      List<int>.from(bytes),
                                      'student360-template.xlsx',
                                    );
                                  } catch (e) {
                                    if (mounted) {
                                      setState(() => error = errorText(e));
                                    }
                                  }
                                },
                          icon: const Icon(Icons.download),
                          label: const Text('Download Excel template'),
                        ),
                        ImportTemplateButtons(
                          path: '/v1/students/import/template',
                          filename: 'student-template',
                          query: {'sheet': sheet},
                          formats: const ['csv'],
                          enabled: !busy,
                        ),
                        FilledButton.icon(
                          onPressed: busy ? null : preview,
                          icon: const Icon(Icons.upload_file),
                          label: const Text('Choose file & preview'),
                        ),
                        TextButton(
                          onPressed: busy ? null : importHistory,
                          child: const Text('Import history'),
                        ),
                      ],
                    ),
                    const Text(
                      'Blank cells preserve existing values. Student code links sheets. Aadhaar is masked in reviews and exports. Upload photos and documents separately. Excel keeps its recognised sheet names.',
                    ),
                  ],
                  if (step == 1) ...[
                    Text(
                      uploadName,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const Text(
                      'Confirm suggested mappings. Student ID means the stable student code; Roll Number is a separate identifier. Map each target once.',
                    ),
                    for (final info in mappingSheets)
                      ExpansionTile(
                        initiallyExpanded: true,
                        title: Text(info['sheet']),
                        children: [
                          for (final source in info['columns'])
                            Padding(
                              padding: const EdgeInsets.all(6),
                              child: DropdownButtonFormField<String>(
                                initialValue:
                                    columnMapping[info['sheet']][source],
                                isExpanded: true,
                                decoration: InputDecoration(
                                  labelText: source,
                                  helperText:
                                      'Sample: ${info['sample'][source] ?? ''}',
                                  helperMaxLines: 1,
                                ),
                                items: [
                                  const DropdownMenuItem(
                                    value: '__skip__',
                                    child: Text('Do not import'),
                                  ),
                                  ...[
                                    for (final target in info['allowed'])
                                      DropdownMenuItem(
                                        value: target,
                                        child: Text(fieldLabel(target)),
                                      ),
                                  ],
                                ],
                                onChanged: busy
                                    ? null
                                    : (value) => setState(
                                        () =>
                                            columnMapping[info['sheet']][source] =
                                                value,
                                      ),
                              ),
                            ),
                        ],
                      ),
                  ],
                  if (job != null && step >= 2) ...[
                    Text(
                      '${job['summary']?['created'] ?? 0} new · ${job['summary']?['updated'] ?? 0} updates · ${job['summary']?['skipped'] ?? 0} unchanged/skipped · ${conflicts.length} conflicts',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    if (step == 2) ...[
                      importIssues(),
                      for (final conflict in conflicts)
                        duplicateReview(conflict),
                      if (conflicts.isNotEmpty)
                        OutlinedButton(
                          onPressed:
                              busy ||
                                  conflicts.any(
                                    (c) =>
                                        decisions[c['key']]?['action'] ==
                                            null ||
                                        (c['candidates'] != null &&
                                            decisions[c['key']]?['action'] !=
                                                'skip' &&
                                            decisions[c['key']]?['target_id'] ==
                                                null),
                                  )
                              ? null
                              : reviewDuplicates,
                          child: const Text('Apply choices & validate again'),
                        ),
                      for (final row in job['summary']?['preview_rows'] ?? [])
                        ExpansionTile(
                          title: Text(
                            '${row['student_code']} · ${row['sheet']} row ${row['row']}',
                          ),
                          children: [
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: SelectableText(
                                (row['values'] as Map).entries
                                    .map(
                                      (e) =>
                                          '${fieldLabel(e.key)}: ${e.value ?? 'Empty'}',
                                    )
                                    .join('\n'),
                              ),
                            ),
                          ],
                        ),
                    ],
                    if (step == 3)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          'Review the totals above. Confirming saves the validated records and the duplicate choices you reviewed. Changes are checked again before saving.',
                        ),
                      ),
                    if (step == 4) ...[
                      Text(
                        '${job['summary']?['committed_rows'] ?? 0} records saved successfully.',
                      ),
                      importIssues(),
                      TextButton(
                        onPressed: () => setState(() {
                          step = 0;
                          job = null;
                          uploadBytes = null;
                        }),
                        child: const Text('Import another file'),
                      ),
                    ],
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Close'),
      ),
      if (step > 0 && step < 4)
        TextButton(
          onPressed: busy
              ? null
              : () => setState(
                  () => step = step == 2 && uploadBytes == null ? 0 : step - 1,
                ),
          child: const Text('Back'),
        ),
      if (step == 1)
        FilledButton(
          onPressed: busy ? null : validateMappedImport,
          child: const Text('Validate mapped file'),
        ),
      if (step == 2 &&
          job != null &&
          conflicts.isEmpty &&
          (job['errors'] as List).isEmpty)
        FilledButton(
          onPressed: busy ? null : () => setState(() => step = 3),
          child: const Text('Review confirmation'),
        ),
      if (step == 3)
        FilledButton(
          onPressed: busy ? null : commitImport,
          child: const Text('Confirm & import validated records'),
        ),
    ],
  );
}
