import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

import 'student_directory_test.dart' show DirectoryAdapter;
import 'grid_framework_test.dart' show Candidate, TestGridAdapter;

void main() {
  testWidgets('mobile edits remain visible until explicit review', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    app.api = SessionController()
      ..user = {
        'id': 'mobile-review',
        'permissions': ['companies.read', 'companies.write'],
      };
    final adapter = TestGridAdapter();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: app.PlacementDataGrid<Candidate>(adapter: adapter),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Record actions').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit authorized fields'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Designation'),
      'Campus Recruiter',
    );
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.text('1 rows with unsaved changes'), findsOneWidget);
    expect(find.text('Review & save'), findsOneWidget);
    expect(adapter.commands.contains('edits/preview'), isFalse);
    await tester.tap(find.text('Review & save'));
    await tester.pumpAndSettle();
    expect(adapter.commands.contains('edits/preview'), isTrue);
    expect(tester.takeException(), isNull);
  });
  for (final width in [
    320.0,
    360.0,
    375.0,
    390.0,
    430.0,
    768.0,
    1024.0,
    1440.0,
  ]) {
    testWidgets('compact shell and KPI layout fit $width', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      app.api = SessionController()
        ..user = {
          'permissions': ['students.read', 'companies.read'],
        };
      var more = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: app.productivityTheme(ThemeData(useMaterial3: true), width),
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  app.Heading(
                    'Recruitment overview',
                    'Current campus activity',
                    action: IconButton(
                      onPressed: () {},
                      icon: const Icon(Icons.refresh),
                    ),
                  ),
                  const app.ResponsiveKpiGrid(
                    children: [
                      app.CompactKpiCard(label: 'Students', value: '2,450'),
                      app.CompactKpiCard(label: 'Placed', value: '860'),
                      app.CompactKpiCard(label: 'Drives', value: '42'),
                      app.CompactKpiCard(label: 'Offers', value: '912'),
                    ],
                  ),
                ],
              ),
            ),
            bottomNavigationBar: app.MobileWorkspaceNavigation(
              path: '/',
              onMore: () => more = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final number = tester.widget<Text>(find.text('2,450'));
      expect(number.style!.fontSize, width < 600 ? 22 : 26);
      await tester.tap(find.text('More'));
      await tester.pump();
      expect(more, isTrue);
      if (width < 600) {
        expect(
          tester.getRect(find.text('Students').first).top,
          tester.getRect(find.text('Placed').first).top,
        );
      }
    });
  }

  testWidgets('mobile filter edits make no query until Apply', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final adapter = DirectoryAdapter();
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = adapter;
    app.api.user = {
      'permissions': ['students.read'],
    };
    await tester.pumpWidget(
      MaterialApp(
        home: app.StudentDirectoryPage(
          urlState: jsonEncode({'view': 'list', 'size': 10, 'page': 1}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final count = adapter.requests.length;
    await tester.tap(find.byTooltip('Filters (0)'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Academic details'));
    await tester.tap(find.text('Academic details'));
    await tester.pumpAndSettle();
    final fields = find.byWidgetPredicate(
      (w) => w is TextFormField && '${w.key}'.contains('min_cgpa:'),
    );
    expect(fields, findsOneWidget);
    await tester.ensureVisible(fields);
    await tester.enterText(fields, '8');
    await tester.pump(const Duration(milliseconds: 500));
    expect(adapter.requests.length, count);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show 12 students'));
    await tester.pumpAndSettle();
    expect(adapter.requests.length, count + 1);
    expect(adapter.requests.last['min_cgpa'], '8');
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone form editor keeps save above keyboard', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 800),
            viewInsets: EdgeInsets.only(bottom: 260),
          ),
          child: const app.PoolFormBuilder(
            catalog: {
              'field_types': ['short_text', 'email'],
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    for (final tab in ['Questions', 'Design', 'Rules', 'Preview', 'Settings']) {
      expect(find.text(tab), findsWidgets);
    }
    final save = find.widgetWithText(FilledButton, 'Save draft');
    expect(save, findsOneWidget);
    expect(tester.getRect(save).bottom, lessThanOrEqualTo(540));
    expect(tester.takeException(), isNull);
  });
}
