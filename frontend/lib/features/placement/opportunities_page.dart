part of '../../main.dart';

DateTime? opportunityDeadline(dynamic item) {
  final end = DateTime.tryParse('${item['drive']['application_end']}');
  final role = DateTime.tryParse('${item['opening']?['application_deadline']}');
  return end == null
      ? role
      : role != null && role.isBefore(end)
      ? role
      : end;
}

String? eligibilityProfileSection(dynamic detail) {
  final hint = jsonEncode(detail).toLowerCase();
  if (hint.contains('document') || hint.contains('resume')) return 'documents';
  if (hint.contains('cgpa') ||
      hint.contains('backlog') ||
      hint.contains('academic') ||
      hint.contains('percentage') ||
      hint.contains('degree')) {
    return 'academic-overview';
  }
  if (hint.contains('skill')) return 'skills';
  if (hint.contains('verification') || hint.contains('profile')) {
    return 'overview';
  }
  return null;
}

String? opportunityApplicationBlockReason(
  dynamic item, {
  required DateTime now,
  bool submitting = false,
}) {
  if (submitting) return 'Your application is being submitted. Please wait.';
  if (item['application_status'] != null) {
    return 'You already applied for this role. Check Applications for updates.';
  }
  final drive = item['drive'];
  if (!['published', 'applications_open'].contains(drive['status'])) {
    return 'Applications are not open. Drive status: ${fieldLabel(drive['status'] ?? 'unknown')}.';
  }
  final start = DateTime.tryParse('${drive['application_start']}');
  final end = DateTime.tryParse('${drive['application_end']}');
  final roleDeadline = DateTime.tryParse(
    '${item['opening']?['application_deadline']}',
  );
  if (start == null || end == null) {
    return 'Application dates are unavailable. Contact the placement office.';
  }
  final deadline = roleDeadline != null && roleDeadline.isBefore(end)
      ? roleDeadline
      : end;
  if (now.isAfter(deadline)) {
    return 'The application deadline has passed (${localTime(deadline)}).';
  }
  if (now.isBefore(start)) {
    return 'Applications have not opened yet. You can apply from ${localTime(start)} (local time).';
  }
  if (item['eligibility']?['outcome'] == 'pending') {
    return 'Your eligibility is pending verification. Review the eligibility details or contact the placement office.';
  }
  if (item['eligibility']?['outcome'] != 'eligible') {
    return 'You do not meet the eligibility requirements. Review the eligibility details.';
  }
  return null;
}

class OpportunitiesPage extends StatefulWidget {
  const OpportunitiesPage({super.key});
  @override
  State<OpportunitiesPage> createState() => _OpportunitiesPageState();
}

