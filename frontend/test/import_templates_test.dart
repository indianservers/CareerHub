import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class TemplateAdapter implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    calls.add(options);
    return ResponseBody.fromString(
      jsonEncode({'detail': 'Template download temporarily unavailable'}),
      503,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  late TemplateAdapter adapter;
  setUp(() {
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    adapter = TemplateAdapter();
    app.api.dio.httpClientAdapter = adapter;
    app.api.user = {
      'id': 'officer',
      'permissions': [
        'admin.write',
        'companies.read',
        'companies.write',
        'students.write',
      ],
    };
  });
  testWidgets(
    'template buttons fit narrow screens and use the server format contract',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: app.ImportTemplateButtons(
              path: '/v1/crm/contacts/import/template',
              filename: 'contacts-template',
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Download CSV template'), findsOneWidget);
      expect(find.text('Download Excel template'), findsOneWidget);
      await t.tap(find.text('Download Excel template'));
      await t.pumpAndSettle();
      expect(adapter.calls.single.method, 'GET');
      expect(adapter.calls.single.path, endsWith('/contacts/import/template'));
      expect(adapter.calls.single.queryParameters['format'], 'xlsx');
      expect(find.byType(SnackBar), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'CRM import offers templates before file selection without a write',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: app.CRMImportDialog(kind: 'contacts')),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Download CSV template'), findsOneWidget);
      expect(find.text('Download Excel template'), findsOneWidget);
      expect(find.text('Choose Excel / CSV file'), findsOneWidget);
      expect(adapter.calls, isEmpty);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('CSV section templates preserve the selected student sheet', (
    t,
  ) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: app.ImportTemplateButtons(
            path: '/v1/students/import/template',
            filename: 'student360-skills-template',
            formats: ['csv'],
            query: {'sheet': 'Skills'},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Download CSV template'));
    await t.pumpAndSettle();
    expect(adapter.calls.single.queryParameters, {
      'sheet': 'Skills',
      'format': 'csv',
    });
    expect(find.text('Download Excel template'), findsNothing);
  });
  testWidgets('disabled templates make no requests', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: app.ImportTemplateButtons(
            path: '/v1/lifecycle/results/template',
            filename: 'results',
            enabled: false,
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Download CSV template'));
    await t.pumpAndSettle();
    expect(adapter.calls, isEmpty);
  });
}
