import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:trina_grid/trina_grid.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class Candidate {
  final String id, name;
  String designation;
  int version;
  final double? cgpa;
  Candidate(
    this.id,
    this.name, {
    this.designation = 'Recruiter',
    this.version = 1,
    this.cgpa = 8.5,
  });
}

class TestGridAdapter extends app.GridDataSourceAdapter<Candidate> {
  final requests = <Map<String, dynamic>>[];
  final commands = <String>[];
  final saved = <Map<String, dynamic>>[];
  final records = List.generate(
    200,
    (i) => Candidate(
      '$i',
      'Candidate ${i.toString().padLeft(3, '0')}',
      cgpa: i == 0 ? null : 8.5,
    ),
  );
  @override
  String get module => 'contacts';
  @override
  String rowId(Candidate row) => row.id;
  @override
  Map<String, dynamic> values(Candidate row) => {
    'id': row.id,
    'name': row.name,
    'designation': row.designation,
    'record_version': row.version,
  };
  @override
  Future<app.GridPage<Candidate>> fetch(
    Map<String, dynamic> query,
    CancelToken cancellation,
  ) async {
    requests.add(Map<String, dynamic>.from(jsonDecode(jsonEncode(query))));
    var rows = records
        .where(
          (r) => r.name.toLowerCase().contains(
            '${query['q'] ?? ''}'.toLowerCase(),
          ),
        )
        .toList();
    final total = rows.length;
    final sort = query['sorts'] as List? ?? [];
    if (sort.isNotEmpty && sort.first['direction'] == 'desc') {
      rows = rows.reversed.toList();
    }
    final page = query['page'] as int? ?? 1;
    rows = rows.skip((page - 1) * 50).take(50).toList();
    return app.GridPage(
      rows: rows,
      columns: [
        app.GridColumnDefinition<Candidate>(
          field: 'id',
          title: 'ID',
          value: (r) => r.id,
          hidden: true,
        ),
        app.GridColumnDefinition<Candidate>(
          field: 'name',
          title: 'Name',
          value: (r) => r.name,
          group: 'Identity',
        ),
        app.GridColumnDefinition<Candidate>(
          field: 'designation',
          title: 'Designation',
          value: (r) => r.designation,
          editable: true,
        ),
        app.GridColumnDefinition<Candidate>(
          field: 'cgpa',
          title: 'CGPA',
          value: (row) => row.cgpa,
          type: 'number',
        ),
        app.GridColumnDefinition<Candidate>(
          field: 'record_version',
          title: 'Version',
          value: (r) => r.version,
          type: 'number',
          hidden: true,
        ),
      ],
      total: total,
      population: 20000,
      title: 'Test contacts',
      exportAllowed: true,
    );
  }

  @override
  Future<dynamic> loadViews() async => {'items': saved};
  @override
  Future<dynamic> command(String path, Map<String, dynamic> data) async {
    commands.add(path);
    if (path == 'views') {
      saved.add({
        'name': data['name'],
        'layout': data['layout'],
        'shared': false,
        'user_id': 'tester',
        'record_version': 1,
      });
      return saved.last;
    }
    if (path == 'selection') {
      return {'token': 'selection', 'count': data['ids']?.length ?? 200};
    }
    if (path == 'edits/preview') {
      return {
        'token': 'edit',
        'changes': [
          for (final e in data['edits'])
            {
              'before': {'designation': 'Recruiter'},
              'after': e['values'],
            },
        ],
      };
    }
    if (path == 'edits/edit/confirm') return {'changes': []};
    return {'items': []};
  }
}

