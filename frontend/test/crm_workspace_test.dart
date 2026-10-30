import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class CRMAdapter implements HttpClientAdapter {
  final requests = <String>[];
  final company = {
    'id': 'company-1',
    'name': 'SYNTHETIC Nexora Labs',
    'industry': 'IT & Software',
    'headquarters': 'Hyderabad',
    'website': 'https://example.com',
    'status': 'active',
    'hiring_status': 'active_hiring',
    'record_version': 1,
  };
  final contact = {
    'id': 'contact-1',
    'company_id': 'company-1',
    'full_name': 'Synthetic Meera Rao',
    'designation': 'Talent Acquisition Lead',
    'official_email': 'synthetic@example.com',
    'business_phone': '+919000000001',
    'contact_status': 'active',
    'record_version': 1,
  };
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add(options.path);
    dynamic value = {'items': [], 'total': 0};
    if (options.path.endsWith('/catalog')) {
      value = {
        'companies': [company],
        'users': [
          {'id': 'officer', 'name': 'Placement Officer'},
        ],
        'industries': ['IT & Software'],
        'locations': ['Hyderabad'],
        'designations': ['Talent Acquisition Lead'],
        'contact_locations': [],
      };
    }
    if (options.path.endsWith('/summary')) {
      value = {
        'companies': 6,
        'partners': 3,
        'drives': 2,
        'due': 2,
        'contacts': 6,
        'calls': 2,
        'today': 1,
        'overdue': 1,
        'timezone': 'Asia/Kolkata',
        'local_now': '2026-10-30T11:00',
      };
    }
    if (options.path.endsWith('/companies/query')) {
      value = {
        'total': 6,
        'items': [
          for (int n = 0; n < 6; n++)
            {
              ...company,
              'id': 'company-${n + 1}',
              'contacts': 3,
              'last_activity': null,
              'next_follow_up': null,
            },
        ],
      };
    }
    if (options.path.endsWith('/contacts/query')) {
      value = {
        'total': 6,
        'items': [
          for (int n = 0; n < 6; n++)
            {
              ...contact,
              'id': 'contact-${n + 1}',
              'company_name': company['name'],
              'last_activity': null,
              'next_follow_up': null,
            },
        ],
      };
    }
    if (options.path.contains('/companies/') &&
        !options.path.endsWith('/query')) {
      value = {
        ...company,
        'contacts': [contact],
        'jobs': [],
        'drives': [],
        'activity': [],
      };
    }
    if (options.path.contains('/contacts/') &&
        !options.path.endsWith('/query')) {
      value = {...contact, 'company': company, 'activity': []};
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
  testWidgets(
    'HR research backlink closes narrow-screen preview before routing',
    (tester) async {
      tester.view.physicalSize = const Size(390, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final adapter = CRMAdapter();
      adapter.contact['data'] = {'recruiter_prospect_id': 'prospect-1'};
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = adapter;
      app.api.user = {
        'id': 'officer',
        'name': 'Placement Officer',
        'permissions': ['companies.read'],
      };
      final router = GoRouter(
        initialLocation: '/contacts',
        routes: [
          ShellRoute(
            builder: (_, _, child) => child,
            routes: [
              GoRoute(
                path: '/contacts',
                builder: (_, _) => const app.CRMWorkspace(
                  kind: 'contacts',
                  initialId: 'contact-1',
                ),
              ),
              GoRoute(
                path: '/companies/recruiters/prospects/:id',
                builder: (_, _) => const Scaffold(
                  body: Text('Recruiter research destination'),
                ),
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Recruiter research'));
      await tester.tap(find.text('Recruiter research'));
      await tester.pumpAndSettle();
      expect(find.text('Recruiter research destination'), findsOneWidget);
      expect(find.text('Contact details'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('linked HR contact opens its detail on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = CRMAdapter();
    app.api.user = {
      'id': 'officer',
      'name': 'Placement Officer',
      'permissions': ['companies.read'],
    };
    await tester.pumpWidget(
      const MaterialApp(
        home: app.CRMWorkspace(kind: 'contacts', initialId: 'contact-1'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Contact details'), findsOneWidget);
    expect(find.text('Synthetic Meera Rao'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
  for (final width in [390.0, 900.0, 1280.0, 1586.0]) {
    for (final kind in ['companies', 'contacts']) {
      testWidgets('$kind mockup workspace fits $width', (tester) async {
        tester.view.physicalSize = Size(width, 1100);
        tester.view.devicePixelRatio = 1;
        tester.view.padding = const FakeViewPadding(top: 44, bottom: 24);
        tester.view.viewPadding = const FakeViewPadding(top: 44, bottom: 24);
        addTearDown(tester.view.resetPadding);
        addTearDown(tester.view.resetViewPadding);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        app.api = SessionController();
        app.api.dio.interceptors.clear();
        app.api.dio.httpClientAdapter = CRMAdapter();
        app.api.user = {
          'id': 'officer',
          'name': 'Placement Officer',
          'permissions': [
            'companies.read',
            'companies.write',
            'admin.write',
            'reports.read',
          ],
        };
        await tester.pumpWidget(
          MaterialApp(home: app.CRMWorkspace(kind: kind)),
        );
        await tester.pumpAndSettle();
        expect(
          find
              .text(
                width < 700
                    ? (kind == 'companies' ? 'Companies' : 'Contacts')
                    : (kind == 'companies'
                          ? 'Company Management'
                          : 'HR Contact Manager'),
              )
              .first,
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        if (width < 1100) {
          expect(
            tester.getRect(find.byTooltip('Open navigation')).top,
            greaterThanOrEqualTo(44),
          );
        }
      });
    }
  }
}
