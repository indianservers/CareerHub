import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class SelectionAdapter implements HttpClientAdapter {
  int requests = 0;
  bool delayed;
  SelectionAdapter({this.delayed = false});
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    final index = ++requests;
    if (delayed) {
      await Future<void>.delayed(
        Duration(milliseconds: index == 1 ? 2000 : 10),
      );
    }
    return ResponseBody.fromString(
      jsonEncode({
        'total': index == 1 ? 111 : 222,
        'eligible_percentage': 50,
        'counts': {'eligible': 5, 'ineligible': 4, 'pending': 1},
        'branches': {'CSE': 5},
        'changes': {},
        'baseline_version': 1,
        'academic_snapshot_hash': 'synthetic-snapshot',
        'evaluated_at': '2026-10-29T12:00:00Z',
      }),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }
}

void main() {
  for (final width in [390.0, 768.0, 1440.0]) {
    testWidgets('Selection studio and resizable grid fit $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = SelectionAdapter();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: app.EligibilityStudio(
                ruleSetId: 'rules',
                baselineId: 'version',
                expression: {
                  'op': 'and',
                  'children': [
                    {'field': 'degree_cgpa', 'operator': 'gte', 'value': 7},
                  ],
                },
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: app.EligibilityGrid(
              rows: [
                {
                  'student_id': 'student',
                  'outcome': 'eligible',
                  'reasons': [],
                  'facts': {
                    'name': 'Synthetic Candidate',
                    'roll_number': 'SYN-001',
                    'degree_cgpa': '8.5',
                  },
                },
              ],
              columns: const ['degree_cgpa'],
              selected: {},
              onSelect: (_, _) {},
              onSort: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('Obsolete matching responses cannot replace newer edits', (
    tester,
  ) async {
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    final adapter = SelectionAdapter(delayed: true);
    app.api.dio.httpClientAdapter = adapter;
    final expression = <String, dynamic>{
      'field': 'degree_cgpa',
      'operator': 'gte',
      'value': 7,
    };
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: app.EligibilityStudio(
              ruleSetId: 'rules',
              baselineId: 'v',
              expression: expression,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    final builder = tester.widget<app.EligibilityBuilder>(
      find.byType(app.EligibilityBuilder),
    );
    expression['value'] = 8;
    builder.onChanged(expression);
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(adapter.requests, 2);
    expect(find.text('222 students in population'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
    expect(find.text('111 students in population'), findsNothing);
    expect(find.text('222 students in population'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
