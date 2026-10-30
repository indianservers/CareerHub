import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

import 'student_operations_responsive_test.dart';

class TabAdapter implements HttpClientAdapter {
  final calls = <String, int>{};
  final Completer<void>? delayed;
  final HttpClientAdapter? delegate;
  TabAdapter({this.delayed, this.delegate});
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    calls.update(options.path, (n) => n + 1, ifAbsent: () => 1);
    if (options.path == '/slow') await delayed!.future;
    if (delegate != null) return delegate!.fetch(options, stream, cancel);
    return ResponseBody.fromString(
      jsonEncode({'name': options.path}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  setUp(() {
    app.workspaceDrafts.clear();
    app.api = SessionController()
      ..user = {
        'id': 'test',
        'permissions': ['students.read', 'admin.write'],
      };
    app.api.dio.interceptors.clear();
  });
  Future<GoRouter> mount(
    WidgetTester tester, {
    String initial = '/detail',
    TabAdapter? adapter,
  }) async {
    app.api.dio.httpClientAdapter = adapter ?? TabAdapter();
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        ShellRoute(
          builder: (context, state, child) => Scaffold(body: child),
          routes: [
            GoRoute(
              path: '/detail',
              builder: (context, state) => app.DetailTabbedPage(
                header: const [Text('Profile header')],
                panes: [
                  app.DetailPane('Overview', Icons.person_outline, [
                    const TextField(
                      decoration: InputDecoration(labelText: 'Draft name'),
                    ),
                    app.Remote(
                      path: adapter?.delayed != null ? '/slow' : '/overview',
                      builder: (data, _) =>
                          Text('Overview result ${data['name']}'),
                    ),
                  ]),
                  app.DetailPane('Academics', Icons.school_outlined, [
                    app.Remote(
                      path: '/academics',
                      builder: (data, _) => const Text('Academic panel'),
                    ),
                  ]),
                  const app.DetailPane('Documents', Icons.folder_outlined, [
                    Text('Document panel'),
                    TextField(
                      decoration: InputDecoration(labelText: 'Document search'),
                    ),
                  ]),
                ],
              ),
            ),
            GoRoute(
              path: '/students/:id',
              builder: (_, state) => app.Student360Page(
                id: state.pathParameters['id']!,
                initialSection: app.studentInitialSection(state.uri),
              ),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets(
    'deep links, refresh reconstruction and query navigation select only the requested panel',
    (tester) async {
      final adapter = TabAdapter();
      final router = await mount(
        tester,
        initial: '/detail?tab=academics&keep=1',
        adapter: adapter,
      );
      expect(find.text('Academic panel'), findsOneWidget);
      expect(adapter.calls['/overview'], isNull);
      await tester.tap(find.text('Documents'));
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.queryParameters['tab'],
        'documents',
      );
      expect(
        router.routeInformationProvider.value.uri.queryParameters['keep'],
        '1',
      );
      router.go('/detail?tab=academics&keep=1');
      await tester.pumpAndSettle();
      expect(find.text('Academic panel'), findsOneWidget);
      expect(adapter.calls['/academics'], 1);
      router.go('/detail?tab=documents');
      await tester.pumpAndSettle();
      expect(find.text('Document panel'), findsOneWidget);
    },
  );
  testWidgets(
    'visited panels preserve fields and hidden panels leave the focus and semantics tree',
    (tester) async {
      final adapter = TabAdapter();
      await mount(tester, adapter: adapter);
      await tester.enterText(find.byType(TextField), 'Synthetic draft');
      await tester.tap(find.text('Documents'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('Overview result /overview'), findsNothing);
      await tester.tap(find.text('Overview'));
      await tester.pumpAndSettle();
      expect(find.text('Synthetic draft'), findsOneWidget);
      expect(adapter.calls['/overview'], 1);
    },
  );
  testWidgets('unsaved and busy guards apply to tab switching', (tester) async {
    final router = await mount(tester);
    final owner = Object();
    app.workspaceDrafts[owner] = (dirty: () => true, busy: () => false);
    await tester.tap(find.text('Documents'));
    await tester.pumpAndSettle();
    expect(find.text('Discard unsaved changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(
      router.routeInformationProvider.value.uri.queryParameters['tab'],
      isNull,
    );
    app.workspaceDrafts[owner] = (dirty: () => true, busy: () => true);
    await tester.tap(find.text('Documents'));
    await tester.pumpAndSettle();
    expect(find.text('Document panel'), findsNothing);
    app.workspaceDrafts.clear();
  });
  testWidgets(
    'keyboard arrows and end/home activate tabs with native tab semantics',
    (tester) async {
      final router = await mount(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.queryParameters['tab'],
        'academics',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.end);
      await tester.pumpAndSettle();
      expect(find.text('Document panel'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.home);
      await tester.pumpAndSettle();
      expect(find.text('Overview result /overview'), findsOneWidget);
    },
  );
  testWidgets(
    'Student 360 restores section search and never offers student editing',
    (tester) async {
      final adapter = TabAdapter(delegate: StudentOperationsAdapter(false));
      app.api.user = {
        'id': 'student',
        'permissions': ['self.read', 'self.write'],
      };
      await mount(
        tester,
        initial: '/students/synthetic?section=skills',
        adapter: adapter,
      );
      expect(find.text('Add record'), findsNothing);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Search this section'),
        'Python',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Overview').first);
    await tester.tap(find.text('Overview').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Skills & Projects'));
      await tester.tap(find.text('Skills & Projects'));
      await tester.pumpAndSettle();
      expect(find.text('Python'), findsOneWidget);
      expect(find.text('Add record'), findsNothing);
    },
  );
}
