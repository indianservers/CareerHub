part of '../main.dart';

List<(String, String)> workspaceBreadcrumbs(String location) {
  final path = Uri.parse(location).path;
  final destinations = workspaceDestinations();
  String label(String route) =>
      destinations
          .where((d) => d.$3 == route)
          .map((d) => d.$1.split(' — ').first)
          .firstOrNull ??
      fieldLabel(route.split('/').last);
  if (path == '/') return [('Workspace', '/')];
  final result = <(String, String)>[];
  final groups = <String, (String, String)>{
    '/external-students': ('Students', '/students'),
    '/students': ('Students', '/students'),
    '/academics': ('Students', '/students'),
    '/criteria': ('Students', '/students'),
    '/workflows/students': ('Students', '/students'),
    '/pool': ('Hiring Drives', '/hiring'),
    '/forms': ('Hiring Drives', '/hiring'),
    '/companies': ('Companies & Contacts', '/companies'),
    '/contacts': ('Companies & Contacts', '/companies'),
    '/follow-ups': ('Companies & Contacts', '/companies'),
    '/jobs': ('Companies & Contacts', '/companies'),
    '/reports': ('Reports', '/reports'),
    '/analytics': ('Reports', '/reports'),
    '/custom-reports': ('Reports', '/reports'),
    '/placement': ('Hiring Drives', '/hiring'),
    '/drives': ('Hiring Drives', '/hiring'),
    '/interviews': ('Hiring Drives', '/hiring'),
    '/applications': ('Hiring Drives', '/hiring'),
    '/offers': ('Hiring Drives', '/hiring'),
    '/rounds': ('Hiring Drives', '/hiring'),
    '/attendance': ('Hiring Drives', '/hiring'),
    '/shortlists': ('Hiring Drives', '/hiring'),
    '/settings': ('Settings', '/settings'),
    '/grids': ('Students', '/students'),
    '/career-preparation': (
      'Career Preparation',
      '/career-preparation/mock-interviews',
    ),
  };
  final group = groups.entries
      .where((e) => path.startsWith(e.key))
      .firstOrNull
      ?.value;
  if (group != null && canOpenWorkspace(group.$2)) result.add(group);
  final segments = path.split('/').where((s) => s.isNotEmpty).toList();
  for (var i = 1; i < segments.length; i++) {
    final parent = '/${segments.take(i).join('/')}';
    if (destinations.any((d) => d.$3 == parent) &&
        canOpenWorkspace(parent) &&
        !result.any((d) => d.$2 == parent)) {
      result.add((label(parent), parent));
    }
  }
  var current = destinations
      .where((d) => d.$3 == path)
      .map((d) => d.$1.split(' — ').first)
      .firstOrNull;
  current ??= RegExp(r'^[0-9a-f-]{32,}$').hasMatch(segments.last)
      ? 'Details'
      : segments.last == 'new'
      ? 'Create'
      : label(path);
  if (result.isNotEmpty && result.last.$2 == path) result.removeLast();
  result.add((current, path));
  return result;
}

class WorkspaceBreadcrumbs extends StatelessWidget {
  final String path;
  const WorkspaceBreadcrumbs({super.key, required this.path});
  @override
  Widget build(BuildContext context) {
    final items = workspaceBreadcrumbs(path);
    return Semantics(
      label: 'Breadcrumb navigation',
      child: Container(
        color: const Color(0xFFF6F9FF),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              IconButton(
                tooltip: 'Go to dashboard',
                onPressed: () => context.go('/'),
                icon: const Icon(Icons.home_outlined, size: 16),
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
              ),
              for (var i = 0; i < items.length; i++) ...[
                const Icon(Icons.chevron_right, size: 16, color: muted),
                if (i == items.length - 1)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Text(
                      items[i].$1,
                      style: const TextStyle(
                        fontFamily: 'CampusForm',
                        fontSize: 12,
                        color: crmInk,
                      ),
                    ),
                  )
                else
                  TextButton(
                    onPressed: () => context.go(items[i].$2),
                    child: Text(
                      items[i].$1,
                      style: const TextStyle(
                        fontFamily: 'CampusForm',
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
