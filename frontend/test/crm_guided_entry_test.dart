import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;

Future<void> open(
  WidgetTester t,
  List<app.FieldSpec> fields,
  Future<dynamic> Function(Map<String, dynamic>) save, {
  Map initial = const {},
}) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => app.showCRMGuidedEditor(
              context,
              'Add Company',
              fields,
              initial,
              save,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('Open'));
  await t.pumpAndSettle();
}

Future<void> click(WidgetTester t, String text) async {
  await t.ensureVisible(find.text(text));
  await t.tap(find.text(text));
  await t.pumpAndSettle();
}

Future<void> enter(WidgetTester t, String key, String value) async {
  final target = find.byKey(ValueKey(key));
  await t.ensureVisible(target);
  await t.enterText(target, value);
  await t.pump();
}

void main() {
  for (final width in [390.0, 1440.0]) {
    testWidgets(
      'Guided company validates and retains address across five steps at $width',
      (t) async {
        t.view.physicalSize = Size(width, 1000);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        Map<String, dynamic>? saved;
        await open(
          t,
          [
            ...app.companyOperationFields,
            const app.FieldSpec('address', 'Address', type: 'multiline'),
            const app.FieldSpec('city', 'City'),
            const app.FieldSpec('country', 'Country'),
            const app.FieldSpec('notes', 'Notes', type: 'multiline'),
          ],
          (value) async {
            saved = value;
          },
        );
        await click(t, 'Save & Next');
        expect(find.text('Required'), findsWidgets);
        expect(saved, isNull);
        await enter(t, 'step-0-name', 'Synthetic Guided Company');
        await enter(t, 'step-0-legal_name', 'Synthetic Guided Company Ltd');
        await enter(t, 'step-0-headquarters', 'Hyderabad');
        final industry = find.byKey(const ValueKey('step-0-industry'));
        await t.ensureVisible(industry);
        await t.tap(industry);
        await t.pumpAndSettle();
        await t.tap(find.text('Software').last);
        await t.pumpAndSettle();
        await click(t, 'Save & Next');
        await enter(t, 'step-1-city', 'Hyderabad');
        await enter(t, 'step-1-country', 'India');
        await click(t, 'Save & Next');
        await click(t, 'Back');
        expect(find.text('Hyderabad'), findsOneWidget);
        await click(t, 'Save & Next');
        await click(t, 'Save & Next');
        await click(t, 'Save & Next');
        await enter(t, 'step-4-notes', 'Synthetic company note');
        await click(t, 'Save changes');
        expect(saved?['city'], 'Hyderabad');
        expect(saved?['country'], 'India');
        expect(saved?['industry'], 'Software');
        expect(saved?['notes'], 'Synthetic company note');
        expect(t.takeException(), isNull);
      },
    );
    testWidgets(
      'Guided HR preserves reporting manager and availability at $width',
      (t) async {
        t.view.physicalSize = Size(width, 1000);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        Map<String, dynamic>? saved;
        await open(
          t,
          [
            ...app.hrOperationFields,
            const app.FieldSpec('reporting_to', 'Reporting to'),
            const app.FieldSpec('availability', 'Availability'),
            const app.FieldSpec('notes', 'Notes', type: 'multiline'),
          ],
          (value) async {
            saved = value;
          },
        );
        await enter(t, 'step-0-full_name', 'Synthetic HR');
        await enter(t, 'step-0-designation', 'Campus Recruiter');
        await enter(t, 'step-0-reporting_to', 'Head of Talent');
        await click(t, 'Next: Contact Details');
        await enter(t, 'step-1-official_email', 'hr@synthetic.invalid');
        await click(t, 'Next: Communication Preferences');
        await enter(t, 'step-2-availability', 'Mon–Fri, 10 AM–5 PM IST');
        await click(t, 'Next: Additional Information');
        await click(t, 'Save changes');
        expect(saved?['reporting_to'], 'Head of Talent');
        expect(saved?['availability'], 'Mon–Fri, 10 AM–5 PM IST');
        expect(saved?['official_email'], 'hr@synthetic.invalid');
        expect(t.takeException(), isNull);
      },
    );
  }
}
