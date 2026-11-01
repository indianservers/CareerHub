import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class OutreachAdapter implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  bool invalid = false;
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
    if (o.path.endsWith('/catalog')) {
      data = {
        'companies': [],
        'users': [],
        'contacts': [
          {
            'id': 'hr-1',
            'name': 'Synthetic HR',
            'company_id': 'company-1',
            'email': 'hr@example.test',
          },
        ],
        'requirements': [],
        'shortlists': [],
        'templates': [],
        'stages': ['researching'],
      };
    }
    if (o.path.endsWith('/opportunities/op-1')) {
      data = {
        'id': 'op-1',
        'title': 'Synthetic opportunity',
        'company_id': 'company-1',
        'company_name': 'Synthetic Employer',
        'stage': 'researching',
        'owner_name': 'Officer',
        'contact_ids': ['hr-1'],
        'contacts': [],
        'attribution': {},
        'duplicate_outreach_warnings': [],
        'history': [],
        'follow_ups': [],
        'meetings': [],
        'submissions': [],
        'messages': [],
        'drafts': [
          {
            'id': 'draft-1',
            'purpose': 'introduction',
            'status': 'approved',
            'record_version': 1,
            'subject': 'Synthetic subject',
            'body': '<p>Synthetic body</p>',
          },
        ],
      };
    }
    if (o.path.endsWith('/drafts/draft-1/preview')) {
      data = {
        'preview': {
          'fingerprint': 'fixture-fingerprint',
          'mode': 'local',
          'notice': 'Captured locally',
          'sender': {'sender': ''},
          'recipients': [
            {'name': 'Synthetic HR', 'email': 'hr@example.test'},
          ],
          'subject': 'Synthetic subject',
          'body': '<p>Synthetic body</p>',
          'attachments': [],
        },
        'approvals': [
          {'draft_version': 1, 'fingerprint': 'fixture-fingerprint'},
        ],
      };
    }
    if (o.path.endsWith('/opportunities')) data = {'items': [], 'total': 0};
    if (o.method == 'POST' && o.path.endsWith('/drafts')) {
      if (invalid) {
        status = 422;
        data = {'detail': 'Review the subject and business recipients'};
      } else {
        data = {'id': 'draft-1'};
      }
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
  late OutreachAdapter adapter;
  setUp(() {
    app.outreachNavigationState.clear();
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    adapter = OutreachAdapter();
    app.api.dio.httpClientAdapter = adapter;
    app.api.user = {
      'id': 'officer',
      'permissions': [
        'companies.read',
        'companies.write',
        'outreach.approve',
        'outreach.send',
        'outreach.share',
      ],
    };
  });
  test('rich formatting survives editing and HTML is escaped', () {
    final controller = app.OutreachRichController(
      '<p>Hello <strong>HR</strong></p>',
    );
    expect(controller.toHtml(), contains('<strong>HR</strong>'));
    controller.value = controller.value.copyWith(
      text: 'Hello HR<script>',
      selection: const TextSelection.collapsed(offset: 16),
    );
    expect(controller.toHtml(), contains('&lt;script&gt;'));
    expect(controller.toHtml(), isNot(contains('<script>')));
    controller.dispose();
  });
  testWidgets('narrow outreach read does not queue messages or read students', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: app.OutreachPage())),
    );
    await t.pumpAndSettle();
    expect(find.text('Outreach Workspace'), findsOneWidget);
    expect(adapter.calls.where((c) => c.method != 'GET'), isEmpty);
    expect(adapter.calls.where((c) => c.path.contains('/students')), isEmpty);
    expect(t.takeException(), isNull);
  });
  for (final width in [900.0, 1672.0]) {
    testWidgets('reference outreach at $width with enlarged text', (t) async {
      t.view.physicalSize = Size(width, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.5)),
            child: child!,
          ),
          home: const Scaffold(body: app.OutreachPage()),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Total Opportunities'), findsOneWidget);
      expect(find.text('Expected Hiring Year'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
  testWidgets(
    'narrow composer keeps validation errors and never sends implicitly',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      adapter.invalid = true;
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: app.OutreachComposer(
              opportunity: {
                'id': 'op-1',
                'company_id': 'company-1',
                'contact_ids': ['hr-1'],
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Audience & Attachments'), findsOneWidget);
      await t.tap(find.text('Save draft'));
      await t.pumpAndSettle();
      expect(
        find.textContaining('Review the subject and business recipients'),
        findsOneWidget,
      );
      final saved = adapter.calls.singleWhere((c) => c.method == 'POST');
      expect(saved.data['contact_ids'], ['hr-1']);
      expect(saved.data['body'], contains('<p>'));
      expect(adapter.calls.where((c) => c.path.endsWith('/send')), isEmpty);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'student direct workspace displays denied and makes no API calls',
    (t) async {
      app.api.user = {
        'id': 'student',
        'permissions': ['student.self'],
      };
      await t.pumpWidget(
        const MaterialApp(home: Scaffold(body: app.OutreachPage())),
      );
      await t.pumpAndSettle();
      expect(
        find.text('Authorized placement staff access required.'),
        findsOneWidget,
      );
      expect(adapter.calls, isEmpty);
    },
  );
  testWidgets('approved preview queues exactly one explicit test send', (
    t,
  ) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: app.OutreachDetailPage(id: 'op-1', tab: 'communications'),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Preview / review / send'));
    await t.pumpAndSettle();
    expect(find.text('Exact snapshot approved.'), findsOneWidget);
    expect(adapter.calls.where((c) => c.path.endsWith('/send')), isEmpty);
    await t.tap(find.text('Queue test send'));
    await t.pumpAndSettle();
    final sent = adapter.calls.where((c) => c.path.endsWith('/send')).toList();
    expect(sent, hasLength(1));
    expect(sent.single.data['confirmed'], isTrue);
    expect(sent.single.data['fingerprint'], 'fixture-fingerprint');
    expect(t.takeException(), isNull);
  });
}
