import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;

void main() {
  testWidgets(
    'Ruhi defaults to reserved space, drags freely, and avoids action buttons',
    (t) async {
      t.view.physicalSize = const Size(1200, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      var opened = 0, action = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: app.RuhiLauncherLayer(
              enabled: true,
              page: '/test',
              onOpen: () => opened++,
              child: Stack(
                children: [
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: ElevatedButton(
                      onPressed: () => action++,
                      child: const Text('Page action'),
                    ),
                  ),
                  Positioned(
                    left: 320,
                    top: 300,
                    child: ElevatedButton(
                      onPressed: () => action++,
                      child: const Text('Another action'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final launcher = find.byKey(const ValueKey('ruhi-draggable-launcher'));
      expect(
        t.getRect(launcher).overlaps(t.getRect(find.text('Page action'))),
        isFalse,
      );
      final original = t.getCenter(launcher);
      await t.dragFrom(original, const Offset(200, 150) - original);
      await t.pumpAndSettle();
      expect(
        (t.getCenter(launcher) - const Offset(200, 150)).distance,
        lessThan(4),
      );
      expect(opened, 0);
      await t.tap(launcher);
      await t.pumpAndSettle();
      expect(opened, 1);
      final blocked = t.getCenter(find.text('Another action'));
      await t.dragFrom(t.getCenter(launcher), blocked - t.getCenter(launcher));
      await t.pumpAndSettle();
      expect(
        t
            .getRect(launcher)
            .overlaps(t.getRect(find.byType(ElevatedButton).last)),
        isFalse,
      );
      await t.tap(find.text('Another action'));
      expect(action, 1);
      await t.dragFrom(t.getCenter(launcher), const Offset(-3000, -3000));
      await t.pumpAndSettle();
      expect(t.getTopLeft(launcher).dx, greaterThanOrEqualTo(0));
      expect(t.getTopLeft(launcher).dy, greaterThanOrEqualTo(0));
      t.view.physicalSize = const Size(390, 700);
      await t.pumpAndSettle();
      expect(t.getBottomRight(launcher).dx, lessThanOrEqualTo(390));
      expect(t.getBottomRight(launcher).dy, lessThanOrEqualTo(700));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Ruhi moves away when a newly loaded control appears underneath',
    (t) async {
      t.view.physicalSize = const Size(1200, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final show = ValueNotifier(false);
      addTearDown(show.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: app.RuhiLauncherLayer(
              enabled: true,
              page: '/test',
              onOpen: () {},
              child: ValueListenableBuilder<bool>(
                valueListenable: show,
                builder: (context, visible, _) => Stack(
                  children: [
                    if (visible)
                      Positioned(
                        left: 178,
                        top: 128,
                        child: FilledButton(
                          onPressed: () {},
                          child: const Text('Loaded action'),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final launcher = find.byKey(const ValueKey('ruhi-draggable-launcher'));
      await t.dragFrom(
        t.getCenter(launcher),
        const Offset(200, 150) - t.getCenter(launcher),
      );
      await t.pumpAndSettle();
      show.value = true;
      await t.pumpAndSettle();
      expect(
        t.getRect(launcher).overlaps(t.getRect(find.byType(FilledButton))),
        isFalse,
      );
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('No launcher or reserved lane without Ruhi access', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: app.RuhiLauncherLayer(
            enabled: false,
            page: '/test',
            onOpen: () {},
            child: const SizedBox.expand(key: ValueKey('content')),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('ruhi-draggable-launcher')), findsNothing);
    expect(t.getSize(find.byKey(const ValueKey('content'))).width, 800);
  });
}
