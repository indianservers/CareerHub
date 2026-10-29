part of '../main.dart';

class AppShell extends StatelessWidget {
  final String path;
  final Widget child;
  const AppShell({super.key, required this.path, required this.child});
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
    if (api.can('students.read'))
      ('Academics', Icons.menu_book_outlined, '/academics'),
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
      ('Interviews', Icons.forum_outlined, '/calendar'),
    ('Offers', Icons.verified_outlined, '/upcoming/Offers'),
    if (api.can('companies.read'))
      ('Calendar', Icons.calendar_today_outlined, '/calendar'),
    if (api.can('reports.read'))
      ('Reports', Icons.bar_chart_rounded, '/reports'),
    ('Communications', Icons.mail_outline, '/upcoming/Communications'),
    if (api.can('admin.write'))
      ('Settings', Icons.settings_outlined, '/settings'),
  ];
  Widget sidebar(BuildContext context) => Container(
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
                      color: selected ? Colors.white : const Color(0xFF97A9C8),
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
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final desktop = box.maxWidth >= 1050;
      return Scaffold(
        drawer: desktop ? null : Drawer(child: Builder(builder: sidebar)),
        body: Row(
          children: [
            if (desktop) sidebar(context),
            Expanded(
              child: Column(
                children: [
                  Container(
                    height: 76,
                    color: Colors.white,
                    padding: EdgeInsets.symmetric(
                      horizontal: desktop ? 36 : 16,
                    ),
                    child: Row(
                      children: [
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
                        const Expanded(
                          child: Text(
                            'Training & Placement Cell',
                            style: TextStyle(color: muted, fontSize: 13),
                          ),
                        ),
                        const Icon(
                          Icons.shield_outlined,
                          color: Color(0xFF249B77),
                          size: 16,
                        ),
                        const SizedBox(width: 6),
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
                destinations: const [
                  NavigationDestination(
                    icon: Icon(Icons.grid_view_outlined),
                    label: 'Home',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.person_outline),
                    label: 'Students',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.business_outlined),
                    label: 'Companies',
                  ),
                ],
              ),
      );
    },
  );
}
