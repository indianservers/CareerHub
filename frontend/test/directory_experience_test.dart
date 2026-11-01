import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

import 'student_directory_test.dart' show DirectoryAdapter;

class ExperienceAdapter extends DirectoryAdapter {
  Map<String, dynamic>? exportPayload;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    dynamic value;
    if (options.path.endsWith('/work-queues')) {
      value = {
        'counts': {
          'unplaced': 7,
          'missing_documents': 4,
          'verification': 2,
          'incomplete': 9,
        },
      };
    }
    if (options.path.endsWith('/count')) value = {'total': 7};
    if (options.path.endsWith('/export-jobs')) {
      if (options.method == 'POST') {
        exportPayload = Map<String, dynamic>.from(options.data);
        value = {'id': 'export-1', 'status': 'preparing'};
      } else {
        value = {'items': []};
      }
    }
    if (value != null) {
      return ResponseBody.fromString(
        jsonEncode(value),
        200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }
    return super.fetch(options, stream, cancel);
  }
}

Future<ExperienceAdapter> openDirectory(
  WidgetTester t, {
  double width = 1440,
  String view = 'list',
}) async {
  t.view.physicalSize = Size(width, 1100);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final adapter = ExperienceAdapter();
  app.api = SessionController()
    ..user = {
      'id': 'officer',
      'name': 'Test Officer',
      'permissions': [
        'students.read',
        'students.write',
        'admin.write',
        'reports.read',
        'companies.read',
        'companies.write',
      ],
    };
  app.api.dio.interceptors.clear();
  app.api.dio.httpClientAdapter = adapter;
  await t.pumpWidget(
    MaterialApp(
      theme: app.productivityTheme(ThemeData(useMaterial3: true), width),
      home: app.StudentDirectoryPage(urlState: jsonEncode({'view': view})),
    ),
  );
  await t.pumpAndSettle();
  return adapter;
}

void main() {
  testWidgets(
    'Student quick preview opens and returns without leaving the list',
    (t) async {
      await openDirectory(t);
      await t.ensureVisible(find.text('Student 0'));
      await t.tap(find.text('Student 0'));
      await t.pumpAndSettle();
      expect(find.text('Student quick preview'), findsOneWidget);
      expect(find.text('Open full profile'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.text('Back to students'));
      await t.pumpAndSettle();
      expect(find.text('Student Directory'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Work queue applies one clear filter and keeps saved views available',
    (t) async {
      final adapter = await openDirectory(t);
      await t.ensureVisible(find.textContaining('students · Directory tools'));
      await t.tap(find.textContaining('students · Directory tools'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Work queues'));
      await t.tap(find.text('Work queues'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Missing documents (4)'));
      await t.tap(find.text('Missing documents (4)'));
      await t.pumpAndSettle();
      expect(adapter.requests.last['documents'], 'missing');
      expect(find.text('Saved Views'), findsOneWidget);
      expect(find.text('Hide insights'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Advanced filter preview updates the apply button before applying',
    (t) async {
      await openDirectory(t, width: 900);
      final filters = find.widgetWithText(
        OutlinedButton,
        'Advanced filters (0)',
      );
      await t.ensureVisible(filters);
      await t.tap(filters);
      await t.pumpAndSettle();
      final cgpa = find.widgetWithText(TextFormField, 'CGPA min');
      await t.tap(find.text('Academic details').last);
      await t.pumpAndSettle();
      await t.ensureVisible(cgpa);
      await t.enterText(cgpa, '7');
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.text('Show 7 students'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Export requires scope and queues the reviewed contact preset', (
    t,
  ) async {
    final adapter = await openDirectory(t);
    await t.tap(find.widgetWithText(OutlinedButton, 'Export'));
    await t.pumpAndSettle();
    expect(find.text('Choose students to export'), findsOneWidget);
    await t.tap(find.textContaining('All matching current filters'));
    await t.pumpAndSettle();
    await t.tap(find.text('Contact sheet'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('Includes personal contact details'),
      findsOneWidget,
    );
    await t.tap(find.text('Download reviewed export'));
    await t.pumpAndSettle();
    expect(adapter.exportPayload?['snapshot_id'], 'snapshot-1');
    expect(adapter.exportPayload?['columns'], containsAll(['email', 'phone']));
    expect(find.text('Export history'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.text('Close').last);
    await t.pumpAndSettle();
  });
}
