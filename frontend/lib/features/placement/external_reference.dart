part of '../../main.dart';

extension _ExternalReference on _PoolWorkspaceState {
  void externalFilter(String key, dynamic value) {
    updatePool(() {
      if (value == null || value == '') {
        filters.remove(key);
      } else {
        filters[key] = value;
      }
      page = 1;
    });
    load();
  }

  Future<void> externalAdd() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ExternalCandidateDialog(
        colleges: List<Map>.from(catalog['colleges'] ?? []),
      ),
    );
    if (saved == true) load();
  }

  Future<void> externalImport() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['xlsx', 'csv'],
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (bytes.length > 2000000) {
      if (mounted) toast(context, 'Choose a file no larger than 2 MB.');
      return;
    }
    await action(() async {
      final result = await api.request(
        '$poolRoot/external-import',
        method: 'POST',
        data: FormData.fromMap({
          'file': MultipartFile.fromBytes(bytes, filename: file.name),
        }),
      );
      if (mounted) {
        toast(context, 'Imported ${result['created']} external students.');
      }
    });
  }

  Future<void> externalTemplate() async {
    await action(() async {
      final bytes = await api.request(
        '$poolRoot/external-template',
        responseType: ResponseType.bytes,
      );
      await saveDownload(
        List<int>.from(bytes),
        'external-students-template.xlsx',
      );
    });
  }

  Widget externalSelect(
    String title,
    String key,
    Map<String, String> values, {
    Map<String, dynamic>? mappings,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: const TextStyle(fontSize: 12, color: crmMuted)),
      const SizedBox(height: 6),
      DropdownButtonFormField<String>(
        key: ValueKey('$key-${filters[key]}'),
        initialValue: values.containsKey('${filters[key] ?? ''}')
            ? '${filters[key] ?? ''}'
            : '',
        isExpanded: true,
        decoration: const InputDecoration(),
        items: values.entries
            .map(
              (e) => DropdownMenuItem(
                value: e.key,
                child: Text(
                  e.value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            )
            .toList(),
        onChanged: (value) => externalFilter(key, mappings?[value] ?? value),
      ),
    ],
  );
  Widget referenceExternal(
    BuildContext context,
    List<Map> items,
  ) => ReferenceWorkspaceFrame(
    child: LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 1120;
        final summary = Map<String, dynamic>.from(data?['summary'] ?? {});
        final total = (summary['total'] ?? data?['total'] ?? 0) as num;
        final courses = Map<String, dynamic>.from(data?['courses'] ?? {});
        final main = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: math.min(620, box.maxWidth - 36),
                  child: Row(
                    children: [
                      Container(
                        width: 56,
                        height: 56,
                        decoration: BoxDecoration(
                          color: const Color(0xFFE9F0FF),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Icon(
                          Icons.group_add,
                          color: crmAccent,
                          size: 30,
                        ),
                      ),
                      const SizedBox(width: 16),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'External Students',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'Manage external candidates separately from your college students with complete tracking.',
                              style: TextStyle(color: crmMuted, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (api.can('students.write'))
                      FilledButton.icon(
                        onPressed: busy ? null : externalAdd,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Add External Student'),
                      ),
                    if (api.can('students.write'))
                      OutlinedButton.icon(
                        onPressed: busy ? null : externalImport,
                        icon: const Icon(Icons.upload_outlined, size: 18),
                        label: const Text('Import'),
                      ),
                    PopupMenuButton<String>(
                      tooltip: 'External student actions',
                      onSelected: (value) =>
                          value == 'save' ? savedView(true) : load(),
                      itemBuilder: (_) => const [
                        PopupMenuItem(
                          value: 'save',
                          child: Text('Save current view'),
                        ),
                        PopupMenuItem(value: 'refresh', child: Text('Refresh')),
                      ],
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 20),
            ResponsiveKpiGrid(
              children: [
                referenceMetric(
                  'Total External Students',
                  '$total',
                  Icons.group_add,
                  crmAccent,
                  'Registered in system',
                ),
                referenceMetric(
                  'Eligible for Placement',
                  '${summary['eligible'] ?? 0}',
                  Icons.check_circle,
                  const Color(0xFF06B67D),
                  'Meet eligibility criteria',
                ),
                referenceMetric(
                  'Applied to Drives',
                  '${summary['applied'] ?? 0}',
                  Icons.work,
                  const Color(0xFF8849F8),
                  'Submitted applications',
                ),
                referenceMetric(
                  'Placed Students',
                  '${summary['placed'] ?? 0}',
                  Icons.person_outline,
                  const Color(0xFFFF9600),
                  'Successfully placed',
                ),
              ],
            ),
            const SizedBox(height: 14),
            referenceCard(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: math.min(470, box.maxWidth - 72),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.filter_alt_outlined, color: crmAccent),
                            SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Filters',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    'Use filters to find and manage external students',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: crmMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => savedView(false),
                            icon: const Icon(Icons.bookmark_outline, size: 17),
                            label: const Text('Saved Views'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () {
                              updatePool(() {
                                filters.clear();
                                search = '';
                                externalSearchController.clear();
                                page = 1;
                              });
                              load();
                            },
                            icon: const Icon(Icons.restart_alt, size: 17),
                            label: const Text('Reset Filters'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  LayoutBuilder(
                    builder: (context, bounds) {
                      final width = bounds.maxWidth >= 850
                          ? (bounds.maxWidth - 48) / 4
                          : bounds.maxWidth >= 550
                          ? (bounds.maxWidth - 16) / 2
                          : bounds.maxWidth;
                      final secondWidth = bounds.maxWidth >= 850
                          ? (bounds.maxWidth - 64) / 5
                          : width;
                      return Wrap(
                        spacing: 16,
                        runSpacing: 16,
                        children: [
                          SizedBox(
                            width: width,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Search',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: crmMuted,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                TextFormField(
                                  controller: externalSearchController,
                                  decoration: const InputDecoration(
                                    prefixIcon: Icon(Icons.search, size: 18),
                                    hintText:
                                        'Name, email, phone or college...',
                                  ),
                                  onChanged: (value) {
                                    debounce?.cancel();
                                    debounce = Timer(
                                      const Duration(milliseconds: 350),
                                      () {
                                        search = value;
                                        page = 1;
                                        load();
                                      },
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: externalSelect(
                              'Registration Status',
                              'review_status',
                              {
                                '': 'All Status',
                                'pending': 'Pending',
                                'approved': 'Approved',
                                'rejected': 'Rejected',
                              },
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: externalSelect(
                              'Eligibility Status',
                              'eligibility',
                              {
                                '': 'All Status',
                                'eligible': 'Eligible',
                                'ineligible': 'Not Eligible',
                              },
                            ),
                          ),
                          SizedBox(
                            width: width,
                            child: externalSelect('Course / Degree', 'degree', {
                              '': 'All Courses',
                              for (final key in courses.keys) key: key,
                            }),
                          ),
                          SizedBox(
                            width: secondWidth,
                            child: externalSelect(
                              'College / University',
                              'college_id',
                              {
                                '': 'All Colleges',
                                for (final c in catalog['colleges'] ?? [])
                                  '${c['id']}': '${c['name']}',
                              },
                            ),
                          ),
                          SizedBox(
                            width: secondWidth,
                            child: externalSelect(
                              'Year of Passing',
                              'graduation_year',
                              {
                                '': 'All Years',
                                for (final y in data?['years'] ?? [])
                                  '$y': '$y',
                              },
                            ),
                          ),
                          SizedBox(
                            width: secondWidth,
                            child: externalSelect(
                              'Applied to Drives',
                              'applied',
                              {
                                '': 'All',
                                'true': 'Applied',
                                'false': 'Not Applied',
                              },
                            ),
                          ),
                          SizedBox(
                            width: secondWidth,
                            child: externalSelect(
                              'Placement Status',
                              'placed',
                              {
                                '': 'All',
                                'true': 'Placed',
                                'false': 'Not Placed',
                              },
                            ),
                          ),
                          SizedBox(
                            width: secondWidth,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 20),
                              child: OutlinedButton.icon(
                                onPressed: academicRules,
                                icon: const Icon(Icons.tune, size: 17),
                                label: Text(
                                  'Academic rules (${filters.length})',
                                ),
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: advancedFilters,
                            icon: const Icon(
                              Icons.filter_alt_outlined,
                              size: 17,
                            ),
                            label: const Text('Other filters'),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            if (error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(error!, style: const TextStyle(color: Colors.red)),
              ),
            if (busy) const LinearProgressIndicator(),
            referenceCard(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final tab in [
                          ('All Students', ''),
                          ('Eligible', 'eligible'),
                          ('Applied', 'applied'),
                          ('Placed', 'placed'),
                          ('Not Eligible', 'ineligible'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: TextButton(
                              onPressed: () {
                                updatePool(() {
                                  filters.remove('eligibility');
                                  filters.remove('applied');
                                  filters.remove('stage');
                                  filters.remove('placed');
                                  if (tab.$2 == 'applied') {
                                    filters['applied'] = true;
                                  } else if (tab.$2 == 'placed') {
                                    filters['placed'] = true;
                                  } else if (tab.$2.isNotEmpty) {
                                    filters['eligibility'] = tab.$2;
                                  }
                                  page = 1;
                                });
                                load();
                              },
                              child: Text(
                                '${tab.$1} (${summary[tab.$2.isEmpty ? 'total' : tab.$2] ?? 0})',
                              ),
                            ),
                          ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 140,
                          child: DropdownButtonFormField<String>(
                            initialValue: externalGroup,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Group by',
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'college',
                                child: Text('College'),
                              ),
                              DropdownMenuItem(
                                value: 'course',
                                child: Text('Course'),
                              ),
                              DropdownMenuItem(
                                value: 'none',
                                child: Text('None'),
                              ),
                            ],
                            onChanged: (v) =>
                                updatePool(() => externalGroup = v!),
                          ),
                        ),
                        const SizedBox(width: 12),
                        IconButton(
                          tooltip: 'Table view',
                          onPressed: () => updatePool(() => view = 'table'),
                          icon: Icon(
                            Icons.table_chart_outlined,
                            color: view != 'cards' ? crmAccent : crmMuted,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Cards view',
                          onPressed: () => updatePool(() => view = 'cards'),
                          icon: Icon(
                            Icons.grid_view_outlined,
                            color: view == 'cards' ? crmAccent : crmMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (data == null && error == null)
                    const Padding(
                      padding: EdgeInsets.all(30),
                      child: LinearProgressIndicator(),
                    )
                  else if (items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(30),
                      child: Text('No external students match these filters.'),
                    )
                  else if (view == 'cards')
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final row in items)
                          SizedBox(
                            width: 300,
                            child: referenceCard(
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text('${row['full_name']}'),
                                subtitle: Text(
                                  '${row['college_name'] ?? ''}\n${listContactText(row)}',
                                ),
                                onTap: () => showProfile(row),
                              ),
                            ),
                          ),
                      ],
                    )
                  else
                    externalTable(items),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Showing ${items.isEmpty ? 0 : (page - 1) * 25 + 1} to ${math.min(page * 25, data?['total'] ?? 0)} of ${data?['total'] ?? 0} students',
                          style: const TextStyle(fontSize: 12, color: crmMuted),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Previous external students',
                        onPressed: page > 1
                            ? () {
                                updatePool(() => page--);
                                load();
                              }
                            : null,
                        icon: const Icon(Icons.chevron_left),
                      ),
                      Text('$page'),
                      IconButton(
                        tooltip: 'Next external students',
                        onPressed: page * 25 < (data?['total'] ?? 0)
                            ? () {
                                updatePool(() => page++);
                                load();
                              }
                            : null,
                        icon: const Icon(Icons.chevron_right),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
        final side = externalSide(summary, courses, total);
        return SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: main),
                    const SizedBox(width: 18),
                    SizedBox(width: 280, child: side),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [main, const SizedBox(height: 16), side],
                ),
        );
      },
    ),
  );
  Widget externalTable(List<Map> items) {
    final groups = <String, List<Map>>{};
    for (final row in items) {
      final key = externalGroup == 'none'
          ? ''
          : externalGroup == 'course'
          ? '${row['profile']?['degree'] ?? 'Not specified'}'
          : '${row['college_name'] ?? 'College'}';
      groups.putIfAbsent(key, () => []).add(row);
    }
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: box.maxWidth),
          child: DataTable(
            headingRowHeight: 42,
            dataRowMinHeight: 90,
            dataRowMaxHeight: 130,
            columnSpacing: 24,
            horizontalMargin: 12,
            headingRowColor: const WidgetStatePropertyAll(Color(0xFFF2F5FF)),
            columns: [
              DataColumn(
                label: Checkbox(
                  value: items.every(
                    (r) => externalSelection.contains(r['id']),
                  ),
                  onChanged: (v) => updatePool(() {
                    for (final r in items) {
                      if (v == true) {
                        externalSelection.add('${r['id']}');
                      } else {
                        externalSelection.remove(r['id']);
                      }
                    }
                  }),
                ),
              ),
              for (final title in [
                'Student',
                'College / University',
                'Course',
                'Year',
                'Status',
                'Drives Applied',
                'Actions',
              ])
                DataColumn(
                  label: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
            rows: [
              for (final group in groups.entries) ...[
                if (group.key.isNotEmpty)
                  DataRow(
                    color: const WidgetStatePropertyAll(Color(0xFFF7F9FF)),
                    cells: [
                      DataCell(
                        IconButton(
                          tooltip: 'Toggle ${group.key}',
                          onPressed: () => updatePool(() {
                            externalCollapsed.contains(group.key)
                                ? externalCollapsed.remove(group.key)
                                : externalCollapsed.add(group.key);
                          }),
                          icon: Icon(
                            externalCollapsed.contains(group.key)
                                ? Icons.chevron_right
                                : Icons.expand_more,
                            size: 18,
                          ),
                        ),
                      ),
                      DataCell(
                        Text(
                          '${group.key} (${group.value.length} students)',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      for (var i = 0; i < 6; i++)
                        const DataCell(SizedBox.shrink()),
                    ],
                  ),
                if (!externalCollapsed.contains(group.key))
                  for (final row in group.value)
                    DataRow(
                      cells: [
                        DataCell(
                          Checkbox(
                            value: externalSelection.contains(row['id']),
                            onChanged: (v) => updatePool(() {
                              v == true
                                  ? externalSelection.add('${row['id']}')
                                  : externalSelection.remove(row['id']);
                            }),
                          ),
                        ),
                        DataCell(
                          SizedBox(
                            width: 220,
                            child: InkWell(
                              onTap: () => showProfile(row),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    radius: 18,
                                    backgroundColor: const Color(0xFFE6F1FF),
                                    child: Text(
                                      '${row['full_name']}'
                                          .split(' ')
                                          .take(2)
                                          .map((s) => s.isEmpty ? '' : s[0])
                                          .join(),
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: crmAccent,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '${row['full_name']}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          '${row['email'] ?? '—'}\nMobile: ${row['mobile'] ?? '—'}',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: crmMuted,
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
                        DataCell(
                          SizedBox(
                            width: 160,
                            child: Text(
                              '${row['college_name'] ?? '—'}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            '${row['profile']?['degree'] ?? '—'}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        DataCell(
                          Text(
                            '${row['profile']?['graduation_year'] ?? '—'}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        DataCell(
                          crmBadge(
                            row['placed'] == true
                                ? 'Placed'
                                : row['eligibility_status'] == 'ineligible'
                                ? 'Not Eligible'
                                : fieldLabel(
                                    '${row['review_status'] ?? 'pending'}',
                                  ),
                            color: row['placed'] == true
                                ? const Color(0xFF00A976)
                                : row['eligibility_status'] == 'ineligible'
                                ? const Color(0xFFEF345A)
                                : const Color(0xFFF29A00),
                          ),
                        ),
                        DataCell(
                          Text(
                            '${row['applications_count'] ?? 0}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                        DataCell(
                          PopupMenuButton<String>(
                            tooltip: 'External student actions',
                            onSelected: (_) => showProfile(row),
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'profile',
                                child: Text('View student profile'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget externalSide(Map summary, Map courses, num total) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      referenceCard(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Student Overview',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                SizedBox(
                  width: 105,
                  height: 105,
                  child: CustomPaint(
                    painter: _ExternalDonut(
                      total: total.toDouble(),
                      eligible: (summary['eligible'] ?? 0).toDouble(),
                      ineligible: (summary['ineligible'] ?? 0).toDouble(),
                    ),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$total',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const Text(
                            'Total',
                            style: TextStyle(fontSize: 12, color: crmMuted),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final entry in [
                        ('Eligible', 'eligible', const Color(0xFF32CAA0)),
                        ('Not Eligible', 'ineligible', const Color(0xFFFFA34B)),
                        ('Placed', 'placed', crmAccent),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Row(
                            children: [
                              Icon(Icons.circle, color: entry.$3, size: 8),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  entry.$1,
                                  style: const TextStyle(fontSize: 10),
                                ),
                              ),
                              Text(
                                '${summary[entry.$2] ?? 0}',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      referenceCard(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Students by Course',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 18),
            for (final e in courses.entries.take(6))
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Row(
                  children: [
                    SizedBox(
                      width: 90,
                      child: Text(
                        '${e.key}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    Expanded(
                      child: LinearProgressIndicator(
                        value: total == 0 ? 0 : (e.value as num) / total,
                        color: [
                          crmAccent,
                          const Color(0xFF9D67FA),
                          const Color(0xFF21BFB4),
                        ][courses.keys.toList().indexOf(e.key) % 3],
                        minHeight: 12,
                        borderRadius: BorderRadius.circular(3),
                        backgroundColor: const Color(0xFFEEF3FF),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text('${e.value}', style: const TextStyle(fontSize: 12)),
                  ],
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      referenceCard(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Quick Actions',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            if (api.can('students.write')) ...[
              externalQuick(
                'Add External Student',
                'Register a new candidate',
                Icons.group_add,
                externalAdd,
              ),
              externalQuick(
                'Import from Excel',
                'Bulk import students',
                Icons.upload_file,
                externalImport,
              ),
              externalQuick(
                'Download Template',
                'Get Excel template',
                Icons.download,
                externalTemplate,
              ),
            ],
            externalQuick(
              'Manage Eligibility',
              'Set eligibility criteria',
              Icons.verified_outlined,
              () => context.go('/criteria'),
            ),
          ],
        ),
      ),
      if (externalTip) ...[
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0xFFF0EBFF),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.lightbulb_outline,
                    color: Color(0xFF873CFF),
                    size: 19,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Tip',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF873CFF),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Dismiss tip',
                    onPressed: () => updatePool(() => externalTip = false),
                    icon: const Icon(Icons.close, size: 16),
                  ),
                ],
              ),
              const Text(
                'External students are tracked separately from your college students and do not affect internal placement statistics.',
                style: TextStyle(fontSize: 12, color: crmMuted, height: 1.6),
              ),
            ],
          ),
        ),
      ],
    ],
  );
  Widget externalQuick(
    String title,
    String subtitle,
    IconData icon,
    VoidCallback callback,
  ) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(icon, color: crmAccent),
    title: Text(
      title,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
    ),
    subtitle: Text(
      subtitle,
      style: const TextStyle(fontSize: 11, color: crmMuted),
    ),
    trailing: const Icon(Icons.chevron_right, size: 16),
    onTap: callback,
  );
}

class _ExternalDonut extends CustomPainter {
  final double total, eligible, ineligible;
  _ExternalDonut({
    required this.total,
    required this.eligible,
    required this.ineligible,
  });
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(7, 7, size.width - 14, size.height - 14);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..color = const Color(0xFFE6EBF5);
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi, false, paint);
    paint.color = const Color(0xFFFFA64E);
    canvas.drawArc(
      rect,
      -math.pi / 2 + (total <= 0 ? 0 : 2 * math.pi * eligible / total),
      total <= 0 ? 0 : 2 * math.pi * ineligible / total,
      false,
      paint,
    );
    paint.color = const Color(0xFF32CAA0);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      total <= 0 ? 0 : 2 * math.pi * eligible / total,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_ExternalDonut old) =>
      old.total != total ||
      old.eligible != eligible ||
      old.ineligible != ineligible;
}

class _ExternalCandidateDialog extends StatefulWidget {
  final List<Map> colleges;
  const _ExternalCandidateDialog({required this.colleges});
  @override
  State<_ExternalCandidateDialog> createState() =>
      _ExternalCandidateDialogState();
}

class _ExternalCandidateDialogState extends State<_ExternalCandidateDialog> {
  final form = GlobalKey<FormState>();
  final fields = {
    for (final key in [
      'full_name',
      'email',
      'mobile',
      'degree',
      'branch',
      'graduation_year',
      'cgpa',
      'tenth',
      'twelfth',
      'diploma',
      'department',
      'batch',
      'current_semester',
      'active_backlogs',
      'historical_backlogs',
      for (var n = 1; n <= 20; n++) ...[
        'semester_${n}_sgpa',
        'semester_${n}_cgpa',
      ],
    ])
      key: TextEditingController(),
  };
  String? college, error;
  bool busy = false;
  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      await api.request(
        '$poolRoot/external-candidates',
        method: 'POST',
        data: {
          'full_name': fields['full_name']!.text,
          'email': fields['email']!.text,
          'mobile': fields['mobile']!.text,
          'college_id': college,
          'profile': {
            'degree': fields['degree']!.text,
            'branch': fields['branch']!.text,
            'department': fields['department']!.text,
            'batch': fields['batch']!.text,
            for (final key in [
              'tenth',
              'twelfth',
              'diploma',
              'current_semester',
              'active_backlogs',
              'historical_backlogs',
            ])
              if (fields[key]!.text.isNotEmpty)
                key: num.parse(fields[key]!.text),
            'semesters': {
              for (var n = 1; n <= 20; n++)
                if (fields['semester_${n}_sgpa']!.text.isNotEmpty ||
                    fields['semester_${n}_cgpa']!.text.isNotEmpty)
                  '$n': {
                    for (final metric in ['sgpa', 'cgpa'])
                      if (fields['semester_${n}_$metric']!.text.isNotEmpty)
                        metric: num.parse(
                          fields['semester_${n}_$metric']!.text,
                        ),
                  },
            },
            if (fields['graduation_year']!.text.isNotEmpty)
              'graduation_year': int.tryParse(fields['graduation_year']!.text),
            if (fields['cgpa']!.text.isNotEmpty)
              'cgpa': num.tryParse(fields['cgpa']!.text),
          },
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add External Student'),
    content: SizedBox(
      width: 560,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'College / University *',
                ),
                items: [
                  for (final c in widget.colleges)
                    DropdownMenuItem(
                      value: '${c['id']}',
                      child: Text(
                        '${c['name']}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => college = v,
                validator: (v) => v == null ? 'Choose a college' : null,
              ),
              const SizedBox(height: 16),
              for (final entry in fields.entries.where(
                (e) => !e.key.startsWith('semester_'),
              ))
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: TextFormField(
                    controller: entry.value,
                    decoration: InputDecoration(
                      labelText:
                          fieldLabel(entry.key) +
                          (entry.key == 'full_name' || entry.key == 'email'
                              ? ' *'
                              : ''),
                    ),
                    validator: (v) {
                      if (['full_name', 'email'].contains(entry.key) &&
                          (v ?? '').trim().isEmpty) {
                        return 'Required';
                      }
                      if (entry.key == 'email' &&
                          !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                              .hasMatch(v ?? '')) {
                        return 'Enter a valid email';
                      }
                      if (v != null &&
                          v.trim().isNotEmpty &&
                          [
                            'cgpa',
                            'tenth',
                            'twelfth',
                            'diploma',
                            'graduation_year',
                            'current_semester',
                            'active_backlogs',
                            'historical_backlogs',
                          ].contains(entry.key)) {
                        final number = num.tryParse(v);
                        final maximum =
                            ['tenth', 'twelfth', 'diploma'].contains(entry.key)
                            ? 100
                            : entry.key == 'cgpa'
                            ? 10
                            : entry.key == 'current_semester'
                            ? 20
                            : entry.key == 'graduation_year'
                            ? 2100
                            : 100;
                        if (number == null ||
                            !number.isFinite ||
                            number < 0 ||
                            number > maximum) {
                          return 'Enter a number from 0 to $maximum';
                        }
                      }
                      return null;
                    },
                  ),
                ),
              ExpansionTile(
                title: const Text('Semester-wise academic results'),
                subtitle: const Text('SGPA and cumulative CGPA · 0–10'),
                children: [
                  for (var n = 1; n <= 20; n++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          for (final metric in ['sgpa', 'cgpa'])
                            SizedBox(
                              width: 220,
                              child: TextFormField(
                                controller: fields['semester_${n}_$metric'],
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                decoration: InputDecoration(
                                  labelText:
                                      'Semester $n · ${metric.toUpperCase()}',
                                ),
                                validator: (v) {
                                  if (v == null || v.trim().isEmpty) {
                                    return null;
                                  }
                                  final value = num.tryParse(v);
                                  return value == null ||
                                          !value.isFinite ||
                                          value < 0 ||
                                          value > 10
                                      ? 'Enter a value from 0 to 10'
                                      : null;
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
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
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: busy ? null : save,
        child: Text(busy ? 'Saving...' : 'Add Student'),
      ),
    ],
  );
}
