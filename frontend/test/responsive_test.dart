import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class FixtureAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final data = switch (options.path) {
      '/dashboard' => {
        'students': 2,
        'companies': 0,
        'active_companies': 0,
        'users': 1,
        'unverified_semesters': 0,
        'departments': [],
        'recent_students': [],
        'recent_companies': [],
      },
      '/catalog' => {
        'institution': {'name': 'Test College', 'code': 'TEST'},
        'departments': [],
        'courses': [],
        'batches': [],
      },
      _ => {
        'items': [
          for (var i = 0; i < 2; i++)
            {
              'id': '$i',
              'full_name': 'Sample Student $i',
              'roll_number': 'TEST00$i',
              'registration_number': 'REG$i',
              'status': 'active',
              'department_id': null,
            },
        ],
        'total': 2,
      },
    };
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
  for (final width in [390.0, 768.0, 1440.0]) {
    testWidgets('Dashboard and student directory fit ${width.toInt()}px', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      app.api = SessionController();
      app.api.dio.interceptors.clear();
      app.api.dio.httpClientAdapter = FixtureAdapter();
      app.api.user = {
        'permissions': ['students.read', 'students.write', 'reports.read'],
        'name': 'Test Officer',
      };
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: app.Dashboard())),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Good Morning, Placement Officer!'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: app.DirectoryPage(student: true)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Student directory'), findsOneWidget);
      expect(find.text('Sample Student 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
