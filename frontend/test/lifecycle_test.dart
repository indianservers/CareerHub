import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class LifecycleAdapter implements HttpClientAdapter {
  final bool staff;
  final String offerStatus;
  LifecycleAdapter(this.staff, {this.offerStatus = 'released'});
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    final path = options.path.split('?').first;
    final date = DateTime.now()
        .add(const Duration(days: 7))
        .toUtc()
        .toIso8601String();
    dynamic data = {'items': [], 'total': 0};
    if (path == '/catalog') {
      data = {'departments': [], 'courses': [], 'batches': []};
    }
    if (path == '/v1/operations/catalog') {
      data = {'companies': [], 'users': [], 'resources': [], 'batches': []};
    }
    if (path == '/v1/lifecycle/catalog') {
      data = {
        'staff': staff,
        'officer': staff,
        'drives': [
          {'id': 'drive', 'title': 'SYNTHETIC Software Recruitment'},
        ],
        'rounds': [
          {
            'id': 'round',
            'drive_id': 'drive',
            'name': 'Technical Interview',
            'sequence': 1,
          },
        ],
        'application_states': {
          'shortlisted': ['assessment_scheduled', 'rejected', 'withdrawn'],
        },
      };
    }
    if (path == '/v1/lifecycle/interviews') {
      data = {
        'items': [
          {
            'id': 'interview',
            'drive_id': 'drive',
            'student_name': 'SYNTHETIC Candidate',
            'roll_number': 'SYN-001',
            'round_name': 'Technical Interview',
            'company_name': 'SYNTHETIC Employer',
            'scheduled_at': date,
            'ends_at': date,
            'venue': 'Campus Interview Hall',
            'interviewer_name': 'Synthetic Interviewer',
            'attendance': 'present',
            'attendance_version': 1,
            'record_version': 1,
            'status': 'scheduled',
            'result': null,
            'rubric': [],
            'maximum_score': '100',
          },
        ],
        'total': 1,
        'staff': staff,
        'attendance_totals': {'present': 1},
      };
    }
    if (path == '/v1/lifecycle/rounds') {
      data = {
        'items': [
          {
            'id': 'round',
            'sequence': 1,
            'name': 'Technical Interview',
            'job_title': 'Software Engineer',
            'assessment_type': 'technical_interview',
            'duration_minutes': 30,
            'maximum_score': '100',
            'passing_score': '60',
            'rubric': [],
          },
        ],
        'total': 1,
      };
    }
    if (path == '/v1/lifecycle/applications') {
      data = {
        'items': [
          {
            'id': 'application',
            'student_name': 'SYNTHETIC Candidate',
            'roll_number': 'SYN-001',
            'company_name': 'SYNTHETIC Employer',
            'job_title': 'Software Engineer',
            'status': 'shortlisted',
            'record_version': 1,
            'applied_at': date,
          },
        ],
        'total': 1,
        'staff': staff,
      };
    }
    if (path == '/v1/lifecycle/offers') {
      data = {
        'items': [
          {
            'id': 'offer',
            'company_name': 'SYNTHETIC Employer',
            'job_title': 'Software Engineer',
            'student_name': 'SYNTHETIC Candidate',
            'status': offerStatus,
            'effective_status': offerStatus,
            'record_version': 1,
            'currency': 'INR',
            'annual_ctc': '750000',
            'fixed_compensation': '700000',
            'variable_compensation': '50000',
            'joining_bonus': '10000',
            'offered_location': 'Synthetic City',
            'acceptance_deadline': date,
            'joining_date': date.split('T').first,
            'benefits': 'Synthetic benefits',
            'service_agreement': 'None',
          },
        ],
        'total': 1,
        'staff': staff,
        'officer': staff,
      };
    }
    if (path == '/v1/lifecycle/policies') {
      data = {
        'items': [
          {
            'id': 'policy',
            'version': 1,
            'name': 'Synthetic policy',
            'created_at': date,
            'rules': {
              'maximum_active_applications': 5,
              'maximum_accepted_offers': 1,
            },
          },
        ],
        'total': 1,
      };
    }
    if (path.startsWith('/v1/lifecycle/reports/')) {
      data = {
        'items': [
          {'company': 'SYNTHETIC Employer', 'students': 1, 'offers': 1},
        ],
        'total': 1,
        'definition': 'Distinct student counts.',
      };
    }
    if (path.endsWith('/timeline')) {
      data = {
        'metrics': {
          'unique_companies_attended': 1,
          'tests_attended': 1,
          'interviews_attended': 2,
          'offers_received': 1,
        },
        'items': [
          {
            'company_name': 'SYNTHETIC Employer',
            'status': 'accepted',
            'drive_title': 'Synthetic Drive',
            'detail': 'Offer accepted',
            'at': date,
          },
        ],
        'total': 1,
        'companies': [
          {'id': 'company', 'name': 'SYNTHETIC Employer'},
        ],
      };
    }
    if (path == '/v1/lifecycle/dashboard') {
      data = {
        'metrics': {
          'total_students': 2,
          'eligible_students': 1,
          'students_placed': 1,
          'students_not_placed': 1,
        },
        'packages': [
          {
            'currency': 'INR',
            'average_package': '750000',
            'highest_package': '750000',
          },
        ],
        'pending_actions': {'offer_drafts': 1},
        'recent_activity': [],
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
  for (final width in [390.0, 768.0, 1440.0]) {
    for (final staff in [false, true]) {
      testWidgets(
        'Populated lifecycle ${staff ? 'staff' : 'student'} screens fit ${width.toInt()}px',
        (tester) async {
          tester.view.physicalSize = Size(width, 1100);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          app.api = SessionController();
          app.api.dio.interceptors.clear();
          app.api.dio.httpClientAdapter = LifecycleAdapter(staff);
          app.api.user = {
            'student_id': staff ? null : 'student',
            'name': 'Synthetic',
            'permissions': staff
                ? [
                    'companies.read',
                    'companies.write',
                    'admin.write',
                    'reports.read',
                  ]
                : ['self.read', 'self.write'],
          };
          final pages = <Widget>[
            const app.InterviewWorkspace(),
            const app.LifecycleApplicationsPage(),
            const app.OfferWorkspace(),
            const app.PageContent(
              children: [app.PlacementTimeline(studentId: 'student')],
            ),
            if (staff) ...[
              const app.InterviewWorkspace(mode: 'rounds'),
              const app.InterviewWorkspace(mode: 'attendance'),
              const app.PlacementPoliciesPage(),
              const app.OperationalReportsPage(),
              const app.CommunicationDraftsPage(),
              const app.PageContent(children: [app.RecruitmentMetrics()]),
            ],
          ];
          for (final page in pages) {
            await tester.pumpWidget(MaterialApp(home: Scaffold(body: page)));
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: '${page.runtimeType} at $width, staff=$staff',
            );
          }
        },
      );
    }
  }
  testWidgets('Student offer view omits staff approval and release actions', (
    tester,
  ) async {
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = LifecycleAdapter(false);
    app.api.user = {
      'permissions': ['self.read'],
    };
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: app.OfferWorkspace())),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('SYNTHETIC Employer · Software Engineer'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('SYNTHETIC Employer · Software Engineer'));
    await tester.pumpAndSettle();
    expect(find.text('Accept offer'), findsOneWidget);
    expect(find.text('Approve'), findsNothing);
    expect(find.text('Release offer'), findsNothing);
    expect(find.text('Upload official letter'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Officer can return an approved offer to draft for letter correction',
    (tester) async {
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = LifecycleAdapter(
        true,
        offerStatus: 'approved',
      );
      app.api.user = {
        'permissions': ['companies.read', 'companies.write', 'admin.write'],
      };
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: app.OfferWorkspace())),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('SYNTHETIC Employer · Software Engineer'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('SYNTHETIC Employer · Software Engineer'));
      await tester.pumpAndSettle();
      expect(find.text('Return to draft'), findsOneWidget);
      expect(find.text('Release offer'), findsOneWidget);
      expect(find.text('Accept offer'), findsNothing);
      await tester.ensureVisible(find.text('Return to draft'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Return to draft'));
      await tester.pumpAndSettle();
      expect(find.text('Confirm Draft'), findsOneWidget);
      expect(find.text('Reason / authorized note'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
