import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

import 'lifecycle_test.dart' show LifecycleAdapter;

class StudentFeedbackAdapter extends LifecycleAdapter {
  StudentFeedbackAdapter() : super(false);
  bool blocked = false, expired = false;
  int decisions = 0;
  final decision = Completer<void>();
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    if (options.path.endsWith('/decision')) {
      decisions++;
      await decision.future;
      return ResponseBody.fromString(
        '{}',
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    final response = await super.fetch(options, stream, cancel);
    if (!options.path.split('?').first.endsWith('/offers') &&
        !options.path.split('?').first.endsWith('/interviews')) {
      return response;
    }
    final data = jsonDecode(await utf8.decoder.bind(response.stream).join());
    for (final row in data['items']) {
      if (options.path.split('?').first.endsWith('/offers')) {
        row['acceptance_blockers'] = blocked
            ? [
                {'message': 'Accepted-offer limit reached'},
              ]
            : [];
        if (expired) {
          row['acceptance_deadline'] = DateTime.now()
              .subtract(const Duration(minutes: 1))
              .toIso8601String();
        }
      } else {
        row['meeting_url'] = 'https://example.com/interview';
      }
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

class RefreshHarness extends StatefulWidget {
  const RefreshHarness({super.key});
  @override
  State<RefreshHarness> createState() => RefreshHarnessState();
}

class RefreshHarnessState extends State<RefreshHarness>
    with app.StudentLiveRefresh<RefreshHarness> {
  int refreshes = 0;
  @override
  void initState() {
    super.initState();
    startStudentRefresh();
    scheduleStudentBoundary([DateTime.now().add(const Duration(seconds: 1))]);
  }

  @override
  void refreshStudentData() {
    if (mounted) setState(() => refreshes++);
  }

  @override
  Widget build(BuildContext context) => Text('$refreshes');
}

void main() {
  testWidgets(
    'student dashboard shows interview, offer and application actions',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: app.StudentHome(
              student: {
                'id': 'student',
                'full_name': 'Student',
                'semesters': [],
                'skills': [],
                'certifications': [],
                'required_actions': [
                  {
                    'kind': 'interview',
                    'title': 'Technical interview tomorrow',
                    'at': '2026-11-02T09:00:00Z',
                    'route': '/interviews',
                  },
                  {
                    'kind': 'offer',
                    'title': 'Offer decision due',
                    'at': '2026-11-03T09:00:00Z',
                    'route': '/offers',
                  },
                  {
                    'kind': 'application',
                    'title': 'Application closing soon',
                    'at': '2026-11-04T09:00:00Z',
                    'route': '/opportunities',
                  },
                ],
              },
            ),
          ),
        ),
      );
      expect(find.text('Upcoming deadlines & actions'), findsOneWidget);
      expect(find.text('Technical interview tomorrow'), findsOneWidget);
      expect(find.text('Offer decision due'), findsOneWidget);
      expect(find.text('Application closing soon'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'student screens refresh at date boundary, periodically and on resume',
    (tester) async {
      final key = GlobalKey<RefreshHarnessState>();
      await tester.pumpWidget(MaterialApp(home: RefreshHarness(key: key)));
      await tester.pump(const Duration(seconds: 2));
      expect(key.currentState!.refreshes, 1);
      await tester.pump(const Duration(seconds: 30));
      expect(key.currentState!.refreshes, 2);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(key.currentState!.refreshes, greaterThan(2));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 1));
      expect(tester.takeException(), isNull);
    },
  );
  Future<void> open(
    WidgetTester tester,
    StudentFeedbackAdapter adapter, {
    bool interview = false,
  }) async {
    tester.view.physicalSize = const Size(1440, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = adapter;
    app.api.user = {
      'student_id': 'student',
      'permissions': ['self.read'],
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: interview
              ? const app.InterviewWorkspace()
              : const app.OfferWorkspace(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.text(
        interview
            ? 'SYNTHETIC Employer · Technical Interview'
            : 'SYNTHETIC Employer · Software Engineer',
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'policy blocker explains disabled accept while decline is available',
    (tester) async {
      await open(tester, StudentFeedbackAdapter()..blocked = true);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Accept offer'),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Decline offer'),
            )
            .onPressed,
        isNotNull,
      );
      expect(
        find.textContaining('Accepted-offer limit reached.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('locally expired offer explains why decisions are unavailable', (
    tester,
  ) async {
    await open(tester, StudentFeedbackAdapter()..expired = true);
    expect(find.text('Accept offer'), findsNothing);
    expect(
      find.textContaining('acceptance deadline has passed'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('offer request locks both actions until completed', (
    tester,
  ) async {
    final adapter = StudentFeedbackAdapter();
    await open(tester, adapter);
    await tester.ensureVisible(find.text('Accept offer'));
    await tester.tap(find.text('Accept offer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm decision'));
    await tester.pumpAndSettle();
    expect(adapter.decisions, 1);
    expect(find.text('Submitting…'), findsOneWidget);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Decline offer'),
          )
          .onPressed,
      isNull,
    );
    adapter.decision.complete();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('interview provides join action and check-in guidance', (
    tester,
  ) async {
    await open(tester, StudentFeedbackAdapter(), interview: true);
    expect(find.text('Join interview'), findsOneWidget);
    expect(find.text('Check-in window (local time)'), findsOneWidget);
    expect(find.textContaining('Get your attendance code'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
