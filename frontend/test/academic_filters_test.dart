import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;

void main() {
  for (final width in [390.0, 1440.0]) {
    testWidgets('Academic AND/OR builder works at $width', (tester) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map<String, dynamic>? returned;
      final requests = <Map<String, dynamic>>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  returned = await app.showAcademicFilters(
                    context,
                    null,
                    count: (expression, token) async {
                      requests.add(
                        Map<String, dynamic>.from(
                          jsonDecode(jsonEncode(expression)),
                        ),
                      );
                      return (expression['children'] as List).isEmpty
                          ? 223
                          : 14;
                    },
                  );
                },
                child: const Text('Open filters'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open filters'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(find.text('223 students match'), findsOneWidget);
      await tester.tap(find.text('10th & 12th ≥ 60%'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(find.text('14 students match'), findsOneWidget);
      await tester.tap(find.text('All · AND').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Any · OR').last);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Apply filters'));
      await tester.tap(find.text('Apply filters'));
      await tester.pumpAndSettle();
      expect(returned?['op'], 'or');
      expect(returned?['children'], hasLength(1));
      expect(returned?['children'][0]['op'], 'and');
      expect(returned?['children'][0]['children'], hasLength(2));
      expect(requests.last['op'], 'or');
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets(
    'Invalid filter cannot be applied and clear rules really clears',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: app.AcademicFilterDialog(
              initial: {
                'op': 'and',
                'children': [
                  {'field': 'cgpa', 'operator': 'gte', 'value': 11},
                ],
              },
              count: (expression, token) async {
                if ((expression['children'] as List).isNotEmpty) {
                  throw Exception('CGPA must be 0–10');
                }
                return 223;
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Apply filters'),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Clear rules'));
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pumpAndSettle();
      expect(find.text('223 students match'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Apply filters'),
            )
            .onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Academic builder visual preview with nested groups', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const previewKey = ValueKey('academic-filter-preview');
    await tester.pumpWidget(
      RepaintBoundary(
        key: previewKey,
        child: MaterialApp(
          home: Scaffold(
            body: app.AcademicFilterDialog(
              initial: {
                'op': 'and',
                'children': [
                  {
                    'field': 'class10_percentage',
                    'operator': 'gte',
                    'value': 60,
                  },
                  {
                    'field': 'class12_percentage',
                    'operator': 'gte',
                    'value': 60,
                  },
                  {
                    'op': 'or',
                    'children': [
                      {'field': 'department', 'operator': 'eq', 'value': 'CSE'},
                      {
                        'field': 'semester_3_sgpa',
                        'operator': 'gte',
                        'value': 8,
                      },
                    ],
                  },
                ],
              },
              count: (expression, token) async => 14,
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(previewKey),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final preview = File('../.runtime/academic-filters-preview.png');
      await preview.parent.create(recursive: true);
      await preview.writeAsBytes(bytes!.buffer.asUint8List());
    });
  });
}
