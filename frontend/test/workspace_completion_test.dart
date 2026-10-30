import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class CompletionAdapter implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  int verifications = 0;
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    calls.add(o);
    dynamic data = {};
    int status = 200;
    if (o.path == '/auth/login') {
      data = {'mfa_required': true, 'challenge': 'test-challenge'};
    }
    if (o.path == '/auth/mfa/verify') {
      verifications++;
      if (verifications == 1) {
        status = 401;
        data = {'detail': 'Invalid authentication code'};
      } else {
        data = {'access_token': 'verified-token'};
      }
    }
    if (o.path == '/me') {
      data = {
        'id': 'officer',
        'permissions': ['reports.read'],
      };
    }
    if (o.path.endsWith('/report-schedules/clock')) {
      data = {'timezone': 'Asia/Kolkata', 'local_now': '2026-11-01T09:00:00'};
    }
    if (o.path.endsWith('/report-schedules/resolve-time')) {
      data = {'utc': '2026-11-02T03:30:00Z'};
    }
    if (o.path.endsWith('/company-options')) {
      final beyond = o.queryParameters['q'] == 'Beyond';
      data = {
        'items': [
          {
            'id': beyond ? 'company-1001' : 'company-1',
            'name': beyond ? 'Beyond first thousand' : 'First company',
          },
        ],
        'total': beyond ? 1 : 1005,
      };
    }
    return ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  test('MFA retries a wrong code using the same challenge before establishing a session', () async {
    final api = SessionController();
    final adapter = CompletionAdapter();
    api.dio.interceptors.clear();
    api.dio.httpClientAdapter = adapter;
    int prompts = 0;
    await api.login(
      'officer@example.test',
      'TestPassword123!',
      mfaCode: (challenge) async {
        prompts++;
        if (prompts == 2) {
          expect(
            challenge['verification_error'],
            'Invalid authentication code',
          );
        }
        return prompts == 1 ? '000000' : '123456';
      },
    );
    expect(prompts, 2);
    expect(api.token, 'verified-token');
    expect(api.user!['id'], 'officer');
    expect(
      adapter.calls
          .where((r) => r.path == '/auth/mfa/verify')
          .map((r) => r.data['challenge']),
      everyElement('test-challenge'),
    );
  });
  testWidgets(
    'scheduled report uses institution time picker and saves on a narrow screen',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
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
      expect(find.textContaining('Asia/Kolkata'), findsOneWidget);
      await t.enterText(find.byType(TextFormField).first, 'Weekly placements');
      await t.tap(find.text('Create schedule'));
      await t.pumpAndSettle();
      final write = adapter.calls.firstWhere(
        (o) => o.path == '/v1/report-schedules',
      );
      expect(write.data['next_run'], '2026-11-02T03:30:00Z');
      expect(write.data['report']['format'], 'xlsx');
      expect(find.byType(app.ReportScheduleDialog), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'company picker searches past the catalog limit and retains the selected label',
    (t) async {
      app.api = SessionController();
      final adapter = CompletionAdapter();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = adapter;
      String? selected;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (c, update) => app.RemoteCompanyOptionField(
                label: 'Company',
                value: selected,
                options: const {},
                required: true,
                onChanged: (v) => update(() => selected = v),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Search companies'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Beyond');
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      await t.tap(find.text('Beyond first thousand'));
      await t.pumpAndSettle();
      expect(selected, 'company-1001');
      expect(find.text('Beyond first thousand'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