Future<void> mount(
  WidgetTester tester,
  TestGridAdapter adapter,
  double width,
) async {
  tester.view.physicalSize = Size(width, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  app.gridSessionViews.clear();
  app.api = SessionController();
  app.api.user = {
    'id': 'tester',
    'permissions': ['admin.write', 'companies.write', 'reports.read'],
  };
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: app.PlacementDataGrid<Candidate>(adapter: adapter)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Controlled grid save shortcut keeps layout without unsupported API commands',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      app.gridSessionViews.clear();
      app.api = SessionController();
      app.api.user = {'id': 'tester'};
      final adapter = TestGridAdapter();
      final columns = [
        app.GridColumnDefinition<Candidate>(
          field: 'name',
          title: 'Name',
          value: (row) => row.name,
          width: 220,
        ),
      ];
      Widget page() => MaterialApp(
        home: Scaffold(
          body: app.PlacementDataGrid<Candidate>(
            adapter: adapter,
            columns: columns,
            controlledPage: app.GridPage(
              title: 'Controlled records',
              rows: adapter.records.take(3).toList(),
              columns: columns,
              total: 3,
              population: 3,
            ),
          ),
        ),
      );
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      final manager = tester
          .state<TrinaGridState>(find.byType(TrinaGrid))
          .stateManager;
      final column = manager.columns.firstWhere(
        (column) => column.field == 'name',
      );
      manager.resizeColumn(column, 75);
      final savedWidth = column.width;
      manager.setCurrentCell(manager.rows.first.cells['name'], 0);
      manager.gridFocusNode.requestFocus();
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      expect(find.text('Layout saved for this session.'), findsOneWidget);
      expect(adapter.commands, isEmpty);
      expect(adapter.requests, isEmpty);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(page());
      await tester.pumpAndSettle();
      final restored = tester
          .state<TrinaGridState>(find.byType(TrinaGrid))
          .stateManager;
      expect(
        restored.columns.firstWhere((column) => column.field == 'name').width,
        savedWidth,
      );
      expect(tester.takeException(), isNull);
    },
  );
  for (final width in [390.0, 768.0, 1440.0]) {
    testWidgets('Typed enterprise grid fits $width and pages remain bounded', (
      tester,
    ) async {
      final adapter = TestGridAdapter();
      await mount(tester, adapter, width);
      expect(find.text('Test contacts'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (width >= 700) {
        final grid = tester.widget<TrinaGrid>(find.byType(TrinaGrid));
        expect(grid.rows.length, 50);
        expect(
          grid.columns.firstWhere((c) => c.field == 'name').frozen,
          TrinaColumnFrozen.start,
        );
        expect(grid.columns.last.frozen, TrinaColumnFrozen.end);
        expect(find.text('Candidate 049'), findsNothing);
      }
    });
  }
  testWidgets(
    'Decimal academic values and missing records are never rounded into misleading values',
    (tester) async {
      final adapter = TestGridAdapter();
      await mount(tester, adapter, 1440);
      expect(find.text('8.5'), findsWidgets);
      expect(find.text('9'), findsNothing);
      expect(find.text('0'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  test('Range and persistent selection use stable row IDs and reset on dataset changes', () {
    final selection = app.GridSelectionController();
    selection.bind('dataset1');
    final page = ['a', 'b', 'c', 'd', 'e'];
    selection.toggle('b', true, 1, page);
    selection.toggle('e', true, 4, page, range: true);
    expect(selection.ids, {'b', 'c', 'd', 'e'});
    selection.bind('dataset1');
    expect(selection.count, 4);
    selection.bind('different filter');
    expect(selection.count, 0);
  });
  testWidgets('Sorting is delegated and selection survives pagination', (
    tester,
  ) async {
    final adapter = TestGridAdapter();
    await mount(tester, adapter, 1440);
    await tester.tap(find.text('Name').first);
    await tester.pumpAndSettle();
    expect(adapter.requests.last['sorts'], isNotEmpty);
    await tester.tap(find.text('Select visible page'));
    await tester.pumpAndSettle();
    expect(find.text('50 records selected'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byTooltip('Next page'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byTooltip('Next page'));
    await tester.pumpAndSettle();
    expect(adapter.requests.last['page'], 2);
    expect(find.text('50 records selected'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Native column resizing reordering and frozen panes persist to a named layout',
    (tester) async {
      final adapter = TestGridAdapter();
      await mount(tester, adapter, 1440);
      final state = tester.state<TrinaGridState>(find.byType(TrinaGrid));
      final manager = state.stateManager;
      final designation = manager.columns.firstWhere(
        (c) => c.field == 'designation',
      );
      final oldWidth = designation.width;
      manager.resizeColumn(designation, 50);
      manager.toggleFrozenColumn(designation, TrinaColumnFrozen.end);
      await tester.pumpAndSettle();
      expect(designation.width, greaterThan(oldWidth));
      await tester.tap(find.text('Save layout'));
      await tester.pumpAndSettle();
      expect(adapter.saved.single['layout']['pins']['designation'], 'right');
      expect(
        adapter.saved.single['layout']['widths']['designation'],
        greaterThan(oldWidth),
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Keyboard movement and reviewed inline editing remain separate', (
    tester,
  ) async {
    final adapter = TestGridAdapter();
    await mount(tester, adapter, 1440);
    final manager = tester
        .state<TrinaGridState>(find.byType(TrinaGrid))
        .stateManager;
    manager.setCurrentCell(manager.rows.first.cells['designation'], 0);
    manager.gridFocusNode.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(manager.currentRowIdx, 1);
    manager.changeCellValue(
      manager.rows[1].cells['designation']!,
      'Senior recruiter',
      force: true,
      callOnChangedEvent: true,
    );
    await tester.pumpAndSettle();
    expect(find.text('1 rows with unsaved changes'), findsOneWidget);
    expect(adapter.commands, isNot(contains('edits/edit/confirm')));
    await tester.tap(find.text('Review & save'));
    await tester.pumpAndSettle();
    expect(adapter.commands, contains('edits/preview'));
    await tester.tap(find.text('Confirm & save'));
    await tester.pumpAndSettle();
    expect(adapter.commands, contains('edits/edit/confirm'));
    expect(find.text('1 rows with unsaved changes'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Search debounce sends the final query and temporary filters are explicit',
    (tester) async {
      final adapter = TestGridAdapter();
      await mount(tester, adapter, 1440);
      final field = find.byType(TextField).first;
      await tester.enterText(field, 'Can');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.enterText(field, 'Candidate 01');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(adapter.requests.last['q'], 'Candidate 01');
      expect(adapter.requests.where((q) => q['q'] == 'Can'), isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
}
