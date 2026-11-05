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
  int unreadNotifications = 0;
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
      final inbox = await api.request('/v1/communications/inbox');
      if (!mounted || generation != countGeneration) return;
      setState(() {
        unreadNotifications = (inbox['unread'] as num? ?? 0).toInt();
        pendingCounts['/offers'] =
            ((pending['offer_drafts'] ?? 0) as num).toInt() +
            ((pending['offers_awaiting_release'] ?? 0) as num).toInt();
        pendingCounts['/attendance'] =
            ((pending['unmarked_attendance'] ?? 0) as num).toInt();
        pendingCounts['/hiring'] =
            (pendingCounts['/offers'] ?? 0) +
            (pendingCounts['/attendance'] ?? 0);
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
    if (path == '/hiring' || path.startsWith('/pool-')) return 'Hiring Drives';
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

  List<(String, IconData, String)> get destinations => workspaceDestinations();
  List<(String, IconData, List<(String, IconData, String)>)> get menuGroups {
    final primaryPaths = primaryWorkspaceDestinations()
        .map((d) => d.$3)
        .toSet();
    final remaining = destinations
        .where((d) => !primaryPaths.contains(d.$3))
        .toList();
    List<(String, IconData, String)> take(Set<String> paths) {
      final items = remaining.where((d) => paths.contains(d.$3)).toList();
      remaining.removeWhere((d) => paths.contains(d.$3));
      return items;
    }

    return [
      (
        'Students',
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
          if (api.user?['student_id'] != null)
            '/students/${api.user!['student_id']}',
        }),
      ),
      (
        'Companies & Contacts',
        Icons.business_outlined,
        take({
          '/companies',
          '/contacts',
          '/companies/discover',
          '/companies/prospects',
          '/companies/recruiters/discover',
          '/companies/recruiters/prospects',
          '/companies/fit',
          '/companies/watchlists',
          '/placement/intelligence',
          '/placement/requirements',
          '/jobs',
          '/follow-ups',
          '/placement/outreach',
          '/placement/follow-ups',
          '/communications',
        }),
      ),
      (
        'Hiring Drives',
        Icons.work_outline,
        take({
              '/hiring',
              '/drives',
              '/pool-drives',
              '/opportunities',
              '/forms',
              '/forms/published',
              '/forms/templates',
              '/forms/builder',
              '/forms/responses',
              '/forms/campaigns',
              '/pool-applications',
              '/pool-pipeline',
              '/applications',
              '/criteria',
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
              '/placement/resumes',
            })
            .where((d) => {'/hiring', '/forms', '/calendar'}.contains(d.$3))
            .toList(),
      ),
      (
        'Reports',
        Icons.insights_outlined,
        take({
          '/reports',
          '/analytics',
          '/custom-reports',
          '/placement/analytics',
          '/pool-analytics',
          '/forms/analytics',
          '/exports',
        }),
      ),
      ('Settings', Icons.settings_outlined, remaining),
    ].where((group) => group.$3.isNotEmpty).toList();
  }

  bool selectedPage(String target) =>
      (target == '/hiring' &&
          {
            '/drives',
            '/pool-drives',
            '/applications',
            '/pool-applications',
            '/pool-pipeline',
            '/shortlists',
            '/rounds',
            '/interviews',
            '/attendance',
            '/offers',
            '/grids/joining',
            '/grids/results',
          }.any((route) => path == route || path.startsWith('$route/'))) ||
      path == target ||
      (target != '/' &&
          !destinations.any((d) => d.$3 == path) &&
          path.startsWith('$target/'));

  Widget referenceHeader(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'Toggle sidebar',
        onPressed: () => setState(() {
          collapsed = !collapsed;
          workspaceNavigation.collapsed = collapsed;
          workspaceNavigation.save();
        }),
        icon: const Icon(Icons.arrow_back, size: 20),
      ),
      const SizedBox(width: 4),
      Expanded(
        child: Align(
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 690),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => openWorkspaceCommands(context, destinations),
              child: Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .85),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFCDDCF5)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.search, size: 20, color: Color(0xFF506893)),
                    SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        'Search students, companies, drives, applications...',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    ),
                    Text(
                      'Ctrl + K',
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 20),
      IconButton(
        tooltip: 'Notifications',
        onPressed: () => context.go('/notifications'),
        icon: Badge(
          isLabelVisible: unreadNotifications > 0,
          label: Text('$unreadNotifications'),
          child: const Icon(Icons.notifications_outlined, size: 22),
        ),
      ),
      const SizedBox(width: 14),
      IconButton(
        tooltip: 'Settings',
        onPressed: () => context.go(
          api.can('admin.write') ? '/settings' : '/account-security',
        ),
        icon: const Icon(Icons.settings_outlined, size: 22),
      ),
      const SizedBox(width: 24),
      CircleAvatar(
        radius: 17,
        backgroundColor: const Color(0xFFD7E5FF),
        child: Text(
          (api.user?['name'] as String? ?? 'U').characters.firstOrNull
                  ?.toUpperCase() ??
              'U',
          style: const TextStyle(color: Color(0xFF21365F), fontSize: 14),
        ),
      ),
      if (MediaQuery.sizeOf(context).width >= 1200) ...[
        const SizedBox(width: 12),
        Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              api.can('admin.write')
                  ? 'Placement Officer'
                  : api.can('companies.read')
                  ? 'Placement Assistant'
                  : 'Student',
              style: const TextStyle(fontSize: 12),
            ),
            const Text(
              'Training & Placement Cell',
              style: TextStyle(fontSize: 11, color: muted),
            ),
          ],
        ),
      ],
      const SizedBox(width: 16),
      PopupMenuButton<String>(
        tooltip: 'Account',
        onSelected: (v) {
          if (v == 'logout') api.logout();
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'logout', child: Text('Sign out')),
        ],
        icon: const Icon(Icons.keyboard_arrow_down, size: 20),
      ),
    ],
  );

  Widget sidebar(BuildContext context) {
    if (!collapsed || MediaQuery.sizeOf(context).width < 1050) {
      return preciseSidebar(context);
    }
    return Material(
      color: const Color(0xFF102142),
      child: SizedBox(
        width: 72,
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
                icon: const Icon(Icons.logout, color: Colors.white),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final desktop = box.maxWidth >= 1050;
      final crumbs = workspaceBreadcrumbs(path);
      final (String, String)? mobileParent =
          UiLayout.mobile(context) &&
              path != '/' &&
              (crumbs.length > 1 || path.startsWith('/students/'))
          ? (crumbs.length > 1 ? crumbs[crumbs.length - 2] : ('Home', '/'))
          : null;
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
              openWorkspaceCommands(context, destinations),
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
              openWorkspaceCommands(context, destinations),
        },
        child: Scaffold(
          drawer: desktop ? null : Drawer(child: Builder(builder: sidebar)),
          body: RuhiLauncherLayer(
            enabled:
                api.user?['ruhi_access'] == true && !UiLayout.mobile(context),
            page: path,
            onOpen: () => showDialog<void>(
              context: context,
              builder: (_) => const RuhiChatDialog(),
            ),
            child: SafeArea(
              bottom: false,
              child: Row(
                children: [
                  if (desktop) sidebar(context),
                  Expanded(
                    child: Column(
                      children: [
                        Container(
                          height: desktop
                              ? math.max(
                                  56,
                                  (MediaQuery.textScalerOf(context).scale(12) +
                                              MediaQuery.textScalerOf(context)
                                                  .scale(11)) *
                                          1.3 +
                                      8,
                                )
                              : math.max(
                                  52,
                                  MediaQuery.textScalerOf(context).scale(14) *
                                          1.3 +
                                      12,
                                ),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Color(0xFFE1EFFF),
                                Color(0xFFE4E4FF),
                                Color(0xFFEAF4FF),
                              ],
                            ),
                          ),
                          padding: EdgeInsets.symmetric(
                            horizontal: desktop ? 12 : 8,
                          ),
                          child: desktop
                              ? referenceHeader(context)
                              : Row(
                                  children: [
                                    if (desktop)
                                      IconButton(
                                        tooltip: collapsed
                                            ? 'Expand sidebar'
                                            : 'Collapse sidebar',
                                        onPressed: () => setState(() {
                                          collapsed = !collapsed;
                                          workspaceNavigation.collapsed =
                                              collapsed;
                                          workspaceNavigation.save();
                                        }),
                                        icon: Icon(
                                          collapsed
                                              ? Icons.menu_open
                                              : Icons.menu,
                                        ),
                                      ),
                                    if (!desktop)
                                      Builder(
                                        builder: (context) => IconButton(
                                          tooltip: mobileParent == null
                                              ? 'Open navigation menu'
                                              : 'Back to ${mobileParent.$1}',
                                          icon: Icon(
                                            mobileParent == null
                                                ? Icons.menu
                                                : Icons.arrow_back_rounded,
                                          ),
                                          onPressed: () {
                                            if (mobileParent != null) {
                                              context.go(mobileParent.$2);
                                            } else {
                                              Scaffold.of(context).openDrawer();
                                            }
                                          },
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
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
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
                                      tooltip: 'Search records & commands · Ctrl+K / Cmd+K',
                                      onPressed: () => openWorkspaceCommands(
                                        context,
                                        destinations,
                                      ),
                                      icon: const Icon(Icons.search, size: 21),
                                    ),
                                    if (desktop)
                                      IconButton(
                                        tooltip: 'Favorite this page',
                                        onPressed: () => setState(() {
                                          workspaceNavigation.favorites
                                                  .contains(path)
                                              ? workspaceNavigation.favorites
                                                    .remove(path)
                                              : workspaceNavigation.favorites
                                                    .add(path);
                                          workspaceNavigation.save();
                                        }),
                                        icon: Icon(
                                          workspaceNavigation.favorites
                                                  .contains(path)
                                              ? Icons.star
                                              : Icons.star_outline,
                                          size: 20,
                                          color:
                                              workspaceNavigation.favorites
                                                  .contains(path)
                                              ? const Color(0xFFA87800)
                                              : muted,
                                        ),
                                      ),
                                    if (desktop)
                                      PopupMenuButton<String>(
                                        tooltip: 'Pinned actions & favorites',
                                        onSelected: (value) {
                                          if (value == 'pin') {
                                            workspaceNavigation.pinned.contains(
                                                  path,
                                                )
                                                ? workspaceNavigation.pinned
                                                      .remove(path)
                                                : workspaceNavigation.pinned
                                                      .add(path);
                                            workspaceNavigation.save();
                                          } else {
                                            context.go(value);
                                          }
                                        },
                                        itemBuilder: (_) => [
                                          const PopupMenuItem(
                                            value: 'pin',
                                            child: Text(
                                              'Pin / unpin current page',
                                            ),
                                          ),
                                          for (final item in destinations.where(
                                            (d) =>
                                                workspaceNavigation.pinned
                                                    .contains(d.$3) ||
                                                workspaceNavigation.favorites
                                                    .contains(d.$3),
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
                                        onPressed: () =>
                                            context.go('/notifications'),
                                        icon: const Icon(
                                          Icons.notifications_outlined,
                                          size: 21,
                                        ),
                                      ),
                                    if (!desktop &&
                                        api.user?['ruhi_access'] == true)
                                      IconButton(
                                        tooltip: 'Chat with Ruhi',
                                        onPressed: () => showDialog<void>(
                                          context: context,
                                          builder: (_) =>
                                              const RuhiChatDialog(),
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
                                        style: TextStyle(
                                          color: muted,
                                          fontSize: 12,
                                        ),
                                      ),
                                  ],
                                ),
                        ),
                        Expanded(
                          child: SharedWorkspaceShell(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (!UiLayout.mobile(context))
                                  WorkspaceBreadcrumbs(path: path),
                                Expanded(child: child),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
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

extension _PreciseShell on _AppShellState {
  Widget preciseSidebar(BuildContext context) {
    Widget link(
      String label,
      IconData icon,
      String route, {
      bool nested = false,
    }) {
      final selected = selectedPage(route);
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
        child: Material(
          color: selected ? const Color(0xFF1D50CD) : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          child: InkWell(
            borderRadius: BorderRadius.circular(7),
            onTap: () {
              if (Scaffold.maybeOf(context)?.isDrawerOpen ?? false) {
                Scaffold.of(context).closeDrawer();
              }
              context.go(route);
            },
            child: Container(
              height: UiLayout.mobile(context) ? 44 : 36,
              padding: EdgeInsets.only(left: nested ? 20 : 13, right: 12),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: selected ? Colors.white : const Color(0xFFC0CCE5),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Text(
                      label.split(' — ').first,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'CampusCondensed',
                        fontSize: 13,
                        color: selected
                            ? Colors.white
                            : const Color(0xFFDFE7F7),
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                  if ((pendingCounts[route] ?? 0) > 0)
                    Tooltip(
                      message: '${pendingCounts[route]} pending actions',
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF294878),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '${pendingCounts[route]}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      key: const ValueKey('workspace-navigation'),
      width: 238,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0A1731), Color(0xFF102347), Color(0xFF0B1831)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 14, 14, 23),
            child: Row(
              children: [
                SizedBox(
                  width: 43,
                  height: 43,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: CampusButtons.blue,
                      borderRadius: BorderRadius.all(Radius.circular(11)),
                    ),
                    child: Icon(
                      Icons.school_rounded,
                      color: Colors.white,
                      size: 29,
                    ),
                  ),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'CampusHub',
                          style: TextStyle(
                            fontFamily: 'CampusCondensed',
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                        Text(
                          'Placement Workspace',
                          style: TextStyle(
                            fontFamily: 'CampusCondensed',
                            fontSize: 12,
                            color: Color(0xFFB1C1DD),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                for (final item in primaryWorkspaceDestinations())
                  link(item.$1, item.$2, item.$3),
                Theme(
                  data: Theme.of(context).copyWith(
                    dividerColor: Colors.transparent,
                    listTileTheme: const ListTileThemeData(
                      minLeadingWidth: 18,
                      horizontalTitleGap: 14,
                    ),
                  ),
                  child: ExpansionTile(
                    minTileHeight: 36,
                    dense: true,
                    visualDensity: VisualDensity.standard,
                    tilePadding: const EdgeInsets.symmetric(horizontal: 24),
                    leading: const Icon(
                      Icons.history,
                      size: 18,
                      color: Color(0xFFC0CCE5),
                    ),
                    title: const Text(
                      'Recent Pages',
                      style: TextStyle(fontSize: 13, color: Color(0xFFDFE7F7)),
                    ),
                    iconColor: const Color(0xFFAEC0DE),
                    collapsedIconColor: const Color(0xFFAEC0DE),
                    children: [
                      for (final r
                          in workspaceNavigation.recent
                              .where((r) => canOpenWorkspace('${r['path']}'))
                              .take(5))
                        link(
                          destinations
                                  .where((d) => d.$3 == '${r['path']}')
                                  .firstOrNull
                                  ?.$1 ??
                              '${r['label']}',
                          Icons.history,
                          '${r['path']}',
                          nested: true,
                        ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Divider(height: 1, color: Color(0xFF283C5D)),
                ),
                for (final group in menuGroups)
                  Theme(
                    data: Theme.of(context).copyWith(
                      dividerColor: Colors.transparent,
                      listTileTheme: const ListTileThemeData(
                        minLeadingWidth: 18,
                        horizontalTitleGap: 14,
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: ExpansionTile(
                          key: ValueKey(
                            'precise-${group.$1}:${group.$3.any((d) => selectedPage(d.$3))}',
                          ),
                          minTileHeight: UiLayout.mobile(context) ? 44 : 36,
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
                          dense: true,
                          visualDensity: VisualDensity.standard,
                          tilePadding: const EdgeInsets.symmetric(
                            horizontal: 13,
                          ),
                          childrenPadding: const EdgeInsets.only(bottom: 8),
                          backgroundColor: const Color(0xFF182C4D),
                          collapsedBackgroundColor: Colors.transparent,
                          iconColor: const Color(0xFFAEC0DE),
                          collapsedIconColor: const Color(0xFFAEC0DE),
                          leading: Icon(
                            group.$2,
                            size: 18,
                            color: const Color(0xFFC0CCE5),
                          ),
                          title: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              group.$1 == 'Administration & Account'
                                  ? 'Settings'
                                  : group.$1,
                              maxLines: 1,
                              style: const TextStyle(
                                fontFamily: 'CampusCondensed',
                                fontSize: 13,
                                fontWeight: FontWeight.w400,
                                color: Color(0xFFDFE7F7),
                              ),
                            ),
                          ),
                          children: [
                            for (final d in group.$3)
                              link(d.$1, d.$2, d.$3, nested: true),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.all(11),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF172A4C),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: const Color(0xFF213758)),
            ),
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF235ACA), Color(0xFF173A94)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Center(
                    child: Text(
                      'S',
                      style: TextStyle(color: Colors.white, fontSize: 19),
                    ),
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${api.user?['institution_name'] ?? 'Synthetic'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                      const Text(
                        'Institution workspace',
                        style: TextStyle(
                          color: Color(0xFFACBEDD),
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Sign out',
                  constraints: const BoxConstraints.tightFor(
                    width: 44,
                    height: 44,
                  ),
                  padding: EdgeInsets.zero,
                  onPressed: () => api.logout(),
                  icon: const Icon(
                    Icons.logout,
                    size: 19,
                    color: Color(0xFFB8C8E4),
                  ),
                ),
              ],
            ),
          ),
          if (UiLayout.mobile(context))
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: TextButton.icon(
                onPressed: () => branding_links.launchUrl(
                  Uri.parse('https://www.IndianServers.com'),
                  mode: branding_links.LaunchMode.externalApplication,
                ),
                icon: const Icon(
                  Icons.verified_outlined,
                  size: 15,
                  color: Color(0xFFACBEDD),
                ),
                label: const Text(
                  'Built by Indian Servers',
                  style: TextStyle(color: Color(0xFFACBEDD), fontSize: 11),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
