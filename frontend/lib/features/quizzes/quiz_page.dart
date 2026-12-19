import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import 'questions.dart';
import 'quiz_library.dart';
import 'quiz_tools.dart';

class QuizPage extends StatefulWidget {
  const QuizPage({
    super.key,
    this.onActivity,
    this.now = DateTime.now,
    this.request,
    this.officer = false,
  });
  final QuizRequest? request;
  final bool officer;
  final DateTime Function() now;
  final void Function(Object, bool)? onActivity;
  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> {
  final random = Random();
  String? topic;
  int count = 10, index = 0, seconds = 0;
  bool confirming = false;
  bool mock = false, finished = false;
  List<Question> questions = [];
  final answers = <int, int>{};
  Timer? timer;
  DateTime? deadline;
  String? attemptId, receipt, publishedTitle;
  bool saving = false, failed = false;
  int section = 0;
  int get score =>
      answers.entries.where((e) => questions[e.key].answer == e.value).length;

  void start([Map? run]) {
    timer?.cancel();
    setState(() {
      attemptId = run?['id'];
      publishedTitle = run?['title'];
      final secure = Random.secure();
      receipt = List.generate(
        16,
        (_) => secure.nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();
      if (run == null) {
        questions = generateQuiz(count, mock ? null : topic, random);
      } else {
        questions = [
          for (final q in run['questions'])
            Question.fromMap(q, publishedTitle!),
        ];
        count = questions.length;
        mock = true;
      }
      answers.clear();
      index = 0;
      finished = false;
      confirming = false;
      seconds = (run?['minutes'] ?? count) * 60;
      deadline = mock ? widget.now().add(Duration(seconds: seconds)) : null;
    });
    widget.onActivity?.call(this, true);
    if (mock) {
      timer = Timer.periodic(const Duration(seconds: 1), (_) => checkTime());
    }
  }

  bool checkTime() {
    if (finished) return false;
    if (deadline == null) return true;
    final left = deadline!.difference(widget.now()).inMilliseconds;
    if (left <= 0) {
      seconds = 0;
      finish();
      return false;
    }
    setState(() => seconds = (left / 1000).ceil());
    return true;
  }

  void finish() {
    timer?.cancel();
    if (widget.request != null) {
      save();
      return;
    }
    widget.onActivity?.call(this, false);
    setState(() => finished = true);
  }

  Future<void> save() async {
    setState(() {
      saving = true;
      failed = false;
    });
    final choices = [
      for (final (i, q) in questions.indexed)
        answers[i] == null ? null : q.options.indexOf(answers[i]!),
    ];
    try {
      final result = await widget.request!(
        attemptId == null ? '/practice' : '/attempts/$attemptId/submit',
        {
          'choices': choices,
          if (attemptId == null) ...{
            'receipt': receipt,
            'timed': mock,
            'topic': mock ? 'Mixed' : topic ?? 'Mixed',
            'questions': questions.map((q) => q.toMap()).toList(),
          },
        },
      );
      if (!mounted) return;
      setState(() {
        questions = [
          for (final q in result['questions'])
            Question.fromMap(q, result['title']),
        ];
        answers.clear();
        for (final (i, value) in List.from(result['choices']).indexed) {
          if (value != null) answers[i] = value;
        }
        saving = false;
        finished = true;
      });
      widget.onActivity?.call(this, false);
    } catch (_) {
      if (mounted) {
        setState(() {
          saving = false;
          failed = true;
        });
      }
    }
  }

  void reset() {
    widget.onActivity?.call(this, false);
    setState(() {
      if (attemptId != null) {
        count = 10;
        mock = false;
      }
      attemptId = null;
      publishedTitle = null;
      finished = false;
      failed = false;
      questions = [];
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    widget.onActivity?.call(this, false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final setup = questions.isEmpty;
    final title = publishedTitle ?? (mock ? 'Mock quiz' : 'Practice quiz');
    if (saving) return const Center(child: CircularProgressIndicator());
    if (failed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Could not save your answers. Check your connection and retry.',
            ),
            FilledButton(onPressed: save, child: const Text('Retry save')),
            TextButton(onPressed: reset, child: const Text('Discard attempt')),
          ],
        ),
      );
    }
    final sections = [
      'Practice',
      'Published mocks',
      'My history',
      if (widget.officer) 'Question banks',
      if (widget.officer) 'Performance',
    ];
    return SingleChildScrollView(
      key: ValueKey((setup, finished, index)),
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      setup
                          ? Icons.quiz_outlined
                          : finished
                          ? Icons.fact_check_outlined
                          : Icons.school_outlined,
                      color: colors.onPrimaryContainer,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      setup
                          ? 'Placement quizzes'
                          : finished
                          ? '$score / $count correct'
                          : title,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: colors.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      setup
                          ? 'Practice a topic or take a timed mock quiz. Try as many times as you like.'
                          : finished
                          ? '${mock && seconds == 0 ? "Time is up. " : ""}${answers.length - score} incorrect  •  ${count - answers.length} skipped  •  ${(100 * score / count).round()}%'
                          : 'Question ${index + 1} of $count  •  ${answers.length} answered',
                      style: TextStyle(color: colors.onPrimaryContainer),
                    ),
                    if (!setup && !finished) ...[
                      const SizedBox(height: 12),
                      LinearProgressIndicator(value: answers.length / count),
                      if (mock)
                        Text(
                          '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, "0")} remaining',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.onPrimaryContainer,
                          ),
                        ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),
              if (setup && widget.request != null) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final (i, label) in sections.indexed)
                      ChoiceChip(
                        label: Text(label),
                        selected: section == i,
                        onSelected: (_) => setState(() => section = i),
                      ),
                  ],
                ),
                const Divider(height: 32),
              ],
              if (setup && section == 4 && widget.officer)
                QuizReports(request: widget.request!)
              else if (setup && section != 0)
                QuizLibrary(
                  key: ValueKey(section),
                  section: section,
                  request: widget.request!,
                  officer: widget.officer,
                  onStart: start,
                )
              else if (setup) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final mode in [false, true])
                      ChoiceChip(
                        label: Text(mode ? 'Mock quiz' : 'Practice quiz'),
                        selected: mock == mode,
                        onSelected: (_) => setState(() => mock = mode),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                if (!mock) ...[
                  Text('Topic', style: theme.textTheme.titleMedium),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final t in [null, ...topics])
                        ChoiceChip(
                          label: Text(t ?? 'Mixed'),
                          selected: topic == t,
                          onSelected: (_) => setState(() => topic = t),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],
                Text('Questions', style: theme.textTheme.titleMedium),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final n in [5, 10, 20, 30])
                      ChoiceChip(
                        label: Text('$n'),
                        selected: count == n,
                        onSelected: (_) => setState(() => count = n),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  mock
                      ? '$count minutes across aptitude, reasoning and programming. Your answers submit automatically when time runs out.'
                      : 'No time limit. You can revisit questions before submitting.',
                ),
                const SizedBox(height: 8),
                const Text(
                  'Review answers and explanations after submission. Find saved results in My history.',
                ),
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: start,
                  child: Text(mock ? 'Start mock quiz' : 'Start practice'),
                ),
              ] else if (finished) ...[
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    if (attemptId == null)
                      FilledButton(
                        onPressed: start,
                        child: const Text('Try new questions'),
                      ),
                    OutlinedButton(
                      onPressed: reset,
                      child: Text(
                        attemptId == null
                            ? 'Change settings'
                            : 'Back to published mocks',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text('Answer review', style: theme.textTheme.titleLarge),
                for (final (i, q) in questions.indexed)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${i + 1}. ${q.prompt}',
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            answers[i] == q.answer
                                ? 'Correct · ${q.label(q.answer)}'
                                : '${answers[i] == null ? "Skipped" : "Your answer · ${q.label(answers[i]!)}"}   Correct answer · ${q.label(q.answer)}',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: answers[i] == q.answer
                                  ? colors.primary
                                  : colors.error,
                            ),
                          ),
                          Text(q.explanation),
                        ],
                      ),
                    ),
                  ),
              ] else ...[
                Text(
                  questions[index].topic,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.primary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  questions[index].prompt,
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                for (final option in questions[index].options)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: answers[index] == option
                              ? colors.primary
                              : colors.outlineVariant,
                        ),
                      ),
                      selected: answers[index] == option,
                      selectedTileColor: colors.secondaryContainer,
                      leading: Icon(
                        answers[index] == option
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                      ),
                      title: Text(questions[index].label(option)),
                      onTap: () {
                        if (checkTime()) {
                          setState(() {
                            answers[index] = option;
                            confirming = false;
                          });
                        }
                      },
                    ),
                  ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: index == 0
                          ? null
                          : () => setState(() => index--),
                      child: const Text('Previous'),
                    ),
                    if (index < count - 1)
                      FilledButton(
                        onPressed: () => setState(() => index++),
                        child: const Text('Next'),
                      ),
                    if (index == count - 1 || answers.length == count)
                      FilledButton(
                        onPressed: () {
                          if (checkTime()) {
                            if (answers.length == count) {
                              finish();
                            } else {
                              setState(() => confirming = true);
                            }
                          }
                        },
                        child: const Text('Submit quiz'),
                      ),
                  ],
                ),
                if (confirming)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        children: [
                          Text(
                            '${count - answers.length} unanswered questions will receive zero points. Submit now?',
                          ),
                          Wrap(
                            children: [
                              TextButton(
                                onPressed: () =>
                                    setState(() => confirming = false),
                                child: const Text('Go back'),
                              ),
                              FilledButton(
                                onPressed: () {
                                  if (checkTime()) finish();
                                },
                                child: const Text('Submit'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 18),
                Wrap(
                  spacing: 6,
                  children: [
                    for (int i = 0; i < count; i++)
                      ChoiceChip(
                        label: Text('${i + 1}'),
                        showCheckmark: false,
                        avatar: answers.containsKey(i)
                            ? const Icon(Icons.check, size: 16)
                            : null,
                        selected: index == i,
                        onSelected: (_) => setState(() => index = i),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
