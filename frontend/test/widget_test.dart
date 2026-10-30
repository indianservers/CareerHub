import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart';

void main() {
  testWidgets('Login validates required credentials before submission', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LoginPage()));
    await tester.ensureVisible(find.text('Sign in to CampusHub'));
    await tester.tap(find.text('Sign in to CampusHub'));
    await tester.pump();
    expect(find.text('Enter your institution email address'), findsOneWidget);
    expect(find.text('Enter your password'), findsOneWidget);
  });
}
