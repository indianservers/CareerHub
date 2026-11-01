import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'grid_framework_test.dart' as fixtures;

class RecruitmentGridAdapter extends fixtures.TestGridAdapter {
  final String kind;
  RecruitmentGridAdapter(this.kind);
  @override
  String get module => kind;
  @override
  Map<String, dynamic> values(fixtures.Candidate row) => {
    ...super.values(row),
    'company': 'SYNTHETIC Employer',
    'job_role': 'Software Engineer',
    'status': 'scheduled',
  };
}

void main() {
  for (final module in ['applications', 'interviews', 'offers']) {
    for (final width in [390.0, 768.0, 1440.0]) {
      testWidgets('$module premium grid preserves tools and search at $width', (
        tester,
      ) async {
        final adapter = RecruitmentGridAdapter(module);
        await fixtures.mount(tester, adapter, width);
        expect(
          find.text(switch (module) {
            'interviews' => 'Scheduled Interviews',
            'offers' => 'Offers & joining',
            _ => 'Applications',
          }),
          findsOneWidget,
        );
        if (width < 700) {
          expect(find.text('200 matching records'), findsOneWidget);
          await tester.tap(find.byTooltip('List tools'));
          await tester.pumpAndSettle();
          expect(find.text('Save view'), findsOneWidget);
          expect(find.text('Columns / layout'), findsOneWidget);
          expect(find.text('Export Excel'), findsOneWidget);
          await tester.tapAt(const Offset(5, 5));
          await tester.pumpAndSettle();
        } else {
          expect(find.text('Matching $module'), findsOneWidget);
          expect(find.text('On this page'), findsOneWidget);
          expect(find.text('Save view'), findsOneWidget);
        }
        await tester.enterText(find.byType(TextField).first, 'Candidate 007');
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(adapter.requests.last['q'], 'Candidate 007');
        expect(tester.takeException(), isNull);
      });
    }
  }
}
