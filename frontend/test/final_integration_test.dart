import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class FinalAdapter implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    calls.add(options);
    final path = options.path.split('?').first;
    dynamic result;
    if (path.endsWith('/custom-reports/catalog')) {
      result = {
        'items': [
          {
            'id': 'students',
            'columns': [
              {'field': 'name', 'type': 'text'},
              {'field': 'roll_number', 'type': 'text'},
              {'field': 'cgpa', 'type': 'number'},
            ],
          },
        ],
      };
    } else if (path.endsWith('/custom-reports/run')) {
      result = {
        'columns': ['name'],
        'items': [
          {'name': 'Recorded Student'},
        ],
        'rows': 1,
        'source_rows': 1,
      };
    } else if (path.endsWith('/communications/templates')) {
      result = {
        'items': [
          {
            'id': 'template1',
            'name': 'Interview invitation',
            'channel': 'email',
            'approved': true,
            'subject': 'Interview',
            'body': 'Dear {student_name}',
          },
        ],
      };
    } else if (path.endsWith('/communications/history')) {
      result = {
        'items': [
          {
            'id': 'message1',
            'subject': 'Interview notice',
            'channel': 'email',
            'status': 'local_preview',
            'body': 'Recorded preview',
            'attempts': 1,
          },
        ],
        'total': 1,
      };
    } else if (path.endsWith('/communications/inbox')) {
      result = {
        'items': [
          {
            'id': 'notification1',
            'subject': 'Interview scheduled',
            'body': 'Check your secure portal',
            'priority': 'normal',
            'category': 'interview',
            'created_at': '2026-10-30',
            'read_at': null,
          },
        ],
        'total': 1,
        'unread': 1,
      };
    } else if (path.endsWith('/read')) {
      result = {'read': true};
    } else if (path.endsWith('/analytics')) {
      result = {
        'metrics': {
          'total_students': 20000,
          'students_placed': 1,
          'students_joined': 0,
        },
        'packages': [
          {
            'currency': 'INR',
            'students': 1,
            'average_ctc': '750000',
            'median_ctc': '750000',
            'highest_ctc': '750000',
          },
        ],
        'breakdowns': {
          'department': [
            {'name': 'CSE', 'students': 100, 'placed': 1},
          ],
        },
        'coverage': {'cohort_students': 20000},
        'generated_at': '2026-10-30',
        'multiple_offer_students': 0,
        'policy_exceptions': 0,
        'period': {'scope': 'Current cohort'},
        'definitions': {'placed': 'Distinct live-offer students'},
      };
    } else {
      result = {'items': [], 'total': 0};
    }
    return ResponseBody.fromString(
      jsonEncode(result),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  for (final width in [390.0, 768.0, 1440.0]) {
    testWidgets('Final integration pages fit $width and show truthful states', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      app.api = SessionController()
        ..user = {
          'id': 'officer',
          'permissions': [
            'admin.write',
            'companies.read',
            'companies.write',
            'reports.read',
          ],
        };
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = FinalAdapter();
      for (final page in [
        const app.CommunicationCenter(),
        const app.NotificationInbox(),
        const app.PlacementAnalyticsPage(),
        const app.CustomReportBuilderPage(),
        const app.OperationalImportsPage(),
        const app.AccountSecurityPage(),
      ]) {
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: page)));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$page at $width');
        await tester.pumpWidget(const SizedBox());
      }
    });
  }
  testWidgets('Custom report preview uses selected authorized fields', (
    tester,
  ) async {
    final adapter = FinalAdapter();
    app.api = SessionController()
      ..user = {
        'permissions': ['reports.read'],
      };
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = adapter;
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: app.CustomReportBuilderPage())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Name'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Preview report'));
    await tester.pumpAndSettle();
    expect(adapter.calls.last.data['columns'], ['name']);
    await tester.scrollUntilVisible(find.text('Recorded Student'), 160, scrollable: find.byType(Scrollable).first);
    expect(find.text('Recorded Student'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Inbox marks a notification through the real endpoint contract', (
    tester,
  ) async {
    final adapter = FinalAdapter();
    app.api = SessionController()
      ..user = {
        'id': 'student',
        'student_id': 'own',
        'permissions': ['self.read'],
      };
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = adapter;
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: app.NotificationInbox())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mark read'));
    await tester.pumpAndSettle();
    expect(
      adapter.calls.any(
        (r) => r.path.endsWith('/notification1/read') && r.method == 'POST',
      ),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });
}
