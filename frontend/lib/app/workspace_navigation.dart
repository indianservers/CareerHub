part of '../main.dart';

final workspaceNavigation = WorkspaceNavigation();

class WorkspaceNavigation extends ChangeNotifier {
  String? owner;
  final favorites = <String>{}, pinned = <String>{};
  final recent = <Map<String, dynamic>>[];
  bool collapsed = false;
  int? version;
  Future<void> load() async {
    final id = api.user?['id'];
    if (id == null || owner == id) return;
    owner = id;
    favorites.clear();
    pinned.clear();
    recent.clear();
    version = null;
    collapsed = false;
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
        collapsed = data['collapsed'] == true;
      }
    } catch (_) {}
    notifyListeners();
  }

  Future<void> save() async {
    if (owner == null) return;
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
            'recent': recent.take(12).toList(),
            'collapsed': collapsed,
          },
          if (version != null) 'expected_version': version,
        },
      );
      version = result['record_version'];
    } catch (_) {}
    notifyListeners();
  }

  void remember(String path, String label) {
    if (owner == null) return;
    recent.removeWhere((v) => v['path'] == path);
    recent.insert(0, {'path': path, 'label': label});
    if (recent.length > 12) recent.removeLast();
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
  int sequence = 0;
  await showDialog(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, change) => Dialog(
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
                    timer = Timer(const Duration(milliseconds: 300), () async {
                      cancellation = CancelToken();
                      try {
                        final response = await api.request(
                          '/v1/grids/search/global',
                          query: {'q': value},
                          cancelToken: cancellation,
                        );
                        if (!closed && ticket == sequence) {
                          change(() {
                            matches = response['items'];
                            busy = false;
                          });
                        }
                      } catch (_) {
                        if (!closed) change(() => busy = false);
                      }
                    });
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
                          workspaceNavigation.remember(
                            match['path'],
                            '${match['label']}',
                          );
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
                    if (controller.text.isEmpty &&
                        workspaceNavigation.recent.isNotEmpty)
                      const ListTile(
                        dense: true,
                        title: Text(
                          'Recent records & pages',
                          style: TextStyle(color: muted, fontSize: 12),
                        ),
                      ),
                    if (controller.text.isEmpty)
                      for (final item in workspaceNavigation.recent.take(5))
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
      ),
    ),
  );
  closed = true;
  timer?.cancel();
  cancellation?.cancel();
  controller.dispose();
}
