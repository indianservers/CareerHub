import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;

class PublicAdapter implements HttpClientAdapter {
  bool unavailable = true;
  final calls = <RequestOptions>[];
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    calls.add(options);
    return ResponseBody.fromString(
      jsonEncode(
        unavailable
            ? {'detail': 'Record not found'}
            : {
                'title': 'SYNTHETIC audit registration',
                'description': 'Test opportunity',
                'job_title': 'Engineer',
                'colleges': [
                  {'id': 'college', 'name': 'Test College'},
                ],
              },
      ),
      unavailable ? 404 : 200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  for (final isForm in [false, true]) {
    testWidgets('Unavailable public link has safe recovery, form=$isForm', (
      t,
    ) async {
      final adapter = PublicAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'http://test.local/api'))
        ..httpClientAdapter = adapter;
      await t.pumpWidget(
        MaterialApp(
          home: app.PoolPublicPage(
            token: 'synthetic-token',
            isForm: isForm,
            httpClient: dio,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Registration unavailable'), findsOneWidget);
      expect(find.textContaining('DioException'), findsNothing);
      if (!isForm) adapter.unavailable = false;
      await t.tap(find.text('Try again'));
      await t.pumpAndSettle();
      expect(adapter.calls.length, 2);
      if (!isForm) {
        expect(find.text('Full name'), findsOneWidget);
        expect(find.text('Registration unavailable'), findsNothing);
      }
      expect(t.takeException(), isNull);
    });
  }
  testWidgets(
    'Changing a public link reloads content and clears the old error',
    (t) async {
      final adapter = PublicAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'http://test.local/api'))
        ..httpClientAdapter = adapter;
      await t.pumpWidget(
        MaterialApp(
          home: app.PoolPublicPage(token: 'expired-link', httpClient: dio),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Registration unavailable'), findsOneWidget);
      adapter.unavailable = false;
      await t.pumpWidget(
        MaterialApp(
          home: app.PoolPublicPage(token: 'published-link', httpClient: dio),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Registration unavailable'), findsNothing);
      expect(find.text('Full name'), findsOneWidget);
      expect(adapter.calls.last.path, endsWith('/published-link'));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Public registration prevents malformed academic input before review',
    (t) async {
      t.view.physicalSize = const Size(900, 1200);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final adapter = PublicAdapter()..unavailable = false;
      final dio = Dio(BaseOptions(baseUrl: 'http://test.local/api'))
        ..httpClientAdapter = adapter;
      await t.pumpWidget(
        MaterialApp(
          home: app.PoolPublicPage(token: 'synthetic-token', httpClient: dio),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Confirm email'), findsNothing);
      await t.enterText(
        find.byKey(const ValueKey('full_name')),
        'Audit Candidate',
      );
      await t.enterText(find.byKey(const ValueKey('email')), 'bad email');
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(find.text('Enter a valid email address'), findsOneWidget);
      await t.enterText(
        find.byKey(const ValueKey('email')),
        'audit@example.test',
      );
      await t.tap(find.byType(DropdownButtonFormField<String>));
      await t.pumpAndSettle();
      await t.tap(find.text('Test College').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('degree')), 'B.Tech');
      await t.enterText(find.byKey(const ValueKey('branch')), 'CSE');
      await t.enterText(
        find.byKey(const ValueKey('graduation_year')),
        '2026.5',
      );
      await t.enterText(find.byKey(const ValueKey('cgpa')), 'NaN');
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(
        find.text('Enter a whole number from 1950 to 2100'),
        findsOneWidget,
      );
      expect(find.text('Enter a number from 0 to 10'), findsOneWidget);
      expect(adapter.calls.where((r) => r.method == 'POST'), isEmpty);
      expect(t.takeException(), isNull);
    },
  );
}
