import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:placement_officer/main.dart' as app;

import 'shared_navigation_test.dart' show signedIn;

class ExternalAdapter implements HttpClientAdapter {
  final requests = <Map<String, dynamic>>[];
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add({'path': options.path, ...options.queryParameters});
    final college = 'SYNTHETIC Institute of Technology with a long campus name';
    final value = options.path.endsWith('/catalog')
        ? {
            'colleges': [
              {'id': 'college', 'name': college},
            ],
          }
        : {
            'items': [
              for (var n = 0; n < 3; n++)
                {
                  'id': 'external-$n',
                  'full_name': 'Synthetic External Candidate $n',
                  'email': 'candidate$n@example.invalid',
                  'college_name': college,
                  'profile': {
                    'degree': 'B.Tech (Computer Science)',
                    'graduation_year': 2027,
                  },
                  'review_status': 'pending',
                  'applications_count': n,
                  'eligibility_status': n == 0 ? 'ineligible' : 'eligible',
                },
            ],
            'total': 3,
            'summary': {
              'total': 3,
              'eligible': 2,
              'ineligible': 1,
              'placed': 0,
              'applied': 2,
            },
            'courses': {'B.Tech (Computer Science)': 3},
            'years': [2027],
          };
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
  for (final width in [390.0, 900.0, 1280.0, 1672.0]) {
    testWidgets(
      'External registry supports grouped data and large text at $width',
      (t) async {
        t.view.physicalSize = Size(width, 1100);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        signedIn('officer');
        final adapter = ExternalAdapter();
        app.api.dio.httpClientAdapter = adapter;
        await t.pumpWidget(
          MaterialApp(
            theme: app.productivityTheme(ThemeData(useMaterial3: true), width),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: const Scaffold(body: app.PoolWorkspace(mode: 'external')),
          ),
        );
        await t.pumpAndSettle();
        expect(find.text('External Students'), findsOneWidget);
        expect(find.text('Filters'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.enterText(find.byType(TextFormField).first, 'Candidate');
        await t.pump(const Duration(milliseconds: 400));
        await t.pumpAndSettle();
        expect(adapter.requests.any((r) => r['q'] == 'Candidate'), isTrue);
        expect(t.takeException(), isNull);
      },
    );
  }
  test(
    'Breadcrumbs preserve authorized parents and hide record identifiers',
    () {
      signedIn('officer');
      expect(app.workspaceBreadcrumbs('/external-students').first, (
        'Student Management',
        '/students',
      ));
      expect(
        app
            .workspaceBreadcrumbs(
              '/students/12345678-1234-1234-1234-123456789abc',
            )
            .last
            .$1,
        'Details',
      );
      expect(
        app.workspaceBreadcrumbs('/forms/responses?form=example').last.$2,
        '/forms/responses',
      );
      signedIn('student');
      expect(
        app
            .workspaceBreadcrumbs('/offers')
            .every((item) => app.canOpenWorkspace(item.$2)),
        isTrue,
      );
    },
  );
  testWidgets('Breadcrumb parent opens its real route', (t) async {
    signedIn('officer');
    final router = GoRouter(
      initialLocation: '/external-students',
      routes: [
        GoRoute(
          path: '/external-students',
          builder: (_, _) => const Scaffold(
            body: app.WorkspaceBreadcrumbs(path: '/external-students'),
          ),
        ),
        GoRoute(
          path: '/students',
          builder: (_, _) =>
              const Scaffold(body: Text('Student directory destination')),
        ),
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('Home destination')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(MaterialApp.router(routerConfig: router));
    await t.pumpAndSettle();
    await t.tap(find.text('Student Management'));
    await t.pumpAndSettle();
    expect(find.text('Student directory destination'), findsOneWidget);
  });
}
