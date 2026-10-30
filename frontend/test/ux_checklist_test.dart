import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

import 'eligibility_workspace_test.dart' show MatchingAdapter;
import 'grid_framework_test.dart' show Candidate, TestGridAdapter;
import 'lifecycle_test.dart' show LifecycleAdapter;
import 'student_operations_responsive_test.dart' show StudentOperationsAdapter;

Future<void> openEditor(
  WidgetTester tester,
  Future<dynamic> Function(Map<String, dynamic>) save, {
  List<app.FieldSpec> fields = const [
    app.FieldSpec('name', 'Company name', required: true),
  ],
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                app.showEditor(context, 'Edit company', fields, {}, save),
            child: const Text('Open editor'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open editor'));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(() => app.workspaceDrafts.clear());
  testWidgets('Column layout cancels safely and can reorder without dragging', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final hidden = <String>{},
        widths = <String, double>{},
        pins = <String, String>{};
    final order = ['name', 'cgpa'];
    final columns = [
      app.GridColumnDefinition<Map>(
        field: 'name',
        title: 'Name',
        value: (row) => row['name'],
      ),
      app.GridColumnDefinition<Map>(
        field: 'cgpa',
        title: 'CGPA',
        value: (row) => row['cgpa'],
      ),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => app.gridColumnSettings(
                context,
                columns,
                hidden,
                widths,
                pins,
                order,
              ),
              child: const Text('Layout'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Layout'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Move Name down'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(hidden, isEmpty);
    expect(order, ['name', 'cgpa']);
    await tester.tap(find.text('Layout'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Move Name down'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply layout'));
    await tester.pumpAndSettle();
    expect(hidden, {'name'});
    expect(order, ['cgpa', 'name']);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Read-only calendar hides scheduling actions and explains restriction',
    (tester) async {
      app.api = SessionController()
        ..user = {
          'permissions': ['companies.read'],
        };
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = StudentOperationsAdapter(false);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: app.RecruitmentCalendar())),
      );
      await tester.pumpAndSettle();
      expect(find.text('Add activity'), findsNothing);
      expect(find.text('Add venue / resource'), findsNothing);
      expect(find.text('View-only calendar'), findsOneWidget);
    },
  );
  testWidgets('Sidebar counts use actual pending-action metrics', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    app.api = SessionController()
      ..user = {
        'name': 'Synthetic officer',
        'permissions': ['companies.read', 'companies.write'],
      };
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = LifecycleAdapter(true);
    await tester.pumpWidget(
      const MaterialApp(
        home: app.AppShell(path: '/offers', child: Text('Offers workspace')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('1 pending actions'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Invalid calendar dates stay beside the field without submitting',
    (tester) async {
      var calls = 0;
      await openEditor(
        tester,
        (_) async {
          calls++;
          return {};
        },
        fields: const [
          app.FieldSpec(
            'joining_date',
            'Joining date (YYYY-MM-DD)',
            required: true,
          ),
        ],
      );
      await tester.enterText(find.byType(TextFormField), '2026-02-30');
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid date as YYYY-MM-DD'), findsOneWidget);
      expect(calls, 0);
      expect(
        find.byTooltip('Choose Joining date (YYYY-MM-DD)'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextFormField), '2026-02-28');
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(calls, 1);
    },
  );
  testWidgets(
    'Server validation attaches to its field and retains entered values',
    (tester) async {
      await openEditor(tester, (_) async {
        final request = RequestOptions(path: '/company');
        throw DioException(
          requestOptions: request,
          response: Response(
            requestOptions: request,
            statusCode: 422,
            data: {
              'detail': [
                {
                  'loc': ['body', 'name'],
                  'msg': 'Company already exists',
                },
              ],
            },
          ),
        );
      });
      await tester.enterText(find.byType(TextFormField), 'Existing company');
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      final field = tester.widget<TextFormField>(find.byType(TextFormField));
      expect(field.controller!.text, 'Existing company');
      expect(find.text('Company already exists'), findsOneWidget);
      expect(find.byType(app.Editor), findsOneWidget);
    },
  );
  testWidgets(
    'Failed save preserves values, blocks duplicate saves and allows retry',
    (tester) async {
      var calls = 0;
      final pending = Completer<void>();
      await openEditor(tester, (values) async {
        calls++;
        expect(values['name'], 'A long company name retained after failure');
        if (calls == 1) {
          await pending.future;
          throw Exception('Offline. Try again.');
        }
        return {};
      });
      await tester.enterText(
        find.byType(TextFormField),
        'A long company name retained after failure',
      );
      await tester.tap(find.text('Save changes'));
      await tester.pump();
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      expect(
        tester.widget<TextFormField>(find.byType(TextFormField)).enabled,
        isFalse,
      );
      expect(calls, 1);
      pending.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('Please try again'), findsOneWidget);
      expect(
        find.text('A long company name retained after failure'),
        findsOneWidget,
      );
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(calls, 2);
      expect(find.byType(app.Editor), findsNothing);
      expect(find.text('Changes saved'), findsOneWidget);
    },
  );

  testWidgets('Cancel and keyboard back protect unsaved form values', (
    tester,
  ) async {
    await openEditor(tester, (_) async => {});
    await tester.enterText(find.byType(TextFormField), 'Unsaved company');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Discard unsaved changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.text('Unsaved company'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator).first).maybePop();
    await tester.pumpAndSettle();
    expect(find.text('Discard unsaved changes?'), findsOneWidget);
    await tester.tap(find.text('Discard changes'));
    await tester.pumpAndSettle();
    expect(find.byType(app.Editor), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Long choices are searchable and save the underlying identifier',
    (tester) async {
      String? selected;
      await openEditor(
        tester,
        (values) async {
          selected = values['company'];
          return {};
        },
        fields: [
          app.FieldSpec(
            'company',
            'Company',
            required: true,
            options: {for (var i = 0; i < 100; i++) 'id-$i': 'Recruiter $i'},
          ),
        ],
      );
      await tester.tap(find.text('Select Company'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Recruiter 98');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Recruiter 98'), findsOneWidget);
      expect(find.text('Recruiter 12'), findsNothing);
      await tester.tap(find.widgetWithText(ListTile, 'Recruiter 98'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(selected, 'id-98');
    },
  );

  testWidgets(
    'Sidebar-style route replacement protects unsaved eligibility criteria',
    (tester) async {
      tester.view.physicalSize = const Size(1586, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      app.api = SessionController()
        ..user = {
          'permissions': ['companies.write', 'students.read'],
        };
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = MatchingAdapter();
      final router = GoRouter(
        initialLocation: '/criteria',
        routes: [
          GoRoute(
            path: '/criteria',
            onExit: app.confirmWorkspaceExit,
            builder: (_, _) => const app.CriteriaPage(id: 'rules'),
          ),
          GoRoute(
            path: '/other',
            builder: (_, _) => const Scaffold(body: Text('Other workspace')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      final cgpa = find.byWidgetPredicate(
        (widget) => widget is TextFormField && widget.initialValue == '7.0',
      );
      await tester.enterText(cgpa, '8.0');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      router.go('/other');
      await tester.pumpAndSettle();
      expect(find.text('Discard unsaved changes?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Other workspace'), findsNothing);
      router.go('/other');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard changes'));
      await tester.pumpAndSettle();
      expect(find.text('Other workspace'), findsOneWidget);
      expect(app.workspaceDrafts, isEmpty);
    },
  );

  testWidgets('Mobile all-matching exclusions remain visibly unchecked', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    app.api = SessionController()..user = {'id': 'tester', 'permissions': []};
    app.gridSessionViews.clear();
    final selection = app.GridSelectionController();
    addTearDown(selection.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: app.PlacementDataGrid<Candidate>(
            adapter: TestGridAdapter(),
            selectionController: selection,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    selection.token = 'snapshot';
    selection.matchingCount = 200;
    selection.excluded.add('0');
    selection.changed();
    await tester.pumpAndSettle();
    final boxes = tester.widgetList<Checkbox>(find.byType(Checkbox)).toList();
    expect(boxes.first.value, isFalse);
    expect(boxes[1].value, isTrue);
    expect(find.text('199 records selected'), findsOneWidget);
  });

  test('All source icon buttons provide explicit accessible labels', () {
    final missing = <String>[];
    for (final file
        in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
      final source = file.readAsStringSync();
      for (final match in RegExp(
        r'\bIconButton(?:\.(?:filled|filledTonal|outlined))?\(',
      ).allMatches(source)) {
        var end = match.end, depth = 1;
        while (end < source.length && depth > 0) {
          if (source[end] == '(') depth++;
          if (source[end] == ')') depth--;
          end++;
        }
        if (!RegExp(r'\btooltip\s*:')
            .hasMatch(source.substring(match.end, end))) {
          missing.add(
            '${file.path}:${source.substring(0, match.start).split('\n').length}',
          );
        }
      }
    }
    expect(
      missing,
      isEmpty,
      reason: 'Every icon action needs a purpose, including disabled actions.',
    );
  });

  test('Shared small text colors meet WCAG AA on light surfaces', () {
    double contrast(Color foreground, Color background) {
      final a = foreground.computeLuminance(),
          b = background.computeLuminance();
      return (a > b ? a + .05 : b + .05) / (a > b ? b + .05 : a + .05);
    }

    for (final color in [
      app.muted,
      app.matchMuted,
      app.navy,
      app.matchInk,
      app.crmMuted,
      app.loginMuted,
    ]) {
      for (final surface in [Colors.white, const Color(0xFFF4F6FB)]) {
        expect(contrast(color, surface), greaterThanOrEqualTo(4.5));
      }
    }
    for (final color in [
      Colors.green,
      Colors.orange,
      Colors.red,
      app.blue,
      Colors.yellow,
    ]) {
      expect(
        contrast(
          app.badgeInk(color),
          Color.alphaBlend(color.withValues(alpha: .1), Colors.white),
        ),
        greaterThanOrEqualTo(4.5),
      );
    }
  });
}
