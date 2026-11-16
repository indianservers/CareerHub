import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class ImportSafetyAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    return ResponseBody.fromString(
      jsonEncode({
        'references': {
          'campuses': [],
          'specializations': [],
          'grading-schemes': [],
          'skill-catalog': [],
        },
        'sections': {},
        'items': [],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  testWidgets(
    'academic import blocks errors and conflicts while allowing valid and explicit partial previews',
    (t) async {
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = ImportSafetyAdapter();
      await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: app.Student360Tools())),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('Import', skipOffstage: true));
      await t.pumpAndSettle();
      final dynamic state = t.state(find.byType(app.Student360Tools));
      final job = {
        'status': 'preview',
        'summary': {'created': 29, 'skipped': 0, 'conflicts': []},
        'errors': [
          {'sheet': 'Backlogs', 'row': 4, 'error': 'Marks exceed maximum'},
        ],
      };
      state.setState(() {
        state.job = job;
      });
      await t.pumpAndSettle();
      FilledButton commit() => t.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Commit this preview'),
      );
      expect(commit().onPressed, isNull);
      expect(
        find.text(
          'No records have been saved. Correct the errors in Excel and upload the full workbook again.',
        ),
        findsOneWidget,
      );
      state.setState(() {
        state.partial = true;
      });
      await t.pumpAndSettle();
      expect(commit().onPressed, isNotNull);
      state.setState(() {
        state.partial = false;
        job['errors'] = [];
      });
      await t.pumpAndSettle();
      expect(commit().onPressed, isNotNull);
      state.setState(() {
        (job['summary'] as Map)['conflicts'] = [
          {'key': 'Backlogs:4'},
        ];
      });
      await t.pumpAndSettle();
      expect(commit().onPressed, isNull);
      expect(
        find.textContaining('Matching records need review.'),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );
}
