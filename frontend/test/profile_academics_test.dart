import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/main.dart' as app;
import 'package:placement_officer/core/api/client.dart';

Map<String, dynamic> academicFixture(
  int count, {
  bool pendingLast = false,
  bool multiple = false,
}) {
  final semesters = <Map<String, dynamic>>[],
      subjects = <Map<String, dynamic>>[],
      attempts = <Map<String, dynamic>>[],
      metrics = <Map<String, dynamic>>[];
  final ids = <String, String>{};
  for (var i = 1; i <= count; i++) {
    semesters.add({
      'id': 'sem-$i',
      'degree_enrollment_id': 'degree-1',
      'number': i,
      'academic_year': '202${(i - 1) ~/ 2 + 2}–202${(i - 1) ~/ 2 + 3}',
      'verification': 'verified',
    });
    subjects.add({
      'id': 'subject-$i',
      'semester_id': 'sem-$i',
      'subject_code': 'CS${i}01',
      'subject_name': 'Subject $i',
      'credits': '4.00',
      'maximum_internal_marks': '40',
      'maximum_external_marks': '60',
      'category': 'core',
    });
    final complete = !(pendingLast && i == count);
    if (complete) {
      ids['subject-$i'] = 'attempt-$i';
      attempts.add({
        'id': 'attempt-$i',
        'subject_id': 'subject-$i',
        'attempt_number': 1,
        'exam_type': 'regular',
        'exam_date': '2025-01-01',
        'internal_marks': '35',
        'external_marks': '55',
        'grade': 'A',
        'grade_points': '8.5',
        'result_status': 'passed',
        'verification': 'verified',
      });
    }
    metrics.add({
      'semester_id': 'sem-$i',
      'number': i,
      'sgpa': complete ? '8.500' : null,
      'cgpa': i > 1 || complete ? '8.500' : null,
      'credits': complete ? '4.00' : '0',
      'earned_credits': complete ? '4.00' : '0',
      'subjects_recorded': 1,
      'subjects_with_results': complete ? 1 : 0,
      'subjects_completed': complete ? 1 : 0,
      'completed': complete,
      'active_backlogs': 0,
    });
  }
  if (multiple && count > 0) {
    attempts.add({
      'id': 'supplementary',
      'subject_id': 'subject-1',
      'attempt_number': 2,
      'exam_type': 'supplementary',
      'exam_date': '2025-02-01',
      'internal_marks': '30',
      'external_marks': '20',
      'grade': 'F',
      'grade_points': '0',
      'result_status': 'failed',
      'verification': 'pending',
    });
  }
  return {
    'semesters': semesters,
    'subjects': subjects,
    'attempts': attempts,
    'backlogs': [],
    'qualifications': [],
    'summaries': count == 0
        ? []
        : [
            {
              'degree_id': 'degree-1',
              'university': 'Test University',
              'scale': '10',
              'cgpa': '8.500',
              'earned_credits': '${(count - (pendingLast ? 1 : 0)) * 4}.00',
              'recorded_curriculum_credits': '${count * 4}.00',
              'subjects_completed': count - (pendingLast ? 1 : 0),
              'completed_semesters': count - (pendingLast ? 1 : 0),
              'active_backlogs': 0,
              'historical_backlogs': multiple ? 1 : 0,
              'attempt_policy': 'best',
              'selected_attempt_ids': ids,
              'semester_summaries': metrics,
              'calculation': 'Credit weighted; best attempt',
            },
          ],
  };
}

