part of '../main.dart';

abstract final class UiLayout {
  static const phone = 600.0, tablet = 1050.0;
  static bool mobile(BuildContext context) =>
      MediaQuery.sizeOf(context).width < phone;
  static EdgeInsets pagePadding(BuildContext context) =>
      EdgeInsets.all(mobile(context) ? 12 : 20);
  static double title(BuildContext context) => mobile(context) ? 20 : 24;
  static double section(BuildContext context) => mobile(context) ? 16 : 18;
}

ThemeData productivityTheme(ThemeData base, double width) {
  final mobile = width < UiLayout.phone;
  TextStyle text(double size, [FontWeight weight = FontWeight.w400]) =>
      TextStyle(fontSize: size, height: 1.3, fontWeight: weight, color: navy);
  return base.copyWith(
    textTheme: TextTheme(
      displayLarge: text(mobile ? 24 : 28, FontWeight.w700),
      displayMedium: text(mobile ? 24 : 28, FontWeight.w700),
      displaySmall: text(mobile ? 22 : 26, FontWeight.w700),
      headlineLarge: text(mobile ? 20 : 24, FontWeight.w700),
      headlineMedium: text(mobile ? 20 : 24, FontWeight.w700),
      headlineSmall: text(mobile ? 18 : 22, FontWeight.w700),
      titleLarge: text(mobile ? 17 : 19, FontWeight.w600),
      titleMedium: text(mobile ? 15 : 16, FontWeight.w600),
      titleSmall: text(14, FontWeight.w600),
      bodyLarge: text(14),
      bodyMedium: text(14),
      bodySmall: text(12),
      labelLarge: text(13, FontWeight.w600),
      labelMedium: text(12, FontWeight.w500),
      labelSmall: text(12),
    ).apply(fontFamily: base.textTheme.bodyMedium?.fontFamily),
    appBarTheme: base.appBarTheme.copyWith(
      toolbarHeight: 52,
      titleTextStyle: text(18, FontWeight.w600),
      centerTitle: false,
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 64,
      labelTextStyle: WidgetStatePropertyAll(text(12, FontWeight.w500)),
      iconTheme: const WidgetStatePropertyAll(IconThemeData(size: 21)),
    ),
    listTileTheme: base.listTileTheme.copyWith(
      minTileHeight: 48,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      titleTextStyle: text(14, FontWeight.w500),
      subtitleTextStyle: text(12),
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      labelStyle: text(13),
      // InputDecorator scales floating labels to 75%; keep rendered text at 12px.
      floatingLabelStyle: text(16),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    ),
    tabBarTheme: base.tabBarTheme.copyWith(
      labelStyle: text(13, FontWeight.w600),
      unselectedLabelStyle: text(13),
      labelPadding: const EdgeInsets.symmetric(horizontal: 12),
    ),
    chipTheme: base.chipTheme.copyWith(
      labelStyle: text(12),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    ),
  );
}

class CompactKpiCard extends StatelessWidget {
  final String label, value;
  final IconData? icon;
  final VoidCallback? onTap;
  const CompactKpiCard({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    this.onTap,
  });
  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: muted),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: UiLayout.mobile(context) ? 22 : 26,
                fontWeight: FontWeight.w700,
                color: navy,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class ResponsiveKpiGrid extends StatelessWidget {
  final List<Widget> children;
  const ResponsiveKpiGrid({super.key, required this.children});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final columns = box.maxWidth < 600
          ? 2
          : box.maxWidth < 1000
          ? 3
          : 4;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final child in children)
            SizedBox(
              width: (box.maxWidth - (columns - 1) * 8) / columns,
              child: child,
            ),
        ],
      );
    },
  );
}

class MobileWorkspaceNavigation extends StatelessWidget {
  final String path;
  final VoidCallback onMore;
  const MobileWorkspaceNavigation({
    super.key,
    required this.path,
    required this.onMore,
  });
  @override
  Widget build(BuildContext context) {
    final entries = <(String, IconData, String)>[
      ('Home', Icons.home_outlined, '/'),
      if (api.can('students.read'))
        ('Students', Icons.people_outline, '/students')
      else if (api.user?['student_id'] != null)
        (
          'Profile',
          Icons.person_outline,
          '/students/${api.user!['student_id']}',
        ),
      (
        'Drives',
        Icons.work_outline,
        api.can('companies.read') ? '/drives' : '/opportunities',
      ),
      if (api.can('companies.read'))
        ('Forms', Icons.dynamic_form_outlined, '/forms'),
      ('More', Icons.menu, '#more'),
    ];
    var selected = entries.indexWhere(
      (e) => e.$3 == '/'
          ? path == '/'
          : path == e.$3 || path.startsWith('${e.$3}/'),
    );
    if (path.startsWith('/pool-')) {
      selected = entries.indexWhere((e) => e.$1 == 'Drives');
    }
    if (path == '/external-students') {
      selected = entries.indexWhere((e) => e.$1 == 'Students');
    }
    if (selected < 0) selected = entries.length - 1;
    return NavigationBar(
      selectedIndex: selected,
      onDestinationSelected: (i) {
        if (entries[i].$3 == '#more') {
          onMore();
        } else {
          context.go(entries[i].$3);
        }
      },
      destinations: [
        for (final e in entries)
          NavigationDestination(icon: Icon(e.$2), label: e.$1),
      ],
    );
  }
}

Future<T?> showResponsivePanel<T>({
  required BuildContext context,
  required String title,
  required WidgetBuilder body,
  required List<Widget> Function(BuildContext) actions,
}) {
  Widget content(BuildContext panel) => SafeArea(
    top: false,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(panel).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(panel).height * .88,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 4, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(panel).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(panel),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Expanded(child: body(panel)),
            Padding(
              padding: const EdgeInsets.all(12),
              child: OverflowBar(
                spacing: 8,
                overflowSpacing: 8,
                alignment: MainAxisAlignment.end,
                children: actions(panel),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  if (MediaQuery.sizeOf(context).width < 700) {
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: content,
    );
  }
  return showDialog<T>(
    context: context,
    builder: (panel) =>
        Dialog(child: SizedBox(width: 680, child: content(panel))),
  );
}
