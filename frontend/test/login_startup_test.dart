import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/core/api/client.dart';
import 'package:placement_officer/main.dart' as app;

class SignedOutSession extends SessionController {
  @override
  Future<void> restore() async {
    ready = true;
    notifyListeners();
  }
}

class CancelledGoogleSession extends SessionController {
  @override
  Future<void> loginWithGoogle({
    bool remember = true,
    Future<String?> Function(dynamic)? mfaCode,
    Future<void> Function(List<dynamic>)? recoveryCodes,
  }) async {
    throw Exception('Google sign-in was cancelled.');
  }
}

void main() {
  testWidgets('Google cancellation shows its message and allows retry', (
    tester,
  ) async {
    app.api = CancelledGoogleSession();
    await tester.pumpWidget(const MaterialApp(home: app.LoginPage()));
    final google = find.byKey(const ValueKey('google-sign-in'));
    await tester.ensureVisible(google);
    await tester.tap(google);
    await tester.pumpAndSettle();
    expect(find.text('Google sign-in was cancelled.'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(google).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });
  for (final size in [const Size(1280, 720), const Size(390, 844)]) {
    testWidgets('Real app login renders and supports keyboard at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            app.sessionProvider.overrideWithValue(SignedOutSession()),
          ],
          child: const app.PlacementApp(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);
      for (var i = 0; i < 8; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      expect(
        tester.getSize(find.byKey(const ValueKey('login-email'))).width,
        greaterThan(100),
      );
    });
  }
}
