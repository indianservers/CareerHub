import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/core/api/client.dart';
import 'package:placement_officer/main.dart' as app;

import 'lifecycle_test.dart' show LifecycleAdapter;

class PaginatedRecruitmentAdapter extends LifecycleAdapter {
  final requests = <RequestOptions>[];
  PaginatedRecruitmentAdapter(super.staff);
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    final response = await super.fetch(options, stream, cancel);
    final data = jsonDecode(
      utf8.decode(await response.stream.expand((bytes) => bytes).toList()),
    );
    if ([
      'applications',
      'interviews',
      'offers',
    ].any((kind) => options.path.split('?').first.endsWith('/$kind'))) {
      data['total'] = 41;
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
  Future<PaginatedRecruitmentAdapter> open(
    WidgetTester tester,
    Widget page, {
    bool staff = false,
    double width = 390,
  }) async {
    tester.view.physicalSize = Size(width, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final adapter = PaginatedRecruitmentAdapter(staff);
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = adapter;
    app.api.user = {
      'student_id': staff ? null : 'student',
      'permissions': staff
          ? ['companies.read', 'companies.write', 'admin.write']
          : ['self.read', 'self.write'],
    };
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: page)));
    await tester.pumpAndSettle();
    return adapter;
  }

  Future<void> reveal(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  for (final staff in [false, true]) {
    for (final width in [390.0, 768.0, 1440.0]) {
      testWidgets('Expanded interviews and offers fit $width, staff=$staff', (
        tester,
      ) async {
        await open(
          tester,
          const app.InterviewWorkspace(),
          staff: staff,
          width: width,
        );
        final interview = find.text(
          staff
              ? 'SYNTHETIC Candidate · Technical Interview'
              : 'SYNTHETIC Employer · Technical Interview',
        );
        await reveal(tester, interview);
        await tester.tap(interview);
        await tester.pumpAndSettle();
        expect(find.text('Results & history'), findsOneWidget);
        expect(find.text('Evaluate'), staff ? findsOneWidget : findsNothing);
        expect(find.text('Reschedule'), staff ? findsOneWidget : findsNothing);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox());
        await open(
          tester,
          const app.OfferWorkspace(),
          staff: staff,
          width: width,
        );
        final offer = find.text('SYNTHETIC Employer · Software Engineer');
        await reveal(tester, offer);
        await tester.tap(offer);
        await tester.pumpAndSettle();
        expect(find.text('Timeline & letters'), findsOneWidget);
        expect(
          find.text('Accept offer'),
          staff ? findsNothing : findsOneWidget,
        );
        expect(
          find.text('Withdraw offer'),
          staff ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Application actions retain role permissions, staff=$staff', (
      tester,
    ) async {
      await open(tester, const app.LifecycleApplicationsPage(), staff: staff);
      final actions = find.byTooltip('Application actions');
      await reveal(tester, actions);
      await tester.tap(actions);
      await tester.pumpAndSettle();
      expect(find.text('Status history'), findsOneWidget);
      expect(
        find.text('Withdraw application'),
        staff ? findsNothing : findsOneWidget,
      );
      expect(
        find.text('Assessment Scheduled'),
        staff ? findsOneWidget : findsNothing,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'Application summaries and next page preserve server pagination',
    (tester) async {
      final adapter = await open(
        tester,
        const app.LifecycleApplicationsPage(),
        width: 1440,
      );
      expect(find.text('Matching applications'), findsOneWidget);
      expect(find.text('41'), findsOneWidget);
      expect(find.text('Shortlisted · this page'), findsOneWidget);
      final next = find.byTooltip('Next page');
      await reveal(tester, next);
      await tester.tap(next);
      await tester.pumpAndSettle();
      final request = adapter.requests.lastWhere(
        (r) => r.path.contains('/applications?'),
      );
      expect(Uri.parse(request.path).queryParameters['page'], '2');
      expect(tester.takeException(), isNull);
    },
  );
}
