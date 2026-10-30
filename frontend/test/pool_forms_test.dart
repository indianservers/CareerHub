import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;

void main() {
  testWidgets('multi-page form validates required fields and submits values', (
    tester,
  ) async {
    Map<String, dynamic>? response;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: app.PoolFormRenderer(
            fields: const [
              {
                'id': 'name',
                'type': 'short_text',
                'label': 'Full name',
                'required': true,
                'page': 0,
              },
              {
                'id': 'note',
                'type': 'long_text',
                'label': 'Extra details',
                'page': 1,
                'visible_when': {'field': 'name', 'equals': 'Show'},
              },
            ],
            settings: const {'consent': 'I consent'},
            onSubmit: (values) async {
              response = Map.from(values);
            },
          ),
        ),
      ),
    );
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(find.text('Required'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'Learner');
    await tester.tap(find.text('Continue'));
    await tester.pump();
    expect(find.text('Page 2 of 2'), findsOneWidget);
    expect(find.text('Extra details'), findsNothing);
    await tester.tap(find.byType(Checkbox));
    await tester.pump();
    await tester.tap(find.text('Submit'));
    await tester.pump();
    expect(response, {'name': 'Learner'});
  });

  testWidgets('career preview contains no assessment submission controls', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: app.CareerPreparationPage(module: 'mock-interviews'),
        ),
      ),
    );
    expect(find.text('COMING SOON'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.textContaining('not available yet'), findsOneWidget);
  });

  testWidgets('builder offers mobile component canvas and properties tabs', (
    tester,
  ) async {
    tester.view.resetPhysicalSize();
    await tester.pumpWidget(
      const MaterialApp(
        home: app.PoolFormBuilder(
          catalog: {
            'field_types': ['short_text', 'email'],
          },
        ),
      ),
    );
    expect(find.text('Components'), findsOneWidget);
    expect(find.text('Canvas'), findsOneWidget);
    expect(find.text('Properties'), findsOneWidget);
    await tester.tap(find.text(app.fieldLabel('short_text')));
    await tester.pump();
    await tester.tap(find.text('Canvas'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Page 1'), findsOneWidget);
  });
}
