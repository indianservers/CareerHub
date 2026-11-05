import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

import 'crm_workspace_test.dart' show CRMAdapter;
import 'student_directory_test.dart' show DirectoryAdapter;
import 'eligibility_workspace_test.dart' show MatchingAdapter;

const staff = [
  'companies.read',
  'companies.write',
  'students.read',
  'students.write',
  'reports.read',
];
void signedIn(String role) {
  app.workspaceNavigation.owner = null;
  app.workspaceNavigation.collapsed = false;
  app.workspaceNavigation.expandedGroups.clear();
  app.workspaceNavigation.recent.clear();
  app.api = SessionController()
    ..user = {
      'name': 'Synthetic $role',
      'student_id': role == 'student' ? 'student-1' : null,
      'permissions': role == 'student'
          ? ['self.read', 'self.write']
          : [
              ...staff,
              if (role == 'officer') ...[
                'admin.write',
                'users.write',
                'audit.read',
              ],
            ],
    };
  app.api.dio.interceptors.clear();
}

class NavigationAdapter implements HttpClientAdapter {
  final HttpClientAdapter delegate;
  NavigationAdapter(this.delegate);
  @override
  void close({bool force = false}) => delegate.close(force: force);
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    dynamic value;
    if (options.path.endsWith('/drives')) {
      value = {'items': [], 'total': 0};
    }
    if (options.path == '/v1/lifecycle/dashboard') {
      value = {
        'metrics': {},
        'pending_actions': {'offer_drafts': 1},
      };
    }
    if (options.path == '/v1/communications/inbox') {
      value = {'items': [], 'total': 0, 'unread': 0};
    }
    if (options.path.startsWith('/v1/pool/')) {
      value = options.path.endsWith('/catalog')
          ? {'companies': [], 'colleges': [], 'form_versions': []}
          : options.path.endsWith('/analytics')
          ? {
              'drive_statuses': {},
              'application_stages': {},
              'registration_trend': [],
            }
          : {'items': [], 'total': 0};
    }
    if (value == null) return delegate.fetch(options, stream, cancel);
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
  testWidgets('Hiring hub switches between regular and pool campus drives', (
    t,
  ) async {
    t.view.physicalSize = const Size(1440, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    signedIn('officer');
    app.api.dio.httpClientAdapter = NavigationAdapter(CRMAdapter());
    await t.pumpWidget(
      MaterialApp(
        theme: app.productivityTheme(ThemeData(useMaterial3: true), 1440),
        home: const Scaffold(body: app.HiringDrivesPage()),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Regular campus'), findsOneWidget);
    expect(find.byType(app.DrivesPage), findsOneWidget);
    await t.tap(find.textContaining('Pool campus'));
    await t.pumpAndSettle();
    expect(find.byType(app.PoolWorkspace), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final role in ['officer', 'assistant', 'student']) {
    test(
      '$role navigation uses one authorized catalog without duplicate routes',
      () {
        signedIn(role);
        final routes = app.workspaceDestinations().map((d) => d.$3).toList();
        expect(routes.length, routes.toSet().length);
        expect(routes, contains('/'));
        if (role == 'student') {
          expect(
            routes,
            containsAll([
              '/students/student-1',
              '/opportunities',
              '/applications',
              '/interviews',
              '/offers',
            ]),
          );
          for (final path in [
            '/pool-drives',
            '/students',
            '/companies',
            '/contacts',
            '/reports',
            '/settings',
            '/forms',
            '/criteria',
            '/grids/users',
            '/grids/audit',
          ]) {
            expect(routes, isNot(contains(path)));
          }
          expect(app.canOpenWorkspace('/students/another-student'), isFalse);
          expect(app.canOpenWorkspace('/settings?tab=users'), isFalse);
        } else {
          expect(
            routes,
            containsAll([
              '/students',
              '/companies',
              '/contacts',
              '/pool-drives',
              '/forms',
            ]),
          );
          expect(routes.contains('/settings'), role == 'officer');
          expect(routes.contains('/grids/users'), role == 'officer');
          expect(routes.contains('/grids/audit'), role == 'officer');
        }
        expect(
          app.primaryWorkspaceDestinations().every(
            (d) => routes.contains(d.$3),
          ),
          isTrue,
        );
        expect(
          app.mobileWorkspaceDestinations().every(
            (d) => d.$3 == '#more' || routes.contains(d.$3),
          ),
          isTrue,
        );
      },
    );
    testWidgets('$role desktop menu matches its authorized destinations', (
      t,
    ) async {
      t.view.physicalSize = const Size(1440, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      signedIn(role);

      app.api.dio.httpClientAdapter = NavigationAdapter(CRMAdapter());
      await t.pumpWidget(
        MaterialApp(
          theme: app.productivityTheme(ThemeData(useMaterial3: true), 1440),
          home: const app.AppShell(path: '/', child: Text('Workspace body')),
        ),
      );
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('workspace-navigation')),
        findsOneWidget,
      );
      if (role == 'student') {
        expect(find.text('Companies'), findsNothing);
        expect(find.text('Pool Campus Drives'), findsNothing);
        expect(find.text('My profile'), findsOneWidget);
        expect(find.text('Opportunities'), findsOneWidget);
      } else {
        expect(find.text('Companies & Contacts'), findsOneWidget);
        expect(find.text('Recruitment'), findsNothing);
        expect(find.text('Hiring Drives'), findsOneWidget);
      }
      expect(t.takeException(), isNull);
    });
    testWidgets('$role has the same role menu in the mobile drawer', (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      signedIn(role);

      app.api.dio.httpClientAdapter = NavigationAdapter(CRMAdapter());
      await t.pumpWidget(
        MaterialApp(
          theme: app.productivityTheme(ThemeData(useMaterial3: true), 390),
          home: const app.AppShell(path: '/', child: Text('Workspace body')),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.byTooltip('Open navigation menu'), findsOneWidget);
      await t.tap(find.byTooltip('Open navigation menu'));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('workspace-navigation')),
        findsOneWidget,
      );
      if (role == 'student') {
        expect(find.text('Pool Campus Drives'), findsNothing);
        expect(find.text('Companies'), findsNothing);
        expect(find.text('My profile'), findsOneWidget);
      } else {
        expect(find.text('Hiring Drives'), findsOneWidget);
        expect(find.text('Companies & Contacts'), findsOneWidget);
      }
      expect(t.takeException(), isNull);
    });
  }
  for (final path in [
    '/students',
    '/companies',
    '/contacts',
    '/criteria',
    '/pool-drives',
  ]) {
    for (final width in [390.0, 1440.0]) {
      testWidgets('One shared navigation around $path at $width', (t) async {
        t.view.physicalSize = Size(width, 1000);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        signedIn('officer');
        final HttpClientAdapter delegate = path == '/students'
            ? DirectoryAdapter()
            : path == '/criteria'
            ? MatchingAdapter()
            : CRMAdapter();
        app.api.dio.httpClientAdapter = NavigationAdapter(delegate);
        final Widget page = switch (path) {
          '/students' => const app.StudentDirectoryPage(),
          '/companies' => const app.CRMWorkspace(kind: 'companies'),
          '/contacts' => const app.CRMWorkspace(kind: 'contacts'),
          '/criteria' => const app.CriteriaPage(),
          _ => const app.PoolWorkspace(),
        };
        await t.pumpWidget(
          MaterialApp(
            theme: app.productivityTheme(ThemeData(useMaterial3: true), width),
            home: app.AppShell(path: path, child: page),
          ),
        );
        await t.pumpAndSettle();
        expect(find.byType(app.SharedWorkspaceShell), findsOneWidget);
        expect(find.byType(app.WorkspaceRail), findsNothing);
        expect(find.byTooltip('Open navigation'), findsNothing);
        if (width >= 1050) {
          expect(
            find.byKey(const ValueKey('workspace-navigation')),
            findsOneWidget,
          );
          expect(find.text('CampusHub'), findsOneWidget);
          expect(find.byType(NavigationBar), findsNothing);
        } else {
          expect(find.byType(NavigationBar), findsOneWidget);
          final hasParent = app.workspaceBreadcrumbs(path).length > 1;
          expect(
            find.byTooltip('Open navigation menu'),
            hasParent ? findsNothing : findsOneWidget,
          );
          if (hasParent) {
            expect(find.byTooltip(RegExp('^Back to ')), findsOneWidget);
          }
          expect(find.text('More'), findsOneWidget);
        }
        expect(t.takeException(), isNull);
      });
    }
  }
  testWidgets(
    'Collapsed menu survives page changes and mobile uses the same drawer',
    (t) async {
      t.view.physicalSize = const Size(1440, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      signedIn('officer');

      app.api.dio.httpClientAdapter = NavigationAdapter(CRMAdapter());
      Widget shell(String path) => MaterialApp(
        theme: app.productivityTheme(
          ThemeData(useMaterial3: true),
          t.view.physicalSize.width,
        ),
        home: app.AppShell(path: path, child: const Text('Workspace body')),
      );
      await t.pumpWidget(shell('/students'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Toggle sidebar'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('workspace-navigation')), findsNothing);
      await t.pumpWidget(shell('/companies'));
      await t.pumpAndSettle();
      expect(app.workspaceNavigation.collapsed, isTrue);
      expect(find.byKey(const ValueKey('workspace-navigation')), findsNothing);
      t.view.physicalSize = const Size(390, 844);
      await t.pumpWidget(shell('/companies'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Open navigation menu'));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('workspace-navigation')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('workspace-navigation')),
          matching: find.text('Companies'),
        ),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );
}
