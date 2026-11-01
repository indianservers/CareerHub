part of '../../main.dart';

extension _DirectoryExperience on _StudentDirectoryPageState {
  Widget directoryToolbar(double width) {
    final narrow = width < 700;
    final searchField = WorkspaceSearchField(
      controller: search,
      focusNode: directorySearchFocus,
      loading: loading,
      label: 'Search students',
      hint: 'Search by name, roll number, email or keyword...',
      onChanged: (value) => change('q', value),
      onSubmitted: (_) => fetch(),
    );
    Widget field(String key, String label) => DropdownButtonFormField<String>(
      key: ValueKey('premium-$key-${state[key]}-$controlRevision'),
      initialValue:
          state[key] is List &&
              (state[key] as List).length == 1 &&
              optionsFor(key).containsKey('${state[key][0]}')
          ? '${state[key][0]}'
          : '',
      isExpanded: true,
      decoration: InputDecoration(labelText: label, isDense: true),
      items: [
        DropdownMenuItem(value: '', child: Text('All ${label.toLowerCase()}')),
        for (final item in optionsFor(key).entries.where((e) => e.key != ''))
          DropdownMenuItem(
            value: item.key,
            child: Text(item.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (value) => change(
        key,
        value == null || value.isEmpty ? null : [value],
        immediate: true,
      ),
    );
    return Container(
      padding: EdgeInsets.all(narrow ? 12 : 18),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: directoryLine),
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [
          BoxShadow(
            color: Color(0x060B1835),
            blurRadius: 18,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          if (narrow)
            searchField
          else
            Row(
              children: [
                Expanded(flex: 3, child: searchField),
                for (final entry in <(String, String)>[
                  ('department_ids', 'Departments'),
                  ('batch_ids', 'Batches'),
                  ('student_status', 'Status'),
                  ('course_ids', 'Programs'),
                ]) ...[
                  const SizedBox(width: 12),
                  Expanded(child: field(entry.$1, entry.$2)),
                ],
              ],
            ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (narrow)
                IconButton(
                  tooltip: 'Filters (${activeKeys.length})',
                  onPressed: openMobileFilters,
                  icon: const Icon(Icons.tune),
                )
              else
                OutlinedButton.icon(
                  onPressed: openMobileFilters,
                  icon: const Icon(Icons.tune, size: 17),
                  label: Text('Advanced filters (${activeKeys.length})'),
                ),
              OutlinedButton.icon(
                onPressed: saveSearch,
                icon: const Icon(Icons.bookmark_border, size: 17),
                label: const Text('Save Search'),
              ),
              OutlinedButton.icon(
                onPressed: savedSearches,
                icon: const Icon(Icons.grid_view_outlined, size: 17),
                label: const Text('Saved Views'),
              ),
              TextButton(onPressed: reset, child: const Text('Clear all')),
              if (api.can('reports.read'))
                FilledButton.icon(
                  onPressed: actionBusy
                      ? null
                      : () => export(all: selectionCount == 0),
                  icon: const Icon(Icons.file_download_outlined, size: 17),
                  label: Text(
                    selectionCount == 0
                        ? 'Export filtered results'
                        : 'Export $selectionCount selected',
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget directoryQuickActions(Map<String, dynamic> row) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final action in <(String, IconData, String)>[
        ('View Student 360°', Icons.visibility_outlined, 'master'),
        if (api.can('students.write'))
          ('Edit Student', Icons.edit_outlined, 'master'),
        if (api.can('companies.write'))
          ('Communication', Icons.chat_bubble_outline, 'communications'),
        ('View Documents', Icons.description_outlined, 'documents'),
      ])
        Padding(
          padding: const EdgeInsets.only(right: 4),
          child: SizedBox(
            width: 32,
            height: 32,
            child: IconButton.filledTonal(
              tooltip: action.$1,
              style: IconButton.styleFrom(
                minimumSize: const Size(30, 30),
                maximumSize: const Size(32, 32),
                padding: const EdgeInsets.all(5),
                foregroundColor: directoryAccent,
                backgroundColor: const Color(0xFFF1F5FD),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: () => action.$3 == 'communications'
                  ? notifySelectedStudents(studentId: row['id'])
                  : action.$1 == 'Edit Student'
                  ? editDirectoryStudent(row)
                  : profile(row['id'], action.$3),
              icon: Icon(action.$2, size: 17),
            ),
          ),
        ),
      PopupMenuButton<String>(
        tooltip: 'More student actions',
        icon: const Icon(Icons.more_vert, size: 18),
        onSelected: (section) async {
          if (section != 'export') {
            profile(row['id'], section);
            return;
          }
          try {
            final bytes = await api.request(
              '/export/students',
              query: {'ids': row['id'], 'format': 'xlsx'},
              responseType: ResponseType.bytes,
            );
            await saveDownload(
              List<int>.from(bytes),
              'student-${row['id']}.xlsx',
            );
          } catch (e) {
            if (mounted) toast(context, errorText(e));
          }
        },
        itemBuilder: (_) => [
          PopupMenuItem(
            value: 'academic-overview',
            child: Text('Academic details'),
          ),
          PopupMenuItem(value: 'backlogs', child: Text('Backlogs')),
          const PopupMenuItem(
            value: 'certifications',
            child: Text('Certifications'),
          ),
          const PopupMenuItem(
            value: 'placement-history',
            child: Text('Placement history'),
          ),
          if (api.can('reports.read'))
            const PopupMenuItem(value: 'export', child: Text('Export profile')),
        ],
      ),
    ],
  );

  Future<void> editDirectoryStudent(Map<String, dynamic> row) async {
    final id = row['id'];
    try {
      final current = await api.request('/v1/students/$id');
      if (!mounted) return;
      final saved = await showEditor(
        context,
        'Edit ${row['name']}',
        [
          const FieldSpec('first_name', 'First name', required: true),
          const FieldSpec('middle_name', 'Middle name'),
          const FieldSpec('last_name', 'Last name'),
          const FieldSpec('roll_number', 'Roll number', required: true),
          const FieldSpec(
            'university_registration_number',
            'Registration number',
            required: true,
          ),
          ...studentFields(catalog)
              .skip(3)
              .map(
                (field) => FieldSpec(
                  field.key == 'batch_id' ? 'academic_batch_id' : field.key,
                  field.label,
                  options: field.options,
                ),
              ),
        ],
        {
          ...current,
          'university_registration_number':
              current['university_registration_number'] ??
              current['registration_number'],
          'academic_batch_id':
              current['academic_batch_id'] ?? current['batch_id'],
        },
        (values) => api.request(
          '/v1/students/$id',
          query: {'expected_version': current['record_version']},
          method: 'PATCH',
          data: values,
        ),
      );
      if (saved && mounted) await fetch();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  String filterChipLabel(String key, dynamic value) {
    if (key == 'needs_verification') return 'Needs verification';
    final operator = key.startsWith('min_') || key.endsWith('_min')
        ? '≥'
        : key.startsWith('max_') || key.endsWith('_max')
        ? '≤'
        : ':';
    final title = (_StudentDirectoryPageState.labels[key] ?? fieldLabel(key))
        .replaceAll(RegExp(r'\s(min|max)(\s|$)'), ' ')
        .trim();
    if (key == 'academic_filters') {
      return academicRuleSummary(value);
    }
    if (key == 'filters') {
      return 'Custom rules';
    }
    return '$title $operator ${optionsFor(key)['$value'] ?? _StudentDirectoryPageState.choices[key]?[value] ?? value}';
  }

  void applyColumnPreset(String preset) {
    final fields = switch (preset) {
      'Contact details' => [
        'name',
        'roll_number',
        'email',
        'phone',
        'department',
        'batch',
      ],
      'Academic review' => [
        'name',
        'roll_number',
        'department',
        'class10_percentage',
        'class12_percentage',
        'cgpa',
        'active_backlogs',
        'historical_backlogs',
      ],
      _ => [
        'name',
        'department',
        'cgpa',
        'active_backlogs',
        'skills',
        'readiness',
        'placement_status',
        'completion',
      ],
    };
    final layout = <String, dynamic>{
      ...Map<String, dynamic>.from(state['grid_layout'] ?? {}),
      'columns': fields,
      'hidden': workspaceColumns
          .map((c) => c.field)
          .where((field) => !fields.contains(field))
          .toList(),
      'pins': {'name': 'left', 'roll_number': 'left'},
    };
    refreshDirectory(() {
      state['grid_layout'] = layout;
      state['view'] = 'grid';
    });
    directoryGridKey.currentState?.restore(layout);
    writeUrl();
    fetch();
  }

  Future<void> explainEligibility(String studentId) async {
    final rule = state['rule_version_id'];
    if (rule == null) {
      toast(
        context,
        'Choose a company eligibility rule in Advanced filters first.',
      );
      return;
    }
    try {
      final result = await api.request(
        '$directoryApi/eligibility-explanation/$studentId',
        query: {'rule_id': rule},
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text('Eligibility: ${fieldLabel(result['outcome'])}'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (result['evaluated_at'] != null)
                    Text(
                      'Assessment recorded: ${localTime(result['evaluated_at'])}',
                    ),
                  const Text(
                    'Recorded assessment for the selected company rule. Reassess after profile or rule changes.',
                  ),
                  for (final reason in result['reasons'] ?? [])
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        reason is Map
                            ? '${reason['explanation'] ?? reason['message'] ?? reason}'
                            : '$reason',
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
          ],
        ),
      );
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<String?> chooseExportScope() => showDialog<String>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Choose students to export'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            enabled: selectionCount > 0,
            title: Text('Selected students ($selectionCount)'),
            subtitle: const Text(
              'Includes selections across pages and excludes unchecked students.',
            ),
            onTap: selectionCount == 0
                ? null
                : () => Navigator.pop(dialog, 'selected'),
          ),
          ListTile(
            title: Text(
              'All matching current filters (${data?['total'] ?? 0})',
            ),
            subtitle: const Text(
              'Exports every matching page, not just the visible rows.',
            ),
            onTap: () => Navigator.pop(dialog, 'filtered'),
          ),
          ListTile(
            title: Text(
              'All students (${data?['overall']?['total'] ?? data?['total'] ?? 0})',
            ),
            subtitle: const Text(
              'Ignores current filters. Your access permissions still apply.',
            ),
            onTap: () => Navigator.pop(dialog, 'institution'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );

  Future<void> loadWorkQueues() async {
    try {
      final result = await api.request('$directoryApi/work-queues');
      if (mounted) {
        refreshDirectory(
          () => queueCounts = Map<String, dynamic>.from(result['counts'] ?? {}),
        );
      }
    } catch (_) {
      // The directory remains usable if the optional counts cannot load.
    }
  }

  void applyWorkQueue(Map<String, dynamic> filters) {
    debounce?.cancel();
    refreshDirectory(() {
      for (final key in _StudentDirectoryPageState.labels.keys) {
        state.remove(key);
      }
      state.addAll(filters);
      state['page'] = 1;
      search.clear();
      state.remove('q');
      clearSelection();
      controlRevision++;
    });
    writeUrl();
    fetch();
  }

  Widget workQueueStrip() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      spacing: 8,
      children: [
        for (final item in <(String, String, Map<String, dynamic>)>[
          (
            'unplaced',
            'Unplaced',
            {
              'placement_status': [
                'eligible',
                'not_assessed',
                'not_ready',
                'shortlisted',
                'interview',
                'offered',
              ],
            },
          ),
          ('missing_documents', 'Missing documents', {'documents': 'missing'}),
          ('verification', 'Needs verification', {'needs_verification': true}),
          ('incomplete', 'Incomplete profiles', {'max_completion': 99}),
        ])
          ActionChip(
            label: Text(
              '${item.$2}${queueCounts[item.$1] == null ? '' : ' (${queueCounts[item.$1]})'}',
            ),
            onPressed: () => applyWorkQueue(item.$3),
          ),
        TextButton(onPressed: reset, child: const Text('All students')),
      ],
    ),
  );

  Future<void> previewFilterCount() async {
    final ticket = ++filterPreviewGeneration;
    filterPreviewCount = null;
    filterCountSignal.value = null;
    filterPreviewError = null;
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted || !editingFilters || ticket != filterPreviewGeneration) {
      return;
    }
    try {
      final result = await api.request(
        '$directoryApi/count',
        method: 'POST',
        data: state,
      );
      if (mounted && editingFilters && ticket == filterPreviewGeneration) {
        refreshDirectory(() => filterPreviewCount = result['total']);
        filterCountSignal.value = filterPreviewCount;
        refreshFilterPanel?.call(() {});
      }
    } catch (e) {
      if (mounted && editingFilters && ticket == filterPreviewGeneration) {
        refreshDirectory(() => filterPreviewError = errorText(e));
        refreshFilterPanel?.call(() {});
      }
    }
  }

  Future<void> reviewStudentSelection() async {
    var page = 1;
    dynamic result;
    String? failure;
    bool busy = false;
    await showDialog<void>(
      context: context,
      builder: (dialog) => StatefulBuilder(
        builder: (dialog, update) {
          Future<void> load() async {
            update(() {
              busy = true;
              failure = null;
            });
            try {
              final response = await api.request(
                '$directoryApi/selection-review?page=$page',
                method: 'POST',
                data: selection,
              );
              if (dialog.mounted) update(() => result = response);
            } catch (e) {
              if (dialog.mounted) update(() => failure = errorText(e));
            } finally {
              if (dialog.mounted) update(() => busy = false);
            }
          }

          return AlertDialog(
            title: Text('Review $selectionCount selected students'),
            content: SizedBox(
              width: 600,
              height: 440,
              child: Column(
                children: [
                  const Text(
                    'Selections can span pages. Remove a student here to exclude them from the next bulk action.',
                  ),
                  if (busy) const LinearProgressIndicator(),
                  if (failure != null)
                    Text(failure!, style: const TextStyle(color: Colors.red)),
                  if (result == null && !busy)
                    TextButton(
                      onPressed: load,
                      child: const Text('Load selected students'),
                    ),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final row in result?['items'] ?? [])
                          CheckboxListTile(
                            value: rowSelected(row['id']),
                            title: Text(row['name']),
                            subtitle: Text(
                              '${row['roll_number']} · ${row['department'] ?? ''}',
                            ),
                            onChanged: (yes) {
                              selectRow(row['id'], yes == true);
                              update(() {});
                            },
                          ),
                      ],
                    ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      TextButton(
                        onPressed: busy || page <= 1
                            ? null
                            : () {
                                page--;
                                load();
                              },
                        child: const Text('Previous'),
                      ),
                      Text('Page $page'),
                      TextButton(
                        onPressed:
                            busy ||
                                result == null ||
                                page * 50 >= (result['total'] as num)
                            ? null
                            : () {
                                page++;
                                load();
                              },
                        child: const Text('Next'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialog),
                child: const Text('Done'),
              ),
            ],
          );
        },
      ),
    );
  }
}

class DirectoryExportHistory extends StatefulWidget {
  const DirectoryExportHistory({super.key});
  @override
  State<DirectoryExportHistory> createState() => _DirectoryExportHistoryState();
}

class _DirectoryExportHistoryState extends State<DirectoryExportHistory> {
  List<dynamic>? jobs;
  String? error;
  Timer? refresh;
  bool loading = false;
  @override
  void initState() {
    super.initState();
    load();
    refresh = Timer.periodic(const Duration(seconds: 3), (_) {
      if (jobs?.any((job) => job['status'] == 'preparing') ?? false) load();
    });
  }

  @override
  void dispose() {
    refresh?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    if (loading) return;
    loading = true;
    try {
      final result = await api.request('$directoryApi/export-jobs');
      if (mounted) {
        setState(() {
          jobs = result['items'];
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      loading = false;
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Export history'),
    content: SizedBox(
      width: 650,
      height: 400,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Continue working while exports prepare. Your latest 10 exports are available for 24 hours. Access is checked again before download.',
          ),
          if (error != null)
            Text(error!, style: const TextStyle(color: Colors.red)),
          if (jobs == null) const LinearProgressIndicator(),
          Expanded(
            child: ListView(
              children: [
                if (jobs != null && jobs!.isEmpty)
                  const ListTile(
                    title: Text(
                      'No exports yet. Start one from the student directory.',
                    ),
                  ),
                for (final job in jobs ?? [])
                  ListTile(
                    title: Text(job['filename']),
                    subtitle: Text(
                      '${job['created_at']} · ${job['status']}${job['error'] == null ? '' : ' · ${job['error']}'}',
                    ),
                    trailing: job['status'] == 'preparing'
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(),
                          )
                        : job['status'] == 'ready'
                        ? IconButton(
                            tooltip: 'Download export',
                            icon: const Icon(Icons.download),
                            onPressed: () async {
                              try {
                                final bytes = await api.request(
                                  '$directoryApi/export-jobs/${job['id']}/download',
                                  responseType: ResponseType.bytes,
                                );
                                await saveDownload(
                                  List<int>.from(bytes),
                                  job['filename'],
                                );
                              } catch (e) {
                                if (mounted) {
                                  setState(() => error = errorText(e));
                                }
                              }
                            },
                          )
                        : null,
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: load, child: const Text('Refresh')),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}
