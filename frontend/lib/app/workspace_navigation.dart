part of '../main.dart';

final workspaceNavigation = WorkspaceNavigation();

/// Marks routed page content so feature workspaces do not render another menu.
class SharedWorkspaceShell extends InheritedWidget {
  const SharedWorkspaceShell({super.key, required super.child});
  static bool contains(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SharedWorkspaceShell>() !=
      null;
  @override
  bool updateShouldNotify(SharedWorkspaceShell oldWidget) => false;
}

/// One permission-aware destination catalog for sidebar, recents and commands.
List<(String, IconData, String)> workspaceDestinations() {
  final candidates = [
    if (api.can('companies.read')) ...[
      ('Pool Campus Drives', Icons.groups_outlined, '/pool-drives'),
      ('Forms Dashboard', Icons.dynamic_form_outlined, '/forms'),
      if (api.can('companies.write'))
        ('Form Builder', Icons.edit_note_outlined, '/forms/builder'),
      ('Form Responses', Icons.fact_check_outlined, '/forms/responses'),
      ('Registration Campaigns', Icons.campaign_outlined, '/forms/campaigns'),
      if (api.can('reports.read'))
        ('Forms Analytics', Icons.analytics_outlined, '/forms/analytics'),
      ('Published Forms', Icons.public_outlined, '/forms/published'),
      (
        'Form Templates',
        Icons.dashboard_customize_outlined,
        '/forms/templates',
      ),
    ],
    if (api.can('students.read')) ...[
      (
        'External Students',
        Icons.person_add_alt_outlined,
        '/external-students',
      ),
      ('Drive Applications', Icons.assignment_outlined, '/pool-applications'),
      ('Selection Pipeline', Icons.view_kanban_outlined, '/pool-pipeline'),
    ],
    if (api.can('reports.read') && api.can('companies.read'))
      ('Recruitment Analytics', Icons.insights_outlined, '/pool-analytics'),
    (
      'Mock Interviews — Coming Soon',
      Icons.record_voice_over_outlined,
      '/career-preparation/mock-interviews',
    ),
    (
      'Aptitude Tests — Coming Soon',
      Icons.psychology_outlined,
      '/career-preparation/aptitude-tests',
    ),
    (
      'Technical Assessments — Coming Soon',
      Icons.code_outlined,
      '/career-preparation/technical-assessments',
    ),
    (
      'Communication Skills — Coming Soon',
      Icons.forum_outlined,
      '/career-preparation/communication-skills',
    ),
    (
      'Resume Analyzer — Coming Soon',
      Icons.description_outlined,
      '/career-preparation/resume-analyzer',
    ),
    (
      'AI Interview Coach — Coming Soon',
      Icons.auto_awesome_outlined,
      '/career-preparation/ai-interview-coach',
    ),
    ('Dashboard', Icons.home_rounded, '/'),
    if (api.can('students.read'))
      ('Students', Icons.person_search_outlined, '/students'),
    if (api.can('students.read'))
      (
        'Manage Students',
        Icons.manage_accounts_outlined,
        '/workflows/students',
      ),
    if (api.can('admin.write')) ...[
      ('Add Student', Icons.person_add_outlined, '/students/add'),
      ('Student Import / Export', Icons.import_export, '/settings/student360'),
    ],
    if (api.user?['student_id'] != null && !api.can('students.read'))
      (
        'My profile',
        Icons.person_outline,
        '/students/${api.user!['student_id']}',
      ),
    if (api.can('students.read')) ...[
      ('Academics', Icons.menu_book_outlined, '/academics'),
      ('Backlogs', Icons.history_edu, '/grids/backlogs'),
      ('Skills', Icons.psychology_outlined, '/grids/skills'),
      (
        'Certifications',
        Icons.workspace_premium_outlined,
        '/grids/certifications',
      ),
    ],
    if (api.can('companies.read')) ...[
      (
        'Outreach Workspace',
        Icons.mark_email_read_outlined,
        '/placement/outreach',
      ),
      ('Follow-up Queue', Icons.task_alt, '/placement/follow-ups'),
      (
        'Watchlists & Alerts',
        Icons.visibility_outlined,
        '/companies/watchlists',
      ),
    ],
    if (api.can('companies.read') && api.can('reports.read'))
      ('Placement Analytics', Icons.insights_outlined, '/placement/analytics'),
    if (api.user?['ruhi_access'] == true)
      (
        'AI Resume Analyzer',
        Icons.document_scanner_outlined,
        '/placement/resumes',
      ),
    if (api.can('admin.write'))
      (
        'Communication Integrations',
        Icons.mail_outline,
        '/settings/integrations/communications',
      ),
    if (canUseIntelligence) ...[
      (
        'Placement Intelligence',
        Icons.psychology_outlined,
        '/placement/intelligence',
      ),
      (
        'Hiring Requirements',
        Icons.fact_check_outlined,
        '/placement/requirements',
      ),
      ('Company Fit Explorer', Icons.travel_explore, '/companies/fit'),
    ],
    if (api.can('companies.read'))
      ('Companies', Icons.business_outlined, '/companies'),
    if (api.can('companies.read'))
      ('Discover Companies', Icons.travel_explore, '/companies/discover'),
    if (api.can('companies.read')) ...[
      (
        'Discover Recruiters',
        Icons.person_search_outlined,
        '/companies/recruiters/discover',
      ),
      (
        'Saved Recruiters',
        Icons.people_outline,
        '/companies/recruiters/prospects',
      ),
    ],
    if (api.can('companies.read'))
      ('Saved Prospects', Icons.bookmarks_outlined, '/companies/prospects'),
    (
      api.can('companies.read') ? 'Placement Drives' : 'Opportunities',
      Icons.work_outline,
      api.can('companies.read') ? '/drives' : '/opportunities',
    ),
    if (api.can('companies.read'))
      ('Job openings', Icons.work_outline_rounded, '/jobs'),
    if (api.can('companies.read'))
      ('HR Contacts', Icons.badge_outlined, '/contacts'),
    if (api.can('companies.read'))
      ('Follow-ups', Icons.task_alt_outlined, '/follow-ups'),
    (
      'Eligibility',
      Icons.rule_outlined,
      api.can('companies.write') ? '/criteria' : '/opportunities',
    ),
    ('Applications', Icons.assignment_outlined, '/applications'),
    if (api.can('companies.write'))
      ('Shortlists', Icons.checklist, '/shortlists'),
    if (api.can('reports.read'))
      ('Export builder', Icons.file_download_outlined, '/exports'),
    if (api.can('companies.read'))
      ('Rounds', Icons.format_list_numbered, '/rounds'),
    ('Scheduled Interviews', Icons.forum_outlined, '/interviews'),
    if (api.can('companies.write'))
      (
        'Schedule Interviews',
        Icons.edit_calendar_outlined,
        '/workflows/interviews',
      ),
    if (api.can('companies.write'))
      ('Attendance', Icons.fact_check_outlined, '/attendance'),
    ('Offers & joining', Icons.verified_outlined, '/offers'),
    ('Joining status', Icons.task_alt, '/grids/joining'),
    ('Interview results', Icons.score_outlined, '/grids/results'),
    if (api.can('audit.read'))
      ('Audit logs', Icons.manage_search, '/grids/audit'),
    if (api.can('admin.write'))
      ('Grid frame metrics', Icons.speed, '/grid-performance'),
    if (api.can('users.write'))
      ('User management', Icons.admin_panel_settings_outlined, '/grids/users'),
    if (api.can('admin.write'))
      ('Placement policies', Icons.policy_outlined, '/policies'),
    if (api.user?['student_id'] != null)
      ('My placement timeline', Icons.timeline, '/timeline'),
    if (api.can('companies.read'))
      ('Calendar', Icons.calendar_today_outlined, '/calendar'),
    if (api.can('reports.read'))
      ('Reports', Icons.bar_chart_rounded, '/reports'),
    if (api.can('reports.read'))
      ('Placement analytics', Icons.insights_outlined, '/analytics'),
    if (api.can('reports.read'))
      ('Custom report builder', Icons.table_chart_outlined, '/custom-reports'),
    if (api.can('companies.write'))
      ('Communication center', Icons.mail_outline, '/communications'),
    if (api.can('companies.write'))
      (
        'Operational imports',
        Icons.upload_file_outlined,
        '/operational-imports',
      ),
    ('Notifications', Icons.notifications_outlined, '/notifications'),
    ('Account security', Icons.lock_outline, '/account-security'),
    if (api.can('admin.write'))
      ('Settings', Icons.settings_outlined, '/settings'),
  ];
  final seen = <String>{};
  return [
    for (final item in candidates)
      if (canOpenWorkspace(item.$3) && seen.add(item.$3)) item,
  ];
}

List<(String, IconData, String)> primaryWorkspaceDestinations() {
  final available = {for (final d in workspaceDestinations()) d.$3: d};
  final paths = api.can('companies.read')
      ? ['/', '/pool-drives', '/students', '/companies', '/contacts']
      : [
          '/',
          '/students/${api.user?['student_id']}',
          '/opportunities',
          '/applications',
          '/interviews',
          '/offers',
        ];
  return [
    for (final path in paths)
      if (available.containsKey(path)) available[path]!,
  ];
}

List<(String, IconData, String)> mobileWorkspaceDestinations() {
  final allowed = workspaceDestinations().map((d) => d.$3).toSet();
  final entries = [
    ('Home', Icons.home_outlined, '/'),
    if (allowed.contains('/students'))
      ('Students', Icons.people_outline, '/students')
    else if (api.user?['student_id'] != null)
      ('Profile', Icons.person_outline, '/students/${api.user!['student_id']}'),
    (
      'Drives',
      Icons.work_outline,
      api.can('companies.read') ? '/drives' : '/opportunities',
    ),
    if (allowed.contains('/forms'))
      ('Forms', Icons.dynamic_form_outlined, '/forms'),
  ];
  return [
    ...entries.where((d) => allowed.contains(d.$3)),
    ('More', Icons.menu, '#more'),
  ];
}

bool canOpenWorkspace(String location) {
  final path = Uri.tryParse(location)?.path ?? location;
  if (path == '/grids/users') return api.can('users.write');
  if (path == '/grids/audit') return api.can('audit.read');
  if (path == '/grid-performance') return api.can('admin.write');
  if (path == '/policies') return api.can('admin.write');
  if (path.startsWith('/workflows/students')) return api.can('students.read');
  if (path.startsWith('/workflows/interviews') ||
      path == '/attendance' ||
      path == '/shortlists' ||
      path == '/rounds') {
    return api.can('companies.write');
  }
  if (path == '/communications' || path == '/operational-imports') {
    return api.can('companies.write');
  }
  if (path == '/academics' ||
      path.startsWith('/grids/backlogs') ||
      path.startsWith('/grids/skills') ||
      path.startsWith('/grids/certifications')) {
    return api.can('students.read');
  }
  if (path.startsWith('/students/') && path != '/students/add') {
    return api.can('students.read') ||
        (api.user?['student_id'] != null &&
            path == '/students/${api.user?['student_id']}');
  }
  if (path == '/timeline') return api.user?['student_id'] != null;

  if (path == '/forms/builder') return api.can('companies.write');
  if (path == '/forms/analytics') {
    return api.can('reports.read') && api.can('companies.read');
  }
  if (path == '/forms/responses') return api.can('students.read');
  if (path == '/external-students' ||
      path == '/pool-applications' ||
      path == '/pool-pipeline') {
    return api.can('students.read');
  }
  if (path == '/pool-analytics') {
    return api.can('reports.read') && api.can('companies.read');
  }
  if (path == '/pool-drives' || path.startsWith('/forms')) {
    return api.can('companies.read');
  }
  if (path.startsWith('/placement/resumes')) {
    return api.user?['ruhi_access'] == true;
  }
  if (path.startsWith('/placement/outreach') ||
      path.startsWith('/placement/follow-ups') ||
      path.startsWith('/companies/watchlists')) {
    return api.can('companies.read');
  }
  if (path.startsWith('/placement/analytics')) {
    return api.can('companies.read') && api.can('reports.read');
  }
  if (path.startsWith('/placement/intelligence') ||
      path.startsWith('/placement/requirements') ||
      path.startsWith('/companies/fit')) {
    return canUseIntelligence;
  }
  if (path.startsWith('/companies/recruiters') ||
      path.startsWith('/companies/discover') ||
      path.startsWith('/companies/prospects')) {
    return api.can('companies.read');
  }
  if (path.startsWith('/settings') || path == '/students/add') {
    return api.can('admin.write');
  }
  if ([
    '/reports',
    '/analytics',
    '/custom-reports',
    '/exports',
  ].contains(path)) {
    return api.can('reports.read');
  }
  if (path == '/criteria') return api.can('companies.write');
  if ([
    '/companies',
    '/contacts',
    '/follow-ups',
    '/jobs',
    '/drives',
    '/calendar',
  ].contains(path)) {
    return api.can('companies.read');
  }
  if (path == '/students') return api.can('students.read');
  return true;
}

// Route guards also cover sidebar links and browser back, which PopScope alone
// does not protect when GoRouter replaces a page with context.go().
final workspaceDrafts =
    <Object, ({bool Function() dirty, bool Function() busy})>{};
Future<bool> confirmWorkspaceExit(BuildContext context, GoRouterState _) =>
    confirmDetailExit(context);

Future<bool> confirmDetailExit(BuildContext context) async {
  // An expired or signed-out session must always be able to reach sign-in.
  if (api.user == null) return true;
  if (workspaceDrafts.values.any((draft) => draft.busy())) {
    toast(context, 'Please wait for the current save to finish.');
    return false;
  }
  if (!workspaceDrafts.values.any((draft) => draft.dirty())) return true;
  return confirmDiscardChanges(context);
}

Future<bool> confirmDiscardChanges(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Discard unsaved changes?'),
        content: const Text(
          'Your changes have not been saved. Stay to keep editing, or discard them and leave.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Discard changes'),
          ),
        ],
      ),
    ) ??
    false;