class _OpportunitiesPageState extends State<OpportunitiesPage>
    with StudentLiveRefresh<OpportunitiesPage> {
  @override
  void refreshStudentData() {
    if (mounted && !loading && submitting.isEmpty) load();
  }

  static const ink = Color(0xFF102344),
      accent = Color(0xFF155DFC),
      line = Color(0xFFE3EAF5);
  int page = 1, requestVersion = 0;
  String view = 'all',
      query = '',
      company = '',
      location = '',
      mode = '',
      status = '',
      presentation = 'list';
  final submitting = <String>{}, expanded = <String>{};
  final search = TextEditingController();
  Timer? debounce;
  dynamic data;
  bool loading = true, initializedExpansion = false;
  String? error;
  List<dynamic> get items => data?['items'] as List? ?? [];
  @override
  void initState() {
    super.initState();
    startStudentRefresh();
    load();
  }

  @override
  void dispose() {
    debounce?.cancel();
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final version = ++requestVersion;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final result = await api.request(
        '$operationsRoot/opportunities',
        query: {
          'page': page,
          'view': view,
          'q': query,
          if (company.isNotEmpty) 'company_id': company,
          if (location.isNotEmpty) 'location': location,
          if (mode.isNotEmpty) 'mode': mode,
          if (status.isNotEmpty) 'status': status,
        },
      );
      if (!mounted || version != requestVersion) return;
      setState(() {
        data = result;
        scheduleStudentBoundary(
          items.expand(
            (item) => [
              item['drive']['application_start'],
              opportunityDeadline(item),
            ],
          ),
        );
        if (!initializedExpansion && items.isNotEmpty) {
          expanded.add('${items.first['job_role']['id']}');
          initializedExpansion = true;
        }
      });
    } catch (e) {
      if (mounted && version == requestVersion) {
        setState(() => error = errorText(e));
      }
    } finally {
      if (mounted && version == requestVersion) setState(() => loading = false);
    }
  }

  void filter(VoidCallback change) {
    setState(() {
      change();
      page = 1;
    });
    load();
  }

  String window(dynamic item) {
    if (item['opportunity_status'] != null) {
      return '${item['opportunity_status']}';
    }
    final drive = item['drive'];
    final start = DateTime.tryParse('${drive['application_start']}');
    final end = opportunityDeadline(item);
    if (['published', 'applications_open'].contains(drive['status'])) {
      if (start != null && start.isAfter(DateTime.now())) return 'upcoming';
      if (end != null && end.isAfter(DateTime.now())) return 'active';
    }
    return 'closed';
  }

  Color stateColor(String value) => switch (value) {
    'active' || 'eligible' => const Color(0xFF079669),
    'upcoming' || 'pending' => accent,
    _ => const Color(0xFF617393),
  };
  Widget badge(String value) {
    final color = stateColor(value);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        fieldLabel(value),
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
    );
  }

  List<String> skills(dynamic item) => List<String>.from(
    item['opening']?['requirements']?['required_skills'] ?? [],
  );
  Widget skillTags(dynamic item) => Wrap(
    spacing: 5,
    runSpacing: 4,
    children: [
      for (final skill in skills(item).take(4))
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          decoration: BoxDecoration(
            color: const Color(0xFFEDF3FF),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            skill,
            style: const TextStyle(color: Color(0xFF355485), fontSize: 11),
          ),
        ),
      if (skills(item).length > 4)
        Tooltip(
          message: skills(item).skip(4).join(', '),
          child: Text(
            '+${skills(item).length - 4}',
            style: const TextStyle(fontSize: 11, color: accent),
          ),
        ),
    ],
  );
  Widget kpis(double width) {
    final entries = <(String, String, IconData, Color)>[
      ('Total Opportunities', 'total', Icons.work_outline, accent),
      (
        'Active Opportunities',
        'active',
        Icons.business_outlined,
        const Color(0xFF079669),
      ),
      (
        'Your Applications',
        'applications',
        Icons.people_outline,
        const Color(0xFF7145EC),
      ),
      (
        'Shortlisted',
        'shortlisted',
        Icons.handshake_outlined,
        const Color(0xFFEA790A),
      ),
      (
        'Offers Released',
        'offers',
        Icons.emoji_events_outlined,
        const Color(0xFF04A7B8),
      ),
    ];
    final n = width >= 1050
        ? 5
        : width >= 650
        ? 3
        : 2;
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final e in entries)
          SizedBox(
            width: (width - (n - 1) * 12) / n,
            child: Tooltip(
              message: ['applications', 'shortlisted', 'offers'].contains(e.$2)
                  ? 'Your records only. Other students’ recruitment information is private.'
                  : 'Published opportunities in your institution, before search filters.',
              child: Container(
                padding: const EdgeInsets.all(14),
                constraints: const BoxConstraints(minHeight: 82),
                decoration: BoxDecoration(
                  color: Color.alphaBlend(
                    e.$4.withValues(alpha: .065),
                    Colors.white,
                  ),
                  border: Border.all(color: e.$4.withValues(alpha: .17)),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 47,
                      height: 47,
                      decoration: BoxDecoration(
                        color: e.$4.withValues(alpha: .16),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(e.$3, color: e.$4, size: 27),
                    ),
                    const SizedBox(width: 13),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            data == null
                                ? '—'
                                : workspaceCount(
                                    data?['summary']?[e.$2] ??
                                        (e.$2 == 'total'
                                            ? data?['counts']?['all']
                                            : null),
                                  ),
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              color: ink,
                            ),
                          ),
                          Text(
                            e.$1,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF617393),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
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

  Widget dropdown(
    String label,
    String value,
    Map<String, String> options,
    ValueChanged<String> changed,
  ) => DropdownButtonFormField<String>(
    key: ValueKey('$label:$value'),
    initialValue: value,
    isExpanded: true,
    decoration: InputDecoration(
      labelText: label,
      filled: true,
      fillColor: const Color(0xFFFBFCFF),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: line),
      ),
    ),
    items: [
      DropdownMenuItem(value: '', child: Text('All ${label.toLowerCase()}')),
      for (final entry in options.entries)
        DropdownMenuItem(
          value: entry.key,
          child: Text(
            entry.value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
    ],
    onChanged: (v) => changed(v ?? ''),
  );
  Widget filters(double width) {
    final options = data?['filter_options'];
    final fields = <Widget>[
      dropdown('Companies', company, {
        for (final c in options?['companies'] ?? [])
          '${c['id']}': '${c['name']}',
      }, (v) => filter(() => company = v)),
      dropdown('Work location', location, {
        for (final l in options?['locations'] ?? []) '$l': '$l',
      }, (v) => filter(() => location = v)),
      dropdown('Drive mode', mode, {
        for (final m in options?['modes'] ?? []) '$m': fieldLabel(m),
      }, (v) => filter(() => mode = v)),
      dropdown('Status', status, const {
        'active': 'Active',
        'upcoming': 'Upcoming',
        'closed': 'Closed',
      }, (v) => filter(() => status = v)),
    ];
    final searchField = TextField(
      controller: search,
      decoration: InputDecoration(
        hintText:
            'Search opportunities by title, company, role, location, skills...',
        prefixIcon: const Icon(Icons.search, size: 19),
        filled: true,
        fillColor: const Color(0xFFF8FAFE),
        isDense: true,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: line),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: line),
        ),
      ),
      onChanged: (v) {
        debounce?.cancel();
        debounce = Timer(
          const Duration(milliseconds: 350),
          () => filter(() => query = v),
        );
      },
      onSubmitted: (v) {
        debounce?.cancel();
        filter(() => query = v);
      },
    );
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(13),
      ),
      child: width >= 1150
          ? Row(
              children: [
                Expanded(flex: 3, child: searchField),
                for (final field in fields) ...[
                  const SizedBox(width: 10),
                  Expanded(child: field),
                ],
                const SizedBox(width: 10),
                moreFilters(),
              ],
            )
          : Column(
              children: [
                searchField,
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final field in fields)
                      SizedBox(width: (width - 30) / 2, child: field),
                    moreFilters(),
                  ],
                ),
              ],
            ),
    );
  }

  Widget moreFilters() => OutlinedButton.icon(
    onPressed: () => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'More filters',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 16),
              const Text('Your eligibility & applications'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final v in ['all', 'eligible', 'applied', 'incomplete'])
                    ChoiceChip(
                      label: Text(fieldLabel(v)),
                      selected: view == v,
                      onSelected: (_) {
                        Navigator.pop(c);
                        filter(() => view = v);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(c);
                  search.clear();
                  filter(() {
                    query = '';
                    view = 'all';
                    company = '';
                    location = '';
                    mode = '';
                    status = '';
                  });
                },
                icon: const Icon(Icons.filter_alt_off_outlined),
                label: const Text('Reset filters'),
              ),
            ],
          ),
        ),
      ),
    ),
    icon: const Icon(Icons.filter_alt_outlined, size: 17),
    label: const Text('More Filters'),
  );
  Widget metadata(IconData icon, String label, String value) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 21, color: ink),
      const SizedBox(width: 12),
      Flexible(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 11, color: Color(0xFF617393)),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    ],
  );
  Widget detailHeading(IconData icon, String title, Color color) => Row(
    children: [
      Container(
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: .1),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Icon(icon, size: 19, color: color),
      ),
      const SizedBox(width: 9),
      Expanded(
        child: Text(
          title,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: ink,
          ),
        ),
      ),
    ],
  );
  Future<void> showOpportunityEvaluation(dynamic item) => showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: const Text('Full eligibility evaluation'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Eligibility criteria',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(describeRule(item['criteria'])),
              const SizedBox(height: 20),
              const Text(
                'Your evaluation',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              for (final reason in item['eligibility']['reasons'] ?? [])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('${reason['explanation']}'),
                ),
              badge('${item['eligibility']['outcome']}'),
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

  Widget opportunity(dynamic item, double width) {
    final id = '${item['job_role']['id']}',
        open = expanded.contains('${item['job_role']['id']}');
    final opening = item['opening'], drive = item['drive'];
    final tint = skills(item).any((s) => s.toLowerCase().contains('data'))
        ? const Color(0xFF079669)
        : const Color(0xFF7541F0);
    final companyInfo = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        detailHeading(
          Icons.business_outlined,
          'Company, Role & Eligibility Details',
          const Color(0xFF7541F0),
        ),
        const SizedBox(height: 9),
        Padding(
          padding: const EdgeInsets.only(left: 43),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${item['company']['industry'] ?? 'Industry not recorded'} · ${item['company']['headquarters'] ?? 'Location not recorded'}',
              ),
              const SizedBox(height: 4),
              Text('${opening['description'] ?? ''}'),
              const SizedBox(height: 4),
              Text(
                'Service agreement: ${opening['service_agreement'] ?? 'None recorded'}',
              ),
              const SizedBox(height: 4),
              Text(
                'Recruitment process: ${opening['recruitment_process'] ?? 'Not recorded'}',
              ),
              if ([
                'internship',
                'internship_to_full_time',
              ].contains(opening['employment_type'])) ...[
                const SizedBox(height: 4),
                Text(
                  'Internship duration: ${opening['requirements']?['internship_duration_months'] ?? 'Not recorded'} months',
                ),
                Text(
                  'Monthly stipend: ${opening['currency']} ${opening['requirements']?['monthly_stipend'] ?? 'Not recorded'}',
                ),
                if (opening['employment_type'] == 'internship_to_full_time')
                  Text(
                    'Conversion conditions: ${opening['requirements']?['conversion_conditions'] ?? 'Not recorded'}',
                  ),
              ],
              if (opening['variable_compensation'] != null)
                Text(
                  'Annual variable compensation: ${opening['currency']} ${opening['variable_compensation']}',
                ),
            ],
          ),
        ),
      ],
    );
    final evaluation = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        detailHeading(
          Icons.check_circle_outline,
          'Eligibility Criteria',
          const Color(0xFF079669),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(left: 40),
          child: Text(
            describeRule(item['criteria']),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 12, height: 1.5),
          ),
        ),
        const SizedBox(height: 14),
        detailHeading(Icons.bar_chart_outlined, 'Your Evaluation', accent),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.only(left: 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final reason
                  in (item['eligibility']['reasons'] as List? ?? []).take(2))
                Text(
                  '${reason['explanation']}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12, height: 1.5),
                ),
              const SizedBox(height: 5),
              badge('${item['eligibility']['outcome']}'),
              if ((item['eligibility']['reasons'] as List? ?? []).length > 2 ||
                  describeRule(item['criteria']).split('\n').length > 3)
                TextButton(
                  onPressed: () => showOpportunityEvaluation(item),
                  child: const Text('View full evaluation'),
                ),
            ],
          ),
        ),
      ],
    );
    final steps = '${opening['recruitment_process'] ?? ''}'
        .split(RegExp(r'[,;\n]'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .take(4)
        .toList();
    final process = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        detailHeading(
          Icons.analytics_outlined,
          'Recruitment Process',
          const Color(0xFF7541F0),
        ),
        const SizedBox(height: 14),
        if (steps.isEmpty)
          const Text('Process not recorded')
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (i, step) in steps.indexed)
                Expanded(
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Container(
                              height: 2,
                              color: i == 0 ? Colors.transparent : line,
                            ),
                          ),
                          CircleAvatar(
                            radius: 14,
                            backgroundColor: i == 0 ? accent : line,
                            child: Text(
                              '${i + 1}',
                              style: TextStyle(
                                fontSize: 11,
                                color: i == 0 ? Colors.white : ink,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Container(
                              height: 2,
                              color: i == steps.length - 1
                                  ? Colors.transparent
                                  : line,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        step,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF617393),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        const SizedBox(height: 16),
        applicationAction(item, load),
      ],
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: EdgeInsets.all(open ? 18 : 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: line),
        boxShadow: const [
          BoxShadow(
            color: Color(0x050F2855),
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (c, b) => Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 14,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: b.maxWidth >= 900 ? b.maxWidth - 485 : b.maxWidth,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: open ? 49 : 42,
                        height: open ? 49 : 42,
                        decoration: BoxDecoration(
                          color: tint.withValues(alpha: .1),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(
                          skills(item)
                                  .any((s) => s.toLowerCase().contains('data'))
                              ? Icons.bar_chart
                              : Icons.code,
                          color: tint,
                          size: 27,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${drive['title']} - ${item['job_role']['title']}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: ink,
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                            const SizedBox(height: 4),
                            if (open) ...[
                              Text(
                                '${item['company']['name']}',
                                style: const TextStyle(
                                  color: Color(0xFF506B93),
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 6),
                              skillTags(item),
                            ] else
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      '${item['company']['name']}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFF506B93),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Flexible(child: skillTags(item)),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                badge(window(item)),
                SizedBox(
                  width: 165,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${opening['currency']} ${opening['fixed_compensation']}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          color: ink,
                        ),
                      ),
                      const Text(
                        'Annual Fixed Compensation',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFF617393),
                        ),
                      ),
                    ],
                  ),
                ),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    PopupMenuButton<String>(
                      tooltip: 'Opportunity actions',
                      onSelected: (v) {
                        if (v == 'applications') {
                          context.go('/applications');
                        } else if (v == 'company') {
                          final website = '${item['company']['website'] ?? ''}';
                          if (website.startsWith('https://') ||
                              website.startsWith('http://')) {
                            discoveryOpenUrl(context, website);
                          }
                        } else {
                          setState(
                            () => open ? expanded.remove(id) : expanded.add(id),
                          );
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'details',
                          child: Text('View opportunity details'),
                        ),
                        const PopupMenuItem(
                          value: 'applications',
                          child: Text('Your applications'),
                        ),
                        if ('${item['company']['website'] ?? ''}'.startsWith(
                          'http',
                        ))
                          const PopupMenuItem(
                            value: 'company',
                            child: Text('Company website'),
                          ),
                      ],
                      icon: const Icon(Icons.more_vert, size: 19),
                    ),
                    FilledButton.icon(
                      onPressed: () => setState(
                        () => open ? expanded.remove(id) : expanded.add(id),
                      ),
                      icon: Icon(
                        open
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                        size: 17,
                      ),
                      iconAlignment: IconAlignment.end,
                      label: const Text('View Details'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (open) ...[
            const SizedBox(height: 22),
            LayoutBuilder(
              builder: (c, b) {
                final entries = <Widget>[
                  metadata(
                    Icons.calendar_month_outlined,
                    'Application Deadline',
                    localTime(opportunityDeadline(item)),
                  ),
                  metadata(
                    Icons.location_on_outlined,
                    'Work Location',
                    (item['locations'] as List? ?? []).isEmpty
                        ? 'Not recorded'
                        : (item['locations'] as List).join(', '),
                  ),
                  metadata(
                    Icons.work_outline,
                    'Work Arrangement',
                    fieldLabel(opening['work_arrangement'] ?? 'not_recorded'),
                  ),
                  metadata(
                    Icons.layers_outlined,
                    'Drive Mode',
                    fieldLabel(drive['mode'] ?? 'on_campus'),
                  ),
                  metadata(
                    Icons.people_outline,
                    'Your Application',
                    item['application_status'] == null
                        ? 'Not applied'
                        : fieldLabel(item['application_status']),
                  ),
                  metadata(
                    Icons.verified_outlined,
                    'Eligibility',
                    fieldLabel(item['eligibility']['outcome']),
                  ),
                ];
                final n = b.maxWidth >= 1050
                    ? 6
                    : b.maxWidth >= 650
                    ? 3
                    : 2;
                return Wrap(
                  spacing: 15,
                  runSpacing: 16,
                  children: [
                    for (final e in entries)
                      SizedBox(
                        width: (b.maxWidth - (n - 1) * 15) / n,
                        child: e,
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            const Divider(height: 1, color: line),
            const SizedBox(height: 14),
            DefaultTextStyle(
              style: const TextStyle(
                fontFamily: 'CampusCondensed',
                fontSize: 13,
                color: Color(0xFF355485),
                height: 1.45,
              ),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFF),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: width >= 1050
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 4, child: companyInfo),
                          const SizedBox(width: 24),
                          Expanded(flex: 3, child: evaluation),
                          const SizedBox(width: 24),
                          Expanded(flex: 4, child: process),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          companyInfo,
                          const SizedBox(height: 18),
                          evaluation,
                          const SizedBox(height: 18),
                          process,
                        ],
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget alternateView(double width) {
    if (presentation == 'kanban') {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final stage in ['upcoming', 'active', 'closed'])
              Container(
                width: width < 600 ? width - 24 : (width - 24) / 3,
                margin: const EdgeInsets.only(right: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFEDF3FC),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    badge(stage),
                    const SizedBox(height: 12),
                    for (final item in items.where((i) => window(i) == stage))
                      opportunity(
                        item,
                        width < 600 ? width - 48 : (width - 96) / 3,
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
    }
    final sorted = [...items]
      ..sort(
        (a, b) =>
            '${opportunityDeadline(a)}'.compareTo('${opportunityDeadline(b)}'),
      );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Application deadlines · current page',
          style: TextStyle(fontWeight: FontWeight.w700, color: ink),
        ),
        const SizedBox(height: 12),
        for (final item in sorted) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              localTime(opportunityDeadline(item)),
              style: const TextStyle(
                color: accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          opportunity(item, width),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth - (box.maxWidth < 600 ? 24 : 32);
      return ColoredBox(
        color: const Color(0xFFF5F8FE),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            box.maxWidth < 600 ? 12 : 16,
            6,
            box.maxWidth < 600 ? 12 : 16,
            16,
          ),
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 10,
              children: [
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Placement Opportunities',
                      style: TextStyle(
                        fontSize: 29,
                        fontWeight: FontWeight.w800,
                        color: ink,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Manage job opportunities, hiring drives and track recruitment progress.',
                      style: TextStyle(fontSize: 14, color: Color(0xFF617393)),
                    ),
                  ],
                ),
                if (api.can('companies.write'))
                  FilledButton.icon(
                    onPressed: () => context.go('/drives/new'),
                    icon: const Icon(Icons.add, size: 19),
                    label: const Text('Add Opportunity'),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            kpis(width),
            const SizedBox(height: 20),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 16,
              runSpacing: 10,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final v in [
                      'all',
                      'active',
                      'upcoming',
                      'closed',
                      if (api.can('companies.write')) 'drafts',
                    ])
                      ChoiceChip(
                        showCheckmark: false,
                        label: Text(
                          '${v == 'all' ? 'All Opportunities' : fieldLabel(v)} ${data?['counts']?[v] ?? '—'}',
                        ),
                        selected: view == v,
                        onSelected: (_) => filter(() => view = v),
                        selectedColor: accent,
                        labelStyle: TextStyle(
                          color: view == v
                              ? Colors.white
                              : const Color(0xFF506B93),
                          fontWeight: view == v
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                        side: BorderSide.none,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                  ],
                ),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    backgroundColor: WidgetStateProperty.resolveWith(
                      (s) => s.contains(WidgetState.selected)
                          ? accent
                          : Colors.white,
                    ),
                    foregroundColor: WidgetStateProperty.resolveWith(
                      (s) => s.contains(WidgetState.selected)
                          ? Colors.white
                          : const Color(0xFF506B93),
                    ),
                  ),
                  segments: const [
                    ButtonSegment(
                      value: 'list',
                      icon: Icon(Icons.format_list_bulleted, size: 17),
                      label: Text('List'),
                    ),
                    ButtonSegment(
                      value: 'kanban',
                      icon: Icon(Icons.view_kanban_outlined, size: 17),
                      label: Text('Kanban'),
                    ),
                    ButtonSegment(
                      value: 'calendar',
                      icon: Icon(Icons.calendar_month_outlined, size: 17),
                      label: Text('Calendar'),
                    ),
                  ],
                  selected: {presentation},
                  onSelectionChanged: (v) =>
                      setState(() => presentation = v.first),
                ),
              ],
            ),
            const SizedBox(height: 12),
            filters(width),
            const SizedBox(height: 6),
            if (loading) const LinearProgressIndicator(minHeight: 2),
            if (error != null)
              Panel(
                'Unable to load opportunities',
                child: Column(
                  children: [
                    Text(error!),
                    TextButton(onPressed: load, child: const Text('Retry')),
                  ],
                ),
              )
            else if (!loading && items.isEmpty)
              Empty(
                'No matching opportunities',
                'Try another search or reset your filters.',
              )
            else if (presentation == 'list') ...[
              for (final item in items) opportunity(item, width),
            ] else
              alternateView(width),
            lifecyclePager(page, data?['total'] ?? 0, (v) {
              setState(() => page = v);
              load();
            }),
          ],
        ),
      );
    },
  );
  Widget applicationAction(dynamic item, VoidCallback reload) {
    final reason = opportunityApplicationBlockReason(
      item,
      now: DateTime.now(),
      submitting: submitting.contains(item['job_role']['id']),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Applications open: ${localTime(item['drive']['application_start'])} (local time)',
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: reason == null
              ? () async {
                  final roleId = '${item['job_role']['id']}';
                  if (submitting.contains(roleId)) return;
                  setState(() => submitting.add(roleId));
                  final confirm = await showDialog<bool>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('Submit application?'),
                      content: Text(
                        'Apply to ${item['company']['name']} for ${item['job_role']['title']}. Eligibility and the deadline will be checked again.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(c, false),
                          child: const Text('Cancel'),
                        ),
                        FilledButton(
                          onPressed: () => Navigator.pop(c, true),
                          child: const Text('Submit application'),
                        ),
                      ],
                    ),
                  );
                  if (confirm == true && mounted) {
                    try {
                      await api.request(
                        '$operationsRoot/job-roles/${item['job_role']['id']}/apply',
                        method: 'POST',
                        data: {
                          'idempotency_key':
                              'apply:${item['job_role']['id']}:${api.user?['id']}',
                        },
                      );
                      if (mounted) {
                        toast(context, 'Application submitted.');
                        context.go('/applications');
                      }
                    } catch (e) {
                      if (mounted) {
                        toast(context, errorText(e));
                      }
                    }
                  }
                  if (mounted) {
                    setState(() => submitting.remove(roleId));
                  }
                }
              : null,
          icon: const Icon(Icons.send_outlined),
          label: Text(
            submitting.contains(item['job_role']['id'])
                ? 'Submitting…'
                : item['application_status'] != null
                ? 'Applied · ${fieldLabel(item['application_status'])}'
                : 'Apply for this role',
          ),
        ),
        if (reason != null) ...[
          const SizedBox(height: 8),
          Text(reason, style: const TextStyle(color: Color(0xFF506B93))),
          if ([
            'pending',
            'ineligible',
          ].contains(item['eligibility']?['outcome']))
            TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Review eligibility'),
                  content: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final detail
                            in item['eligibility']?['reasons'] ?? [])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${detail['explanation'] ?? 'Contact the placement office for details.'}',
                                ),
                                if (api.user?['student_id'] != null &&
                                    eligibilityProfileSection(detail) != null)
                                  TextButton(
                                    onPressed: () {
                                      Navigator.pop(c);
                                      context.go(
                                        '/students/${api.user!['student_id']}?section=${eligibilityProfileSection(detail)}',
                                      );
                                    },
                                    child: Text(
                                      'Review ${fieldLabel(eligibilityProfileSection(detail)!)}',
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        const Text(
                          'Check the related academic results, documents and profile verification. Contact the placement office for protected records or policy exceptions.',
                        ),
                      ],
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('Close'),
                    ),
                    if (api.user?['student_id'] != null)
                      TextButton(
                        onPressed: () {
                          Navigator.pop(c);
                          context.go('/students/${api.user!['student_id']}');
                        },
                        child: const Text('Review my profile'),
                      ),
                  ],
                ),
              ),
              child: const Text('Review eligibility'),
            ),
        ],
      ],
    );
  }
}

