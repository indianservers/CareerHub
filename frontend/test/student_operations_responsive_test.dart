import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class StudentOperationsAdapter implements HttpClientAdapter {
  final bool officer;
  StudentOperationsAdapter(this.officer);
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    final path = options.path.split('?').first;
    dynamic data = {'items': [], 'total': 0};
    if (path.endsWith('/360')) {
      data = {
        'student': {
          'id': 'synthetic',
          'full_name': 'SYNTHETIC Student',
          'first_name': 'SYNTHETIC',
          'student_code': 'TEST-001',
          'roll_number': 'SYN001',
          'student_status': 'active',
          'profile_verification_status': 'pending',
          'record_version': 1,
          'profile_photo_reference': null,
        },
        'section_counts': {'skills': 0},
        'academic_summaries': [],
        'profile_completeness': 45,
        'permissions': {
          'master': officer ? ['first_name'] : [],
          'skills': ['name', 'proficiency'],
        },
        'is_officer': officer,
      };
    }
    if (path == '/v1/student-schema') {
      data = {
        'is_officer': officer,
        'sections': {
          'master': {
            'schema': {
              'properties': {
                'first_name': {'type': 'string'},
                'roll_number': {'type': 'string'},
              },
            },
            'editable_fields': officer ? ['first_name'] : [],
          },
          'skills': {
            'schema': {
              'properties': {
                'name': {'type': 'string'},
                'proficiency': {'type': 'string'},
              },
            },
            'editable_fields': ['name', 'proficiency'],
          },
        },
        'references': {
          'campuses': [],
          'specializations': [],
          'grading-schemes': [],
          'skill-catalog': [],
        },
        'enum_options': {},
      };
    }
    if (path == '/v1/operations/catalog') {
      data = {'companies': [], 'users': [], 'resources': []};
    }
    if (path == '/v1/operations/export-sources') {
      data = {'rules': [], 'shortlists': []};
    }
    if (path == '/v1/operations/export-templates') {
      data = {
        'items': [],
        'columns': ['name', 'roll_number', 'department', 'degree_cgpa'],
      };
    }
    if (path == '/catalog') {
      data = {'departments': [], 'courses': [], 'batches': []};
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
  for (final width in [390.0, 768.0, 1440.0]) {
    for (final officer in [false, true]) {
      testWidgets(
        'Student 360 ${officer ? 'officer' : 'student'} permissions fit ${width.toInt()}px',
        (tester) async {
          tester.view.physicalSize = Size(width, 1100);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          app.api = SessionController();
          app.api.dio.interceptors.clear();
          app.api.dio.httpClientAdapter = StudentOperationsAdapter(officer);
          app.api.user = {
            'name': 'Synthetic',
            'permissions': officer
                ? ['admin.write', 'students.read']
                : ['self.read'],
          };
          await tester.pumpWidget(
            const MaterialApp(
              home: Scaffold(body: app.Student360Page(id: 'synthetic')),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('SYNTHETIC Student'), findsOneWidget);
          expect(tester.takeException(), isNull);
          if (!officer) {
            expect(find.text('Edit'), findsNothing);
            expect(find.text('Request a correction'), findsNothing);
          } else {
            expect(find.text('Edit personal details'), findsOneWidget);
          }
        },
      );
    }
    testWidgets(
      'Operations workspaces and nested rule builder fit ${width.toInt()}px',
      (tester) async {
        tester.view.physicalSize = Size(width, 1100);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        app.api = SessionController();
        app.api.dio.interceptors.clear();
        app.api.dio.httpClientAdapter = StudentOperationsAdapter(true);
        app.api.user = {
          'name': 'Synthetic Officer',
          'permissions': ['admin.write', 'companies.write', 'reports.read'],
        };
        for (final page in [
          const app.AcademicReviewPage(),
          const app.Student360Tools(),
          const app.Student360Page(id: 'synthetic', initialSection: 'skills'),
          const app.CompanyDirectoryPage(),
          const app.JobsPage(),
          const app.DrivesPage(),
          const app.DriveWizard(),
          const app.RecruitmentCalendar(),
          const app.OperationsExportPage(),
          const app.ApplicationsPage(),
        ]) {
          await tester.pumpWidget(MaterialApp(home: Scaffold(body: page)));
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '${page.runtimeType} at $width',
          );
        }
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: app.EligibilityBuilder(
                  expression: {
                    'op': 'and',
                    'children': [
                      {'field': 'degree_cgpa', 'operator': 'gte', 'value': '7'},
                      {
                        'op': 'or',
                        'children': [
                          {
                            'field': 'department',
                            'operator': 'in',
                            'value': ['CSE', 'IT'],
                          },
                        ],
                      },
                    ],
                  },
                  onChanged: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
