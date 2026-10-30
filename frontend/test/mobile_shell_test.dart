import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

void main() {
  testWidgets('Mobile workspace header clears the status bar', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 44, bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(top: 44, bottom: 24);
    addTearDown(tester.view.reset);
    app.api = SessionController();
    app.api.user = {'permissions': <String>[], 'name': 'Synthetic Student'};
    await tester.pumpWidget(
      const MaterialApp(
        home: app.AppShell(path: '/', child: Text('Mobile content')),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byIcon(Icons.menu).first).top,
      greaterThanOrEqualTo(44),
    );
    expect(tester.takeException(), isNull);
  });
}
