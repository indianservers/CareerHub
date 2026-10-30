import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class MatchingAdapter implements HttpClientAdapter {
  final bool singletonTemplate;
  MatchingAdapter({this.singletonTemplate = false});
  final requests = <RequestOptions>[];
  Map<String, dynamic> expression = {
    'op': 'and',
    'children': [
      {'field': 'graduation_year', 'operator': 'eq', 'value': 2027},
      {
        'field': 'department',
        'operator': 'in',
        'value': ['CSE', 'IT', 'ECE'],
      },
      {'field': 'class10_percentage', 'operator': 'gte', 'value': 70},
      {'field': 'class12_percentage', 'operator': 'gte', 'value': 70},
      {'field': 'degree_cgpa', 'operator': 'gte', 'value': 7.0},
      {'field': 'active_backlogs', 'operator': 'eq', 'value': 0},
      {
        'op': 'or',
        'children': [
          {'field': 'skills', 'operator': 'contains', 'value': 'Python'},
          {'field': 'skills', 'operator': 'contains', 'value': 'Java'},
        ],
      },
    ],
  };
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    dynamic value = {};
    if (options.path == '/catalog') {
      value = {
        'departments': [
          for (final code in ['CSE', 'IT', 'ECE']) {'code': code, 'name': code},
        ],
      };
    }
    if (options.path.endsWith('/rule-sets')) {
      value = {
        'items': [
          {
            'id': 'rules',
            'name': 'Associate Software Engineer',
            'is_template': false,
            'job_role_id': 'role',
          },
          if (singletonTemplate)
            {
              'id': 'template',
              'name': 'Synthetic reusable criteria',
              'is_template': true,
            },
        ],
      };
    }
    if (options.path.endsWith('/versions')) {
      if (options.method == 'POST') {
        expression = Map<String, dynamic>.from(options.data['expression']);
      }
      value = {
        'rule_set': {
          'id': 'rules',
          'name': 'Associate Software Engineer',
          'is_template': false,
          'job_role_id': 'role',
        },
        'items': [
          {
            'id': 'version',
            'version': 3,
            'draft': false,
            'expression': options.path.contains('/template/')
                ? {
                    'op': 'and',
                    'children': [
                      {'field': 'degree_cgpa', 'operator': 'gte', 'value': 8},
                    ],
                  }
                : expression,
          },
        ],
      };
    }
    if (options.path.endsWith('/preview')) {
      value = {
        'total': 1284,
        'counts': {'eligible': 248, 'ineligible': 1036, 'pending': 0},
        'eligible_percentage': 19,
        'matching_total': 248,
        'items': [
          for (int i = 0; i < 5; i++)
            {
              'student_id': 'student-$i',
              'outcome': 'eligible',
              'facts': {
                'name': [
                  'Ananya Sharma',
                  'Rahul Verma',
                  'Priya Reddy',
                  'Arjun Kumar',
                  'Sneha Patel',
                ][i],
                'roll_number': '27C1${1000 + i}',
                'department': ['CSE', 'IT', 'ECE', 'CSE', 'IT'][i],
                'degree_cgpa': [8.9, 8.4, 8.7, 8.1, 8.6][i],
                'active_backlogs': 0,
              },
            },
        ],
      };
    }
    return ResponseBody.fromString(
      jsonEncode(value),
      200,
      headers: {
        'content-type': ['application/json'],
      },
    );
  }
}

