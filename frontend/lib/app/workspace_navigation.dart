part of '../main.dart';

final workspaceNavigation = WorkspaceNavigation();

bool canOpenWorkspace(String path) {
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
  final controller = TextEditingController();
  Timer? timer;
  CancelToken? cancellation;
  List<dynamic> matches = [];
  bool closed = false, busy = false;
  int page = 1, total = 0;
  Future<void> Function(int)? loadPage;
  int sequence = 0;
  await showDialog(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, change) {
        loadPage = (next) async {
          final ticket = ++sequence;
          change(() => busy = true);
          try {
            final response = await api.request(
              '/v1/grids/search/global',
              query: {'q': controller.text, 'page': next},
            );
            if (!closed && ticket == sequence) {
              change(() {
                matches = response['items'];
                total = response['total'] ?? matches.length;
                page = next;
                busy = false;
              });
            }
          } catch (_) {
            if (!closed && ticket == sequence) change(() => busy = false);
          }
        };
        return Dialog(
          child: SizedBox(
            width: 680,
            height: 540,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    controller: controller,
                    autofocus: true,
                    decoration: InputDecoration(
                      labelText: 'Search workspace',
                      hintText: 'Search records or jump to a page…',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(
                        tooltip: 'Close command palette',
                        onPressed: () => Navigator.pop(c),
                        icon: const Icon(Icons.close),
                      ),
                    ),
                    onChanged: (value) {
                      timer?.cancel();
                      cancellation?.cancel();
                      final ticket = ++sequence;
                      change(() => busy = true);
                      timer = Timer(
                        const Duration(milliseconds: 300),
                        () async {
                          cancellation = CancelToken();
                          try {
                            final response = await api.request(
                              '/v1/grids/search/global',
                              query: {'q': value, 'page': 1},
                              cancelToken: cancellation,
                            );
                            if (!closed && ticket == sequence) {
                              change(() {
                                matches = response['items'];
                                total = response['total'] ?? matches.length;
                                page = 1;
                                busy = false;
                              });
                            }
                          } catch (_) {
                            if (!closed) change(() => busy = false);
                          }
                        },
                      );
                    },
                  ),
                ),
                if (busy) const LinearProgressIndicator(minHeight: 2),
                Expanded(
                  child: ListView(
                    children: [
                      for (final match in matches)
                        ListTile(
                          leading: Icon(
                            match['module'] == 'students'
                                ? Icons.person_outline
                                : Icons.business_outlined,
                          ),
                          title: gridHighlighted(
                            '${match['label'] ?? ''}',
                            controller.text,
                          ),
                          subtitle: Text(
                            '${match['secondary'] ?? ''} · ${fieldLabel(match['module'])}',
                          ),
                          onTap: () {
                            Navigator.pop(c);
                            if (match['student_id'] != null) {
                              showStudentGridPreview(
                                context,
                                match['student_id'],
                              );
                            } else {
                              context.go(match['path']);
                            }
                          },
                        ),
                      if (controller.text.trim().length >= 2)
                        ListTile(
                          title: Text('$total matches · Page $page'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: 'Previous search results',
                                onPressed: busy || page <= 1
                                    ? null
                                    : () => loadPage!(page - 1),
                                icon: const Icon(Icons.chevron_left),
                              ),
                              IconButton(
                                tooltip: 'Next search results',
                                onPressed: busy || page * 20 >= total
                                    ? null
                                    : () => loadPage!(page + 1),
                                icon: const Icon(Icons.chevron_right),
                              ),
                            ],
                          ),
                        ),
                      if (controller.text.isEmpty &&
                          workspaceNavigation.recent.isNotEmpty)
                        const ListTile(
                          dense: true,
                          title: Text(
                            'Recent Pages · Last 5',
                            style: TextStyle(color: muted, fontSize: 12),
                          ),
                        ),
                      if (controller.text.isEmpty)
                        for (final item
                            in workspaceNavigation.recent
                                .where(
                                  (item) => canOpenWorkspace('${item['path']}'),
                                )
                                .take(5))
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.history, size: 18),
                            title: Text(item['label']),
                            onTap: () {
                              Navigator.pop(c);
                              context.go(item['path']);
                            },
                          ),
                      const ListTile(
                        dense: true,
                        title: Text(
                          'Quick access',
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                      ),
                      for (final item in destinations.where(
                        (d) => d.$1.toLowerCase().contains(
                          controller.text.toLowerCase(),
                        ),
                      ))
                        ListTile(
                          dense: true,
                          leading: Icon(item.$2, size: 19),
                          title: Text(item.$1),
                          trailing:
                              workspaceNavigation.favorites.contains(item.$3)
                              ? const Icon(
                                  Icons.star,
                                  color: Color(0xFFA87800),
                                  size: 16,
                                )
                              : const Icon(
                                  Icons.subdirectory_arrow_left,
                                  size: 16,
                                ),
                          onTap: () {
                            Navigator.pop(c);
                            workspaceNavigation.remember(item.$3, item.$1);
                            context.go(item.$3);
                          },
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
  closed = true;
  timer?.cancel();
  cancellation?.cancel();
  controller.dispose();
}
