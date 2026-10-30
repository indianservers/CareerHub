part of '../main.dart';

class AppShell extends StatefulWidget {
  final String path;
  final Widget child;
  const AppShell({super.key, required this.path, required this.child});
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  String get path => widget.path;
  Widget get child => widget.child;
  bool collapsed = false;
  final pendingCounts = <String, int>{};
  int countGeneration = 0;
  Set<String> get expandedMenus => workspaceNavigation.expandedGroups;
  @override
  void initState() {
    super.initState();
    workspaceNavigation.addListener(refreshNavigation);
    refreshCounts();
    workspaceNavigation.load().then((_) {
      if (mounted) {
        setState(() => collapsed = workspaceNavigation.collapsed);
        rememberPage();
      }
    });
  }

  @override
  void didUpdateWidget(AppShell old) {
    super.didUpdateWidget(old);
    if (old.path != path) {
      rememberPage();
      refreshCounts();
    }
  }

  void refreshNavigation() {
    if (mounted) setState(() {});
  }

  Future<void> refreshCounts() async {
    if (!api.can('companies.read')) return;
    final generation = ++countGeneration;
    try {
      final data = await api.request('$lifecycleRoot/dashboard');
      final pending = data['pending_actions'] as Map? ?? {};
      if (!mounted || generation != countGeneration) return;
      setState(() {
        pendingCounts['/offers'] =
            ((pending['offer_drafts'] ?? 0) as num).toInt() +
            ((pending['offers_awaiting_release'] ?? 0) as num).toInt();
        pendingCounts['/attendance'] =
            ((pending['unmarked_attendance'] ?? 0) as num).toInt();
      });
    } catch (_) {
      if (mounted && generation == countGeneration) {
        setState(pendingCounts.clear);
      }
    }
  }

  String get breadcrumb {
    if (path == '/') return 'Placement workspace';
    if (path.startsWith('/students/') && path != '/students/add') {
      return 'Students / Student profile';
    }
    if (path.startsWith('/placement/requirements')) {
      return 'Placement Intelligence / Hiring requirements';
    }
    if (path.startsWith('/placement/outreach')) return 'Placement / Outreach';
    if (path.startsWith('/placement/follow-ups')) {
      return 'Placement / Follow-up queue';
    }
    if (path.startsWith('/placement/analytics')) return 'Placement / Analytics';
    if (path.startsWith('/companies/watchlists')) {
      return 'Companies / Watchlists & Alerts';
    }
    if (path.startsWith('/placement/intelligence')) {
      return 'Placement Intelligence';
    }
    if (path.startsWith('/companies/fit')) return 'Companies / Fit explorer';
    if (path.startsWith('/companies/recruiters')) {
      return 'Companies / Recruiter research';
    }
    if (path.startsWith('/companies/discover')) return 'Companies / Discovery';
    if (path.startsWith('/companies/prospects')) {
      return 'Companies / Saved prospects';
    }
    if (path.startsWith('/companies/')) return 'Companies / Company profile';
    if (path.startsWith('/drives/')) {
      return 'Placement drives / ${path.endsWith('/new') ? 'Create drive' : 'Drive details'}';
    }
    final destination = destinations.where((item) => item.$3 == path);
    return destination.isNotEmpty
        ? destination.first.$1
        : path
              .split('/')
              .where((part) => part.isNotEmpty)
              .map(fieldLabel)
              .join(' / ');
  }

  String get mobileTitle {
    if (path == '/') return 'Home';
    if (path == '/students/add') return 'Add student';
    if (path.startsWith('/students/')) return 'Student profile';
    if (path.startsWith('/drives/')) return 'Drive';
    if (path.startsWith('/forms')) return 'Forms';
    if (path.startsWith('/pool-')) return 'Pool recruitment';
    if (path.startsWith('/external-students')) return 'External students';
    final match = destinations.where((d) => d.$3 == path);
    return match.isEmpty
        ? breadcrumb.split(' / ').last
        : match.first.$1.split(' — ').first;
  }

