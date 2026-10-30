import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class DiscoveryAdapter implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  bool configured = true, fail = false;
  final profile = {
    'name': 'Demo Orbit Research',
    'description': 'Fictional fixture for review.',
    'city': 'Hyderabad',
    'industry': 'Software',
    'employee_range': '11–50',
    'founded_year': 2021,
    'company_type': 'startup',
    'website': 'https://demo.example.test',
  };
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
    final p = o.path;
    if (p.endsWith('/capabilities')) {
      data = {
        'providers': [
          {
            'provider': 'crunchbase',
            'configured': false,
            'filters': ['keyword'],
            'sorts': ['relevance'],
            'notes': 'Not configured',
          },
          {
            'provider': 'demo',
            'configured': configured,
            'filters': [
              'keyword',
              'city',
              'industry',
              'company_type',
              'founded_min',
            ],
            'sorts': ['relevance', 'name', '-name'],
            'employee_ranges': {'c_00011_00050': '11–50'},
          },
        ],
        'ai_configured': false,
      };
    }
    if (p.endsWith('/search')) {
      if (fail) {
        status = 503;
        data = {'detail': 'Provider not configured'};
      } else {
        data = {
          'items': [
            {
              'external_id': 'demo-1',
              'provider': 'demo',
              'profile': profile,
              'demo': true,
              'token': 'signed-fixture',
              'fetched_at': '2026-10-30T12:00:00Z',
              'data_gaps': ['funding_stage'],
            },
          ],
          'page': 1,
          'next_cursor': null,
          'total': 1,
          'warnings': ['Synthetic fixtures only'],
          'partial': false,
        };
      }
    }
    if (p.endsWith('/prospects') && o.method == 'POST') {
      data = {'id': 'prospect-1', 'profile': profile};
    }
    if (p.endsWith('/prospects') && o.method == 'GET') {
      data = {
        'items': [
          {
            'id': 'prospect-1',
            'name': profile['name'],
            'profile': profile,
            'effective_profile': profile,
            'identity': 'demo:demo-1',
            'status': 'researching',
            'tags': ['review'],
            'owner_id': 'officer',
            'record_version': 2,
            'created_at': '2026-10-30',
            'notes': 'Officer note',
          },
        ],
        'total': 1,
      };
    }
    if (p.endsWith('/prospects/prospect-1')) {
      data = {
        'id': 'prospect-1',
        'name': profile['name'],
        'profile': profile,
        'effective_profile': profile,
        'status': 'researching',
        'tags': ['review'],
        'owner_id': 'officer',
        'owner_name': 'Officer',
        'notes': 'Persisted officer note',
        'record_version': 2,
        'sources': [
          {
            'provider': 'demo',
            'external_id': 'demo-1',
            'fetched_at': '2026-10-30',
            'facts': profile,
          },
        ],
        'activity': [
          {
            'kind': 'saved',
            'created_at': '2026-10-30',
            'actor_name': 'Officer',
            'detail': {},
          },
        ],
        'conflicts': {},
        'demo': true,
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
  testWidgets(
    'Apply filters runs an explicit search and returning reuses transient results',
    (t) async {
      t.view.physicalSize = const Size(390, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      app.discoveryWorkspaceCache.clear();
      app.api = SessionController();
      final adapter = DiscoveryAdapter();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = adapter;
      app.api.user = {
        'id': 'discovery-cache-test',
        'permissions': ['companies.read'],
      };
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: app.CompanyDiscoveryPage(initialQuery: {'provider': 'demo'}),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Filters'));
      await t.tap(find.text('Filters'));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsOneWidget);
      final city = find.widgetWithText(TextFormField, 'City');
      await t.ensureVisible(city);
      await t.enterText(city, 'Hyderabad');
      await t.tap(find.text('Apply filters'));
      await t.pumpAndSettle();
      final query = adapter.calls.singleWhere(
        (o) => o.path.endsWith('/search'),
      );
      expect(query.data['filters']['city'], 'Hyderabad');
      await t.pumpWidget(const SizedBox());
      await t.pumpAndSettle();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: app.CompanyDiscoveryPage(
              initialQuery: {
                'provider': 'demo',
                'run': '1',
                'filters': jsonEncode({'city': 'Hyderabad'}),
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(
        adapter.calls.where((o) => o.path.endsWith('/search')).length,
        1,
        reason: 'Returning to results must not repeat a paid search.',
      );
      expect(t.takeException(), isNull);
    },
  );

  for (final width in [390.0, 1280.0]) {
    testWidgets(
      'discovery search preview save and saved prospects fit $width',
      (t) async {
        t.view.physicalSize = Size(width, 1000);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        app.api = SessionController();
        final adapter = DiscoveryAdapter();
        app.api.dio.interceptors.clear();
        app.api.dio.httpClientAdapter = adapter;
        app.api.user = {
          'permissions': ['companies.read', 'companies.write', 'admin.write'],
        };
        await t.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: app.CompanyDiscoveryPage(
                initialQuery: {'provider': 'demo'},
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final search = find.widgetWithText(FilledButton, 'Search');
        await t.ensureVisible(search);
        await t.tap(search);
        await t.pumpAndSettle();
        expect(find.textContaining('Synthetic fixtures'), findsOneWidget);
        if (width < 700) {
          await Scrollable.ensureVisible(
            t.element(find.text('Preview company')),
            alignment: 0.5,
          );
          await t.pumpAndSettle();
          await t.tap(find.text('Preview company'));
        } else {
          final orbit = find.text('Demo Orbit Research').first;
          await Scrollable.ensureVisible(t.element(orbit), alignment: 0.5);
          await t.pumpAndSettle();
          await t.tap(orbit);
        }
        await t.pumpAndSettle();
        await t.pump(const Duration(milliseconds: 400));
        await t.pumpAndSettle();
        expect(find.text('Company preview'), findsOneWidget);
        final save = find.text('Save Prospect');
        await t.ensureVisible(save);
        await t.tap(save);
        await t.pumpAndSettle();
        expect(
          adapter.calls
              .where((o) => o.path.endsWith('/prospects') && o.method == 'POST')
              .length,
          1,
        );
        expect(
          adapter.calls.where((o) => o.path.endsWith('/search')).length,
          1,
          reason: 'Preview/save must not cause paid provider refresh',
        );
        expect(t.takeException(), isNull);
        await t.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: app.CompanyDiscoveryPage(saved: true)),
          ),
        );
        await t.pumpAndSettle();
        expect(
          adapter.calls.any(
            (o) => o.path.endsWith('/prospects') && o.method == 'GET',
          ),
          isTrue,
        );
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets('missing provider shows useful fallback and retry', (t) async {
    app.api = SessionController();
    final adapter = DiscoveryAdapter()
      ..configured = false
      ..fail = true;
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = adapter;
    app.api.user = {
      'permissions': ['companies.read'],
    };
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: app.CompanyDiscoveryPage())),
    );
    await t.pumpAndSettle();
    expect(find.text('Provider not configured'), findsOneWidget);
    await t.ensureVisible(find.widgetWithText(FilledButton, 'Search'));
    await t.tap(find.widgetWithText(FilledButton, 'Search'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Retry search'));
    expect(find.text('Retry search'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('student cannot open discovery and no discovery API is called', (
    t,
  ) async {
    app.api = SessionController();
    final adapter = DiscoveryAdapter();
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = adapter;
    app.api.user = {
      'permissions': ['self.read'],
    };
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: app.CompanyDiscoveryPage())),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('authorized placement staff'), findsOneWidget);
    expect(adapter.calls, isEmpty);
  });
  testWidgets('prospect tabs keep source facts and officer notes separate', (
    t,
  ) async {
    app.api = SessionController();
    final adapter = DiscoveryAdapter();
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = adapter;
    app.api.user = {
      'permissions': ['companies.read', 'companies.write'],
    };
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: app.ProspectDetailsPage(id: 'prospect-1')),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Sources & Data'));
    await t.pumpAndSettle();
    expect(find.textContaining('Provider ID:'), findsOneWidget);
    await t.tap(find.text('Notes & Activity'));
    await t.pumpAndSettle();
    expect(find.text('Persisted officer note'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
