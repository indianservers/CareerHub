import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class RecruiterAdapter implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  bool fail = false;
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
    var status = 200;
    if (o.path.endsWith('/capabilities')) {
      data = {
        'providers': [
          {
            'provider': 'apollo',
            'label': 'Apollo',
            'configured': false,
            'filters': ['company_domain', 'titles'],
            'notes': 'Domain search may include former employers.',
          },
          {
            'provider': 'demo',
            'label': 'Local demo',
            'configured': true,
            'filters': ['company_domain', 'titles', 'contact_location'],
          },
        ],
        'presets': {
          'Campus Recruitment': ['Campus Recruiter'],
        },
        'ai_configured': false,
      };
    }
    if (o.path.endsWith('/search')) {
      if (fail) {
        status = 422;
        data = {'detail': 'Invalid company domain. Review the filters.'};
      } else {
        data = {
          'items': [
            {
              'external_id': 'fixture-1',
              'provider': 'demo',
              'profile': {
                'name': 'Fictional Recruiter',
                'title': 'Campus Recruiter',
                'company_name': 'Demo Software',
                'email_available': true,
              },
              'demo': true,
              'token': 'signed-demo',
            },
          ],
          'provider_total': 1,
          'next_page': null,
        };
      }
    }
    if (o.path.endsWith('/prospects') && o.method == 'GET') {
      data = {'items': [], 'total': 0};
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
  late RecruiterAdapter adapter;
  setUp(() {
    app.recruiterStateCache.clear();
    app.api = SessionController();
    adapter = RecruiterAdapter();
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = adapter;
    app.api.user = {
      'id': 'recruiter-test',
      'permissions': ['companies.read'],
    };
  });
  testWidgets(
    'company context prefills domain without running a search or paid action',
    (t) async {
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: app.RecruiterDiscoveryPage(
              initialQuery: {
                'company_name': 'Demo Software',
                'company_domain': 'demo.example.test',
                'company_id': 'company-id',
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        find.textContaining('Company context: Demo Software'),
        findsOneWidget,
      );
      expect(find.textContaining('demo.example.test'), findsOneWidget);
      expect(find.textContaining('Integration not configured'), findsOneWidget);
      expect(adapter.calls.where((c) => c.method == 'POST'), isEmpty);
    },
  );
  testWidgets(
    'narrow screen shows demo cards and preview with independent evidence',
    (t) async {
      t.view.physicalSize = const Size(390, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: app.RecruiterDiscoveryPage(
              initialQuery: {'provider': 'demo'},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Search profiles'));
      await t.tap(find.text('Search profiles'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('DEMO · Fictional Recruiter'));
      await t.tap(find.text('DEMO · Fictional Recruiter'));
      await t.pumpAndSettle();
      expect(find.text('Business email available to enrich'), findsOneWidget);
      expect(find.textContaining('Email deliverability:'), findsWidgets);
      expect(adapter.calls.where((c) => c.path.contains('/billable')), isEmpty);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('validation failure is visible and does not show success', (
    t,
  ) async {
    adapter.fail = true;
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: app.RecruiterDiscoveryPage(initialQuery: {'provider': 'demo'}),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Search profiles'));
    await t.pumpAndSettle();
    expect(find.textContaining('Invalid company domain'), findsOneWidget);
    expect(
      adapter.calls.where(
        (c) => c.path.endsWith('/prospects') && c.method == 'POST',
      ),
      isEmpty,
    );
  });
  testWidgets('student cannot load discovery data', (t) async {
    app.api.user = {
      'id': 'student',
      'permissions': ['self.read'],
    };
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: app.RecruiterDiscoveryPage())),
    );
    await t.pumpAndSettle();
    expect(find.text('Placement staff access required.'), findsOneWidget);
    expect(adapter.calls, isEmpty);
  });
}
