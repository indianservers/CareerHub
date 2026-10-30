import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

import 'crm_workspace_test.dart' show CRMAdapter;
import 'eligibility_workspace_test.dart' show MatchingAdapter;
import 'final_integration_test.dart' show FinalAdapter;
import 'lifecycle_test.dart' show LifecycleAdapter;
import 'student_directory_test.dart' show DirectoryAdapter;
import 'student_intake_test.dart' show IntakeAdapter;
import 'student_operations_responsive_test.dart' show StudentOperationsAdapter;

// Keep the real endpoint contracts from the existing fixtures while stressing
// display values. IDs, permissions, rule operators and state keys stay intact.
class LongValueAdapter implements HttpClientAdapter {
  final HttpClientAdapter delegate;
  LongValueAdapter(this.delegate);
  @override
  void close({bool force = false}) => delegate.close(force: force);
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    final response = await delegate.fetch(options, stream, cancel);
    final bytes = await response.stream.fold<List<int>>(
      [],
      (a, b) => a..addAll(b),
    );
    dynamic longValues(dynamic value) {
      if (value is List) return value.map(longValues).toList();
      if (value is Map) {
        return {
          for (final entry in value.entries)
            entry.key:
                [
                      'name',
                      'full_name',
                      'student_name',
                      'company_name',
                      'job_title',
                      'venue',
                    ].contains(entry.key) &&
                    entry.value is String
                ? '${entry.value} — International Institute of Engineering and Applied Technology, Multi Campus Recruitment Division'
                : longValues(entry.value),
        };
      }
      return value;
    }

