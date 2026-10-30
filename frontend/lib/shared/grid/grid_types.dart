part of '../../main.dart';

class GridColumnDefinition<T> {
  final String field, title, type, group;
  final dynamic Function(T) value;
  final bool editable, hidden, sortable;
  final List<dynamic>? options;
  final Widget Function(BuildContext, T)? cellBuilder;
  final Widget Function(BuildContext)? headerBuilder;
  final String? tooltip;
  final double width;
  const GridColumnDefinition({
    required this.field,
    required this.title,
    required this.value,
    this.type = 'text',
    this.group = 'Record',
    this.editable = false,
    this.hidden = false,
    this.sortable = true,
    this.options,
    this.cellBuilder,
    this.headerBuilder,
    this.tooltip,
    this.width = 160,
  });
}

class GridFilterDefinition {
  final Map<String, dynamic> expression;
  const GridFilterDefinition(this.expression);
  Map<String, dynamic> toJson() => expression;
}

class GridSortDefinition {
  final String field, direction;
  const GridSortDefinition(this.field, [this.direction = 'asc']);
  Map<String, dynamic> toJson() => {'field': field, 'direction': direction};
}

class GridViewPreset {
  final String name;
  final Map<String, dynamic> layout;
  final bool shared;
  final int version;
  const GridViewPreset(
    this.name,
    this.layout, {
    this.shared = false,
    this.version = 1,
  });
}

class GridExportConfiguration {
  final List<String> columns;
  final String format;
  const GridExportConfiguration(this.columns, {this.format = 'xlsx'});
}

class GridPermissionPolicy {
  final Set<String> editableFields;
  final bool canExport;
  const GridPermissionPolicy({
    this.editableFields = const {},
    this.canExport = false,
  });
}

class GridActionDefinition<T> {
  final String label;
  final IconData icon;
  final void Function(T) execute;
  final bool Function(T)? allowed;
  const GridActionDefinition(
    this.label,
    this.icon,
    this.execute, {
    this.allowed,
  });
}

class GridSelectionController extends ChangeNotifier {
  final ids = <String>{};
  final excluded = <String>{};
  String? dataset, token;
  int matchingCount = 0;
  int? anchor;
  bool get allMatching => token != null;
  int get count => allMatching ? matchingCount - excluded.length : ids.length;
  void bind(String key) {
    if (dataset != key) {
      clear();
      dataset = key;
    }
  }

  void changed() => notifyListeners();
  void clear() {
    ids.clear();
    excluded.clear();
    token = null;
    matchingCount = 0;
    anchor = null;
    notifyListeners();
  }

  void toggle(
    String id,
    bool checked,
    int index,
    List<String> page, {
    bool range = false,
  }) {
    if (index < 0 || index >= page.length) return;
    if (anchor != null && (anchor! < 0 || anchor! >= page.length)) {
      anchor = null;
    }
    if (allMatching) {
      if (range && anchor != null) {
        for (
          int i = anchor! < index ? anchor! : index;
          i <= (anchor! > index ? anchor! : index);
          i++
        ) {
          checked ? excluded.remove(page[i]) : excluded.add(page[i]);
        }
      } else {
        checked ? excluded.remove(id) : excluded.add(id);
      }
      anchor = index;
      notifyListeners();
      return;
    }
    matchingCount = 0;
    if (range && anchor != null) {
      for (
        int i = anchor! < index ? anchor! : index;
        i <= (anchor! > index ? anchor! : index);
        i++
      ) {
        checked ? ids.add(page[i]) : ids.remove(page[i]);
      }
    } else {
      checked ? ids.add(id) : ids.remove(id);
    }
    anchor = index;
    notifyListeners();
  }
}

class GridPage<T> {
  final List<T> rows;
  final List<GridColumnDefinition<T>> columns;
  final int total, population;
  final List<dynamic> groups;
  final String title, workflow;
  final bool exportAllowed;
  const GridPage({
    required this.rows,
    required this.columns,
    required this.total,
    required this.population,
    required this.title,
    this.workflow = '',
    this.groups = const [],
    this.exportAllowed = false,
  });
}

abstract class GridDataSourceAdapter<T> {
  String get module;
  String get scopeKey => module;
  String rowId(T row);
  Map<String, dynamic> values(T row);
  Future<GridPage<T>> fetch(
    Map<String, dynamic> query,
    CancelToken cancellation,
  );
  Future<dynamic> command(String path, Map<String, dynamic> data);
  Future<dynamic> loadViews();
}

class HttpGridDataSourceAdapter
    extends GridDataSourceAdapter<Map<String, dynamic>> {
  @override
  final String module;
  final Map<String, dynamic> scope;
  HttpGridDataSourceAdapter(this.module, {this.scope = const {}});
  @override
  String get scopeKey => '$module:${jsonEncode(scope)}';
  @override
  String rowId(Map<String, dynamic> row) => row['id'];
  @override
  Map<String, dynamic> values(Map<String, dynamic> row) => row;
  @override
  Future<GridPage<Map<String, dynamic>>> fetch(
    Map<String, dynamic> query,
    CancelToken cancellation,
  ) async {
    final data = await api.request(
      '/v1/grids/$module/query',
      method: 'POST',
      data: {...query, ...scope},
      cancelToken: cancellation,
    );
    return GridPage(
      rows: List<Map<String, dynamic>>.from(
        (data['items'] as List).map((r) => Map<String, dynamic>.from(r)),
      ),
      columns: [
        for (final c in data['columns'])
          GridColumnDefinition<Map<String, dynamic>>(
            field: c['field'],
            title: gridFieldLabel(c['field']),
            type: c['type'],
            group: c['group'],
            value: (row) => row[c['field']],
            editable: c['editable'] == true,
            hidden: c['hidden'] == true,
            options: c['options'],
            width: ['name', 'title', 'company'].contains(c['field'])
                ? 220
                : 150,
          ),
      ],
      total: data['total'],
      population: data['population_total'],
      groups: data['groups'],
      title: data['title'],
      workflow: data['workflow'],
      exportAllowed: data['export_allowed'] == true,
    );
  }

  @override
  Future<dynamic> command(String path, Map<String, dynamic> data) =>
      api.request(
        '/v1/grids/$module/$path',
        method: 'POST',
        data: (path == 'selection' || path.startsWith('facets/'))
            ? {
                ...data,
                'query': {
                  ...Map<String, dynamic>.from(data['query'] ?? {}),
                  ...scope,
                },
              }
            : data,
      );
  @override
  Future<dynamic> loadViews() => api.request('/v1/grids/$module/views');
}
