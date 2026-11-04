import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

import 'student_directory_test.dart' show DirectoryAdapter;

void main() {
  for (final width in [390.0, 1586.0]) {
    testWidgets('Reviewed verification and export dialogs fit $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = DirectoryAdapter();
      app.api.user = {
        'permissions': [
          'students.read',
          'admin.write',
          'companies.write',
          'reports.read',
        ],
        'name': 'Officer',
      };
      await tester.pumpWidget(
        MaterialApp(
          home: app.StudentDirectoryPage(
            urlState: jsonEncode({'view': 'compact', 'page': 1, 'size': 10}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(Checkbox).first);
      await tester.tap(find.byType(Checkbox).hitTestable().first);
      await tester.pumpAndSettle();
      final verify = find.widgetWithText(OutlinedButton, 'Verify records');
      await tester.ensureVisible(verify);
      await tester.tap(verify);
      await tester.pumpAndSettle();
      expect(find.text('Review pending verification records'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
      await tester.pumpAndSettle();
      final export = find.widgetWithText(OutlinedButton, 'Export selected');
      await tester.ensureVisible(export);
      await tester.tap(export);
      await tester.pumpAndSettle();
      expect(find.text('Choose students to export'), findsOneWidget);
      await tester.tap(find.textContaining('Selected students ('));
      await tester.pumpAndSettle();
      expect(find.text('Download reviewed export'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    for (final view in [
      'grid',
      'cards',
      'compact',
      'board',
      'analytics',
      '360',
    ]) {
      testWidgets('$view workspace fits $width', (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final adapter = DirectoryAdapter();
        app.api = SessionController();
        app.api.dio.interceptors.clear();
        app.api.dio.httpClientAdapter = adapter;
        app.api.user = {
          'permissions': ['students.read'],
          'name': 'Assistant',
        };
        await tester.pumpWidget(
          MaterialApp(
            home: app.StudentDirectoryPage(
              urlState: jsonEncode({'view': view, 'page': 1, 'size': 10}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(adapter.requests.last['view'], view);
        expect(find.text('Student Directory'), findsOneWidget);
        expect(tester.takeException(), isNull);
        if (view == 'board') {
          expect(find.text('Recruitment drive (required)'), findsOneWidget);
        }
        if (view == '360' && width > 1000) {
          expect(find.text('Contact details'), findsOneWidget);
          expect(find.text('Placement summary'), findsOneWidget);
          expect(find.text('View placements'), findsOneWidget);
        }
      });
    }
  }
}
