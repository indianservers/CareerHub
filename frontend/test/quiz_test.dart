import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:placement_officer/features/quizzes/questions.dart';
import 'package:placement_officer/features/quizzes/quiz_page.dart';

void main() {
  test('distinct questions and four unique options including the answer', () {
    for (final t in [null, ...topics]) {
      for (final n in [5, 10, 20, 30]) {
        final qs = generateQuiz(n, t, Random(n));
        expect(qs.map((q) => q.prompt).toSet(), hasLength(n));
        expect(
          qs.map((q) => q.topic).toSet(),
          unorderedEquals(t == null ? topics : [t]),
        );
        for (final q in qs) {
          expect(q.options.toSet(), hasLength(4));
          expect(q.options, contains(q.answer));
        }
      }
    }
  });
  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'published mocks save text answers and reopen in private history',
    (tester) async {
      final q = {
        'prompt': 'Which is a language?',
        'options': ['Dart', 'Two', 'Three', 'Four'],
      };
      final summary = {'id': 'm', 'title': 'Skills', 'size': 1, 'minutes': 3};
      final result = {
        ...summary,
        'questions': [
          {...q, 'correct': 0, 'explanation': 'Dart is a language.'},
        ],
        'choices': [0],
        'mode': 'Published mock',
        'completed_at': '2026-01-01T10:00:00Z',
        'score': 1,
      };
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QuizPage(
              request: (path, body) async {
                switch (path) {
                  case '/mocks':
                    return [summary];
                  case '/mocks/m/start':
                    return {
                      ...summary,
                      'questions': [q],
                    };
                  case '/attempts/m/submit':
                    expect(body!['choices'], [0]);
                    return result;
                  case '/history?offset=0':
                    return [result];
                  case '/history/m':
                    return result;
                  default:
                    throw StateError(path);
                }
              },
            ),
          ),
        ),
      );
      expect(find.text('Question banks'), findsNothing);
      await tap(tester, find.text('Published mocks'));
      await tap(tester, find.text('Start mock'));
      await tap(tester, find.text('Dart'));
      await tap(tester, find.text('Submit quiz'));
      expect(find.text('1 / 1 correct'), findsOneWidget);
      await tap(tester, find.text('Back to published mocks'));
      await tap(tester, find.text('My history'));
      await tap(tester, find.text('Review answers'));
      expect(find.text('Dart is a language.'), findsOneWidget);
    },
  );

  testWidgets(
    'officer can preview Excel instructions and drill into performance',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: QuizPage(
              officer: true,
              request: (path, body) async {
                switch (path) {
                  case '/banks':
                    return [
                      {'id': 'bank', 'title': 'Aptitude', 'size': 2},
                    ];
                  case '/reports/mocks':
                    return [];
                  case '/reports':
                    return [
                      {
                        'student': 's',
                        'name': 'Uma',
                        'roll': 'R1',
                        'attempts': 1,
                        'rank': 1,
                        'quizzes': 1,
                        'average': 80,
                        'latest': 80,
                        'best': 80,
                        'ranked_score': 80,
                      },
                    ];
                  case '/reports?student=s':
                    return [
                      {
                        'title': 'Math',
                        'mode': 'Published mock',
                        'completed_at': '2026-12-19T08:00:00Z',
                        'score': 4,
                        'size': 5,
                        'percent': 80,
                      },
                    ];
                  default:
                    throw StateError(path);
                }
              },
            ),
          ),
        ),
      );
      await tap(tester, find.text('Question banks'));
      await tap(tester, find.text('Import Excel'));
      expect(find.text('Download template'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Confirm import'),
            )
            .onPressed,
        isNull,
      );
      await tap(tester, find.text('Cancel'));
      await tap(tester, find.text('Performance'));
      expect(find.text('#1'), findsOneWidget);
      await tap(tester, find.text('Uma · R1'));
      expect(find.textContaining('4 of 5 correct'), findsOneWidget);
    },
  );

  testWidgets('officer creates bank and publishes a timed quiz', (
    tester,
  ) async {
    final rows = <Map>[];
    Map? published;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: QuizPage(
            officer: true,
            request: (path, body) async {
              if (body == null) return rows;
              if (path == '/banks') rows.add({...body, 'id': 'b', 'size': 2});
              if (path == '/banks/b/publish') published = body;
              return {};
            },
          ),
        ),
      ),
    );
    await tap(tester, find.text('Question banks'));
    await tap(tester, find.text('Create bank'));
    await tester.enterText(find.byType(TextFormField), 'Basics');
    await tap(tester, find.widgetWithText(FilledButton, 'Create bank').last);
    await tap(tester, find.text('Publish mock'));
    await tester.enterText(find.byType(TextFormField).first, 'Assessment');
    await tap(tester, find.widgetWithText(FilledButton, 'Publish mock').last);
    expect(published, {'title': 'Assessment', 'size': 2, 'minutes': 20});
  });

  testWidgets(
    'practice preserves selections, grades skipped items and resets',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: QuizPage())),
      );
      await tap(tester, find.text('5'));
      await tap(tester, find.text('Start practice'));
      await tap(tester, find.byType(ListTile).first);
      await tap(tester, find.text('Next'));
      await tap(tester, find.text('Previous'));
      expect(
        tester.widget<ListTile>(find.byType(ListTile).first).selected,
        isTrue,
      );
      await tap(tester, find.widgetWithText(ChoiceChip, '5'));
      await tap(tester, find.text('Submit quiz'));
      await tap(tester, find.text('Submit'));
      expect(find.textContaining('4 skipped'), findsOneWidget);
      expect(find.byType(Card), findsNWidgets(5));
      await tap(tester, find.text('Try new questions'));
      expect(find.textContaining('0 answered'), findsOneWidget);
    },
  );
  testWidgets('mock expires even with confirmation open on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var now = DateTime(2026);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: QuizPage(now: () => now)),
      ),
    );
    await tap(tester, find.text('Mock quiz'));
    await tap(tester, find.text('Start mock quiz'));
    await tap(tester, find.widgetWithText(ChoiceChip, '10'));
    await tap(tester, find.text('Submit quiz'));
    now = now.add(const Duration(minutes: 11));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('0 / 10 correct'), findsOneWidget);
    expect(find.textContaining('Time is up'), findsOneWidget);
    expect(find.text('Submit'), findsNothing);
  });
}
