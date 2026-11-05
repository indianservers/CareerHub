import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

import 'student_operations_responsive_test.dart' show StudentOperationsAdapter;

class PremiumSectionsAdapter extends StudentOperationsAdapter {
  final calls = <String>[];
  PremiumSectionsAdapter(super.officer);
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    calls.add(options.path);
    final path = options.path.split('?').first;
    dynamic data;
    final skills = {
      'id': 'skill-1',
      'name': 'Python',
      'proficiency': 'advanced',
      'verification': 'verified',
      'record_version': 1,
    };
    if (path.endsWith('/skills')) {
      data = {
        'items': [skills],
        'total': 1,
      };
    }
    if (path.endsWith('/projects')) {
      data = {
        'items': [
          {
            'id': 'project-1',
            'title': 'Campus Portfolio',
            'technologies': ['Flutter', 'Dart'],
            'description': 'A live student portfolio',
            'verification': 'pending',
            'record_version': 1,
          },
        ],
        'total': 1,
      };
    }
    if (path == '/v1/document-types') {
      data = {
        'items': [
          {'code': 'resume', 'name': 'Resume'},
          {'code': 'degree_certificate', 'name': 'Degree certificate'},
        ],
      };
    }
    if (path.endsWith('/documents')) {
      data = {
        'items': [
          {
            'id': 'resume-1',
            'filename': 'Resume.pdf',
            'is_current_resume': true,
            'document_type_code': 'resume',
            'verification': 'verified',
            'record_version': 2,
            'size_bytes': 2048,
            'can_download': true,
            'scan_status': 'clean',
          },
          {
            'id': 'certificate-1',
            'filename': 'Degree.pdf',
            'document_type_code': 'degree_certificate',
            'verification': 'pending',
            'record_version': 1,
            'size_bytes': 4096,
            'can_download': false,
            'scan_status': 'pending',
          },
        ],
      };
    }
    if (path.endsWith('/versions')) {
      data = {
        'versions': [
          {
            'version_number': 1,
            'created_at': '2026-01-01T10:00:00Z',
            'size_bytes': 1024,
          },
        ],
      };
    }
    if (path.endsWith('/download') && options.path.contains('preview=true')) {
      data = {
        'filename': 'Resume.pdf',
        'text': 'Private authenticated resume preview',
      };
    }
    if (path.endsWith('/activity')) {
      data = {
        'items': [
          {
            'id': 'event-1',
            'section': 'skills',
            'action': 'update',
            'created_at': '2026-01-01T10:00:00Z',
            'changed_fields': ['name'],
            if (officer) 'before_values': {'name': 'Earlier skill'},
            if (officer) 'after_values': {'name': 'Python'},
          },
        ],
        'total': 1,
      };
    }
    if (path.endsWith('/timeline')) {
      data = {
        'metrics': {'applications': 3, 'interviews': 2, 'offers': 1},
        'companies': [],
        'items': [
          {
            'id': 'journey-1',
            'company_name': 'Test Recruiter',
            'drive_title': 'Campus Hiring',
            'detail': 'Application submitted',
            'status': 'submitted',
            'at': '2026-01-01T10:00:00Z',
          },
        ],
        'total': 1,
      };
    }
    if (data == null) {
      final response = await super.fetch(options, stream, cancel);
      data = jsonDecode(await utf8.decoder.bind(response.stream).join());
      if (path.endsWith('/360')) {
        data['section_counts'].addAll({
          'skills': 1,
          'projects': 1,
          'certifications': 0,
          'internships': 0,
        });
        data['permissions']['projects'] = officer
            ? ['title', 'description', 'technologies']
            : [];
      }
      if (path == '/v1/student-schema') {
        data['sections']['projects'] = {
          'schema': {
            'properties': {
              'title': {'type': 'string'},
              'technologies': {'type': 'array'},
              'description': {'type': 'string'},
            },
          },
          'editable_fields': officer
              ? ['title', 'description', 'technologies']
              : [],
        };
      }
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
  Future<PremiumSectionsAdapter> open(
    WidgetTester t,
    String section, {
    double width = 1440,
    bool officer = false,
  }) async {
    t.view.physicalSize = Size(width, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final adapter = PremiumSectionsAdapter(officer);
    app.api = SessionController()
      ..user = {
        'id': 'test-user',
        'student_id': 'synthetic',
        'permissions': officer
            ? ['students.read', 'admin.write', 'reports.read']
            : ['self.read', 'self.write'],
      };
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = adapter;
    await t.pumpWidget(
      MaterialApp(
        theme: app.productivityTheme(ThemeData(useMaterial3: true), width),
        home: Scaffold(
          body: app.Student360Page(id: 'synthetic', initialSection: section),
        ),
      ),
    );
    await t.pumpAndSettle();
    return adapter;
  }

  for (final width in [390.0, 768.0, 1440.0]) {
    for (final section in [
      'master',
      'skills',
      'documents',
      'placement-history',
      'activity',
    ]) {
      testWidgets('Premium $section preserves student access at $width', (
        t,
      ) async {
        await open(t, section, width: width);
        expect(find.text('SYNTHETIC Student'), findsOneWidget);
        expect(find.text('Edit Profile'), findsNothing);
        expect(find.text('Add record'), findsNothing);
        expect(find.text('Verify / reject'), findsNothing);
        expect(t.takeException(), isNull);
      });
    }
  }
  testWidgets(
    'Documents search and verification use live authorized metadata',
    (t) async {
      await open(t, 'documents');
      final search = find.widgetWithText(TextField, 'Search documents');
      await t.ensureVisible(search);
      await t.pumpAndSettle();
      await t.enterText(search, 'Resume');
      await t.pumpAndSettle();
      expect(find.text('Resume.pdf · Current resume'), findsOneWidget);
      expect(find.text('Degree.pdf'), findsNothing);
      await t.tap(find.text('Clear filters'));
      await t.pumpAndSettle();
      expect(find.text('Degree.pdf'), findsOneWidget);
      await t.ensureVisible(find.text('Degree.pdf'));
      await t.pumpAndSettle();
      await t.tap(find.text('Degree.pdf'));
      await t.pumpAndSettle();
      expect(find.text('Download'), findsNothing);
      expect(find.text('Verify / reject'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Staff record actions remain available behind the record card', (
    t,
  ) async {
    await open(t, 'skills', officer: true);
    expect(find.text('Add record'), findsOneWidget);
    await t.ensureVisible(find.text('Python'));
    await t.pumpAndSettle();
    await t.tap(find.text('Python'));
    await t.pumpAndSettle();
    expect(find.text('Edit'), findsOneWidget);
    expect(find.text('Archive'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'Activity shows permitted field differences without inventing hidden values',
    (t) async {
      await open(t, 'activity');
      final event = find.text('Skills · Update');
      await t.ensureVisible(event);
      await t.pumpAndSettle();
      await t.tap(event);
      await t.pumpAndSettle();
      expect(find.text('Field updated'), findsOneWidget);
      expect(find.text('Earlier skill'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Projects navigation preserves the existing section endpoint', (
    t,
  ) async {
    final adapter = await open(t, 'skills');
    final projects = find.widgetWithText(TextButton, 'Projects');
    await t.ensureVisible(projects);
    await t.pumpAndSettle();
    await t.tap(projects);
    await t.pumpAndSettle();
    expect(find.text('Campus Portfolio'), findsOneWidget);
    expect(adapter.calls.any((p) => p.contains('/projects?')), isTrue);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'Current resume preview stays in the app and deletion needs confirmation',
    (t) async {
      final adapter = await open(t, 'documents');
      final resume = find.text('Resume.pdf · Current resume');
      await t.ensureVisible(resume);
      await t.tap(resume);
      await t.pumpAndSettle();
      final preview = find.text('Preview');
      await t.ensureVisible(preview);
      await t.tap(preview);
      await t.pumpAndSettle();
      expect(find.text('Private authenticated resume preview'), findsOneWidget);
      expect(
        adapter.calls.any((path) => path.contains('/download?preview=true')),
        isTrue,
      );
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      final deletion = find.text('Delete document');
      await t.ensureVisible(deletion);
      await t.tap(deletion);
      await t.pumpAndSettle();
      expect(find.text('Delete document?'), findsOneWidget);
      expect(adapter.calls.any((path) => path.endsWith('/delete')), isFalse);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect(adapter.calls.any((path) => path.endsWith('/delete')), isFalse);
    },
  );
}
