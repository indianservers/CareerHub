import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class OpportunityAdapter implements HttpClientAdapter {
  final queries = <Map<String, dynamic>>[];
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    queries.add(Map<String, dynamic>.from(options.queryParameters));
    final item = {
      'opportunity_status': 'active',
      'application_status': null,
      'job_role': {'id': 'role-1', 'title': 'Software Engineer'},
      'company': {
        'id': 'company-1',
        'name': 'Test Technologies',
        'industry': 'Software',
        'headquarters': 'Hyderabad',
      },
      'drive': {
        'id': 'drive-1',
        'title': 'Campus hiring',
        'status': 'published',
        'mode': 'hybrid',
        'application_start': DateTime.now()
            .subtract(const Duration(days: 2))
            .toUtc()
            .toIso8601String(),
        'application_end': DateTime.now()
            .add(const Duration(days: 10))
            .toUtc()
            .toIso8601String(),
      },
      'opening': {
        'description': 'Build reliable software.',
        'currency': 'INR',
        'fixed_compensation': '700000',
        'variable_compensation': '0',
        'work_arrangement': 'onsite',
        'employment_type': 'full_time',
        'recruitment_process':
            'Aptitude assessment, Technical interview, HR discussion',
        'requirements': {
          'required_skills': ['Testing', 'Automation', 'Python', 'SQL', 'Web'],
        },
      },
      'locations': ['Hyderabad'],
      'eligibility': {
        'outcome': 'eligible',
        'reasons': [
          {'explanation': 'Degree CGPA meets the minimum.'},
        ],
      },
      'criteria': {'field': 'degree_cgpa', 'operator': 'gte', 'value': 7},
    };
    final data = {
      'items': [item],
      'total': 1,
      'counts': {'all': 1, 'active': 1, 'upcoming': 0, 'closed': 0},
      'summary': {
        'total': 1,
        'active': 1,
        'applications': 0,
        'shortlisted': 0,
        'offers': 0,
      },
      'filter_options': {
        'companies': [
          {'id': 'company-1', 'name': 'Test Technologies'},
        ],
        'locations': ['Hyderabad'],
        'modes': ['hybrid'],
      },
    };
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
  Future<OpportunityAdapter> open(WidgetTester t, double width) async {
    t.view.physicalSize = Size(width, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final adapter = OpportunityAdapter();
    app.api = SessionController()
      ..user = {'id': 'student', 'permissions': <String>[]};
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = adapter;
    await t.pumpWidget(
      MaterialApp(
        theme: app.productivityTheme(ThemeData(useMaterial3: true), width),
        home: const Scaffold(body: app.OpportunitiesPage()),
      ),
    );
    await t.pumpAndSettle();
    return adapter;
  }

  for (final width in [390.0, 768.0, 1440.0]) {
    testWidgets('Opportunity reference layout fits $width', (t) async {
      await open(t, width);
      expect(find.text('Placement Opportunities'), findsOneWidget);
      expect(find.text('Your Applications'), findsOneWidget);
      expect(find.text('Add Opportunity'), findsNothing);
      expect(find.text('Company, Role & Eligibility Details'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.ensureVisible(find.text('View Details'));
      await t.pumpAndSettle();
      await t.tap(find.text('View Details'));
      await t.pumpAndSettle();
      expect(find.text('Company, Role & Eligibility Details'), findsNothing);
      expect(t.takeException(), isNull);
      await t.ensureVisible(find.text('Kanban'));
      await t.pumpAndSettle();
      await t.tap(find.text('Kanban'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.ensureVisible(find.text('Calendar'));
      await t.pumpAndSettle();
      await t.tap(find.text('Calendar'));
      await t.pumpAndSettle();
      expect(find.text('Application deadlines · current page'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('Opportunity search and status use server filters', (t) async {
    final adapter = await open(t, 1440);
    await t.enterText(find.byType(TextField), 'Python');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(adapter.queries.last['q'], 'Python');
    await t.tap(find.text('Upcoming 0'));
    await t.pumpAndSettle();
    expect(adapter.queries.last['view'], 'upcoming');
    expect(t.takeException(), isNull);
  });
}