class ApplicationsPage extends StatelessWidget {
  const ApplicationsPage({super.key});
  @override
  Widget build(BuildContext context) => Remote(
    path: '$operationsRoot/applications',
    builder: (data, reload) => PageContent(
      children: [
        const Heading(
          'Applications',
          'Persisted recruitment applications and current selection status.',
        ),
        Panel(
          'Application history',
          child: Column(
            children: [
              if ((data['items'] as List).isEmpty)
                const Empty(
                  'No applications yet',
                  'Eligible students can apply from Campus opportunities.',
                ),
              for (final row in data['items'])
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${row['job_title'] ?? 'Job role'} · ${row['company_name'] ?? row['id']}',
                  ),
                  subtitle: Text(
                    'Applied ${DateTime.parse(row['applied_at']).toLocal()}${row['student_name'] != null ? ' · ${row['student_name']}' : ''}',
                  ),
                  trailing: api.can('companies.write')
                      ? PopupMenuButton<String>(
                          tooltip: 'Update authorized status',
                          itemBuilder: (_) =>
                              [
                                    'under_review',
                                    'shortlisted',
                                    'interviewing',
                                    'selected',
                                    'rejected',
                                    'withdrawn',
                                  ]
                                  .map(
                                    (s) => PopupMenuItem(
                                      value: s,
                                      child: Text(fieldLabel(s)),
                                    ),
                                  )
                                  .toList(),
                          onSelected: (status) => operationAction(
                            context,
                            '/applications/${row['id']}/status',
                            data: {'status': status},
                            reload: reload,
                          ),
                          child: Status(row['status']),
                        )
                      : Status(row['status']),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class OperationsExportPage extends StatefulWidget {
  final String? ruleId, shortlistId;
  final List<String> studentIds;
  final Map<String, dynamic> filters;
  const OperationsExportPage({
    super.key,
    this.ruleId,
    this.shortlistId,
    this.studentIds = const [],
    this.filters = const {},
  });
  @override
  State<OperationsExportPage> createState() => _OperationsExportPageState();
}

class _OperationsExportPageState extends State<OperationsExportPage> {
  String? rule, shortlist;
  String format = 'xlsx';
  final fields = <String>{
    'name',
    'roll_number',
    'department',
    'degree_cgpa',
    'active_backlogs',
  };
  int revision = 0;
  dynamic preview;
  Map<String, dynamic>? preparedRequest;
  @override
  void initState() {
    super.initState();
    rule = widget.ruleId;
    shortlist = widget.shortlistId;
  }

  @override
  Widget build(BuildContext context) => Remote(
    path: '$operationsRoot/export-sources',
    builder: (sources, _) => Remote(
      path: '$operationsRoot/export-templates',
      builder: (templates, _) => PageContent(
        children: [
          const Heading(
            'Eligible-student export builder',
            'Select authorized columns and create a private, expiring export.',
          ),
          Panel(
            'Export source & columns',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  children: [
                    SizedBox(
                      width: 320,
                      child: DropdownButtonFormField<String>(
                        initialValue: rule,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Eligibility rule version',
                        ),
                        items: [
                          const DropdownMenuItem<String>(
                            value: null,
                            child: Text('Choose criteria version'),
                          ),
                          ...(sources['rules'] as List).map(
                            (r) => DropdownMenuItem(
                              value: r['id'] as String,
                              child: Text('${r['name']} · v${r['version']}'),
                            ),
                          ),
                        ],
                        onChanged: (v) => setState(() {
                          rule = v;
                          shortlist = null;
                        }),
                      ),
                    ),
                    SizedBox(
                      width: 280,
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(shortlist),
                        initialValue: shortlist,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Or frozen shortlist',
                        ),
                        items: [
                          const DropdownMenuItem<String>(
                            value: null,
                            child: Text('No shortlist'),
                          ),
                          ...(sources['shortlists'] as List).map(
                            (r) => DropdownMenuItem(
                              value: r['id'] as String,
                              child: Text(r['name']),
                            ),
                          ),
                        ],
                        onChanged: (v) => setState(() => shortlist = v),
                      ),
                    ),
                    SizedBox(
                      width: 150,
                      child: DropdownButtonFormField<String>(
                        initialValue: format,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Format'),
                        items: const [
                          DropdownMenuItem(value: 'xlsx', child: Text('Excel')),
                          DropdownMenuItem(value: 'csv', child: Text('CSV')),
                        ],
                        onChanged: (v) => setState(() => format = v!),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: (templates['columns'] as List)
                      .where(
                        (key) =>
                            api.can('admin.write') ||
                            !['college_email', 'contact_number'].contains(key),
                      )
                      .map<Widget>(
                        (key) => FilterChip(
                          label: Text(fieldLabel(key)),
                          selected: fields.contains(key),
                          onSelected: (v) => setState(() {
                            v ? fields.add(key) : fields.remove(key);
                          }),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: fields.length * 44.0,
                  child: ReorderableListView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    onReorderItem: (from, to) => setState(() {
                      final ordered = fields.toList();
                      final item = ordered.removeAt(from);
                      ordered.insert(to, item);
                      fields
                        ..clear()
                        ..addAll(ordered);
                    }),
                    children: [
                      for (final field in fields)
                        ListTile(
                          key: ValueKey(field),
                          dense: true,
                          title: Text(fieldLabel(field)),
                          trailing: const Icon(Icons.drag_handle),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    FilledButton.icon(
                      onPressed:
                          fields.isEmpty || (rule == null && shortlist == null)
                          ? null
                          : queue,
                      icon: const Icon(Icons.download),
                      label: const Text('Preview export'),
                    ),
                    TextButton(
                      onPressed: () => saveTemplate(sources),
                      child: const Text('Save company export template'),
                    ),
                    for (final template in templates['items'])
                      ActionChip(
                        label: Text(template['name']),
                        onPressed: () => setState(() {
                          fields.clear();
                          fields.addAll(List<String>.from(template['fields']));
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  'Exports exclude government identifiers, parent contacts, private addresses and certificate files. Jobs use saved evaluation snapshots and expire after 24 hours.',
                  style: TextStyle(color: muted, height: 1.6),
                ),
                if (preview != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${preview['row_count']} students · ${preview['filename']}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        if (preview['status'] == 'preview')
                          FilledButton(
                            onPressed: () => queue(generate: true),
                            child: const Text(
                              'Confirm & generate private file',
                            ),
                          ),
                        const SizedBox(height: 12),
                        for (final row in preview['preview'])
                          Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Wrap(
                              spacing: 18,
                              runSpacing: 10,
                              children: (row as Map).entries
                                  .map<Widget>(
                                    (e) => Info(
                                      fieldLabel(e.key),
                                      '${e.value ?? ''}',
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Remote(
            key: ValueKey(revision),
            path: '$operationsRoot/exports',
            builder: (data, reload) => Panel(
              'Export jobs',
              trailing: TextButton.icon(
                onPressed: reload,
                icon: const Icon(Icons.refresh),
                label: const Text('Refresh status'),
              ),
              child: Column(
                children: [
                  if ((data['items'] as List).isEmpty)
                    const Empty(
                      'No exports generated',
                      'Choose a rule version or shortlist to start.',
                    ),
                  for (final job in data['items'])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(job['filename']),
                      subtitle: Text(
                        '${job['row_count']} rows · ${job['status']} · ${job['progress_count'] ?? 0} processed · expires ${job['expires_at']}${job['error'] != null ? '\n${job['error']}' : ''}',
                      ),
                      trailing: job['status'] == 'ready'
                          ? IconButton(
                              tooltip: 'Download secured export',
                              onPressed: () async {
                                try {
                                  final bytes = await api.request(
                                    '$operationsRoot/exports/${job['id']}/download',
                                    responseType: ResponseType.bytes,
                                  );
                                  await saveDownload(
                                    List<int>.from(bytes),
                                    job['filename'],
                                  );
                                } catch (e) {
                                  if (context.mounted) {
                                    toast(context, errorText(e));
                                  }
                                }
                              },
                              icon: const Icon(Icons.download_outlined),
                            )
                          : Status(job['status']),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
  Future<void> queue({bool generate = false}) async {
    try {
      final payload = generate && preparedRequest != null
          ? {
              ...preparedRequest!,
              'preview_only': false,
              'expected_fingerprint': preview['fingerprint'],
            }
          : <String, dynamic>{
              'preview_only': true,
              'rule_version_id': rule,
              'shortlist_id': shortlist,
              if (shortlist == null && rule == widget.ruleId)
                'student_ids': widget.studentIds,
              if (shortlist == null && rule == widget.ruleId)
                'filters': widget.filters,
              'fields': fields.toList(),
              'format': format,
            };
      final data = await api.request(
        '$operationsRoot/exports',
        method: 'POST',
        data: payload,
      );
      if (context.mounted) {
        setState(() {
          if (!generate) {
            preparedRequest = Map<String, dynamic>.from(
              jsonDecode(jsonEncode(payload)),
            );
          }
          preview = data;
          revision++;
        });
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> saveTemplate(dynamic sources) async {
    String? companyId;
    for (final r in sources['rules']) {
      if (r['id'] == rule) {
        companyId = r['company_id'];
      }
    }
    if (companyId == null) {
      toast(context, 'Choose a company rule version before saving a template.');
      return;
    }
    await showEditor(
      context,
      'Save company export columns',
      const [FieldSpec('name', 'Template name', required: true)],
      {},
      (values) => api.request(
        '$operationsRoot/export-templates',
        method: 'POST',
        data: {
          'company_id': companyId,
          'name': values['name'],
          'fields': fields.toList(),
        },
      ),
    );
    if (context.mounted) {
      setState(() => revision++);
    }
  }
}
