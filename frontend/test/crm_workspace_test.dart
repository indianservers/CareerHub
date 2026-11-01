import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class CRMAdapter implements HttpClientAdapter {
  final requests = <String>[];
  final updates = <Map<String, dynamic>>[];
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
  final Map<String, dynamic> contact = {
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
    if (options.method == 'PATCH' && options.path.contains('/contacts/')) {
      updates.add(Map<String, dynamic>.from(options.data));
      contact.addAll(Map<String, dynamic>.from(options.data));
      contact['record_version'] = (contact['record_version'] as int) + 1;
    }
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
        'id': options.path.split('/').last,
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
  testWidgets('URL selection updates the existing company workspace', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1586, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final adapter = CRMAdapter();
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = adapter;
    app.api.user = {
      'id': 'officer',
      'permissions': ['companies.read'],
    };
    await tester.pumpWidget(
      const MaterialApp(
        home: app.CRMWorkspace(kind: 'companies', initialId: 'company-1'),
      ),
    );
    await tester.pumpAndSettle();
    adapter.requests.clear();
    await tester.pumpWidget(
      const MaterialApp(
        home: app.CRMWorkspace(kind: 'companies', initialId: 'company-2'),
      ),
    );
    await tester.pumpAndSettle();
    expect(adapter.requests, contains('/v1/crm/companies/company-2'));
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Company HR tab exposes contact details without duplicate action',
    (tester) async {
      tester.view.physicalSize = const Size(1586, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final adapter = CRMAdapter();
      adapter.contact['department'] = 'Talent Acquisition';
      adapter.contact['whatsapp_number'] = '+919000000002';
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = adapter;
      app.api.user = {
        'id': 'officer',
        'permissions': ['companies.read'],
      };
      await tester.pumpWidget(
        const MaterialApp(
          home: app.CRMWorkspace(kind: 'companies', initialId: 'company-1'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Find HR Contacts'), findsNothing);
      await tester.tap(find.text('HR Contacts (1)'));
      await tester.pumpAndSettle();
      expect(find.text('Mobile: +919000000001'), findsOneWidget);
      expect(find.text('Email: synthetic@example.com'), findsOneWidget);
      expect(find.text('WhatsApp: +919000000002'), findsOneWidget);
      expect(find.text('Department: Talent Acquisition'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Company tools save primary and inline edits, search and remember navigation',
    (tester) async {
      tester.view.physicalSize = const Size(1586, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final adapter = CRMAdapter();
      adapter.contact['verified_at'] = '2026-10-30T10:00:00+05:30';
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = adapter;
      app.api.user = {
        'id': 'officer',
        'permissions': ['companies.read', 'companies.write'],
      };
      await tester.pumpWidget(
        const MaterialApp(
          home: app.CRMWorkspace(kind: 'companies', initialId: 'company-1'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Active vacancies'), findsOneWidget);
      expect(find.text('Past hiring history'), findsOneWidget);
      expect(find.text('Prepare Outreach'), findsNothing);
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Prepare Outreach'), findsOneWidget);
      expect(find.text('Saved Recruiters'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      final slider = find.byType(Slider);
      await tester.drag(slider, const Offset(80, 0));
      await tester.pumpAndSettle();
      final width = tester.widget<Slider>(slider).value;
      await tester.tap(find.text('HR Contacts (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Last verified:'), findsOneWidget);
      await tester.ensureVisible(find.text('Set primary'));
      await tester.tap(find.text('Set primary'));
      await tester.pumpAndSettle();
      expect(adapter.updates.single['is_primary'], isTrue);
      expect(find.text('Primary HR contact'), findsOneWidget);
      await tester.tap(find.text('Edit phone & email'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Mobile number'),
        '+919876543210',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email address'),
        'new@example.com',
      );
      await tester.ensureVisible(find.text('Overview').last);
      await tester.tap(find.text('Overview').last);
      await tester.pumpAndSettle();
      expect(find.text('Discard unsaved CRM details?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save contact details'));
      await tester.tap(find.text('Save contact details'));
      await tester.pumpAndSettle();
      expect(adapter.updates.last['expected_version'], 2);
      expect(adapter.updates.last['official_email'], 'new@example.com');
      expect(find.text('Mobile: +919876543210'), findsOneWidget);
      final search = find.byKey(const ValueKey('hr-search-company-1'));
      await tester.enterText(search, 'nobody');
      await tester.pumpAndSettle();
      expect(find.text('No contacts match your search.'), findsOneWidget);
      await tester.enterText(search, 'new@example.com');
      await tester.pumpAndSettle();
      expect(find.text('Mobile: +919876543210'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Next company'));
      await tester.tap(find.byTooltip('Next company'));
      await tester.pumpAndSettle();
      expect(adapter.requests, contains('/v1/crm/companies/company-2'));
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.pumpAndSettle();
      adapter.requests.clear();
      await tester.pumpWidget(
        const MaterialApp(home: app.CRMWorkspace(kind: 'companies')),
      );
      await tester.pumpAndSettle();
      expect(adapter.requests, contains('/v1/crm/companies/company-2'));
      expect(find.text('Primary HR contact'), findsOneWidget);
      expect(tester.widget<Slider>(find.byType(Slider)).value, width);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('Company HR tab works inside mobile detail dialog', (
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
      'permissions': ['companies.read'],
    };
    await tester.pumpWidget(
      const MaterialApp(
        home: app.CRMWorkspace(kind: 'companies', initialId: 'company-1'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('HR Contacts (1)'));
    await tester.tap(find.text('HR Contacts (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Mobile: +919000000001'), findsOneWidget);
    expect(find.text('Edit phone & email'), findsNothing);
    expect(find.text('Set primary'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Contact card flags missing data, validates edits and handles save errors',
    (tester) async {
      tester.view.physicalSize = const Size(700, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: app.CompanyHRContactCard(
                contact: {
                  'id': 'hr',
                  'full_name': 'Test Recruiter',
                  'contact_status': 'active',
                },
                canEdit: true,
                busy: false,
                save: (_) async {
                  calls++;
                  throw Exception('Save failed');
                },
                open: () {},
                launch: (_) async {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('Missing mobile'), findsOneWidget);
      expect(find.text('Missing email'), findsOneWidget);
      expect(find.text('Contact details not yet verified'), findsOneWidget);
      await tester.tap(find.text('Edit phone & email'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email address'),
        'bad address',
      );
      await tester.tap(find.text('Save contact details'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid email address'), findsOneWidget);
      expect(calls, 0);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Email address'),
        'valid@example.com',
      );
      await tester.tap(find.text('Save contact details'));
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(
        find.text('The action could not be completed. Please try again.'),
        findsOneWidget,
      );
      expect(find.text('Save contact details'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Contact copy works and inactive contacts cannot become primary',
    (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = call.arguments['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: app.CompanyHRContactCard(
                contact: {
                  'id': 'hr',
                  'full_name': 'Test Recruiter',
                  'contact_status': 'inactive',
                  'official_email': 'copy@example.com',
                },
                canEdit: true,
                busy: false,
                save: (_) async {},
                open: () {},
                launch: (_) async {},
              ),
            ),
          ),
        ),
      );
      expect(find.text('Set primary'), findsNothing);
      await tester.tap(find.byTooltip('Copy Email'));
      await tester.pumpAndSettle();
      expect(copied, 'copy@example.com');
      expect(tester.takeException(), isNull);
    },
  );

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
    for (final kind in ['companies', 'contacts', 'follow-ups']) {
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
                    ? (kind == 'companies'
                          ? 'Companies'
                          : kind == 'follow-ups'
                          ? 'Follow-ups'
                          : 'Contacts')
                    : (kind == 'companies'
                          ? 'Company Management'
                          : kind == 'follow-ups'
                          ? 'Follow-ups'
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
