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

void main() {
  for (final size in [const Size(1280, 720), const Size(390, 844)]) {
    testWidgets('Real app login renders and supports keyboard at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [app.sessionProvider.overrideWithValue(SignedOutSession())],
        child: const app.PlacementApp(),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Welcome back'), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);
      for (var i = 0; i < 8; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      expect(tester.getSize(find.byKey(const ValueKey('login-email'))).width, greaterThan(100));
    });
  }
}
