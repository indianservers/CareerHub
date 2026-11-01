part of '../../main.dart';

class DirectoryPage extends StatefulWidget {
  final bool student;
  const DirectoryPage({super.key, required this.student});
  @override
  State<DirectoryPage> createState() => _DirectoryPageState();
}

class _DirectoryPageState extends State<DirectoryPage> {
  String search = '', department = '', batch = '', status = '';
  Map<String, dynamic>? academicFilters;
  String minCgpa = '', maxBacklogs = '', verification = '', sort = 'full_name';
  final selected = <String>{};
  bool showDepartment = true, showStatus = true;
  int page = 1;
  final searchController = TextEditingController();
  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  final busyRows = <String>{};

  Future<void> studentAction(
    dynamic row,
    String action,
    dynamic catalog,
    VoidCallback reload,
  ) async {
    final id = '${row['id']}';
    if (busyRows.contains(id)) return;
    setState(() => busyRows.add(id));
    try {
      if (action == 'edit') {
        final current = await api.request('/v1/students/$id');
        if (!mounted) return;
        final saved = await showEditor(
          context,
          'Edit ${row['full_name']}',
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
        if (saved && mounted) reload();
      } else if (action == 'message') {
        final templates = await api.request('$communicationRoot/templates');
        if (!mounted) return;
        await composeStudentMessage(
          context,
          templates,
          studentId: id,
          studentName: row['full_name'],
        );
      } else if (action == 'export') {
        final bytes = await api.request(
          '/export/students',
          query: {'ids': id, 'format': 'xlsx'},
          responseType: ResponseType.bytes,
        );
        await saveDownload(List<int>.from(bytes), 'student-$id.xlsx');
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => busyRows.remove(id));
    }
  }

  Widget studentActions(dynamic row, dynamic catalog, VoidCallback reload) {
    final busy = busyRows.contains('${row['id']}');
    Widget button(String label, IconData icon, VoidCallback run, Color color) =>
        IconButton(
          tooltip: '$label ${row['full_name']}',
          onPressed: busy ? null : run,
          icon: Icon(icon, size: 16),
          style: IconButton.styleFrom(
            foregroundColor: color,
            backgroundColor: color.withValues(alpha: 0.07),
            minimumSize: const Size(32, 32),
            maximumSize: const Size(32, 32),
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        );
    return Wrap(
      spacing: 5,
      runSpacing: 5,
      children: [
        button(
          'View',
          Icons.visibility_outlined,
          () => context.go('$root/${row['id']}'),
          blue,
        ),
        if (api.can('students.write'))
          button(
            'Edit',
            Icons.edit_outlined,
            () => studentAction(row, 'edit', catalog, reload),
            const Color(0xFF5865C5),
          ),
        if (api.can('companies.read') && api.can('companies.write'))
          button(
            'Message',
            Icons.chat_bubble_outline,
            () => studentAction(row, 'message', catalog, reload),
            const Color(0xFF087F8C),
          ),
        button(
          'Documents for',
          Icons.folder_open_outlined,
          () => context.go('$root/${row['id']}?section=documents'),
          const Color(0xFF956516),
        ),
        if (api.can('reports.read'))
          button(
            'Export',
            Icons.download_outlined,
            () => studentAction(row, 'export', catalog, reload),
            const Color(0xFF52647A),
          ),
      ],
    );
  }

  String get root => widget.student ? '/students' : '/companies';
  @override
  Widget build(BuildContext context) => Remote(
    path: '/catalog',
    builder: (catalog, _) => Remote(
      path:
          '$root?${Uri(queryParameters: {'q': search, if (widget.student) 'page': '$page', if (widget.student) 'sort': sort, if (department.isNotEmpty) 'department_id': department, if (batch.isNotEmpty) 'batch_id': batch, if (status.isNotEmpty) 'status': status, if (minCgpa.isNotEmpty) 'min_cgpa': minCgpa, if (maxBacklogs.isNotEmpty) 'max_backlogs': maxBacklogs, if (verification.isNotEmpty) 'verification': verification, if (academicFilters != null) 'academic_filters': jsonEncode(academicFilters)}).query}',
      builder: (data, reload) {
        final rows = data['items'] as List;
        return PageContent(
          children: [
            Heading(
              widget.student ? 'Student directory' : 'Company relationships',
              widget.student
                  ? 'Manage every student’s academic and career journey.'
                  : 'Build a lasting network of hiring partners.',
              action:
                  api.can(widget.student ? 'students.write' : 'companies.write')
                  ? FilledButton.icon(
                      onPressed: () async {
                        if (widget.student) {
                          context.go('/students/add');
                          return;
                        }
                        if (await showEditor(
                          context,
                          widget.student ? 'Add student' : 'Add company',
                          widget.student
                              ? studentFields(catalog)
                              : companyFields,
                          {},
                          (values) =>
                              api.request(root, method: 'POST', data: values),
                        )) {
                          reload();
                        }
                      },
                      icon: const Icon(Icons.add, size: 18),
                      label: Text(
                        widget.student ? 'Add student' : 'Add company',
                      ),
                    )
                  : null,
            ),
            if (widget.student)
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () async {
                        final result = await showAcademicFilters(
                          context,
                          academicFilters,
                          count: (expression, token) async {
                            final response = await api.request(
                              '/students',
                              query: {
                                'q': search,
                                'size': 1,
                                if (department.isNotEmpty)
                                  'department_id': department,
                                if (batch.isNotEmpty) 'batch_id': batch,
                                if (status.isNotEmpty) 'status': status,
                                'academic_filters': jsonEncode(expression),
                              },
                              cancelToken: token,
                            );
                            return response['total'];
                          },
                        );
                        if (result != null) {
                          setState(() {
                            academicFilters = result;
                            minCgpa = maxBacklogs = verification = '';
                            page = 1;
                            selected.clear();
                          });
                        }
                      },
                      icon: const Icon(Icons.tune, size: 16),
                      label: Text(
                        academicRuleCount(academicFilters) > 0
                            ? academicRuleSummary(academicFilters)
                            : 'Academic filters',
                      ),
                    ),
                    OutlinedButton(
                      onPressed: () async {
                        await showEditor(
                          context,
                          'Save search',
                          const [
                            FieldSpec('name', 'Search name', required: true),
                          ],
                          {},
                          (values) => api.request(
                            '/filter-presets',
                            method: 'POST',
                            data: {
                              'name': values['name'],
                              'filters': {
                                'q': search,
                                'department_id': department,
                                'batch_id': batch,
                                'min_cgpa': minCgpa,
                                'max_backlogs': maxBacklogs,
                                'verification': verification,
                                if (academicFilters != null)
                                  'academic_filters': academicFilters,
                              },
                            },
                          ),
                        );
                      },
                      child: const Text('Save search'),
                    ),
                    OutlinedButton(
                      onPressed: () async {
                        try {
                          final presets =
                              await api.request('/filter-presets') as List;
                          if (!context.mounted) {
                            return;
                          }
                          await showDialog(
                            context: context,
                            builder: (c) => SimpleDialog(
                              title: const Text('Saved searches'),
                              children: presets.isEmpty
                                  ? [
                                      const Padding(
                                        padding: EdgeInsets.all(20),
                                        child: Text('No saved searches yet.'),
                                      ),
                                    ]
                                  : presets
                                        .map<Widget>(
                                          (p) => SimpleDialogOption(
                                            child: Text(p['name']),
                                            onPressed: () {
                                              final f = p['filters'];
                                              setState(() {
                                                search = f['q'] ?? '';
                                                searchController.text = search;
                                                department =
                                                    f['department_id'] ?? '';
                                                batch = f['batch_id'] ?? '';
                                                minCgpa = f['min_cgpa'] ?? '';
                                                maxBacklogs =
                                                    f['max_backlogs'] ?? '';
                                                verification =
                                                    f['verification'] ?? '';
                                                academicFilters =
                                                    academicExpression(
                                                      f['academic_filters'],
                                                    );
                                                page = 1;
                                              });
                                              Navigator.pop(c);
                                            },
                                          ),
                                        )
                                        .toList(),
                            ),
                          );
                        } catch (e) {
                          if (context.mounted) {
                            toast(context, errorText(e));
                          }
                        }
                      },
                      child: const Text('Saved searches'),
                    ),
                    PopupMenuButton<String>(
                      tooltip: 'Visible columns',
                      onSelected: (v) => setState(() {
                        if (v == 'department') {
                          showDepartment = !showDepartment;
                        } else {
                          showStatus = !showStatus;
                        }
                      }),
                      itemBuilder: (_) => [
                        CheckedPopupMenuItem(
                          value: 'department',
                          checked: showDepartment,
                          child: const Text('Department'),
                        ),
                        CheckedPopupMenuItem(
                          value: 'status',
                          checked: showStatus,
                          child: const Text('Status'),
                        ),
                      ],
                      child: const Padding(
                        padding: EdgeInsets.all(12),
                        child: Icon(Icons.view_column_outlined, size: 20),
                      ),
                    ),
                    if (selected.isNotEmpty)
                      FilledButton.icon(
                        onPressed: () async {
                          try {
                            final bytes = await api.request(
                              '/export/students',
                              query: {
                                'ids': selected.join(','),
                                'format': 'xlsx',
                              },
                              responseType: ResponseType.bytes,
                            );
                            saveDownload(
                              List<int>.from(bytes),
                              'selected-students.xlsx',
                            );
                          } catch (e) {
                            if (context.mounted) {
                              toast(context, errorText(e));
                            }
                          }
                        },
                        icon: const Icon(Icons.download, size: 16),
                        label: Text('Export ${selected.length} selected'),
                      ),
                    TextButton(
                      onPressed: () => setState(() {
                        search = department = batch = status = minCgpa =
                            maxBacklogs = verification = '';
                        academicFilters = null;
                        searchController.clear();
                        selected.clear();
                        page = 1;
                      }),
                      child: const Text('Clear filters'),
                    ),
                  ],
                ),
              ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Wrap(
                      spacing: 14,
                      runSpacing: 14,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 320,
                          child: TextField(
                            controller: searchController,
                            decoration: InputDecoration(
                              labelText: 'Search records',
                              prefixIcon: const Icon(Icons.search, size: 20),
                              hintText: widget.student
                                  ? 'Name, roll or registration number'
                                  : 'Search company names',
                              suffixIcon: IconButton(
                                tooltip: 'Search',
                                onPressed: () => setState(() {
                                  search = searchController.text;
                                  page = 1;
                                }),
                                icon: const Icon(Icons.arrow_forward, size: 18),
                              ),
                            ),
                            onSubmitted: (v) => setState(() {
                              search = v;
                              page = 1;
                            }),
                          ),
                        ),
                        if (widget.student)
                          SizedBox(
                            width: 190,
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              key: ValueKey('department:$department'),
                              initialValue: department,
                              decoration: const InputDecoration(
                                labelText: 'Department',
                              ),
                              items: [
                                const DropdownMenuItem(
                                  value: '',
                                  child: Text('All departments'),
                                ),
                                ...(catalog['departments'] as List).map(
                                  (x) => DropdownMenuItem(
                                    value: x['id'] as String,
                                    child: Text(x['code']),
                                  ),
                                ),
                              ],
                              onChanged: (v) => setState(() {
                                department = v!;
                                page = 1;
                              }),
                            ),
                          ),
                        if (widget.student)
                          SizedBox(
                            width: 170,
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              key: ValueKey('batch:$batch'),
                              initialValue: batch,
                              decoration: const InputDecoration(
                                labelText: 'Batch',
                              ),
                              items: [
                                const DropdownMenuItem(
                                  value: '',
                                  child: Text('All batches'),
                                ),
                                ...(catalog['batches'] as List).map(
                                  (x) => DropdownMenuItem(
                                    value: x['id'] as String,
                                    child: Text(x['name']),
                                  ),
                                ),
                              ],
                              onChanged: (v) => setState(() {
                                batch = v!;
                                page = 1;
                              }),
                            ),
                          ),
                        if (!widget.student)
                          SizedBox(
                            width: 180,
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              initialValue: status,
                              decoration: const InputDecoration(
                                labelText: 'Relationship',
                              ),
                              items:
                                  [
                                        '',
                                        'prospect',
                                        'contacted',
                                        'interested',
                                        'confirmed',
                                        'active',
                                        'completed',
                                        'archived',
                                      ]
                                      .map(
                                        (v) => DropdownMenuItem(
                                          value: v,
                                          child: Text(
                                            v.isEmpty ? 'All statuses' : v,
                                          ),
                                        ),
                                      )
                                      .toList(),
                              onChanged: (v) => setState(() => status = v!),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 22),
                    if (rows.isEmpty)
                      Empty(
                        widget.student
                            ? 'No students found'
                            : 'No companies found',
                        search.isEmpty
                            ? 'Add your first record to get started.'
                            : 'Try another search or filter.',
                      ),
                    if (rows.isNotEmpty)
                      LayoutBuilder(
                        builder: (_, box) {
                          if (box.maxWidth < 850) {
                            return Column(
                              children: rows
                                  .map<Widget>(
                                    (r) => ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      leading: CircleAvatar(
                                        child: Text(
                                          (r[widget.student
                                                  ? 'full_name'
                                                  : 'name']
                                              as String)[0],
                                        ),
                                      ),
                                      title: Text(
                                        r[widget.student
                                            ? 'full_name'
                                            : 'name'],
                                      ),
                                      subtitle: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            r[widget.student
                                                ? 'roll_number'
                                                : 'industry'],
                                          ),
                                          if (widget.student)
                                            ListContactDetails(r),
                                          if (widget.student)
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                top: 10,
                                                bottom: 8,
                                              ),
                                              child: studentActions(
                                                r,
                                                catalog,
                                                reload,
                                              ),
                                            ),
                                        ],
                                      ),
                                      trailing: const Icon(Icons.chevron_right),
                                      onTap: () =>
                                          context.go('$root/${r['id']}'),
                                    ),
                                  )
                                  .toList(),
                            );
                          }
                          return SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: SizedBox(
                              width: box.maxWidth < 1450 ? 1450 : box.maxWidth,
                              child: DataTable(
                                dataRowMinHeight: 64,
                                dataRowMaxHeight: 76,
                                headingRowColor: const WidgetStatePropertyAll(
                                  Color(0xFFF5F7FC),
                                ),
                                horizontalMargin: 16,
                                columnSpacing: 24,
                                sortColumnIndex: widget.student
                                    ? (sort.contains('roll_number') ? 1 : 0)
                                    : null,
                                sortAscending: !sort.startsWith('-'),
                                columns: widget.student
                                    ? [
                                        DataColumn(
                                          label: const Text('Student'),
                                          onSort: (_, ascending) => setState(
                                            () => sort = ascending
                                                ? 'full_name'
                                                : '-full_name',
                                          ),
                                        ),
                                        DataColumn(
                                          label: const Text('Roll number'),
                                          onSort: (_, ascending) => setState(
                                            () => sort = ascending
                                                ? 'roll_number'
                                                : '-roll_number',
                                          ),
                                        ),
                                        const DataColumn(label: Text('Email')),
                                        const DataColumn(label: Text('Mobile')),
                                        if (showDepartment)
                                          const DataColumn(
                                            label: Text('Department'),
                                          ),
                                        if (showStatus)
                                          const DataColumn(
                                            label: Text('Status'),
                                          ),
                                        const DataColumn(
                                          label: Text('Actions'),
                                        ),
                                      ]
                                    : const [
                                        DataColumn(label: Text('Company')),
                                        DataColumn(label: Text('Industry')),
                                        DataColumn(label: Text('Relationship')),
                                        DataColumn(label: Text('')),
                                      ],
                                rows: rows
                                    .map<DataRow>(
                                      (r) => DataRow(
                                        selected: selected.contains(r['id']),
                                        onSelectChanged: widget.student
                                            ? (value) => setState(() {
                                                value == true
                                                    ? selected.add(r['id'])
                                                    : selected.remove(r['id']);
                                              })
                                            : null,
                                        cells: [
                                          DataCell(
                                            SizedBox(
                                              width: 170,
                                              child: Text(
                                                r[widget.student
                                                    ? 'full_name'
                                                    : 'name'],
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                          ),
                                          if (widget.student)
                                            DataCell(Text(r['roll_number'])),
                                          if (widget.student) ...[
                                            DataCell(
                                              SelectableText(
                                                '${r['email'] ?? '—'}',
                                              ),
                                            ),
                                            DataCell(
                                              SelectableText(
                                                '${r['phone'] ?? '—'}',
                                              ),
                                            ),
                                          ],
                                          if (!widget.student || showDepartment)
                                            DataCell(
                                              Text(
                                                widget.student
                                                    ? ((catalog['departments']
                                                                  as List)
                                                              .where(
                                                                (x) =>
                                                                    x['id'] ==
                                                                    r['department_id'],
                                                              )
                                                              .firstOrNull?['code'] ??
                                                          'Unassigned')
                                                    : (r['industry'].isEmpty
                                                          ? '—'
                                                          : r['industry']),
                                              ),
                                            ),
                                          if (!widget.student || showStatus)
                                            DataCell(
                                              Status(
                                                r['student_status'] ??
                                                    r['status'] ??
                                                    'active',
                                              ),
                                            ),
                                          DataCell(
                                            widget.student
                                                ? studentActions(
                                                    r,
                                                    catalog,
                                                    reload,
                                                  )
                                                : TextButton(
                                                    onPressed: () => context.go(
                                                      '$root/${r['id']}',
                                                    ),
                                                    child: const Text('View →'),
                                                  ),
                                          ),
                                        ],
                                      ),
                                    )
                                    .toList(),
                              ),
                            ),
                          );
                        },
                      ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.student
                                ? '${data['total']} students · Page $page'
                                : '${rows.length} companies',
                            style: const TextStyle(color: muted, fontSize: 12),
                          ),
                        ),
                        if (widget.student) ...[
                          IconButton(
                            tooltip: 'Previous page',
                            onPressed: page > 1
                                ? () => setState(() => page--)
                                : null,
                            icon: const Icon(Icons.chevron_left),
                          ),
                          IconButton(
                            tooltip: 'Next page',
                            onPressed: page * 20 < data['total']
                                ? () => setState(() => page++)
                                : null,
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}
