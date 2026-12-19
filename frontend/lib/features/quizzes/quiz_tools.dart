import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/api/platform.dart';

typedef QuizRequest = Future<dynamic> Function(String path, dynamic body);

Future<void> downloadQuiz(
  QuizRequest request,
  String path,
  String filename,
) async {
  final bytes = await request(path, null);
  await saveDownload(List<int>.from(bytes), filename);
}

class QuizImport extends StatefulWidget {
  const QuizImport({super.key, required this.request, required this.bank});
  final QuizRequest request;
  final Map bank;
  @override
  State<QuizImport> createState() => _QuizImportState();
}

class _QuizImportState extends State<QuizImport> {
  List<int>? bytes;
  String? name, error;
  Map? result;
  bool busy = false;
  Future<void> run(Future<void> Function() action) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      final data = e is DioException ? e.response?.data : null;
      if (mounted) {
        setState(
          () =>
              error = data is Map && data['detail'] is String ? data['detail'] : 'Could not process this file. Check the template and connection, then retry.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> upload(bool confirm) async {
    if (!confirm) {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx'],
      );
      if (files.isEmpty || !mounted) return;
      result = null;
      name = files.single.name;
      bytes = await files.single.readAsBytes();
      if (bytes!.length > 5000000) {
        error = 'Select a workbook under 5 MB.';
        return;
      }
    }
    final data = await widget.request(
      "/banks/${widget.bank['id']}/import?confirm=$confirm",
      FormData.fromMap({
        'file': MultipartFile.fromBytes(bytes!, filename: name),
      }),
    );
    if (!mounted) return;
    result = data;
    if (data['imported'] == true) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text("${data['count']} questions added")),
      );
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final errors = result?['errors'] as List? ?? [];
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: Text("Import into ${widget.bank['title']}"),
        content: SizedBox(
          width: 540,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Use the Questions sheet. Enter four different options and the letter A, B, C or D for the correct answer. Up to 1,000 rows and 5 MB per upload.',
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.download),
                      label: const Text('Download template'),
                      onPressed: busy
                          ? null
                          : () => run(
                              () => downloadQuiz(
                                widget.request,
                                '/template.xlsx',
                                'quiz-questions.xlsx',
                              ),
                            ),
                    ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.folder_open),
                      label: const Text('Choose Excel file'),
                      onPressed: busy ? null : () => run(() => upload(false)),
                    ),
                  ],
                ),
                if (name != null) Text(name!),
                if (busy) const LinearProgressIndicator(),
                if (error != null)
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                if (errors.isNotEmpty) ...[
                  Text(
                    '${errors.length} issues. No questions added.',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final e in errors) SelectableText(e),
                ] else if (result != null) ...[
                  Text(
                    "${result!['count']} ready to import",
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final q in result!['preview'])
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(q['prompt']),
                      subtitle: Text("Correct · ${q['options'][q['correct']]}"),
                    ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: busy || result == null || errors.isNotEmpty
                ? null
                : () => run(() => upload(true)),
            child: const Text('Confirm import'),
          ),
        ],
      ),
    );
  }
}

class QuizReports extends StatefulWidget {
  const QuizReports({super.key, required this.request});
  final QuizRequest request;
  @override
  State<QuizReports> createState() => _QuizReportsState();
}

class _QuizReportsState extends State<QuizReports> {
  String filter = 'all', search = '';
  int page = 0;
  bool exporting = false;
  late Future<dynamic> data;
  bool get practice => filter == 'practice';
  String get query => practice
      ? 'practice=true'
      : filter == 'all'
      ? ''
      : 'mock=$filter';
  String url(String base) => query.isEmpty ? base : '$base?$query';
  String percent(dynamic n) => '$n%';
  String date(String value) =>
      DateTime.parse(value).toLocal().toString().substring(0, 16);
  @override
  void initState() {
    super.initState();
    load();
  }

  void load() {
    page = 0;
    data = Future.wait([
      widget.request('/reports/mocks', null),
      widget.request(url('/reports'), null),
    ]);
  }

