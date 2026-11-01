import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;

void main() {
  testWidgets('Contact details stay readable with long values and large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
          child: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16),
              child: app.ListContactDetails({
                'email': 'placement.student.long.email@example.com',
                'phone': '+91 98765 43210',
              }),
            ),
          ),
        ),
      ),
    );
    expect(
      find.textContaining('placement.student.long.email@example.com'),
      findsOneWidget,
    );
    expect(find.textContaining('+91 98765 43210'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Contact details accept student, external candidate and HR fields', () {
    expect(
      app.listContactText({'mobile': '12345', 'email': 'external@example.com'}),
      contains('Mobile: 12345'),
    );
    expect(
      app.listContactText({
        'business_phone': '67890',
        'official_email': 'hr@example.com',
      }),
      contains('Email: hr@example.com'),
    );
    expect(app.listContactText({}), 'Email: —\nMobile: —');
  });
}
