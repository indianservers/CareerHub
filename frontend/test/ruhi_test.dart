import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class RuhiAdapter implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    calls.add(o);
    final dynamic result = switch (o.path) {
      '/v1/ruhi/status' => {'configured': false},
      '/v1/ruhi/resumes' => {'items': [], 'total': 0, 'page': 1},
      '/v1/ruhi/commands' => {
        'items': [
          {
            'number': 1,
            'command': 'Show recent students',
            'category': 'Students',
            'mode': 'Read-only',
            'expected_result': 'Up to 10 students and the matching total.',
            'api': 'POST /api/v1/grids/students/query',
            'requires_query': false,
          },
          {
            'number': 2,
            'command': 'Count all students',
            'category': 'Students',
            'mode': 'Read-only',
            'expected_result': 'Exact visible student count.',
            'api': 'POST /api/v1/grids/students/query',
            'requires_query': false,
          },
        ],
        'total': 200,
      },
      '/v1/ruhi/chat' => {
        'reply': 'Here are the available records.',
        'context': 'signed-test-query-context',
        'suggestions': ['Count these'],
        'source_api': 'POST /api/v1/grids/students/query',
        'records': [
          {
            'title': 'Example Student',
            'detail': 'ST001',
            'path': '/students/example',
          },
        ],
      },
      _ => {},
    };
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
  late RuhiAdapter adapter;
  setUp(() {
    adapter = RuhiAdapter();
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    app.api.user = {
      'id': 'officer',
      'ruhi_access': true,
      'permissions': ['admin.write', 'students.read'],
    };
    app.api.dio.httpClientAdapter = adapter;
    app.api.dio.transformer = SyncTransformer();
  });

  testWidgets('Ruhi shows LLM consent and renders local record cards', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: app.RuhiChatDialog())),
    );
    expect(find.text('Ruhi Robo'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (w) => w is IconButton && w.tooltip == 'Send message',
            ),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Find Example Student');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(find.text('Example Student'), findsOneWidget);
    final request = adapter.calls.singleWhere((o) => o.path == '/v1/ruhi/chat');
    expect(request.data['allow_external_processing'], isTrue);
    expect(request.data['message'], 'Find Example Student');
    await tester.ensureVisible(find.text('Count these'));
    await tester.tap(find.text('Count these'));
    await tester.pumpAndSettle();
    final followup = adapter.calls.lastWhere((o) => o.path == '/v1/ruhi/chat');
    expect(followup.data['context'], 'signed-test-query-context');
    expect(followup.data['message'], 'Count these');
    await tester.tap(find.byTooltip('Clear conversation'));
    await tester.pump();
    expect(find.text('Example Student'), findsNothing);
  });

  testWidgets(
    'Officer analyzer shows upload instructions and missing connection',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: app.ResumeAnalyzerPage())),
      );
      await tester.pumpAndSettle();
      expect(find.text('AI Resume Analyzer'), findsOneWidget);
      expect(find.textContaining('LLM connection needed'), findsOneWidget);
      expect(find.textContaining('Students upload PDFs'), findsOneWidget);
    },
  );

  testWidgets('Student cannot load officer analysis queue', (tester) async {
    app.api.user = {
      'id': 'student',
      'permissions': ['self.read'],
    };
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: app.ResumeAnalyzerPage())),
    );
    await tester.pumpAndSettle();
    expect(find.text('Placement officer access required.'), findsOneWidget);
    expect(adapter.calls, isEmpty);
  });

  testWidgets('Command library filters expected results and fills chat input', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: app.RuhiChatDialog())),
    );
    await tester.tap(find.byTooltip('200 commands and expected results'));
    await tester.pumpAndSettle();
    expect(find.text('200 Ruhi commands'), findsOneWidget);
    final search = find.widgetWithText(
      TextField,
      'Search commands, categories or expected results',
    );
    await tester.enterText(search, 'Exact visible');
    await tester.pumpAndSettle();
    expect(find.text('1. Show recent students'), findsNothing);
    await tester.tap(find.text('2. Count all students'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Exact visible student count.'), findsOneWidget);
    await tester.tap(find.text('Use command'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'Count all students',
    );
  });

  testWidgets(
    'Students and assistants cannot open Ruhi directly even with admin permission',
    (tester) async {
      app.api.user = {
        'id': 'assistant',
        'permissions': ['admin.write'],
        'ruhi_access': false,
      };
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: app.RuhiChatDialog())),
      );
      expect(find.text('Placement officer access required.'), findsOneWidget);
      expect(find.byTooltip('Send message'), findsNothing);
      expect(adapter.calls, isEmpty);
    },
  );
}
