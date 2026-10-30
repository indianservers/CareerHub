import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class DirectoryAdapter implements HttpClientAdapter {
  bool withProfileDetails = false;
  final requests = <Map<String, dynamic>>[];
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    dynamic data = {'items': [], 'total': 0};
    if (options.path.endsWith('/360')) {
      data = {
        'student': {
          'id': 'student-1',
          'full_name': 'Test student',
          'roll_number': 'TEST-1',
        },
        'reference_labels': {'course_id': 'B.Tech'},
        'section_counts': {},
        'academic_summaries': [],
        'placement_summary': {},
        'upcoming_activities': [],
      };
    }
    if (options.path == '/catalog') {
      data = {
        'departments': [
          {
            'id': '11111111-1111-4111-8111-111111111111',
            'name': 'Computer Science',
            'code': 'CSE',
          },
        ],
        'courses': [],
        'batches': [],
      };
    }
    if (options.path == '/v1/student-schema') {
      data = {
        'references': {'specializations': []},
      };
    }
    if (options.path == '${app.directoryApi}/options') {
      data = {
        'skills': ['Python', 'Java'],
        'certifications': [],
        'branches': [],
        'preferred_roles': [],
        'preferred_locations': [],
      };
    }
    if (options.path == '${app.directoryApi}/query') {
      final body = Map<String, dynamic>.from(options.data);
      requests.add(body);
      if (body['q'] == 'slow') {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final page = body['page'] ?? 1;
      final size = body['size'] ?? 10;
      data = {
        'overall': {'total': 12, 'ready': 8, 'backlogs': 3, 'placed': 2},
        'total': 12,
        'page': page,
        'size': size,
        'items': [
          for (var i = (page - 1) * size; i < 12 && i < page * size; i++)
            {
              'id': 'student-$i',
              'name': 'Student $i',
              'student_code': 'STU-$i',
              'roll_number': 'R-$i',
              'department': 'CSE',
              'graduation_year': 2027,
              'cgpa': i == 1 ? null : '8.50',
              'cgpa_scale': '10',
              'active_backlogs': i == 1 ? null : 0,
              'skills': ['Python', 'SQL', 'Java'],
              'placement_status': 'eligible',
              'shortlisted': false,
              if (withProfileDetails && i == 0) ...{
                'linkedin_url': 'https://www.linkedin.com/in/synthetic-student',
                'project_count': 2,
                'projects': [
                  {
                    'title': 'Placement analytics project',
                    'description': 'Built a placement dashboard',
                    'technologies': 'Flutter and Python',
                    'contribution': 'Implemented reporting',
                    'repository_url': 'https://github.com/example/project',
                  },
                ],
              },
            },
        ],
        'insights': {
          'cgpa': [
            {'key': '9_10', 'count': 2},
            {'key': '8_9', 'count': 6},
            {'key': '7_5_8', 'count': 1},
            {'key': 'below_7_5', 'count': 1},
            {'key': 'missing', 'count': 2},
          ],
          'readiness': {'ready': 8, 'not_ready': 2, 'unknown': 2},
          'skills': [
            {'name': 'Python', 'count': 11},
          ],
        },
        'definitions': {'readiness': 'Configured verified eligibility results'},
      };
    }
    if (options.path == '${app.directoryApi}/snapshots') {
      data = {'id': 'snapshot-1', 'count': 12};
    }
    return ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  testWidgets(
    'Student import explains Excel review without overflowing mobile',
    (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: app.DirectoryImportDialog())),
      );
      await tester.pumpAndSettle();
      expect(find.text('Import complete student profiles'), findsOneWidget);
      expect(find.text('Download Excel template'), findsOneWidget);
      expect(find.textContaining('Aadhaar is masked'), findsOneWidget);
      expect(find.text('Confirm & import validated records'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  for (final width in [390.0, 900.0, 1586.0]) {
    testWidgets('Directory fits $width and retains selection across pages', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final adapter = DirectoryAdapter();
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = adapter;
      app.api.user = {
        'name': 'Test Officer',
        'permissions': [
          'students.read',
          'students.write',
          'admin.write',
          'reports.read',
          'companies.write',
        ],
      };
      await tester.pumpWidget(
        MaterialApp(
          home: app.StudentDirectoryPage(
            urlState: jsonEncode({'size': 10, 'page': 1, 'view': 'list'}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Student Directory'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final student = find.text('Student 0');
      await tester.ensureVisible(student);
      await tester.pumpAndSettle();
      final checkboxes = find.byType(Checkbox).hitTestable();
      await tester.tap(checkboxes.first);
      await tester.pumpAndSettle();
      expect(find.textContaining('students selected'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final next = find.byTooltip('Next page');
      await tester.ensureVisible(next);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(adapter.requests.last['page'], 2);
      expect(find.textContaining('students selected'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final field = find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.decoration?.hintText?.startsWith('Search by name') ?? false),
      );
      await tester.ensureVisible(field);
      await tester.enterText(field, 'Python');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(adapter.requests.last['q'], 'Python');
      expect(adapter.requests.last['page'], 1);
      expect(tester.takeException(), isNull);
      {
        final filterButton = width < 700
            ? find.byTooltip('Filters (0)')
            : find.widgetWithText(OutlinedButton, 'Advanced filters (0)');
        await tester.ensureVisible(filterButton);
        await tester.tap(filterButton);
        await tester.pumpAndSettle();
      }
      expect(find.text('Academic details'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'URL directory state restores and profile link keeps return location',
    (tester) async {
      tester.view.physicalSize = const Size(1586, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final adapter = DirectoryAdapter();
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = adapter;
      app.api.user = {
        'permissions': ['students.read'],
        'name': 'Assistant',
      };
      final initial = jsonEncode({
        'q': 'Python',
        'page': 2,
        'size': 10,
        'view': 'cards',
        'sort': '-cgpa',
        'skills': ['Python'],
        'columns': ['student', 'academics'],
      });
      final router = GoRouter(
        initialLocation:
            '/students?${Uri(queryParameters: {'state': initial}).query}',
        routes: [
          GoRoute(
            path: '/students',
            builder: (_, s) => app.StudentDirectoryPage(
              urlState: s.uri.queryParameters['state'],
            ),
          ),
          GoRoute(
            path: '/students/:id',
            builder: (_, s) => Scaffold(
              body: Text(s.uri.queryParameters['returnTo'] ?? 'missing'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      expect(adapter.requests.last['page'], 2);
      expect(adapter.requests.last['skills'], ['Python']);
      final name = find.text('Student 10');
      await tester.ensureVisible(name);
      final fullProfile = find.byTooltip('View student profile').first;
      await tester.ensureVisible(fullProfile);
      await tester.tap(fullProfile);
      await tester.pumpAndSettle();
      expect(find.textContaining('/students?state='), findsOneWidget);
      expect(tester.takeException(), isNull);
      router.go('/students?${Uri(queryParameters: {'state': initial}).query}');
      await tester.pumpAndSettle();
      router.go('/students');
      await tester.pumpAndSettle();
      expect(adapter.requests.last['page'], 1);
      expect(adapter.requests.last['q'], isNull);
      expect(adapter.requests.last['skills'], isNull);
      expect(adapter.requests.last['view'], 'list');
    },
  );
  testWidgets('student list exposes LinkedIn and Project Details columns', (
    t,
  ) async {
    t.view.physicalSize = const Size(1440, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    final adapter = DirectoryAdapter()..withProfileDetails = true;
    app.api.dio.httpClientAdapter = adapter;
    app.api.user = {
      'permissions': ['students.read'],
      'name': 'Officer',
    };
    await t.pumpWidget(
      MaterialApp(
        home: app.StudentDirectoryPage(urlState: jsonEncode({'view': 'list'})),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('LinkedIn Profile'), findsOneWidget);
    expect(find.text('Project Details'), findsOneWidget);

    expect(t.takeException(), isNull);
  });
  testWidgets(
    'mobile project details open with existing professional project data',
    (t) async {
      t.view.physicalSize = const Size(390, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      final adapter = DirectoryAdapter()..withProfileDetails = true;
      app.api.dio.httpClientAdapter = adapter;
      app.api.user = {
        'permissions': ['students.read'],
        'name': 'Officer',
      };
      await t.pumpWidget(
        MaterialApp(
          home: app.StudentDirectoryPage(
            urlState: jsonEncode({'view': 'cards'}),
          ),
        ),
      );
      await t.pumpAndSettle();
      final more = find.byTooltip('More student actions').first;
      await t.ensureVisible(more);
      await t.tap(more);
      await t.pumpAndSettle();
      await t.tap(find.text('Project details'));
      await t.pumpAndSettle();
      expect(find.text('Project Details'), findsOneWidget);
      expect(
        find.textContaining('Built a placement dashboard'),
        findsOneWidget,
      );
      expect(find.text('Repository'), findsOneWidget);
      expect(find.text('Open all projects'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
