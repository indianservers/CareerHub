import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

import 'student_intake_test.dart' show IntakeAdapter;

final assistedCatalog = {
  'institution': {
    'config': {
      'student_branches': ['CSE', 'ECE'],
    },
  },
  'departments': [],
  'courses': [
    {'id': 'course1', 'name': 'B.Tech'},
  ],
  'batches': [],
  'master_hub': {
    'records': {
      'skills': [
        {
          'id': 'skill1',
          'name': 'React',
          'category': 'Web development',
          'aliases': ['ReactJS'],
          'branches': ['CSE'],
          'active': true,
        },
        {
          'id': 'skill2',
          'name': 'SQL',
          'category': 'Databases',
          'aliases': [],
          'branches': [],
          'active': true,
        },
      ],
      'subjects': [
        {
          'id': 'subject1',
          'name': 'Data Structures',
          'code': 'CS201',
          'course_id': 'course1',
          'branch': 'CSE',
          'regulation': 'R23',
          'semester': 3,
          'credits': '3',
          'maximum_internal_marks': '30',
          'maximum_external_marks': '70',
          'active': true,
        },
      ],
      'certifications': [
        {
          'id': 'cert1',
          'name': 'Cloud certificate',
          'issuer': 'Example issuer',
          'active': true,
        },
      ],
      'training': [
        {
          'id': 'training1',
          'name': 'Interview training',
          'provider': 'T&P cell',
          'active': true,
        },
      ],
      'locations': [
        {
          'name': 'Vijayawada',
          'country': 'India',
          'state': 'Andhra Pradesh',
          'district': 'NTR',
          'active': true,
        },
      ],
      'hostels': [
        {'name': 'Main hostel', 'block': 'A', 'room': '101', 'active': true},
      ],
      'transport': [
        {'name': 'Route 1', 'boarding_point': 'Main stop', 'active': true},
      ],
      'roles': [
        {
          'name': 'Software engineer',
          'industry': 'IT & Software',
          'active': true,
        },
      ],
      'institutions': [],
      'universities': [],
    },
  },
};

