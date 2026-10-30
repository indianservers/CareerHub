import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:placement_officer/core/api/client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:placement_officer/main.dart' as app;

class QuickRecordsAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    dynamic data = {'items': []};
    if (options.path.split('?').first.endsWith('/contacts')) {
      data = {
        'items': [
          {
            'contact_type': 'email',
            'value': 'student@example.test',
            'is_primary': true,
          },
        ],
      };
    }
    if (options.path.endsWith('/academics')) {
      data = {
        'qualifications': [
          {'qualification_type': 'class10', 'percentage': '92'},
        ],
        'semesters': [],
      };
    }
    if (options.path.endsWith('/placement-history')) {
      data = {
        'interviews': [
          {
            'company_name': 'Example Recruiter',
            'job_title': 'Developer',
            'scheduled_at': '2026-01-01T10:00:00Z',
            'result': 'cleared',
            'attendance': 'present',
          },
        ],
        'applications': [],
        'offers': [],
      };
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
  testWidgets('student action opens an inside page without stacking previews', (
    tester,
  ) async {
    final router = GoRouter(
      initialLocation: '/students',
      routes: [
        GoRoute(
          path: '/students',
          builder: (context, state) => TextButton(
            onPressed: () => app.showStudentGridPreview(context, 'student-1'),
            child: const Text('Open student'),
          ),
        ),
        GoRoute(
          path: '/students/:id',
          builder: (context, state) =>
              Text('Academic page: ${state.uri.queryParameters['section']}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('Open student'));
    await tester.pumpAndSettle();
    expect(find.text('Academic page: overview'), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
    expect(
      router.routeInformationProvider.value.uri.queryParameters['returnTo'],
      '/students',
    );
  });

  testWidgets(
    'semester marks show subjects and attempts directly at mobile width',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: app.StudentSemesterMarks(
                data: {
                  'semesters': [
                    {
                      'id': 'sem1',
                      'number': 1,
                      'academic_year': '2025',
                      'sgpa': '8.5',
                      'verification': 'verified',
                    },
                  ],
                  'subjects': [
                    {
                      'id': 'sub1',
                      'semester_id': 'sem1',
                      'subject_code': 'CS101',
                      'subject_name': 'Programming',
                      'credits': '4',
                      'maximum_internal_marks': '40',
                      'maximum_external_marks': '60',
                    },
                  ],
                  'attempts': [
                    {
                      'subject_id': 'sub1',
                      'attempt_number': 1,
                      'internal_marks': '35',
                      'external_marks': '55',
                      'grade': 'A',
                      'grade_points': '9',
                      'result_status': 'passed',
                    },
                  ],
                },
              ),
            ),
          ),
        ),
      );
      expect(find.text('CS101 · Programming'), findsOneWidget);
      expect(find.text('Internal: 35 / 40'), findsOneWidget);
      expect(find.text('External: 55 / 60'), findsOneWidget);
      expect(find.text('Result: passed'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'quick overview includes contact, course, school marks and interview history without tab clicks',
    (tester) async {
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = QuickRecordsAdapter();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  app.StudentQuickContact(
                    studentId: 'student-1',
                    overview: {
                      'student': {'current_year': 4, 'current_semester': 8},
                      'reference_labels': {
                        'course_id': 'B.Tech Computer Science',
                        'department_id': 'CSE',
                        'academic_batch_id': '2022–2026',
                      },
                    },
                  ),
                  const app.StudentQuickRecords(studentId: 'student-1'),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('student@example.test'), findsOneWidget);
      expect(find.text('B.Tech Computer Science'), findsOneWidget);
      expect(find.text('92%'), findsOneWidget);
      expect(find.text('Example Recruiter · Developer'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