void main() {
  testWidgets(
    'Wizard nested AND rules populate basic filters without unsaved changes',
    (tester) async {
      tester.view.physicalSize = const Size(1586, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final adapter = MatchingAdapter();
      adapter.expression = {
        'op': 'and',
        'children': [
          {'field': 'graduation_year', 'operator': 'exists'},
          adapter.expression,
        ],
      };
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = adapter;
      app.api.user = {
        'name': 'Synthetic Officer',
        'permissions': ['companies.write', 'students.read'],
      };
      await tester.pumpWidget(
        const MaterialApp(home: app.CriteriaPage(id: 'rules')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byWidgetPredicate(
          (w) => w is TextFormField && w.initialValue == '7.0',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Unsaved changes'), findsNothing);
      final expression = adapter.requests.last.data['expression'];
      expect(
        (expression['children'] as List)
            .where((n) => n['field'] == 'degree_cgpa')
            .length,
        1,
      );
      expect(
        (expression['children'] as List).where((n) => n['op'] == 'or').length,
        1,
      );
      expect(
        (expression['children'] as List)
            .where((n) => n['operator'] == 'exists')
            .length,
        1,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
  testWidgets('Phone eligibility remains usable at 150 percent text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    app.api.dio.httpClientAdapter = MatchingAdapter();
    app.api.user = {
      'name': 'Synthetic Officer',
      'permissions': ['companies.write', 'students.read'],
    };
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: const app.CriteriaPage(id: 'rules'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Open navigation'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  });
  testWidgets(
    'Single-template reuse takes one tap and remains an unsaved draft',
    (tester) async {
      tester.view.physicalSize = const Size(1586, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final adapter = MatchingAdapter(singletonTemplate: true);
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = adapter;
      app.api.user = {
        'name': 'Synthetic Officer',
        'permissions': ['companies.write', 'students.read'],
      };
      await tester.pumpWidget(
        const MaterialApp(home: app.CriteriaPage(id: 'rules')),
      );
      await tester.pumpAndSettle();
      // Existing picker path: open + choose = two taps.
      await tester.tap(find.text('Saved templates'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Synthetic reusable criteria'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(find.textContaining('Unsaved changes'), findsOneWidget);
      final pickerExpression = jsonEncode(
        adapter.requests.last.data['expression'],
      );
      // Direct named action: one tap, with the same preview and no database save.
      await tester.tap(find.text('Reuse template'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpAndSettle();
      expect(
        jsonEncode(adapter.requests.last.data['expression']),
        pickerExpression,
      );
      expect(
        adapter.requests.where(
          (r) => r.path.endsWith('/versions') && r.method == 'POST',
        ),
        isEmpty,
      );
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    },
  );
  setUpAll(() async {
    if (Platform.environment['ELIGIBILITY_PREVIEW_PATH'] != null &&
        Platform.isWindows) {
      final fonts = FontLoader('Segoe UI');
      for (final file in ['segoeui.ttf', 'segoeuib.ttf']) {
        fonts.addFont(
          Future.value(
            ByteData.sublistView(
              await File('C:/Windows/Fonts/$file').readAsBytes(),
            ),
          ),
        );
      }
      await fonts.load();
      await (FontLoader('MaterialIcons')..addFont(
            Future.value(
              ByteData.sublistView(
                await File(
                  'C:/tools/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
                ).readAsBytes(),
              ),
            ),
          ))
          .load();
    }
  });
  for (final width in [390.0, 768.0, 1280.0, 1586.0]) {
    testWidgets(
      'Reference eligibility workspace fits $width and uses live preview',
      (tester) async {
        tester.view.physicalSize = Size(width, 992);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final adapter = MatchingAdapter();
        app.api = SessionController();
        app.api.dio.interceptors.clear();
        app.api.dio.httpClientAdapter = adapter;
        app.api.user = {
          'name': 'Synthetic Officer',
          'permissions': ['companies.write', 'students.read', 'reports.read'],
        };
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Segoe UI'),
            home: const RepaintBoundary(
              key: ValueKey('proof'),
              child: app.CriteriaPage(id: 'rules'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Find the right students'), findsOneWidget);
        expect(find.text('248 eligible'), findsOneWidget);
        if (width >= 1280) {
          expect(
            tester.getRect(find.text('Matching students')).top,
            lessThan(720),
          );
        }
        // Layout exceptions are reported by the test binding.
        if (width == 1586) {
          await tester.tap(find.byType(Checkbox).at(1));
          await tester.pumpAndSettle();
          expect(find.text('1 students selected'), findsOneWidget);
          final search = find.byType(TextField).last;
          await tester.enterText(search, 'Rahul');
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pumpAndSettle();
          expect(adapter.requests.last.data['q'], 'Rahul');
          if (Platform.environment['ELIGIBILITY_PREVIEW_PATH'] != null) {
            await tester.enterText(search, '');
            await tester.pump(const Duration(milliseconds: 400));
            await tester.pumpAndSettle();
            for (final index in [1, 2, 4]) {
              await tester.tap(find.byType(Checkbox).at(index));
              await tester.pumpAndSettle();
            }
            await tester.runAsync(() async {
              final boundary = tester.renderObject<RenderRepaintBoundary>(
                find.byKey(const ValueKey('proof')),
              );
              final snapshot = await boundary.toImage();
              final bytes = await snapshot.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File(Platform.environment['ELIGIBILITY_PREVIEW_PATH']!)
                  .writeAsBytes(bytes!.buffer.asUint8List());
            });
          }
        }
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
      },
    );
  }
}
