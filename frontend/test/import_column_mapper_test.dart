import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart';

void main() {
  test(
    'mapping readiness requires unique destinations and required fields',
    () {
      expect(
        ImportColumnMapper.isValid({'Employer': 'name'}, ['name']),
        isTrue,
      );
      expect(ImportColumnMapper.isValid({'Employer': ''}, ['name']), isFalse);
      expect(
        ImportColumnMapper.isValid({'A': 'name', 'B': 'name'}, ['name']),
        isFalse,
      );
      expect(
        ImportColumnMapper.isValid(
          {'A': 'student_code', 'B': '__skip__'},
          ['student_code'],
          skipValue: '__skip__',
        ),
        isTrue,
      );
    },
  );

  testWidgets('mapping shows samples and supports ignoring columns on mobile', (
    t,
  ) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final mapping = <String, dynamic>{'Employer': 'name', 'Notes': ''};
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: ImportColumnMapper(
                columns: const ['Employer', 'Notes'],
                fields: const ['name', 'website'],
                requiredFields: const ['name'],
                samples: const {'Employer': 'Example Ltd'},
                mapping: mapping,
                onChanged: (source, target) =>
                    setState(() => mapping[source] = target),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Sample: Example Ltd'), findsOneWidget);
    expect(find.text('1 of 2 columns mapped · 1 ignored'), findsOneWidget);
    await t.tap(find.byType(DropdownButtonFormField<String>).first);
    await t.pumpAndSettle();
    await t.tap(find.text('Ignore this column').last);
    await t.pumpAndSettle();
    expect(mapping['Employer'], '');
    expect(find.text('Required fields to map: Name'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
