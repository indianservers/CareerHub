import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

class EnrollmentAdapter implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  bool enabled = true;
  @override
  void close({bool force = false}) {}
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    requests.add(options);
    dynamic result;
    switch (options.path) {
      case '/auth/onboarding/availability':
        result = {'enabled': enabled};
      case '/auth/onboarding/colleges':
        result = [
          {
            'name': 'Same College',
            'code': 'HYD',
            'location': 'Hyderabad, Telangana',
          },
          {
            'name': 'Same College',
            'code': 'VJA',
            'location': 'Vijayawada, Andhra Pradesh',
          },
        ];
      case '/auth/onboarding/college-signup':
        result = {
          'receipt': 'private-status-receipt',
          'message': 'Verify your email and await approval.',
        };
      case '/auth/onboarding/student-requests':
        result = [
          {
            'id': 'request-1',
            'name': 'Student One',
            'email': 'one@example.com',
            'college_name': 'Same College',
            'college_code': 'HYD',
            'location': 'Hyderabad',
            'roll_number': 'R1',
            'registration_number': 'REG1',
          },
        ];
      default:
        result = {'status': 'approved'};
    }
    return ResponseBody.fromString(
      jsonEncode(result),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }
}

void main() {
  EnrollmentAdapter setup(WidgetTester tester) {
    tester.view.physicalSize = const Size(1100, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    app.api = SessionController();
    app.api.dio.interceptors.clear();
    final adapter = EnrollmentAdapter();
    app.api.dio.httpClientAdapter = adapter;
    return adapter;
  }

  testWidgets('TPO submits a college trial without tenant or role privileges', (
    tester,
  ) async {
    final adapter = setup(tester);
    await tester.pumpWidget(const MaterialApp(home: app.SignupPage()));
    await tester.pumpAndSettle();
    expect(find.text('Find my college'), findsNothing);
    await tester.tap(find.text('Sign up for a College TPO trial'));
    await tester.pumpAndSettle();
    for (final entry in {
      'college_name': 'Trial College',
      'college_code': 'TRIAL',
      'institute_email': 'office@example.com',
      'institute_phone': '+914023456789',
      'address': '123 Campus Road',
      'city': 'Hyderabad',
      'state': 'Telangana',
      'pincode': '500001',
      'name': 'TPO Example',
      'contact_designation': 'TPO',
      'email': 'one@example.com',
      'contact_phone': '+919876543210',
      'principal_name': 'Principal Example',
      'principal_email': 'principal@example.com',
      'principal_phone': '+919876543211',
      'password': 'SecurePassword123!',
    }.entries) {
      final field = find.byKey(ValueKey('tpo-${entry.key}'));
      await tester.ensureVisible(field);
      await tester.enterText(field, entry.value);
    }
    await tester.tap(find.text('Submit signup'));
    await tester.pumpAndSettle();
    final body =
        adapter.requests
                .singleWhere((r) => r.path.endsWith('/college-signup'))
                .data
            as Map;
    expect(body['college_code'], 'TRIAL');
    expect(body['pincode'], '500001');
    expect(body['principal_email'], 'principal@example.com');
    expect(body['website'], '');
    expect(body.containsKey('role'), isFalse);
    expect(body.containsKey('institution_id'), isFalse);
    expect(find.text('private-status-receipt'), findsOneWidget);
    expect(find.textContaining('Approval is required'), findsOneWidget);
    expect(app.api.user, isNull);
  });

  testWidgets(
    'college approval screen requires a review note before submission',
    (tester) async {
      final adapter = setup(tester);
      app.api.user = {
        'institution_name': 'Same College',
        'permissions': ['users.write'],
      };
      await tester.pumpWidget(
        const MaterialApp(home: app.EnrollmentApprovalsPage()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      expect(
        adapter.requests.where((r) => r.path.endsWith('/review')),
        isEmpty,
      );
      await tester.enterText(
        find.byType(TextFormField),
        'Identity and official roster checked',
      );
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();
      final body =
          adapter.requests.singleWhere((r) => r.path.endsWith('/review')).data
              as Map;
      expect(body['decision'], 'approve');
      expect(body['note'], 'Identity and official roster checked');
    },
  );

  testWidgets('professional form validates required records and fits a phone', (
    tester,
  ) async {
    final adapter = setup(tester);
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!,
        ),
        home: const Scaffold(body: app.TpoSignupForm()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Submit signup'));
    await tester.pumpAndSettle();
    expect(
      adapter.requests.where((r) => r.path.endsWith('/college-signup')),
      isEmpty,
    );
    expect(find.text('Required'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('disabled signup displays closed enrollment', (tester) async {
    final adapter = setup(tester)..enabled = false;
    await tester.pumpWidget(const MaterialApp(home: app.SignupPage()));
    await tester.pumpAndSettle();
    expect(find.textContaining('Signup is currently closed'), findsOneWidget);
    expect(find.text('Register your college'), findsNothing);
    expect(adapter.requests.length, 1);
  });

  for (final approval in [false, true]) {
    testWidgets(
      '${approval ? 'Approvals' : 'Signup'} fits a phone with large text',
      (tester) async {
        setup(tester);
        tester.view.physicalSize = const Size(390, 844);
        app.api.user = {
          'institution_name': 'College with a long official institution name',
          'permissions': ['users.write'],
        };
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!,
            ),
            home: approval
                ? const app.EnrollmentApprovalsPage()
                : const app.SignupPage(),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}
