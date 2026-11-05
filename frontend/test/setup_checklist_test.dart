import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class SetupAdapter implements HttpClientAdapter {
  bool complete = false;
  bool manage = true;
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode({
      'complete': complete,
      'completed': complete ? 6 : 5,
      'total': 6,
      'percent': complete ? 100 : 83,
      'can_manage': manage,
      'items': [
        for (final title in [
          'College identity',
          'Departments',
          'Branches',
          'Courses / programmes',
          'Student batches',
          'Current academic year',
        ])
          {
            'title': title,
            'complete': complete || title != 'Current academic year',
            'detail': 'Select the academic year.',
            'settings_url': '/settings?tab=academics',
          },
      ],
    }),
    200,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );
}

void main() {
  late SetupAdapter adapter;
  setUp(() {
    app.api = SessionController();
    app.api.user = {'id': 'disposable-officer', 'setup_required': true};
    app.api.dio.interceptors.clear();
    adapter = SetupAdapter();
    app.api.dio.httpClientAdapter = adapter;
  });
  Future<void> render(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: app.CollegeSetupChecklist()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('mandatory settings lock operations until complete', (
    tester,
  ) async {
    await render(tester);
    expect(find.text('5 of 6 completed · 83%'), findsOneWidget);
    expect(find.text('Current academic year'), findsOneWidget);
    expect(find.text('Configure'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Start placement operations'),
          )
          .onPressed,
      isNull,
    );
    expect(find.byType(Checkbox), findsNothing);
  });
  testWidgets('server-confirmed completion unlocks the workspace', (
    tester,
  ) async {
    await render(tester);
    adapter.complete = true;
    await tester.ensureVisible(find.text('Check again'));
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(find.text('6 of 6 completed · 100%'), findsOneWidget);
    expect(app.api.user!['setup_required'], isFalse);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Start placement operations'),
          )
          .onPressed,
      isNotNull,
    );
  });
  testWidgets('assistants see progress without settings actions', (
    tester,
  ) async {
    adapter.manage = false;
    await render(tester);
    expect(find.text('Configure'), findsNothing);
    expect(
      find.textContaining('Ask your college placement officer'),
      findsOneWidget,
    );
  });
}
