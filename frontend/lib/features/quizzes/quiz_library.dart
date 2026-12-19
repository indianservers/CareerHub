import 'package:flutter/material.dart';

import 'quiz_tools.dart';

class QuizLibrary extends StatefulWidget {
  const QuizLibrary({
    super.key,
    required this.request,
    required this.officer,
    required this.onStart,
    required this.section,
  });
  final QuizRequest request;
  final bool officer;
  final void Function(Map) onStart;
  final int section;
  @override
  State<QuizLibrary> createState() => _QuizLibraryState();
}

class _QuizLibraryState extends State<QuizLibrary> {
  int offset = 0;
  Map? bank;
  late Future<dynamic> rows;
  bool opening = false;
  bool get history => widget.section == 2;
  bool get banks => widget.section == 3;
  String get path => bank != null
      ? '/banks/${bank!['id']}/items?offset=$offset'
      : banks
      ? '/banks'
      : history
      ? '/history?offset=$offset'
      : '/mocks';
  @override
  void initState() {
    super.initState();
    rows = widget.request(path, null);
  }

  void refresh([int page = 0]) {
    setState(() {
      offset = page;
      rows = widget.request(path, null);
    });
  }

  Future<void> edit(String action, [Map? row]) async {
    final id = row?['id'];
    final target = switch (action) {
      'Add question' => '/banks/$id/items',
      'Publish mock' => '/banks/$id/publish',
      'Withdraw' => '/mocks/$id/withdraw',
      _ => '/banks',
    };
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _Editor(
        action: action,
        row: row,
        save: (body) => widget.request(target, body),
      ),
    );
    if (mounted && saved == true) {
      refresh();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            action == 'Publish mock'
                ? 'Available in Published mocks'
                : 'Changes saved',
          ),
        ),
      );
    }
  }

  Future<void> open(Map row) async {
    if (opening) return;
    setState(() => opening = true);
    try {
      final id = row['id'];
      final data = await widget.request(
        history ? '/history/$id' : '/mocks/$id/start',
        history ? null : {},
      );
      if (!mounted) return;
      if (!history) {
        widget.onStart(data);
        return;
      }
      setState(() => opening = false);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text("${row['title']} · ${row['score']}/${row['size']}"),
          content: SizedBox(
            width: 540,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: row['size'],
              itemBuilder: (_, i) =>
                  review(data['questions'][i], i, data['choices'][i]),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not open this quiz. Refresh and try again.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => opening = false);
    }
  }

  Widget review(Map q, int i, [int? choice]) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          "${i + 1}. ${q['prompt']}",
          style: Theme.of(context).textTheme.titleMedium,
        ),
        if (history)
          Text(
            choice == null
                ? 'Skipped'
                : "Your answer · ${q['options'][choice]}",
          ),
        if (!history)
          for (final option in q['options']) Text('• $option'),
        Text(
          "Correct · ${q['options'][q['correct']]}",
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        if (q['explanation'] != '') Text(q['explanation']),
      ],
    ),
  );

  Widget card(Map row) {
    final date = history
        ? DateTime.parse(row['completed_at'])
              .toLocal()
              .toString()
              .substring(0, 16)
        : '';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(row['title'], style: Theme.of(context).textTheme.titleLarge),
            Text(
              history
                  ? "${row['mode']}  •  $date  •  ${row['score']}/${row['size']} correct"
                  : "${row['size']} questions${banks ? '' : '  •  ${row['minutes']} minutes'}",
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 6,
              children: [
                if (banks) ...[
                  OutlinedButton.icon(
                    icon: const Icon(Icons.upload_file),
                    label: const Text('Import Excel'),
                    onPressed: () async {
                      final saved = await showDialog<bool>(
                        context: context,
                        barrierDismissible: false,
                        builder: (_) =>
                            QuizImport(request: widget.request, bank: row),
                      );
                      if (mounted && saved == true) refresh();
                    },
                  ),
                  FilledButton(
                    onPressed: () => edit('Add question', row),
                    child: const Text('Add question'),
                  ),
                  OutlinedButton(
                    onPressed: row['size'] == 0
                        ? null
                        : () => edit('Publish mock', row),
                    child: const Text('Publish mock'),
                  ),
                  TextButton(
                    onPressed: () {
                      bank = row;
                      refresh();
                    },
                    child: const Text('View questions'),
                  ),
                ] else ...[
                  FilledButton(
                    onPressed: opening ? null : () => open(row),
                    child: Text(history ? 'Review answers' : 'Start mock'),
                  ),
                  if (!history && widget.officer)
                    TextButton(
                      onPressed: () => edit('Withdraw', row),
                      child: const Text('Withdraw'),
                    ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (bank != null) ...[
        TextButton.icon(
          onPressed: () {
            bank = null;
            refresh();
          },
          icon: const Icon(Icons.arrow_back),
          label: const Text('All banks'),
        ),
        Text(bank!['title'], style: Theme.of(context).textTheme.titleLarge),
        FilledButton(
          onPressed: () => edit('Add question', bank),
          child: const Text('Add question'),
        ),
      ] else if (banks)
        FilledButton.icon(
          onPressed: () => edit('Create bank'),
          icon: const Icon(Icons.add),
          label: const Text('Create bank'),
        ),
      if (opening) const LinearProgressIndicator(),
      FutureBuilder<dynamic>(
        future: rows,
        builder: (_, snapshot) {
          if (snapshot.hasError) {
            return TextButton(
              onPressed: () => refresh(offset),
              child: const Text('Unable to load. Retry'),
            );
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          final list = snapshot.data as List;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    offset > 0
                        ? 'No more entries.'
                        : bank != null
                        ? 'No questions yet.'
                        : banks
                        ? 'Create a bank, add questions, then publish a timed mock quiz.'
                        : history
                        ? 'Completed attempts will appear here.'
                        : 'No mock quizzes have been published yet.',
                  ),
                ),
              for (final (i, row) in list.indexed)
                bank != null ? review(row, offset + i) : card(row),
              if (history || bank != null)
                Wrap(
                  children: [
                    if (offset > 0)
                      TextButton(
                        onPressed: () => refresh(offset - 20),
                        child: const Text('Previous page'),
                      ),
                    if (list.length == 20)
                      TextButton(
                        onPressed: () => refresh(offset + 20),
                        child: const Text('Next page'),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    ],
  );
}

class _Editor extends StatefulWidget {
  const _Editor({required this.action, required this.row, required this.save});
  final String action;
  final Map? row;
  final Future<dynamic> Function(Map<String, dynamic>) save;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final form = GlobalKey<FormState>();
  final values = <String, String>{};
  int correct = 0;
  bool busy = false;
  String? error;
  bool get question => widget.action == 'Add question';
  bool get publish => widget.action == 'Publish mock';
  bool get withdraw => widget.action == 'Withdraw';

  Widget field(
    String name,
    String label, {
    int limit = 120,
    int? max,
    String? initial,
  }) => TextFormField(
    initialValue: initial,
    enabled: !busy,
    maxLength: limit,
    maxLines: limit > 400 ? 4 : 1,
    keyboardType: max != null ? TextInputType.number : null,
    decoration: InputDecoration(labelText: label),
    validator: (value) {
      final v = value?.trim() ?? '';
      if (name != 'explanation' && v.isEmpty) return 'Required';
      if (max != null && ((int.tryParse(v) ?? 0) < 1 || int.parse(v) > max)) {
        return 'Enter 1 to $max';
      }
      return null;
    },
    onSaved: (v) => values[name] = v!.trim(),
  );

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    form.currentState!.save();
    final options = [for (int i = 0; i < 4; i++) values['o$i']];
    if (question && options.toSet().length != 4) {
      setState(() => error = 'Enter four different options.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.save({
        if (!question && !withdraw) 'title': values['title'],
        if (question) ...{
          'prompt': values['prompt'],
          'options': options,
          'correct': correct,
          'explanation': values['explanation'],
        },
        if (publish) ...{
          'size': int.parse(values['size']!),
          'minutes': int.parse(values['minutes']!),
        },
      });
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Could not save. Check your connection and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.action),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.row != null)
                Text(
                  widget.row!['title'],
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              if (withdraw)
                const Text(
                  'Stop new attempts? Current attempts and saved results will remain available.',
                )
              else if (question) ...[
                field('prompt', 'Question', limit: 2000),
                for (int i = 0; i < 4; i++)
                  field('o$i', 'Option ${i + 1}', limit: 400),
                DropdownButtonFormField<int>(
                  initialValue: correct,
                  decoration: const InputDecoration(
                    labelText: 'Correct answer',
                  ),
                  items: [
                    for (int i = 0; i < 4; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text('Option ${i + 1}'),
                      ),
                  ],
                  onChanged: busy ? null : (v) => correct = v!,
                ),
                field('explanation', 'Explanation (optional)', limit: 2000),
              ] else ...[
                field('title', publish ? 'Quiz title' : 'Bank name'),
                if (publish) ...[
                  field(
                    'size',
                    'Questions per attempt',
                    max: (widget.row!['size'] as int).clamp(1, 200),
                    initial: (widget.row!['size'] as int)
                        .clamp(1, 20)
                        .toString(),
                  ),
                  field(
                    'minutes',
                    'Time limit in minutes',
                    max: 240,
                    initial: '20',
                  ),
                  const Text(
                    'Everyone in your institution can take this quiz. Each attempt draws randomly from the current bank. Later additions will only affect new quizzes.',
                  ),
                ],
              ],
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: busy ? null : save,
        child: Text(busy ? 'Saving…' : widget.action),
      ),
    ],
  );
}