  Future<void> export() async {
    setState(() => exporting = true);
    try {
      await downloadQuiz(
        widget.request,
        url('/reports.xlsx'),
        'quiz-performance.xlsx',
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Download failed. Try again.')),
        );
      }
    } finally {
      if (mounted) setState(() => exporting = false);
    }
  }

  void details(Map student) {
    final attempts = widget.request(
      "/reports?student=${student['student']}${query.isEmpty ? '' : '&$query'}",
      null,
    );
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text("${student['name']} · ${student['roll']}"),
        content: SizedBox(
          width: 540,
          height: 420,
          child: FutureBuilder<dynamic>(
            future: attempts,
            builder: (_, snapshot) {
              if (snapshot.hasError) {
                return const Text('Unable to load attempts.');
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final rows = snapshot.data as List;
              return ListView.separated(
                itemCount: rows.length,
                separatorBuilder: (_, _) => const Divider(),
                itemBuilder: (_, i) {
                  final r = rows[i];
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(r['title']),
                    subtitle: Text(
                      "${r['mode']} · ${date(r['completed_at'])}\n${r['score']} of ${r['size']} correct",
                    ),
                    trailing: Text(percent(r['percent'])),
                  );
                },
              );
            },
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
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<dynamic>(
    future: data,
    builder: (_, snapshot) {
      if (snapshot.hasError) {
        return TextButton(
          onPressed: () => setState(load),
          child: const Text('Could not load results. Retry'),
        );
      }
      if (snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      final mocks = snapshot.data[0] as List;
      final all = snapshot.data[1] as List;
      final rows = all
          .where(
            (s) => "${s['name']} ${s['roll']}".toLowerCase().contains(
              search.toLowerCase().trim(),
            ),
          )
          .toList();
      final total = all.fold<int>(0, (n, s) => n + (s['attempts'] as int));
      final theme = Theme.of(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Student performance', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: filter,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Quiz'),
            items: [
              const DropdownMenuItem(
                value: 'all',
                child: Text('All officer mocks'),
              ),
              const DropdownMenuItem(
                value: 'practice',
                child: Text('Self-practice · unranked'),
              ),
              for (final m in mocks)
                DropdownMenuItem<String>(
                  value: m['id'],
                  child: Text(
                    "${m['title']} · ${date(m['created_at'])}${m['published'] ? '' : ' · withdrawn'}",
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) {
              if (value != null) {
                setState(() {
                  filter = value;
                  search = '';
                  load();
                });
              }
            },
          ),
          const SizedBox(height: 12),
          Text(
            practice
                ? 'Self-practice uses learner-generated questions and is excluded from rankings.'
                : filter == 'all'
                ? 'Rank uses the mean of each student’s best percentages across mocks they attempted. Unattempted mocks are excluded. Ties share a rank.'
                : 'Best percentage determines rank. Ties share a rank. Average includes every submitted attempt.',
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '${all.length} students  •  $total attempts',
                style: theme.textTheme.titleMedium,
              ),
              OutlinedButton.icon(
                onPressed: exporting || all.isEmpty ? null : export,
                icon: const Icon(Icons.download),
                label: Text(
                  exporting ? 'Exporting…' : 'Export all students to Excel',
                ),
              ),
              IconButton(
                onPressed: () => setState(load),
                icon: const Icon(Icons.refresh),
                tooltip: 'Refresh results',
              ),
            ],
          ),
          TextFormField(
            initialValue: search,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search name or roll number',
            ),
            onChanged: (v) => setState(() {
              search = v;
              page = 0;
            }),
          ),
          const SizedBox(height: 12),
          if (rows.isEmpty)
            Text(
              all.isEmpty
                  ? 'No student submissions for this selection.'
                  : 'No matching students.',
            ),
          for (final s in rows.skip(page * 20).take(20))
            Card(
              child: InkWell(
                onTap: () => details(s),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (!practice)
                            Padding(
                              padding: const EdgeInsets.only(right: 12),
                              child: Text(
                                "#${s['rank']}",
                                style: theme.textTheme.titleLarge,
                              ),
                            ),
                          Expanded(
                            child: Text(
                              "${s['name']} · ${s['roll']}",
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          if (!practice)
                            Text(
                              percent(s['ranked_score']),
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: theme.colorScheme.primary,
                              ),
                            ),
                          const Icon(Icons.chevron_right),
                        ],
                      ),
                      Text(
                        "${s['attempts']} attempts${filter == 'all' ? ' across ${s['quizzes']} mocks' : ''}  •  Average ${percent(s['average'])}  •  Best ${percent(s['best'])}  •  Latest ${percent(s['latest'])}",
                      ),
                    ],
                  ),
                ),
              ),
            ),
          Wrap(
            children: [
              if (page > 0)
                TextButton(
                  onPressed: () => setState(() => page--),
                  child: const Text('Previous page'),
                ),
              if ((page + 1) * 20 < rows.length)
                TextButton(
                  onPressed: () => setState(() => page++),
                  child: const Text('Next page'),
                ),
            ],
          ),
        ],
      );
    },
  );
}
