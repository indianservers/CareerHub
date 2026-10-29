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
  @override
  void initState() {
    super.initState();
    workspaceNavigation.load().then((_) {
      if (mounted) setState(() => collapsed = workspaceNavigation.collapsed);
    });
  }

  @override
  void didUpdateWidget(AppShell old) {
    super.didUpdateWidget(old);
    if (old.path != path) {
      final match = destinations.where((d) => d.$3 == path);
      if (match.isNotEmpty) workspaceNavigation.remember(path, match.first.$1);
    }
  }

  List<(String, IconData, String)> get destinations => [
    ('Overview', Icons.grid_view_rounded, '/'),
    if (api.can('students.read'))
      ('Students', Icons.people_outline_rounded, '/students'),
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
    if (api.can('companies.read'))
      ('Companies', Icons.business_outlined, '/companies'),
    (
      'Drives',
      Icons.work_outline,
      api.can('companies.read') ? '/drives' : '/opportunities',
    ),
    if (api.can('companies.read'))
      ('Job openings', Icons.work_outline_rounded, '/jobs'),
    if (api.can('companies.read'))
      ('HR contacts', Icons.badge_outlined, '/contacts'),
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
    ('Interviews', Icons.forum_outlined, '/interviews'),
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
    if (api.can('companies.write'))
      ('Communication drafts', Icons.mail_outline, '/communications'),
    if (api.can('admin.write'))
      ('Settings', Icons.settings_outlined, '/settings'),
  ];
  Widget sidebar(BuildContext context) {
    if (collapsed && MediaQuery.sizeOf(context).width >= 1050) {
      return Container(
        width: 72,
        color: navy,
        child: SafeArea(
          child: Column(
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Icon(Icons.school_rounded, color: Colors.white),
              ),
              Expanded(
                child: ListView(
                  children: [
                    for (final item in destinations)
                      Tooltip(
                        message: item.$1,
                        child: IconButton(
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
                icon: const Icon(Icons.logout, color: Colors.white),
              ),
            ],
          ),
        ),
      );
    }
    return Container(
      width: 240,
      color: navy,
      padding: const EdgeInsets.fromLTRB(18, 30, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(left: 10),
            child: Brand(light: true),
          ),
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
              children: destinations.map((item) {
                final selected =
                    path == item.$3 ||
                    (item.$3 != '/' &&
                        !item.$3.contains('upcoming') &&
                        path.startsWith('${item.$3}/'));
                return Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Material(
                    color: selected ? blue : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    child: ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      leading: Icon(
                        item.$2,
                        size: 19,
                        color: selected
                            ? Colors.white
                            : const Color(0xFF97A9C8),
                      ),
                      title: Text(
                        item.$1,
                        style: TextStyle(
                          color: selected
                              ? Colors.white
                              : const Color(0xFFC4CFE2),
                          fontSize: 13,
                        ),
                      ),
                      trailing:
                          item.$3.contains('upcoming') && item.$1 != 'Academics'
                          ? const Icon(
                              Icons.lock_outline,
                              color: Color(0xFF61718E),
                              size: 12,
                            )
                          : null,
                      onTap: () {
                        if (Scaffold.maybeOf(context)?.isDrawerOpen ?? false) {
                          Scaffold.of(context).closeDrawer();
                        }
                        context.go(item.$3);
                      },
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          const Divider(color: Color(0xFF2A3954)),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 6),
            leading: CircleAvatar(
              backgroundColor: const Color(0xFF344766),
              child: Text(
                (api.user?['name'] as String? ?? 'U').substring(0, 1),
                style: const TextStyle(color: Colors.white),
              ),
            ),
            title: Text(
              api.user?['name'] ?? '',
              maxLines: 1,
              style: const TextStyle(color: Colors.white, fontSize: 12),
            ),
            subtitle: const Text(
              'Institution workspace',
              style: TextStyle(color: Color(0xFF91A1BD), fontSize: 10),
            ),
            trailing: IconButton(
              tooltip: 'Sign out',
              icon: const Icon(Icons.logout, size: 18, color: Colors.white70),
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
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final desktop = box.maxWidth >= 1050;
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
              openWorkspaceCommands(context, destinations),
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
              openWorkspaceCommands(context, destinations),
        },
        child: Scaffold(
          drawer: desktop ? null : Drawer(child: Builder(builder: sidebar)),
          body: Row(
            children: [
              if (desktop) sidebar(context),
              Expanded(
                child: Column(
                  children: [
                    Container(
                      height: 64,
                      color: Colors.white,
                      padding: EdgeInsets.symmetric(
                        horizontal: desktop ? 36 : 16,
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
                                icon: const Icon(Icons.menu),
                                onPressed: () =>
                                    Scaffold.of(context).openDrawer(),
                              ),
                            ),
                          const Icon(
                            Icons.account_balance_outlined,
                            size: 18,
                            color: muted,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  path == '/'
                                      ? 'Placement workspace'
                                      : path
                                            .split('/')
                                            .where((part) => part.isNotEmpty)
                                            .take(2)
                                            .map(fieldLabel)
                                            .join(' / '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const Text(
                                  'Training & Placement Cell',
                                  style: TextStyle(fontSize: 10, color: muted),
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
                                    ? workspaceNavigation.favorites.remove(path)
                                    : workspaceNavigation.favorites.add(path);
                                workspaceNavigation.save();
                              }),
                              icon: Icon(
                                workspaceNavigation.favorites.contains(path)
                                    ? Icons.star
                                    : Icons.star_outline,
                                size: 20,
                                color:
                                    workspaceNavigation.favorites.contains(path)
                                    ? const Color(0xFFA87800)
                                    : muted,
                              ),
                            ),
                          PopupMenuButton<String>(
                            tooltip: 'Pinned actions & favorites',
                            onSelected: (value) {
                              if (value == 'pin') {
                                workspaceNavigation.pinned.contains(path)
                                    ? workspaceNavigation.pinned.remove(path)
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
                                    workspaceNavigation.pinned.contains(d.$3) ||
                                    workspaceNavigation.favorites.contains(
                                      d.$3,
                                    ),
                              ))
                                PopupMenuItem(
                                  value: item.$3,
                                  child: Text(item.$1),
                                ),
                            ],
                            icon: const Icon(Icons.push_pin_outlined, size: 19),
                          ),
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
          bottomNavigationBar: desktop
              ? null
              : NavigationBar(
                  selectedIndex: path.startsWith('/students')
                      ? 1
                      : path.startsWith('/companies') ||
                            path.startsWith('/opportunities')
                      ? 2
                      : 0,
                  onDestinationSelected: (index) => context.go(
                    index == 0
                        ? '/'
                        : index == 1
                        ? api.can('students.read')
                              ? '/students'
                              : '/students/${api.user?['student_id']}'
                        : api.can('companies.read')
                        ? '/companies'
                        : '/opportunities',
                  ),
                  destinations: [
                    const NavigationDestination(
                      icon: Icon(Icons.grid_view_outlined),
                      label: 'Home',
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.person_outline),
                      label: api.can('students.read')
                          ? 'Students'
                          : 'My profile',
                    ),
                    NavigationDestination(
                      icon: const Icon(Icons.business_outlined),
                      label: api.can('companies.read')
                          ? 'Companies'
                          : 'Opportunities',
                    ),
                  ],
                ),
        ),
      );
    },
  );
}