class AssistedAdapter extends IntakeAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    dynamic value;
    if (options.path == '/catalog') value = assistedCatalog;
    if (options.path == '/v1/student-intake/drafts/assisted' &&
        options.method == 'GET') {
      value = {
        'record_version': 1,
        'student_id': null,
        'payload': {
          'master': {
            'branch': 'CSE',
            'course_id': 'course1',
            'academic_regulation': 'R23',
          },
          'sections': {
            'degrees': [
              {
                '_key': 'degree1',
                'university': 'Test University',
                'course_id': 'course1',
                'grading_scheme_id': 'scheme1',
                'start_year': 2026,
                'expected_end_year': 2030,
                'semester_count': 8,
                'entry_semester': 1,
              },
            ],
          },
        },
      };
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

Future<AssistedAdapter> open(WidgetTester tester, {bool draft = true}) async {
  tester.view.physicalSize = const Size(1440, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  app.api = SessionController();
  app.api.dio.interceptors.clear();
  final adapter = AssistedAdapter();
  app.api.dio.httpClientAdapter = adapter;
  app.api.user = {
    'permissions': ['students.read', 'students.write', 'admin.write'],
  };
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: app.StudentIntakePage(draftId: draft ? 'assisted' : null),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return adapter;
}

void main() {
  test('Dependent master choices reuse linked locations and accommodation', () {
    expect(
      app.assistedOptions(assistedCatalog, 'addresses', 'city', {
        'country': 'India',
        'state': 'Andhra Pradesh',
        'district': 'NTR',
      })!.keys,
      ['Vijayawada'],
    );
    expect(
      app.assistedOptions(assistedCatalog, 'master', 'hostel_room', {
        'hostel_name': 'Main hostel',
        'hostel_block': 'A',
      })!.keys,
      ['101'],
    );
    expect(
      app.assistedOptions(assistedCatalog, 'master', 'boarding_point', {
        'transport_route': 'Route 1',
      })!.keys,
      ['Main stop'],
    );
  });
  testWidgets(
    'Skill multi-select resolves aliases and requires individual proficiency',
    (tester) async {
      final adapter = await open(tester);
      final tab = find.widgetWithText(TextButton, 'Skills & Languages');
      await tester.ensureVisible(tab);
      await tester.tap(tab);
      await tester.pumpAndSettle();
      final picker = find.text('Select multiple skills');
      await tester.ensureVisible(picker);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Search name, alias or category'),
        'ReactJS',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(CheckboxListTile, 'React'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use 1 selections'));
      await tester.pumpAndSettle();
      final level = find.widgetWithText(
        DropdownButtonFormField<String>,
        'Proficiency *',
      );
      await tester.ensureVisible(level);
      await tester.tap(level);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Intermediate').last);
      await tester.pumpAndSettle();
      final save = find.text('Save Draft');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      final row =
          (adapter.saved!['payload']['sections']['skills'] as List).single;
      expect(row['name'], 'React');
      expect(row['category'], 'Web development');
      expect(row['proficiency'], 'intermediate');
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Curriculum adds linked subjects without student marks', (
    tester,
  ) async {
    final adapter = await open(tester);
    final tab = find.widgetWithText(TextButton, 'Semester Academics');
    await tester.ensureVisible(tab);
    await tester.tap(tab);
    await tester.pumpAndSettle();
    final load = find.text('Review & load subjects');
    await tester.ensureVisible(load);
    await tester.tap(load);
    await tester.pumpAndSettle();
    expect(find.text('CS201 · Data Structures'), findsOneWidget);
    await tester.tap(find.text('Add subjects without scores'));
    await tester.pumpAndSettle();
    final save = find.text('Save Draft');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    final sections = adapter.saved!['payload']['sections'];
    expect(sections['subjects'].single['subject_code'], 'CS201');
    expect(sections['subjects'].single['credits'], '3');
    expect(sections['semesters'].single['number'], 3);
    expect(sections['semesters'].single['sgpa'], isNull);
    expect(sections['attempts'], isNull);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Batch defaults fill new forms and never copy personal data', (
    tester,
  ) async {
    final adapter = await open(tester, draft: false);
    final button = find.text('Batch entry defaults');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    final branch = find.widgetWithText(
      DropdownButtonFormField<String>,
      'Branch',
    );
    await tester.tap(branch);
    await tester.pumpAndSettle();
    await tester.tap(find.text('CSE').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(app.api.studentEntryDefaults, {'branch': 'CSE'});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: app.StudentIntakePage(key: UniqueKey())),
      ),
    );
    await tester.pumpAndSettle();
    final save = find.text('Save Draft');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(adapter.saved!['payload']['master']['branch'], 'CSE');
    expect(adapter.saved!['payload']['master']['first_name'], isNull);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Editor autofills issuer and retains multi-select historical tags',
    (tester) async {
      Map? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: app.Editor(
              title: 'Catalog assisted editor',
              initial: const {'technologies': 'Legacy tool'},
              fields: const [
                app.FieldSpec(
                  'title',
                  'Certificate',
                  options: {'Cloud certificate': 'Cloud certificate'},
                  selectionValues: {
                    'Cloud certificate': {'issuer': 'Example issuer'},
                  },
                ),
                app.FieldSpec(
                  'issuer',
                  'Issuer',
                  options: {'Example issuer': 'Example issuer'},
                ),
                app.FieldSpec(
                  'technologies',
                  'Technologies',
                  type: 'tags',
                  options: {'React': 'React'},
                ),
              ],
              save: (value) async {
                saved = value;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(DropdownButtonFormField<String>, 'Certificate'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cloud certificate').last);
      await tester.pumpAndSettle();
      expect(find.text('Example issuer'), findsOneWidget);
      expect(find.text('Legacy tool (existing value)'), findsOneWidget);
      await tester.tap(find.text('React'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(saved!['issuer'], 'Example issuer');
      expect(saved!['technologies'], contains('Legacy tool'));
      expect(saved!['technologies'], contains('React'));
    },
  );
}
