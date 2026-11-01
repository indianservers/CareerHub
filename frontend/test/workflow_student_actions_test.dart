import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

import 'responsive_test.dart' show FixtureAdapter;

class ActionsAdapter extends FixtureAdapter {
  RequestOptions? saved;
  final requests = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    dynamic value;
    if (options.path == '/v1/students/0') {
      if (options.method == 'PATCH') saved = options;
      value = {
        'first_name': 'Sample',
        'last_name': 'Student',
        'roll_number': 'TEST000',
        'university_registration_number': 'REG0',
        'record_version': 7,
      };
    } else if (options.path.endsWith('/templates')) {
      value = {
        'items': [
          {
            'id': 't1',
            'name': 'Placement update',
            'channel': 'in_app',
            'subject': 'Update',
            'body': 'Hello',
          },
        ],
      };
    } else {
      return super.fetch(options, stream, cancel);
    }
    return ResponseBody.fromString(
      jsonEncode(value),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  Future<ActionsAdapter> open(
    WidgetTester tester, {
    bool writable = true,
  }) async {
    tester.view.physicalSize = const Size(1440, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final adapter = ActionsAdapter();
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = adapter;
    app.api.user = {
      'permissions': [
        'students.read',
        if (writable) ...[
          'students.write',
          'companies.read',
          'companies.write',
          'reports.read',
        ],
      ],
      'name': 'Officer',
    };
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: app.DirectoryPage(student: true))),
    );
    await tester.pumpAndSettle();
    return adapter;
  }

  testWidgets('Student management displays Email and Mobile columns', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Email'), findsOneWidget);
    expect(find.text('Mobile'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('row edit preserves registration and uses current version', (
    tester,
  ) async {
    final adapter = await open(tester);
    await tester.tap(find.byTooltip('Edit Sample Student 0'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Sample Student 0'), findsOneWidget);
    expect(find.text('REG0'), findsOneWidget);
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(adapter.saved, isNotNull);
    expect(adapter.saved!.queryParameters['expected_version'], 7);
    expect(adapter.saved!.data['university_registration_number'], 'REG0');
    expect(tester.takeException(), isNull);
  });

  testWidgets('row message opens composer for that student without sending', (
    tester,
  ) async {
    final adapter = await open(tester);
    await tester.tap(find.byTooltip('Message Sample Student 0'));
    await tester.pumpAndSettle();
    expect(find.text('Message Sample Student 0'), findsOneWidget);
    expect(find.text('Audience'), findsNothing);
    expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('read-only rows retain view and documents actions', (
    tester,
  ) async {
    await open(tester, writable: false);
    expect(find.byTooltip('View Sample Student 0'), findsOneWidget);
    expect(find.byTooltip('Documents for Sample Student 0'), findsOneWidget);
    expect(find.byTooltip('Edit Sample Student 0'), findsNothing);
    expect(find.byTooltip('Message Sample Student 0'), findsNothing);
  });
}