    return ResponseBody.fromString(
      jsonEncode(longValues(jsonDecode(utf8.decode(bytes)))),
      response.statusCode,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  final cases =
      <
        ({
          String name,
          String role,
          Widget page,
          HttpClientAdapter Function() adapter,
        })
      >[
        (
          name: 'company CRM',
          role: 'officer',
          page: const app.CRMWorkspace(kind: 'companies'),
          adapter: CRMAdapter.new,
        ),
        (
          name: 'HR contacts',
          role: 'assistant',
          page: const app.CRMWorkspace(kind: 'contacts'),
          adapter: CRMAdapter.new,
        ),
        (
          name: 'eligibility',
          role: 'officer',
          page: const app.CriteriaPage(id: 'rules'),
          adapter: MatchingAdapter.new,
        ),
        (
          name: 'student directory',
          role: 'officer',
          page: const app.StudentDirectoryPage(),
          adapter: DirectoryAdapter.new,
        ),
        (
          name: 'student intake',
          role: 'officer',
          page: const app.StudentIntakePage(),
          adapter: IntakeAdapter.new,
        ),
        (
          name: 'student 360',
          role: 'student',
          page: const app.Student360Page(id: 'synthetic'),
          adapter: () => StudentOperationsAdapter(false),
        ),
        (
          name: 'academic review',
          role: 'assistant',
          page: const app.AcademicReviewPage(),
          adapter: () => StudentOperationsAdapter(true),
        ),
        (
          name: 'data tools',
          role: 'officer',
          page: const app.Student360Tools(),
          adapter: () => StudentOperationsAdapter(true),
        ),
        (
          name: 'jobs',
          role: 'assistant',
          page: const app.JobsPage(),
          adapter: () => StudentOperationsAdapter(true),
        ),
        (
          name: 'drives',
          role: 'officer',
          page: const app.DrivesPage(),
          adapter: () => StudentOperationsAdapter(true),
        ),
        (
          name: 'drive wizard',
          role: 'officer',
          page: const app.DriveWizard(),
          adapter: () => StudentOperationsAdapter(true),
        ),
        (
          name: 'calendar',
          role: 'assistant',
          page: const app.RecruitmentCalendar(),
          adapter: () => StudentOperationsAdapter(true),
        ),
        (
          name: 'exports',
          role: 'officer',
          page: const app.OperationsExportPage(),
          adapter: () => StudentOperationsAdapter(true),
        ),
        (
          name: 'staff applications',
          role: 'assistant',
          page: const app.LifecycleApplicationsPage(),
          adapter: () => LifecycleAdapter(true),
        ),
        (
          name: 'student applications',
          role: 'student',
          page: const app.LifecycleApplicationsPage(),
          adapter: () => LifecycleAdapter(false),
        ),
        (
          name: 'interviews',
          role: 'student',
          page: const app.InterviewWorkspace(),
          adapter: () => LifecycleAdapter(false),
        ),
        (
          name: 'rounds',
          role: 'officer',
          page: const app.InterviewWorkspace(mode: 'rounds'),
          adapter: () => LifecycleAdapter(true),
        ),
        (
          name: 'attendance',
          role: 'assistant',
          page: const app.InterviewWorkspace(mode: 'attendance'),
          adapter: () => LifecycleAdapter(true),
        ),
        (
          name: 'officer offers',
          role: 'officer',
          page: const app.OfferWorkspace(),
          adapter: () => LifecycleAdapter(true),
        ),
        (
          name: 'student offers',
          role: 'student',
          page: const app.OfferWorkspace(),
          adapter: () => LifecycleAdapter(false),
        ),
        (
          name: 'placement history',
          role: 'student',
          page: const app.PageContent(
            children: [app.PlacementTimeline(studentId: 'student')],
          ),
          adapter: () => LifecycleAdapter(false),
        ),
        (
          name: 'policies',
          role: 'officer',
          page: const app.PlacementPoliciesPage(),
          adapter: () => LifecycleAdapter(true),
        ),
        (
          name: 'operational reports',
          role: 'officer',
          page: const app.OperationalReportsPage(),
          adapter: () => LifecycleAdapter(true),
        ),
        (
          name: 'communications',
          role: 'officer',
          page: const app.CommunicationCenter(),
          adapter: FinalAdapter.new,
        ),
        (
          name: 'notifications',
          role: 'student',
          page: const app.NotificationInbox(),
          adapter: FinalAdapter.new,
        ),
        (
          name: 'analytics',
          role: 'officer',
          page: const app.PlacementAnalyticsPage(),
          adapter: FinalAdapter.new,
        ),
        (
          name: 'custom reports',
          role: 'officer',
          page: const app.CustomReportBuilderPage(),
          adapter: FinalAdapter.new,
        ),
        (
          name: 'imports',
          role: 'officer',
          page: const app.OperationalImportsPage(),
          adapter: FinalAdapter.new,
        ),
        (
          name: 'account security',
          role: 'student',
          page: const app.AccountSecurityPage(),
          adapter: FinalAdapter.new,
        ),
      ];
  for (final width in [390.0, 1280.0]) {
    for (final scenario in cases) {
      testWidgets(
        '${scenario.name} / ${scenario.role}: long data and 150% text at $width',
        (tester) async {
          final prior = FlutterError.onError;
          FlutterError.onError = (details) {
            debugPrint(details.toString());
            prior?.call(details);
          };
          addTearDown(() => FlutterError.onError = prior);
          tester.view.physicalSize = Size(width, 1000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final semantics = tester.ensureSemantics();
          try {
            app.gridSessionViews.clear();
            app.api = SessionController()
              ..user = {
                'id': scenario.role,
                'name':
                    'Synthetic user with an exceptionally long display name',
                if (scenario.role == 'student') 'student_id': 'synthetic',
                'permissions': scenario.role == 'student'
                    ? ['self.read', 'self.write']
                    : [
                        'students.read',
                        'students.write',
                        'companies.read',
                        'companies.write',
                        'reports.read',
                        if (scenario.role == 'officer') 'admin.write',
                      ],
              };
            app.api.dio.interceptors.clear();
            app.api.dio.httpClientAdapter = LongValueAdapter(
              scenario.adapter(),
            );
            await tester.pumpWidget(
              MaterialApp(
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(1.5)),
                  child: child!,
                ),
                home: Scaffold(body: scenario.page),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            expect(tester, meetsGuideline(labeledTapTargetGuideline));
            // Exercise the lower content, not just the first viewport.
            final scrollables = find.byType(Scrollable).hitTestable();
            if (scrollables.evaluate().isNotEmpty) {
              await tester.drag(scrollables.first, const Offset(0, -500));
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);
            }
            await tester.pumpWidget(const SizedBox());
            await tester.pumpAndSettle();
            expect(app.workspaceDrafts, isEmpty);
          } finally {
            semantics.dispose();
          }
        },
      );
    }
  }
}