class WorkspaceNavigation extends ChangeNotifier {
  String? owner;
  final favorites = <String>{}, pinned = <String>{};
  final recent = <Map<String, dynamic>>[];
  bool collapsed = false;
  final expandedGroups = <String>{};
  int? version;
  Future<void> writes = Future<void>.value();
  Future<void> load() async {
    final id = api.user?['id'];
    if (id == null || owner == id) return;
    owner = id;
    favorites.clear();
    pinned.clear();
    recent.clear();
    version = null;
    collapsed = false;
    expandedGroups.clear();
    try {
      final response = await api.request('/v1/grids/navigation/views');
      final rows = (response['items'] as List).where(
        (v) => v['name'] == 'Workspace' && v['user_id'] == id,
      );
      if (rows.isNotEmpty) {
        final row = rows.first;
        version = row['record_version'];
        final data = row['layout'];
        favorites.addAll(List<String>.from(data['favorites'] ?? []));
        pinned.addAll(List<String>.from(data['pinned'] ?? []));
        recent.addAll(
          List<Map<String, dynamic>>.from(
            (data['recent'] as List? ?? []).map(
              (v) => Map<String, dynamic>.from(v),
            ),
          ),
        );
        if (recent.length > 5) recent.removeRange(5, recent.length);
        collapsed = data['collapsed'] == true;
        expandedGroups.addAll(List<String>.from(data['expanded_groups'] ?? []));
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> save() {
    final queuedOwner = owner;
    return writes = writes.then((_) async {
      if (owner == null || owner != queuedOwner) return;
      try {
        final result = await api.request(
          '/v1/grids/navigation/views',
          method: 'POST',
          data: {
            'name': 'Workspace',
            'shared': false,
            'layout': {
              'favorites': favorites.toList(),
              'pinned': pinned.toList(),
              'recent': recent.take(5).toList(),
              'collapsed': collapsed,
              'expanded_groups': expandedGroups.toList(),
            },
            if (version != null) 'expected_version': version,
          },
        );
        if (owner == queuedOwner) version = result['record_version'];
      } catch (_) {}
      notifyListeners();
    });
  }

  void remember(String path, String label) {
    if (owner == null) return;
    recent.removeWhere((v) => v['path'] == path);
    recent.insert(0, {'path': path, 'label': label});
    if (recent.length > 5) recent.removeRange(5, recent.length);
    save();
  }
}

Future<void> openWorkspaceCommands(
  BuildContext context,
  List<(String, IconData, String)> destinations,
) async {
  final selected = await showDialog<Map<String, dynamic>>(
    context: context,
    builder: (_) => WorkspaceCommandDialog(destinations: destinations),
  );
  if (selected == null || !context.mounted) return;
  if (selected['module'] == 'students' && selected['student_id'] != null) {
    showStudentGridPreview(context, selected['student_id']);
  } else {
    workspaceNavigation.remember(selected['path'], selected['label']);
    context.go(selected['path']);
  }
}

class WorkspaceCommandDialog extends StatefulWidget {
  final List<(String, IconData, String)> destinations;
  const WorkspaceCommandDialog({super.key, required this.destinations});
  @override
  State<WorkspaceCommandDialog> createState() => _WorkspaceCommandDialogState();
}

class _WorkspaceCommandDialogState extends State<WorkspaceCommandDialog> {
  final search = TextEditingController();
  Timer? debounce;
  CancelToken? cancellation;
  List<dynamic> matches = [];
  int page = 1, total = 0, generation = 0;
  bool busy = false;
  String? error;
  @override
  void dispose() {
    debounce?.cancel();
    cancellation?.cancel();
    search.dispose();
    super.dispose();
  }

  void changed(String value) {
    debounce?.cancel();
    cancellation?.cancel();
    generation++;
    setState(() {
      error = null;
      matches = [];
      total = 0;
      page = 1;
      busy = value.trim().length >= 2;
    });
    if (value.trim().length >= 2) {
      debounce = Timer(const Duration(milliseconds: 300), () => load(1));
    }
  }

  Future<void> load(int next) async {
    debounce?.cancel();
    cancellation?.cancel();
    if (search.text.trim().length < 2) return;
    final ticket = ++generation;
    cancellation = CancelToken();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await api.request(
        '/v1/grids/search/global',
        query: {'q': search.text.trim(), 'page': next, 'size': 20},
        cancelToken: cancellation,
      );
      if (mounted && ticket == generation) {
        setState(() {
          matches = result['items'];
          total = result['total'] ?? matches.length;
          page = next;
        });
      }
    } catch (e) {
      if (mounted &&
          ticket == generation &&
          !(e is DioException && CancelToken.isCancel(e))) {
        setState(() {
          error = errorText(e);
          matches = [];
        });
      }
    } finally {
      if (mounted && ticket == generation) setState(() => busy = false);
    }
  }

  void choose(Map<String, dynamic> value) => Navigator.pop(context, value);
  @override
  Widget build(BuildContext context) => Dialog(
    child: SizedBox(
      width: 680,
      height: 540,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: search,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Search workspace',
                hintText: 'Search records or jump to a page',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: IconButton(
                  tooltip: 'Close command palette',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ),
              onChanged: changed,
              onSubmitted: (_) => load(1),
            ),
          ),
          if (busy) const LinearProgressIndicator(minHeight: 2),
          if (error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                children: [
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => load(page),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry search'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: ListView(
              children: [
                if (search.text.trim().length == 1)
                  const ListTile(
                    title: Text(
                      'Enter at least two characters to search records.',
                    ),
                  ),
                if (!busy &&
                    error == null &&
                    search.text.trim().length >= 2 &&
                    matches.isEmpty)
                  const ListTile(
                    title: Text('No matching records'),
                    subtitle: Text(
                      'Try a name, company, role or student identifier.',
                    ),
                  ),
                for (final match in matches)
                  ListTile(
                    leading: Icon(
                      match['module'] == 'students'
                          ? Icons.person_outline
                          : Icons.business_outlined,
                    ),
                    title: gridHighlighted(
                      '${match['label'] ?? ''}',
                      search.text,
                    ),
                    subtitle: Text(
                      '${match['secondary'] ?? ''} · ${fieldLabel(match['module'])}',
                    ),
                    onTap: busy
                        ? null
                        : () => choose(Map<String, dynamic>.from(match)),
                  ),
                if (search.text.isEmpty &&
                    workspaceNavigation.recent.isNotEmpty)
                  const ListTile(
                    dense: true,
                    title: Text('Recent Pages · Last 5'),
                  ),
                if (search.text.isEmpty)
                  for (final item
                      in workspaceNavigation.recent
                          .where((item) => canOpenWorkspace('${item['path']}'))
                          .take(5))
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.history),
                      title: Text(item['label']),
                      onTap: () => choose({
                        'path': item['path'],
                        'label': item['label'],
                      }),
                    ),
                const ListTile(dense: true, title: Text('Quick access')),
                for (final item in widget.destinations.where(
                  (d) => d.$1.toLowerCase().contains(search.text.toLowerCase()),
                ))
                  ListTile(
                    dense: true,
                    leading: Icon(item.$2),
                    title: Text(item.$1),
                    onTap: () => choose({'path': item.$3, 'label': item.$1}),
                  ),
              ],
            ),
          ),
          if (search.text.trim().length >= 2 && error == null)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(child: Text('$total matches · Page $page')),
                  IconButton(
                    tooltip: 'Previous search results',
                    onPressed: busy || page == 1 ? null : () => load(page - 1),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    tooltip: 'Next search results',
                    onPressed: busy || page * 20 >= total
                        ? null
                        : () => load(page + 1),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}