  @override
  void dispose() {
    workspaceNavigation.removeListener(refreshNavigation);
    super.dispose();
  }

  void rememberPage() {
    final match = destinations.where((d) => d.$3 == path);
    if (match.isNotEmpty) {
      workspaceNavigation.remember(path, match.first.$1);
    } else if (path.startsWith('/students/')) {
      workspaceNavigation.remember(path, 'Student profile');
    } else if (path.startsWith('/companies/recruiters/prospects/')) {
      workspaceNavigation.remember(path, 'Recruiter prospect details');
    } else if (path.startsWith('/companies/prospects/')) {
      workspaceNavigation.remember(path, 'Prospect details');
    } else if (path.startsWith('/companies/')) {
      workspaceNavigation.remember(path, 'Company profile');
    }
  }

  List<(String, IconData, String)> get destinations => [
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
      (
        'Pool Recruitment Analytics',
        Icons.insights_outlined,
        '/pool-analytics',
      ),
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
    ('Overview', Icons.grid_view_rounded, '/'),
    if (api.can('students.read'))
      (
        'Search Students / Eligible Students',
        Icons.person_search_outlined,
        '/students',
      ),
    if (api.can('students.read'))
      (
        'Manage Students (Add, Edit, Delete)',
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
      ('Company Profiles', Icons.business_outlined, '/companies'),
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
      'Drives',
      Icons.work_outline,
      api.can('companies.read') ? '/drives' : '/opportunities',
    ),
    if (api.can('companies.read'))
      ('Job openings', Icons.work_outline_rounded, '/jobs'),
    if (api.can('companies.read'))
      ('HR contacts', Icons.badge_outlined, '/contacts'),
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
  List<(String, IconData, List<(String, IconData, String)>)> get menuGroups {
    final remaining = destinations.where((d) => d.$3 != '/').toList();
    List<(String, IconData, String)> take(Set<String> paths) {
      final items = remaining.where((d) => paths.contains(d.$3)).toList();
      remaining.removeWhere((d) => paths.contains(d.$3));
      return items;
    }

    return [
      (
        'Recruitment',
        Icons.groups_outlined,
        take({
          '/pool-drives',
          '/pool-applications',
          '/pool-pipeline',
          '/pool-analytics',
        }),
      ),
      (
        'Forms & Registrations',
        Icons.dynamic_form_outlined,
        take({
          '/forms',
          '/forms/published',
          '/forms/templates',
          '/forms/builder',
          '/forms/responses',
          '/forms/campaigns',
          '/forms/analytics',
        }),
      ),
      (
        'Career Preparation',
        Icons.auto_awesome_outlined,
        take({
          '/career-preparation/mock-interviews',
          '/career-preparation/aptitude-tests',
          '/career-preparation/technical-assessments',
          '/career-preparation/communication-skills',
          '/career-preparation/resume-analyzer',
          '/career-preparation/ai-interview-coach',
        }),
      ),
      (
        'Student Management',
        Icons.school_outlined,
        take({
          '/students',
          '/external-students',
          '/workflows/students',
          '/students/add',
          '/settings/student360',
          '/academics',
          '/grids/backlogs',
          '/grids/skills',
          '/grids/certifications',
          '/criteria',
          '/exports',
          if (api.user?['student_id'] != null)
            '/students/${api.user!['student_id']}',
        }),
      ),
      (
        'Company Management',
        Icons.business_outlined,
        take({
          '/companies',
          '/companies/discover',
          '/companies/prospects',
          '/companies/recruiters/discover',
          '/companies/recruiters/prospects',
          '/companies/fit',
          '/companies/watchlists',
          '/placement/intelligence',
          '/placement/requirements',
          '/contacts',
          '/jobs',
          '/follow-ups',
        }),
      ),
      (
        'Placement',
        Icons.work_outline,
        take({
          '/drives',
          '/opportunities',
          '/applications',
          '/shortlists',
          '/rounds',
          '/interviews',
          '/workflows/interviews',
          '/attendance',
          '/offers',
          '/grids/joining',
          '/grids/results',
          '/calendar',
          '/timeline',
          '/communications',
          '/placement/outreach',
          '/placement/resumes',
          '/placement/follow-ups',
          '/operational-imports',
        }),
      ),
      (
        'Reports & Analytics',
        Icons.insights_outlined,
        take({
          '/reports',
          '/analytics',
          '/custom-reports',
          '/placement/analytics',
        }),
      ),
      ('Administration & Account', Icons.settings_outlined, remaining),
    ].where((group) => group.$3.isNotEmpty).toList();
  }

  bool selectedPage(String target) =>
      path == target ||
      (target != '/' &&
          !destinations.any((d) => d.$3 == path) &&
          path.startsWith('$target/'));

  Widget menuItem(BuildContext context, (String, IconData, String) item) {
    final selected = selectedPage(item.$3);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? const Color(0xFFEDF2FF) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: ListTile(
          dense: true,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          leading: Icon(
            item.$2,
            size: 19,
            color: selected ? blue : const Color(0xFF64748B),
          ),
          title: Text(
            item.$1,
            style: TextStyle(
              color: selected ? blue : const Color(0xFF52627A),
              fontSize: 13,
            ),
          ),
          trailing: (pendingCounts[item.$3] ?? 0) == 0
              ? null
              : Tooltip(
                  message: '${pendingCounts[item.$3]} pending actions',
                  child: Semantics(
                    label: '${pendingCounts[item.$3]} pending actions',
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEAF0FF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '${pendingCounts[item.$3]}',
                        style: const TextStyle(color: navy, fontSize: 11),
                      ),
                    ),
                  ),
                ),
          onTap: () {
            if (Scaffold.maybeOf(context)?.isDrawerOpen ?? false) {
              Scaffold.of(context).closeDrawer();
            }
            context.go(item.$3);
          },
        ),
      ),
    );
  }

  Widget sidebar(BuildContext context) {
    if (collapsed && MediaQuery.sizeOf(context).width >= 1050) {
      return Material(
        color: workspaceSurface,
        child: SizedBox(
          width: 72,
          child: SafeArea(
            child: Column(
              children: [
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Icon(Icons.school_rounded, color: navy),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      for (final item in destinations)
                        Tooltip(
                          message: item.$1,
                          child: IconButton(
                            tooltip: item.$1,
                            onPressed: () => context.go(item.$3),
                            icon: Icon(
                              item.$2,
                              color: path == item.$3
                                  ? const Color(0xFF87ABFF)
                                  : const Color(0xFFACBAD3),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Sign out',
                  onPressed: () => api.logout(),
                  icon: const Icon(Icons.logout, color: navy),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return Material(
      color: workspaceSurface,
      child: Container(
        width: 248,
        padding: const EdgeInsets.fromLTRB(12, 24, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(padding: EdgeInsets.only(left: 10), child: Brand()),
            const SizedBox(height: 36),
            const Padding(
              padding: EdgeInsets.only(left: 14),
              child: Text(
                'PLACEMENT WORKSPACE',
                style: TextStyle(
                  color: Color(0xFF8495B7),
                  fontSize: 10,
                  letterSpacing: 1.5,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Expanded(
              child: ListView(
                children: [
                  menuItem(context, destinations.first),
                  ExpansionTile(
                    key: const PageStorageKey('recent-pages'),
                    initiallyExpanded: true,
                    iconColor: muted,
                    collapsedIconColor: muted,
                    leading: const Icon(
                      Icons.history,
                      color: Color(0xFF64748B),
                      size: 20,
                    ),
                    title: const Text(
                      'Recent Pages · Last 5',
                      style: TextStyle(color: navy, fontSize: 13),
                    ),
                    children: [
                      if (workspaceNavigation.recent.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                            'Your visited pages appear here.',
                            style: TextStyle(color: muted, fontSize: 12),
                          ),
                        ),
                      for (final item
                          in workspaceNavigation.recent
                              .where(
                                (item) => canOpenWorkspace('${item['path']}'),
                              )
                              .take(5))
                        menuItem(context, (
                          '${item['label']}',
                          Icons.history,
                          '${item['path']}',
                        )),
                    ],
                  ),
                  for (final group in menuGroups)
                    ExpansionTile(
                      backgroundColor: group.$3.any((d) => selectedPage(d.$3))
                          ? const Color(0xFFEEF3FF)
                          : null,
                      collapsedBackgroundColor:
                          group.$3.any((d) => selectedPage(d.$3))
                          ? const Color(0xFFEEF3FF)
                          : null,
                      key: ValueKey(
                        '${group.$1}:${group.$3.any((d) => selectedPage(d.$3))}',
                      ),
                      initiallyExpanded:
                          expandedMenus.contains(group.$1) ||
                          group.$3.any((d) => selectedPage(d.$3)),
                      onExpansionChanged: (open) {
                        if (open) {
                          expandedMenus.add(group.$1);
                        } else {
                          expandedMenus.remove(group.$1);
                        }
                        workspaceNavigation.save();
                      },
                      iconColor: muted,
                      collapsedIconColor: muted,
                      leading: Icon(
                        group.$2,
                        color: const Color(0xFF64748B),
                        size: 20,
                      ),
                      title: Text(
                        group.$1,
                        style: const TextStyle(
                          color: navy,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      childrenPadding: const EdgeInsets.only(left: 10),
                      children: [
                        for (final item in group.$3) menuItem(context, item),
                      ],
                    ),
                ],
              ),
            ),
            const Divider(color: workspaceLine),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 6),
              leading: CircleAvatar(
                backgroundColor: const Color(0xFFEAF0FF),
                child: Text(
                  (api.user?['name'] as String? ?? 'U').substring(0, 1),
                  style: const TextStyle(color: navy),
                ),
              ),
              title: Text(
                api.user?['name'] ?? '',
                maxLines: 1,
                style: const TextStyle(color: navy, fontSize: 12),
              ),
              subtitle: const Text(
                'Institution workspace',
                style: TextStyle(color: Color(0xFF64748B), fontSize: 10),
              ),
              trailing: IconButton(
                tooltip: 'Sign out',
                icon: const Icon(Icons.logout, size: 18, color: muted),
                onPressed: () async {
                  try {
                    await api.logout();
                  } catch (e) {
                    if (context.mounted) {
                      toast(context, errorText(e));
                    }
                  }
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (path == '/criteria' ||
          path.startsWith('/criteria/') ||
          [
            '/students',
            '/companies',
            '/contacts',
            '/follow-ups',
          ].contains(path)) {
        return child;
      }
      final desktop = box.maxWidth >= 1050;
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
              openWorkspaceCommands(context, destinations),
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
              openWorkspaceCommands(context, destinations),
        },
        child: Scaffold(
          floatingActionButton: desktop && api.user?['ruhi_access'] == true
              ? FloatingActionButton.small(
                  heroTag: 'ruhi-bot',
                  tooltip: 'Chat with Ruhi Robo',
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => const RuhiChatDialog(),
                  ),
                  child: const Icon(Icons.support_agent_rounded),
                )
              : null,
          drawer: desktop ? null : Drawer(child: Builder(builder: sidebar)),
          body: SafeArea(
            bottom: false,
            child: Row(
              children: [
                if (desktop) sidebar(context),
                Expanded(
                  child: Column(
                    children: [
                      Container(
                        height: desktop ? 60 : 52,
                        color: Colors.white,
                        padding: EdgeInsets.symmetric(
                          horizontal: desktop ? 24 : 8,
                        ),
                        child: Row(
                          children: [
                            if (desktop)
                              IconButton(
                                tooltip: collapsed
                                    ? 'Expand sidebar'
                                    : 'Collapse sidebar',
                                onPressed: () => setState(() {
                                  collapsed = !collapsed;
                                  workspaceNavigation.collapsed = collapsed;
                                  workspaceNavigation.save();
                                }),
                                icon: Icon(
                                  collapsed ? Icons.menu_open : Icons.menu,
                                ),
                              ),
                            if (!desktop)
                              Builder(
                                builder: (context) => IconButton(
                                  tooltip: 'Open navigation menu',
                                  icon: const Icon(Icons.menu),
                                  onPressed: () =>
                                      Scaffold.of(context).openDrawer(),
                                ),
                              ),
                            if (desktop)
                              const Icon(
                                Icons.account_balance_outlined,
                                size: 18,
                                color: muted,
                              ),
                            if (desktop) const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    desktop ? breadcrumb : mobileTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  if (desktop)
                                    const Text(
                                      'Training & Placement Cell',
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: muted,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip:
                                  'Search records & commands · Ctrl+K / Cmd+K',
                              onPressed: () =>
                                  openWorkspaceCommands(context, destinations),
                              icon: const Icon(Icons.search, size: 21),
                            ),
                            if (desktop)
                              IconButton(
                                tooltip: 'Favorite this page',
                                onPressed: () => setState(() {
                                  workspaceNavigation.favorites.contains(path)
                                      ? workspaceNavigation.favorites.remove(
                                          path,
                                        )
                                      : workspaceNavigation.favorites.add(path);
                                  workspaceNavigation.save();
                                }),
                                icon: Icon(
                                  workspaceNavigation.favorites.contains(path)
                                      ? Icons.star
                                      : Icons.star_outline,
                                  size: 20,
                                  color:
                                      workspaceNavigation.favorites.contains(
                                        path,
                                      )
                                      ? const Color(0xFFA87800)
                                      : muted,
                                ),
                              ),
                            if (desktop)
                              PopupMenuButton<String>(
                                tooltip: 'Pinned actions & favorites',
                                onSelected: (value) {
                                  if (value == 'pin') {
                                    workspaceNavigation.pinned.contains(path)
                                        ? workspaceNavigation.pinned.remove(
                                            path,
                                          )
                                        : workspaceNavigation.pinned.add(path);
                                    workspaceNavigation.save();
                                  } else {
                                    context.go(value);
                                  }
                                },
                                itemBuilder: (_) => [
                                  const PopupMenuItem(
                                    value: 'pin',
                                    child: Text('Pin / unpin current page'),
                                  ),
                                  for (final item in destinations.where(
                                    (d) =>
                                        workspaceNavigation.pinned.contains(
                                          d.$3,
                                        ) ||
                                        workspaceNavigation.favorites.contains(
                                          d.$3,
                                        ),
                                  ))
                                    PopupMenuItem(
                                      value: item.$3,
                                      child: Text(item.$1),
                                    ),
                                ],
                                icon: const Icon(
                                  Icons.push_pin_outlined,
                                  size: 19,
                                ),
                              ),
                            if (!desktop)
                              IconButton(
                                tooltip: 'Notifications',
                                onPressed: () => context.go('/notifications'),
                                icon: const Icon(
                                  Icons.notifications_outlined,
                                  size: 21,
                                ),
                              ),
                            if (!desktop && api.user?['ruhi_access'] == true)
                              IconButton(
                                tooltip: 'Chat with Ruhi',
                                onPressed: () => showDialog<void>(
                                  context: context,
                                  builder: (_) => const RuhiChatDialog(),
                                ),
                                icon: const Icon(
                                  Icons.support_agent_outlined,
                                  size: 21,
                                ),
                              ),
                            if (desktop)
                              const Icon(
                                Icons.shield_outlined,
                                color: Color(0xFF249B77),
                                size: 16,
                              ),
                            const SizedBox(width: 6),
                            if (desktop)
                              const Text(
                                'Secure workspace',
                                style: TextStyle(color: muted, fontSize: 12),
                              ),
                          ],
                        ),
                      ),
                      Expanded(child: child),
                    ],
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar:
              desktop || MediaQuery.viewInsetsOf(context).bottom > 0
              ? null
              : Builder(
                  builder: (panel) => MobileWorkspaceNavigation(
                    path: path,
                    onMore: () => Scaffold.of(panel).openDrawer(),
                  ),
                ),
        ),
      );
    },
  );
}
