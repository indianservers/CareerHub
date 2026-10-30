import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

import 'workspace_completion_test.dart' show CompletionAdapter;
import 'student_intake_test.dart' show IntakeAdapter;

class ResumedIntakeAdapter extends IntakeAdapter {
  final calls = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    calls.add(o);
    if (o.path == '/v1/student-intake/drafts/draft' && o.method == 'GET') {
      return ResponseBody.fromString(
        jsonEncode({
          'record_version': 2,
          'payload': {
            'master': {'first_name': 'Resumed'},
            'sections': {},
          },
          'attachments': [
            {
              'id': 'pdf',
              'kind': 'document',
              'name': 'saved-resume.pdf',
              'type': 'resume',
              'target': null,
            },
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    return super.fetch(o, stream, cancel);
  }
}

class SearchAdapter extends CompletionAdapter {
  int attempts = 0;
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    if (!o.path.endsWith('/search/global')) {
      return super.fetch(o, stream, cancel);
    }
    calls.add(o);
    attempts++;
    return ResponseBody.fromString(
      jsonEncode(
        attempts == 1
            ? {'detail': 'Search temporarily unavailable'}
            : {
                'items': [
                  {
                    'id': 'company',
                    'module': 'companies',
                    'label': 'Acme page ${o.queryParameters['page']}',
                  },
                ],
                'total': 21,
              },
      ),
      attempts == 1 ? 503 : 200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  testWidgets(
    'resumed intake restores saved files without uploading them again',
    (t) async {
      app.api = SessionController();
      final adapter = ResumedIntakeAdapter();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = adapter;
      app.api.user = {
        'permissions': ['students.read', 'students.write', 'admin.write'],
      };
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: app.StudentIntakePage(draftId: 'draft')),
        ),
      );
      await t.pumpAndSettle();
      final documents = find.widgetWithText(
        TextButton,
        'Documents & Verification',
      );
      await t.ensureVisible(documents);
      await t.tap(documents);
      await t.pumpAndSettle();
      expect(find.text('saved-resume.pdf'), findsOneWidget);
      await t.ensureVisible(find.text('Save Draft'));
      await t.pumpAndSettle();
      await t.tap(find.text('Save Draft'));
      await t.pumpAndSettle();
      expect(
        adapter.calls.where(
          (o) => o.method == 'POST' && o.path.contains('/attachments'),
        ),
        isEmpty,
      );
      expect(adapter.saved!['expected_version'], 2);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('narrow command search recovers errors and paginates', (t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    app.api = SessionController();
    final adapter = SearchAdapter();
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = adapter;
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: app.WorkspaceCommandDialog(destinations: [])),
      ),
    );
    await t.enterText(find.byType(TextField), 'Acme');
    await t.pump(const Duration(milliseconds: 350));
    await t.pumpAndSettle();
    expect(find.text('Retry search'), findsOneWidget);
    await t.tap(find.text('Retry search'));
    await t.pumpAndSettle();
    expect(find.text('21 matches · Page 1'), findsOneWidget);
    await t.tap(find.byTooltip('Next search results'));
    await t.pumpAndSettle();
    expect(find.text('21 matches · Page 2'), findsOneWidget);
    expect(adapter.calls.last.queryParameters['page'], 2);
    expect(t.takeException(), isNull);
  });

  testWidgets('editing schedule preserves institution due time and version', (
    t,
  ) async {
    app.api = SessionController();
    final adapter = CompletionAdapter();
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = adapter;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => showDialog<bool>(
                context: c,
                builder: (_) => const app.ReportScheduleDialog(
                  report: {
                    'dataset': 'students',
                    'columns': ['name'],
                    'format': 'csv',
                  },
                  initial: {
                    'id': 'schedule',
                    'record_version': 7,
                    'name': 'Weekly',
                    'interval_minutes': 10080,
                    'report': {'format': 'csv'},
                    'email_owner': false,
                    'next_run': '2026-11-12T06:30:00Z',
                    'local_times': {'next_run': '2026-11-12T12:00:00'},
                  },
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    await t.tap(find.text('Save schedule'));
    await t.pumpAndSettle();
    final resolved = adapter.calls.firstWhere(
      (o) => o.path.endsWith('/resolve-time'),
    );
    expect(resolved.data['local'], '2026-11-12T12:00');
    final write = adapter.calls.firstWhere((o) => o.path.endsWith('/schedule'));
    expect(write.method, 'PATCH');
    expect(write.data['expected_version'], 7);
    expect(write.data['report']['format'], 'csv');
    expect(t.takeException(), isNull);
  });
}
