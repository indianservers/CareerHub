import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class IntakeAdapter implements HttpClientAdapter {
  final schema = jsonDecode(
    File('test/fixtures/student_intake_schema.json').readAsStringSync(),
  );
  Map? saved;
  Map<String, dynamic>? search;
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    dynamic data = {'items': [], 'total': 0};
    if (options.path == '/catalog') {
      data = {
        'departments': [],
        'courses': [],
        'batches': [],
        'institution': {
          'config': {
            'student_branches': ['CSE', 'ECE'],
          },
        },
      };
    }
    if (options.path == '/v1/student-schema') {
      data = {
        'references': {
          'campuses': [],
          'specializations': [],
          'grading-schemes': [],
          'skill-catalog': [],
        },
      };
    }
    if (options.path == '/v1/student-intake/schema') {
      data = schema;
    }
    if (options.method == 'PUT') {
      saved = options.data;
      data = {'record_version': 1, 'saved_at': '2026-10-30'};
    }
    if (options.path == '/v1/student-intake/search') {
      search = options.queryParameters;
    }
    return ResponseBody.fromString(
      jsonEncode(data),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  testWidgets(
    'Entry tools find branch section and preserve configured choices',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = IntakeAdapter();
      app.api.user = {
        'permissions': ['students.read', 'students.write', 'admin.write'],
      };
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: app.StudentIntakePage())),
      );
      await tester.pumpAndSettle();
      expect(find.text('Find field / section'), findsOneWidget);
      await tester.tap(find.text('Find field / section'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'branch');
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(ListTile, 'College & Accommodation'),
      );
      await tester.pumpAndSettle();
      final branch = find.widgetWithText(
        DropdownButtonFormField<String>,
        'Branch',
      );
      await tester.ensureVisible(branch);
      await tester.tap(branch);
      await tester.pumpAndSettle();
      expect(find.text('CSE').last, findsOneWidget);
      expect(find.text('ECE').last, findsOneWidget);
      await tester.tap(find.text('CSE').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [390.0, 768.0, 1440.0]) {
    testWidgets('Intake preserves fields across tabs and saves draft at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final adapter = IntakeAdapter();
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = adapter;
      app.api.user = {
        'permissions': ['students.read', 'students.write', 'admin.write'],
        'name': 'Test',
      };
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: app.StudentIntakePage())),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      Future<void> openSection(String label, int group) async {
        if (width < 600) {
          final menu = find.byTooltip('Registration steps');
          await tester.ensureVisible(menu);
          await tester.tap(menu);
          await tester.pumpAndSettle();
          await tester.tap(
            find.text(
              '${group + 1}. ${['Basic details', 'Academic details', 'Skills & documents', 'Review & submit'][group]}',
            ),
          );
          await tester.pumpAndSettle();
          final select = find.byWidgetPredicate(
            (w) =>
                w is DropdownButtonFormField<int> &&
                '${w.key}'.contains('mobile-section-'),
          );
          await tester.ensureVisible(select);
          await tester.tap(select);
          await tester.pumpAndSettle();
          await tester.tap(find.text(label).last);
          await tester.pumpAndSettle();
        } else {
          final button = find.widgetWithText(TextButton, label);
          await tester.ensureVisible(button);
          await tester.tap(button);
          await tester.pumpAndSettle();
        }
      }

      final firstName = find.widgetWithText(TextFormField, 'First Name *');
      await tester.ensureVisible(firstName);
      await tester.enterText(firstName, 'Test Student');
      await tester.pumpAndSettle();
      await openSection('Contact & Address', 0);
      expect(find.text('Permanent Address'), findsOneWidget);
      expect(find.text('Correspondence Address'), findsOneWidget);
      final mobile = find.widgetWithText(TextFormField, 'Student mobile');
      await tester.ensureVisible(mobile);
      await tester.enterText(mobile, '9876543210');
      final street = find
          .widgetWithText(TextFormField, 'House / flat / street *')
          .first;
      await tester.ensureVisible(street);
      await tester.enterText(street, 'Example Street');
      final city = find.widgetWithText(TextFormField, 'City / town *').first;
      await tester.ensureVisible(city);
      await tester.enterText(city, 'Vijayawada');
      final copy = find.widgetWithText(
        CheckboxListTile,
        'Same as permanent address',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.ensureVisible(copy);
      await tester.pumpAndSettle();
      await tester.tap(copy);
      await tester.pumpAndSettle();
      expect(find.text('Example Street'), findsNWidgets(2));
      await openSection('Parents & Guardian', 0);
      final father = find.widgetWithText(TextFormField, 'Father name');
      await tester.ensureVisible(father);
      await tester.enterText(father, 'Example Father');
      await tester.pumpAndSettle();
      expect(find.text('Mother'), findsOneWidget);
      expect(find.text('Guardian'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await openSection('10th, 12th & Diploma', 1);
      expect(find.text('Xth Class / SSC'), findsOneWidget);
      expect(find.text('XIIth Class / Intermediate'), findsOneWidget);
      final school = find.widgetWithText(TextFormField, 'School name *');
      await tester.ensureVisible(school);
      await tester.enterText(school, 'Example School');
      await tester.pumpAndSettle();
      await openSection('Semester Academics', 1);
      expect(find.text('Semester I'), findsOneWidget);
      expect(find.text('Semester VIII'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Number'), findsNothing);
      final sgpa = find.widgetWithText(TextFormField, 'SGPA').first;
      await tester.ensureVisible(sgpa);
      await tester.enterText(sgpa, '8.5');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await openSection('Skills & Languages', 2);
      expect(tester.takeException(), isNull);
      final next = find.widgetWithText(FilledButton, 'Save & Next');
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(adapter.saved?['payload']['master']['first_name'], 'Test Student');
      expect(
        adapter.saved?['payload']['sections']['contacts'][0]['contact_type'],
        'phone',
      );
      expect(
        adapter.saved?['payload']['sections']['guardians'][0]['relationship'],
        'father',
      );
      expect(
        adapter
            .saved?['payload']['sections']['qualifications'][0]['qualification_type'],
        'class10',
      );
      expect(
        adapter.saved?['payload']['sections']['semesters'][0]['number'],
        1,
      );
      expect(adapter.saved?['payload']['sections']['addresses'].length, 2);
      expect(
        adapter.saved?['payload']['sections']['addresses'][1]['line1'],
        'Example Street',
      );
      expect(tester.takeException(), isNull);
      await openSection('Personal Details', 0);
      await tester.ensureVisible(firstName);
      expect(find.text('Test Student'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    testWidgets('Student search renders all filters at $width', (tester) async {
      tester.view.physicalSize = Size(width, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final adapter = IntakeAdapter();
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = adapter;
      app.api.user = {
        'permissions': ['students.read', 'students.write', 'admin.write'],
        'name': 'Test',
      };
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: app.StudentSearchPage())),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final skill = find.widgetWithText(TextFormField, 'Skill');
      await tester.ensureVisible(skill);
      await tester.enterText(skill, 'Python');
      final apply = find.widgetWithText(FilledButton, 'Apply Filters');
      await tester.ensureVisible(apply);
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect(adapter.search?['skill'], 'Python');
      expect(tester.takeException(), isNull);
    });
  }
}