void main() {
  Future<void> open(
    WidgetTester t,
    int count, {
    double width = 1440,
    bool pendingLast = false,
    bool multiple = false,
    bool clear = true,
  }) async {
    app.api = SessionController()
      ..user = {'id': 'test-owner', 'permissions': <String>[]};
    t.view.physicalSize = Size(width, 1100);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    if (clear) app.profileAcademicStates.clear();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: app.StudentAcademicWorkspace(
              stateKey: 'test-profile',
              data: academicFixture(
                count,
                pendingLast: pendingLast,
                multiple: multiple,
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  for (final count in [0, 1, 4, 6, 8]) {
    for (final width in [390.0, 1440.0]) {
      testWidgets(
        '$count semester workspace fits $width and selects latest completed',
        (t) async {
          await open(t, count, width: width);
          expect(find.text('Academic Performance'), findsOneWidget);
          expect(t.takeException(), isNull);
          if (count == 0) {
            expect(find.text('No semesters recorded'), findsOneWidget);
          } else {
            expect(find.byKey(ValueKey('semester-sem-$count')), findsOneWidget);
            expect(
              find.text(
                width < 700 ? 'CS${count}01 · Subject $count' : 'CS${count}01',
              ),
              findsOneWidget,
            );
            if (count > 1) {
              expect(
                find.text(width < 700 ? 'CS101 · Subject 1' : 'CS101'),
                findsNothing,
              );
            }
          }
        },
      );
    }
  }
  testWidgets('All semesters uses compact accordions and remembers selection', (
    t,
  ) async {
    await open(t, 6, pendingLast: true);
    expect(find.byKey(const ValueKey('semester-sem-5')), findsOneWidget);
    await t.ensureVisible(find.byKey(const ValueKey('semester-sem-5')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('semester-sem-5')));
    await t.pumpAndSettle();
    await t.tap(find.text('All Semesters').last);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('semester-all')), findsOneWidget);
    expect(find.text('CS101'), findsNothing);
    final expand = find.byTooltip('Expand Semester 1');
    await t.ensureVisible(expand);
    await t.pumpAndSettle();
    await t.tap(expand);
    await t.pumpAndSettle();
    expect(find.text('CS101'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const MaterialApp(home: Text('Another tab')));
    await open(t, 6, pendingLast: true, clear: false);
    expect(find.byKey(const ValueKey('semester-all')), findsOneWidget);
    expect(find.text('CS101'), findsOneWidget);
  });
  testWidgets(
    'Subject details preserve supplementary history and varying mark maxima',
    (t) async {
      await open(t, 1, multiple: true);
      final code = find.text('CS101');
      await t.ensureVisible(code);
      await t.pumpAndSettle();
      await t.tap(code);
      await t.pumpAndSettle();
      expect(find.text('CS101 · Subject 1'), findsOneWidget);
      expect(find.textContaining('Supplementary'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('35 / 40'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('55 / 60'),
        ),
        findsOneWidget,
      );
      expect(find.text('Failed'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Subject search filters records without changing the real CGPA', (
    t,
  ) async {
    await open(t, 4);
    await t.tap(find.byTooltip('Search and sort subjects'));
    await t.pumpAndSettle();
    final search = find.widgetWithText(
      TextFormField,
      'Search subjects by name or code',
    );
    await t.ensureVisible(search);
    await t.pumpAndSettle();
    await t.enterText(search, 'unmatched');
    await t.pumpAndSettle();
    expect(
      find.text('No matching subjects or results recorded.'),
      findsOneWidget,
    );
    expect(find.text('8.5'), findsWidgets);
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'Academic analytics exposes real trend values and backlog metrics',
    (t) async {
      await open(t, 4);
      final analytics = find.text('Academic Analytics');
      await t.ensureVisible(analytics);
      await t.pumpAndSettle();
      await t.tap(analytics);
      await t.pumpAndSettle();
      expect(find.text('SGPA / Cumulative CGPA trend'), findsOneWidget);
      final first = find.text('Sem 1');
      await t.ensureVisible(first);
      await t.pumpAndSettle();
      await t.tap(first);
      await t.pumpAndSettle();
      expect(find.text('Semester 1 · SGPA 8.5 · CGPA 8.5'), findsOneWidget);
      expect(find.text('Highest scoring subjects'), findsOneWidget);
      expect(find.text('Lowest scoring subjects'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('Previous qualifications remain compact and show stored marks', (
    t,
  ) async {
    await open(t, 1);
    final data = academicFixture(1);
    data['qualifications'] = [
      {
        'qualification_type': 'class10',
        'institution_name': 'Test School',
        'board_or_university': 'State Board',
        'passing_year': 2022,
        'percentage': '92.50',
        'verification': 'verified',
      },
    ];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: app.StudentAcademicWorkspace(
              data: data,
              stateKey: 'qualifications-profile',
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Class10 · Test School'), findsNothing);
    final qualifications = find.text('Previous Qualifications');
    await t.ensureVisible(qualifications);
    await t.pumpAndSettle();
    await t.tap(qualifications);
    await t.pumpAndSettle();
    expect(find.text('92.5%'), findsOneWidget);
    expect(find.text('State Board · 2022'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
