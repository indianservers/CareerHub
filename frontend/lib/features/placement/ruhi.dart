part of '../../main.dart';

class RuhiChatDialog extends StatefulWidget {
  const RuhiChatDialog({super.key});
  @override
  State<RuhiChatDialog> createState() => _RuhiChatDialogState();
}

class _RuhiChatDialogState extends State<RuhiChatDialog> {
  final input = TextEditingController();
  final scroll = ScrollController();
  final messages = <Map<String, dynamic>>[];
  bool busy = false, consent = false;
  String? queryContext;
  String? error;
  @override
  void dispose() {
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  Future<void> send([String? followUp]) async {
    final text = followUp ?? input.text.trim();
    if (text.isEmpty || busy || api.user?['ruhi_access'] != true) return;
    final history = messages
        .map((m) => {'role': m['role'], 'content': m['content']})
        .toList();
    setState(() {
      busy = true;
      error = null;
      messages.add({'role': 'user', 'content': text});
      input.clear();
    });
    try {
      final result = await api.request(
        '/v1/ruhi/chat',
        method: 'POST',
        data: {
          'message': text,
          'history': history.skip(math.max(0, history.length - 8)).toList(),
          'allow_external_processing': consent,
          if (queryContext != null) 'context': queryContext,
        },
      );
      if (!mounted) return;
      setState(() {
        queryContext = result['context'];
        messages.add({
          'role': 'assistant',
          'content': result['reply'],
          'records': result['records'] ?? [],
          'suggestions': result['suggestions'] ?? [],
          'source_api': result['source_api'],
          'query_details': result['query_details'],
          'notice': result['notice'],
          'understanding': result['understanding'],
        });
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = errorText(e);
          input.text = text;
        });
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (scroll.hasClients) scroll.jumpTo(scroll.position.maxScrollExtent);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => api.user?['ruhi_access'] != true
      ? const AlertDialog(title: Text('Placement officer access required.'))
      : Dialog(
          insetPadding: const EdgeInsets.all(12),
          child: SizedBox(
            width: 440,
            height: 620,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const CircleAvatar(
                        child: Icon(Icons.support_agent_rounded),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Ruhi Robo',
                          style: TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '200 commands and expected results',
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => RuhiCommandLibrary(
                            onChoose: (command) {
                              Navigator.pop(context);
                              setState(() => input.text = command);
                            },
                          ),
                        ),
                        icon: const Icon(Icons.menu_book_outlined),
                      ),
                      IconButton(
                        tooltip: 'Clear conversation',
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                messages.clear();
                                queryContext = null;
                                error = null;
                                input.clear();
                              }),
                        icon: const Icon(Icons.delete_outline),
                      ),
                      IconButton(
                        tooltip: 'Close Ruhi',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Your placement assistant · read-only access',
                    style: TextStyle(color: muted),
                  ),
                  const Text(
                    '200 commands and common paraphrases work locally. Enable LLM processing for additional wording and advice.',
                    style: TextStyle(fontSize: 11, color: muted),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: consent,
                    onChanged: busy
                        ? null
                        : (v) => setState(() => consent = v ?? false),
                    title: const Text(
                      'Allow messages to be processed by the configured LLM',
                      style: TextStyle(fontSize: 12),
                    ),
                    subtitle: const Text(
                      'App records stay local. Avoid sharing private details in chat.',
                      style: TextStyle(fontSize: 11),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      controller: scroll,
                      children: [
                        if (messages.isEmpty) ...[
                          const Text(
                            'Hi, I’m Ruhi. I can help with resume preparation and find records you can access.',
                          ),
                          const SizedBox(height: 12),
                          for (final prompt in [
                            'How can I improve my resume?',
                            if (api.can('admin.write'))
                              'Open the resume analyzer',
                            if (api.can('admin.write')) 'Find student named ',
                            'Count all students',
                            'Show saved resume reviews',
                          ])
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: OutlinedButton(
                                onPressed: () =>
                                    setState(() => input.text = prompt),
                                child: Text(prompt),
                              ),
                            ),
                        ],
                        for (final m in messages)
                          Card(
                            color: m['role'] == 'user'
                                ? const Color(0xFFEDF2FF)
                                : Colors.white,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    m['role'] == 'user' ? 'You' : 'Ruhi',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  SelectableText('${m['content']}'),
                                  if (m['understanding']?['command'] != null)
                                    Text(
                                      'Interpreted as: ${m['understanding']['command']}',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: muted,
                                      ),
                                    ),
                                  if (m['source_api'] != null)
                                    Text(
                                      'Source: ${m['source_api']}',
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: muted,
                                      ),
                                    ),
                                  if (m['query_details'] != null)
                                    ExpansionTile(
                                      tilePadding: EdgeInsets.zero,
                                      title: const Text(
                                        'Query details',
                                        style: TextStyle(fontSize: 12),
                                      ),
                                      children: [
                                        SelectableText(
                                          const JsonEncoder.withIndent('  ')
                                              .convert(m['query_details']),
                                        ),
                                      ],
                                    ),
                                  for (final record in m['records'] ?? [])
                                    ListTile(
                                      contentPadding: EdgeInsets.zero,
                                      title: Text('${record['title']}'),
                                      subtitle: Text('${record['detail']}'),
                                      trailing: const Icon(Icons.arrow_forward),
                                      onTap: () {
                                        Navigator.pop(context);
                                        context.go('${record['path']}');
                                      },
                                    ),
                                  if (m['role'] == 'assistant')
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: IconButton(
                                        tooltip: 'Copy answer',
                                        icon: const Icon(
                                          Icons.copy_outlined,
                                          size: 16,
                                        ),
                                        onPressed: () => Clipboard.setData(
                                          ClipboardData(
                                            text: '${m['content']}',
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (identical(m, messages.last))
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        for (final suggestion
                                            in m['suggestions'] ?? [])
                                          ActionChip(
                                            label: Text('$suggestion'),
                                            onPressed: busy
                                                ? null
                                                : () => send('$suggestion'),
                                          ),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                          ),
                        if (busy)
                          const Padding(
                            padding: EdgeInsets.all(12),
                            child: LinearProgressIndicator(),
                          ),
                      ],
                    ),
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        error!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  const Text(
                    'AI advice may need checking. No records are changed.',
                    style: TextStyle(fontSize: 11, color: muted),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: input,
                          maxLength: 2000,
                          minLines: 1,
                          maxLines: 3,
                          enabled: !busy,
                          decoration: const InputDecoration(
                            hintText: 'Ask Ruhi…',
                            counterText: '',
                          ),
                          onSubmitted: (_) => send(),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Send message',
                        onPressed: busy ? null : send,
                        icon: const Icon(Icons.send_rounded),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
}

class RuhiCommandLibrary extends StatefulWidget {
  final void Function(String) onChoose;
  const RuhiCommandLibrary({super.key, required this.onChoose});
  @override
  State<RuhiCommandLibrary> createState() => _RuhiCommandLibraryState();
}

class _RuhiCommandLibraryState extends State<RuhiCommandLibrary> {
  String search = '';
  @override
  Widget build(BuildContext context) => api.user?['ruhi_access'] != true
      ? const AlertDialog(title: Text('Placement officer access required.'))
      : Dialog(
          insetPadding: const EdgeInsets.all(12),
          child: SizedBox(
            width: 800,
            height: 680,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          '200 Ruhi commands',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close commands',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const Text(
                    'Placement officers only · Live API data · Read-only',
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    decoration: const InputDecoration(
                      labelText:
                          'Search commands, categories or expected results',
                    ),
                    onChanged: (value) =>
                        setState(() => search = value.toLowerCase()),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: Remote(
                      path: '/v1/ruhi/commands',
                      builder: (data, _) {
                        final items = (data['items'] as List)
                            .where(
                              (c) =>
                                  '${c['number']} ${c['command']} ${c['category']} ${c['expected_result']}'
                                      .toLowerCase()
                                      .contains(search),
                            )
                            .toList();
                        return ListView.builder(
                          itemCount: items.length,
                          itemBuilder: (_, index) {
                            final c = items[index];
                            return ExpansionTile(
                              title: Text('${c['number']}. ${c['command']}'),
                              subtitle: Text('${c['category']} · ${c['mode']}'),
                              childrenPadding: const EdgeInsets.all(12),
                              children: [
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: SelectableText(
                                    'Expected result: ${c['expected_result']}\nAPI: ${c['api']}\n${c['requires_query'] == true ? 'Replace {query} with your search text.' : 'You can also type command ${c['number']}.'}',
                                  ),
                                ),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: TextButton.icon(
                                    onPressed: () =>
                                        widget.onChoose('${c['command']}'),
                                    icon: const Icon(Icons.chat_bubble_outline),
                                    label: const Text('Use command'),
                                  ),
                                ),
                              ],
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
}

class ResumeAnalyzerPage extends StatefulWidget {
  final String initialSearch;
  final String? documentId;
  const ResumeAnalyzerPage({
    super.key,
    this.initialSearch = '',
    this.documentId,
  });
  @override
  State<ResumeAnalyzerPage> createState() => _ResumeAnalyzerPageState();
}

class _ResumeAnalyzerPageState extends State<ResumeAnalyzerPage> {
  final search = TextEditingController(), job = TextEditingController();
  dynamic data, status;
  Map<String, dynamic>? selected;
  String? error;
  bool loading = true, analyzing = false, consent = false;
  int page = 1;
  @override
  void initState() {
    super.initState();
    search.text = widget.initialSearch;
    if (api.user?['ruhi_access'] == true) load();
  }

  @override
  void dispose() {
    search.dispose();
    job.dispose();
    super.dispose();
  }

  Future<void> load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final results = await Future.wait([
        api.request(
          '/v1/ruhi/resumes',
          query: {'q': search.text.trim(), 'page': page},
        ),
        api.request('/v1/ruhi/status'),
      ]);
      if (mounted) {
        setState(() {
          data = results[0];
          status = results[1];
          if (widget.documentId != null && selected == null) {
            final matches = (data['items'] as List).where(
              (item) => item['document_id'] == widget.documentId,
            );
            if (matches.isNotEmpty) {
              selected = Map<String, dynamic>.from(matches.first);
            }
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> analyze(Map<String, dynamic> item) async {
    if (analyzing || !consent) return;
    setState(() {
      analyzing = true;
      error = null;
      selected = item;
    });
    try {
      final result = await api.request(
        '/v1/ruhi/resumes/${item['document_id']}/analyze',
        method: 'POST',
        data: {
          'job_description': job.text.trim(),
          'allow_external_processing': consent,
        },
      );
      if (mounted) {
        setState(() => selected = {...item, 'analysis': result});
        await load();
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => analyzing = false);
    }
  }

  Widget report() {
    final analysis = selected?['analysis'];
    if (analysis == null) {
      return const Text('Select a saved report or analyze an uploaded resume.');
    }
    final r = analysis['report'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${selected!['name']} · Resume review',
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        ),
        Text(
          'Version ${analysis['document_version']} · ${analysis['model']} · ${analysis['created_at']}',
        ),
        if (analysis['stale'] == true)
          const Text(
            'Resume has changed. Analyze the latest version.',
            style: TextStyle(color: Colors.deepOrange),
          ),
        const SizedBox(height: 12),
        SelectableText('${r['summary']}'),
        const SizedBox(height: 12),
        for (final area in r['areas'])
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(fieldLabel('${area['area']}')),
            subtitle: Text(fieldLabel('${area['status']}')),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SelectableText('${area['feedback']}'),
                    if ('${area['evidence']}'.isNotEmpty)
                      SelectableText(
                        'Resume excerpt: “${area['evidence']}”',
                        style: const TextStyle(color: muted),
                      ),
                  ],
                ),
              ),
            ],
          ),
        for (final key in [
          'strengths',
          'improvements',
          'interview_questions',
          'extracted_skills',
        ]) ...[
          const SizedBox(height: 16),
          Text(
            fieldLabel(key),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          for (final text in r[key])
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SelectableText('• $text'),
            ),
        ],
        const SizedBox(height: 16),
        Text('${analysis['notice']}', style: const TextStyle(color: muted)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (api.user?['ruhi_access'] != true) {
      return const Center(child: Text('Placement officer access required.'));
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 90),
      children: [
        const Text(
          'AI Resume Analyzer',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 8),
        const Text(
          'Ruhi reviews student-uploaded resumes across 14 areas. Students upload PDFs from Profile → Documents → Resume.',
        ),
        const SizedBox(height: 16),
        if (status != null && status['configured'] != true)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'LLM connection needed. Configure RUHI_API_URL, RUHI_API_KEY and RUHI_MODEL on the server. Uploaded resumes and saved reports remain available.',
              ),
            ),
          ),
        TextField(
          controller: job,
          minLines: 2,
          maxLines: 5,
          maxLength: 12000,
          enabled: !analyzing,
          decoration: const InputDecoration(
            labelText: 'Company job description (optional)',
            hintText: 'Add the role requirements for contextual feedback',
          ),
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: consent,
          onChanged: analyzing
              ? null
              : (v) => setState(() => consent = v ?? false),
          title: const Text(
            'Allow this resume and job description to be sent to the configured LLM for review',
          ),
          subtitle: const Text(
            'Resume text may contain personal details. Findings are suggestions for officer review.',
          ),
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: search,
                maxLength: 100,
                onSubmitted: (_) {
                  page = 1;
                  load();
                },
                decoration: const InputDecoration(
                  labelText: 'Search student name',
                  counterText: '',
                ),
              ),
            ),
            IconButton(
              tooltip: 'Search resumes',
              onPressed: loading || analyzing
                  ? null
                  : () {
                      page = 1;
                      load();
                    },
              icon: const Icon(Icons.search),
            ),
          ],
        ),
        if (error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(error!, style: const TextStyle(color: Colors.red)),
          ),
        if (loading || analyzing) const LinearProgressIndicator(),
        if (data != null) ...[
          const SizedBox(height: 12),
          Text('${data['total']} uploaded resumes'),
          if ((data['items'] as List).isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No uploaded resumes match this search.'),
            ),
          for (final raw in data['items'])
            Builder(
              builder: (_) {
                final item = Map<String, dynamic>.from(raw);
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${item['name']}',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          '${item['filename']} · version ${item['document_version']}',
                        ),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton(
                              onPressed: () =>
                                  context.go('/students/${item['student_id']}'),
                              child: const Text('Student profile'),
                            ),
                            if (item['analysis'] != null)
                              TextButton(
                                onPressed: () =>
                                    setState(() => selected = item),
                                child: Text(
                                  item['analysis']['stale'] == true
                                      ? 'View outdated report'
                                      : 'View report',
                                ),
                              ),
                            FilledButton.tonalIcon(
                              onPressed:
                                  analyzing ||
                                      !consent ||
                                      status?['configured'] != true
                                  ? null
                                  : () => analyze(item),
                              icon: const Icon(Icons.auto_awesome),
                              label: const Text('Analyze resume'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          Row(
            children: [
              TextButton(
                onPressed: page > 1 && !loading && !analyzing
                    ? () {
                        page--;
                        load();
                      }
                    : null,
                child: const Text('Previous'),
              ),
              Text('Page $page'),
              TextButton(
                onPressed:
                    page * 20 < (data['total'] as num) && !loading && !analyzing
                    ? () {
                        page++;
                        load();
                      }
                    : null,
                child: const Text('Next'),
              ),
            ],
          ),
        ],
        const Divider(height: 32),
        report(),
      ],
    );
  }
}
