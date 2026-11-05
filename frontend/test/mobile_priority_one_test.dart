import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

void main() {
  for (final width in [320.0, 390.0, 600.0, 1050.0]) {
    testWidgets('shared shell uses safe compact chrome at ${width.toInt()}px', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      app.api = SessionController();
      app.api.user = {
        'permissions': <String>[],
        'ruhi_access': true,
        'name': 'Synthetic officer',
      };
      await tester.pumpWidget(
        const MaterialApp(
          home: app.AppShell(
            path: '/students',
            child: SizedBox.expand(
              key: ValueKey('working-content'),
              child: Text('Workspace content'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (width < 600) {
        expect(find.byType(app.WorkspaceBreadcrumbs), findsNothing);
        expect(
          find.byKey(const ValueKey('ruhi-draggable-launcher')),
          findsNothing,
        );
        expect(find.byTooltip('Chat with Ruhi'), findsOneWidget);
        expect(
          tester.getTopLeft(find.byKey(const ValueKey('working-content'))).dy,
          lessThanOrEqualTo(60),
        );
        expect(
          tester.getSize(find.byKey(const ValueKey('working-content'))).height,
          greaterThan(700),
        );
      }
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('phone heading keeps its primary action beside the title', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(12),
            child: app.Heading(
              'Students',
              'Manage your college records',
              action: FilledButton.icon(
                onPressed: () {},
                icon: const Icon(Icons.person_add_alt),
                label: const Text('Add student'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final title = tester.getRect(find.text('Students')),
        button = tester.getRect(
          find.widgetWithText(FilledButton, 'Add student'),
        );
    expect(title.overlaps(button), isFalse);
    expect((title.center.dy - button.center.dy).abs(), lessThan(25));
    expect(tester.getSize(find.byType(app.Heading)).height, lessThan(90));
    expect(tester.takeException(), isNull);
  });
  testWidgets('hidden retained controls never trigger launcher layout reads', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: app.RuhiLauncherLayer(
            enabled: true,
            page: '/retained',
            onOpen: () {},
            child: Stack(
              children: [
                Offstage(
                  offstage: true,
                  child: LayoutBuilder(
                    builder: (_, box) => Column(
                      children: [
                        FilledButton(
                          onPressed: () {},
                          child: const Text('Hidden action'),
                        ),
                        const Text('Unlaid retained text'),
                      ],
                    ),
                  ),
                ),
                const Center(child: Text('Visible workspace')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('ruhi-draggable-launcher')),
      const Offset(-220, -180),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
