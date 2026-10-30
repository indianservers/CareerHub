part of '../main.dart';

final workspaceNavigation = WorkspaceNavigation();

bool canOpenWorkspace(String path) {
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
