import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class MatchingAdapter implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  bool invalidSave = false;
  bool runStarted = false;
  int versionNumber = 1;
  Map<String, dynamic> get criteria => {
    'role_title': 'Source-backed Graduate',
    'description': 'Explicit graduate role',
    'hiring_type': 'full_time',
    'graduation_years': [2027],
    'course_ids': [],
    'department_ids': [],
    'academics': [],
    'required_semesters': [],
    'active_backlog_limit': 0,
    'historical_backlog_limit': null,
    'required_skills': [],
    'preferred_skills': [],
    'location': 'Hyderabad',
    'work_mode': 'hybrid',
    'compensation_min': null,
    'compensation_max': null,
    'compensation_currency': 'INR',
    'compensation_period': 'unknown',
    'deadline': null,
    'timezone': 'Asia/Kolkata',
    'openings': null,
    'additional_rules': null,
    'source_url': null,
    'ambiguities': [],
    'open_eligibility': false,
  };
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    calls.add(o);
    dynamic r = {};
    int code = 200;
    if (o.path.endsWith('/catalog')) {
      r = {
        'companies': [
          {'id': 'company-1', 'name': 'Source Company'},
        ],
        'company_prospects': [],
        'users': [
          {'id': 'officer', 'name': 'Officer'},
        ],
        'courses': [],
        'departments': [],
      };
    }
    if (o.path.endsWith('/dashboard')) {
      r = {
        'counts': {},
        'active': [],
        'awaiting_review': [],
        'recent_runs': [],
        'missing_data_alerts': [],
        'strong_alignment': [],
      };
    }
    if (o.path.endsWith('/requirements/requirement-1')) {
      if (o.method == 'PUT') versionNumber++;
      r = {
        'id': 'requirement-1',
        'title': 'Source-backed Graduate',
        'company_id': 'company-1',
        'company_prospect_id': null,
        'company_name': 'Source Company',
        'owner_id': 'officer',
        'status': versionNumber == 1 ? 'approved' : 'draft',
        'record_version': versionNumber + 1,
        'current_version': {
          'id': 'version-1',
          'number': versionNumber,
          'data': criteria,
          'approved_at': '2026-10-30T12:00:00Z',
          'corrections': {},
          'source_id': null,
        },
        'versions': [],
        'sources': [],
        'runs': [
          if (runStarted)
            {'id': 'run-1', 'status': 'queued', 'created_at': '2026-10-30T12:00:00Z'},
        ],
        'shortlists': [],
        'activity': [],
      };
    }
    if (o.path.endsWith('/requirements') && o.method == 'POST') {
      if (invalidSave) {
        code = 422;
        r = {'detail': 'Review the role title and academic units.'};
      } else {
        r = {'id': 'requirement-1'};
      }
    }
    if (o.path.endsWith('/runs') && o.method == 'POST') {
      runStarted = true;
      r = {'id': 'run-1', 'status': 'queued'};
    }
    if (o.path.endsWith('/runs/run-1')) {
      r = {
        'id': 'run-1',
        'status': 'complete',
        'counts': {'eligible': 0, 'needs_review': 0, 'ineligible': 1},
        'progress': 1,
        'stale': false,
      };
    }
    if (o.path.endsWith('/results')) {
      r = {
        'items': o.queryParameters['outcome'] == 'ineligible'
            ? [
                {
                  'id': 'result-1',
                  'student_id': 'student-1',
                  'outcome': 'ineligible',
                  'snapshot': {
                    'name': 'Synthetic Student',
                    'roll_number': 'S1',
                    'degree_cgpa': '8.5',
                    'active_backlogs': 2,
                    'graduation_year': 2027,
                  },
                  'explanation': [
                    {
                      'rule': 'active_backlogs',
                      'required': 0,
                      'student': 2,
                      'state': 'fail',
                      'reason': 'Explicit mandatory backlog condition',
                      'source': null,
                    },
                  ],
                  'alignment': {
                    'score': 99,
                    'notice': 'Skill alignment is not a hiring probability. Eligibility is independent.',
                    'formula_version': 'skill-alignment-1',
                    'components': {},
                    'skills': [],
                  },
                },
              ]
            : [],
        'total': o.queryParameters['outcome'] == 'ineligible' ? 1 : 0,
        'stale': false,
      };
    }
    if (o.path.endsWith('/gaps')) {
      r = {
        'skills': [],
        'blockers': [],
        'notice': 'No evidence recorded does not mean a student lacks skill.',
      };
    }
    return ResponseBody.fromString(
      jsonEncode(r),
      code,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  late MatchingAdapter adapter;
  setUp(() {
    app.intelligenceState.clear();
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    adapter = MatchingAdapter();
    app.api.dio.httpClientAdapter = adapter;
    app.api.user = {
      'id': 'officer',
      'permissions': [
        'companies.read',
        'companies.write',
        'students.read',
        'matching.run',
        'matching.approve',
      ],
    };
  });
  testWidgets(
    'empty intelligence uses actual stored counts and explains next steps',
    (t) async {
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: app.PlacementIntelligencePage()),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining('Create a requirement'), findsWidgets);
      expect(adapter.calls.where((c) => c.method == 'POST'), isEmpty);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'student cannot open officer intelligence and no data is loaded',
    (t) async {
      app.api.user = {
        'id': 'student',
        'permissions': ['self.read'],
      };
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: app.PlacementIntelligencePage()),
        ),
      );
      await t.pumpAndSettle();
      expect(
        find.text('Authorized placement staff access required.'),
        findsOneWidget,
      );
      expect(adapter.calls, isEmpty);
    },
  );
  testWidgets(
    'failed mandatory rule remains ineligible with high alignment on mobile',
    (t) async {
      t.view.physicalSize = const Size(390, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: app.RequirementMatchingPage(id: 'requirement-1'),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Matching Students'));
      await t.tap(find.text('Matching Students'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Run / recompute matching'));
      await t.tap(find.text('Run / recompute matching'));
      await t.pumpAndSettle();
      expect(find.textContaining(' - queued - run-1'), findsNothing);
      expect(find.textContaining(' - complete - run-1'), findsOneWidget);
      await t.ensureVisible(find.text('Ineligible'));
      await t.tap(find.text('Ineligible'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Synthetic Student'));
      await t.tap(find.text('Synthetic Student'));
      await t.pumpAndSettle();
      expect(find.text('active_backlogs · fail'), findsOneWidget);
      expect(find.textContaining('Eligibility is independent'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'essentials validates a title and submits optional details together',
    (t) async {
      adapter.invalidSave = true;
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: app.HiringRequirementEditor(
              association: {'company_id': 'company-1'},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Essentials'), findsOneWidget);
      await t.tap(find.text('Save draft'));
      await t.pumpAndSettle();
      expect(find.textContaining('Enter a role title'), findsOneWidget);
      expect(adapter.calls.where((c) => c.method == 'POST'), isEmpty);
      await t.enterText(
        find.widgetWithText(TextField, 'Role title'),
        '  Graduate engineer  ',
      );
      final location = find.widgetWithText(
        TextField,
        'Work location (optional)',
      );
      await t.scrollUntilVisible(
        location,
        180,
        scrollable: find
            .descendant(
              of: find.byType(app.PageContent).first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await t.enterText(location, 'Hyderabad');
      final openings = find.widgetWithText(
        TextField,
        'Number of openings (optional)',
      );
      await t.scrollUntilVisible(
        openings,
        180,
        scrollable: find
            .descendant(
              of: find.byType(app.PageContent).first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await t.enterText(openings, '5');
      await t.tap(find.text('Save draft'));
      await t.pumpAndSettle();
      final saved =
          adapter.calls.singleWhere((c) => c.method == 'POST').data as Map;
      expect(saved['company_id'], 'company-1');
      expect(saved['criteria']['role_title'], 'Graduate engineer');
      expect(saved['criteria']['location'], 'Hyderabad');
      expect(saved['criteria']['openings'], 5);
      expect(saved['criteria']['open_eligibility'], false);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('tabbed manual requirement keeps API validation errors visible', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    adapter.invalidSave = true;
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: app.HiringRequirementEditor(
            association: {'company_id': 'company-1'},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Academic Rules'), findsOneWidget);
    expect(find.text('Source & Review'), findsOneWidget);
    await t.enterText(
      find.widgetWithText(TextField, 'Role title'),
      'Graduate engineer',
    );
    await t.tap(find.text('Save draft'));
    await t.pumpAndSettle();
    expect(find.textContaining('Review the role title'), findsOneWidget);
    expect(find.text('Save draft'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'saving an edit refreshes the current requirement approval state',
    (t) async {
      final router = GoRouter(
        initialLocation: '/placement/requirements/requirement-1',
        routes: [
          GoRoute(
            path: '/placement/requirements/:id',
            builder: (_, state) => const Scaffold(
              body: app.RequirementMatchingPage(id: 'requirement-1'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await t.pumpWidget(MaterialApp.router(routerConfig: router));
      await t.pumpAndSettle();
      await t.tap(find.text('Edit · new draft version'));
      await t.pumpAndSettle();
      await t.tap(find.text('Save draft'));
      await t.pumpAndSettle();
      expect(
        find.textContaining('draft · requirement version 2'),
        findsOneWidget,
      );
      expect(find.text('Approve current criteria'), findsOneWidget);
      expect(adapter.calls.where((c) => c.method == 'PUT').length, 1);
      expect(t.takeException(), isNull);
    },
  );
}
