part of '../../main.dart';

const chatRoot = '/auth/messaging';
const chatGreen = Color(0xFF008B45);
const chatPale = Color(0xFFE8F7ED);

class CommunicationWorkspace extends StatefulWidget {
  const CommunicationWorkspace({super.key});
  @override
  State<CommunicationWorkspace> createState() => _CommunicationWorkspaceState();
}

class _CommunicationWorkspaceState extends State<CommunicationWorkspace> {
  final message = TextEditingController(), search = TextEditingController();
  final drafts = <String, Map<String, dynamic>>{};
  List<dynamic> threads = [], attachments = [];
  Map<String, dynamic>? selected;
  String? selectedId, failure, requestKey;
  String audience = 'all', template = 'Custom message';
  bool broadcasts = false, loading = true, busy = false, refreshing = false;
  int pane = 0;
  bool conversationVisible = false;
  DateTime? scheduled;
  Timer? poll;
  bool get isStaff => api.can('companies.read');
  bool get canWrite => api.can('companies.write') || api.can('self.write');
  bool get canSend =>
      selected != null && selected!['can_send'] == true && canWrite;
  static const reminders = <String, String>{
    'Custom message': '',
    'Interview reminder': 'Your interview is coming up. Please check the placement portal for the confirmed date, venue and required documents. Reply here if you need help.',
    'Drive invitation': 'A new campus recruitment drive is available. Please review the eligibility and application deadline in your placement portal.',
    'Document request': 'Please upload the required documents in your secure placement portal and confirm here when completed.',
    'Offer update': 'An offer update is available in your secure placement portal. Please review the details and respond before the deadline.',
  };
  @override
  void initState() {
    super.initState();
    load();
    poll = Timer.periodic(const Duration(seconds: 12), (_) {
      if (!busy) load();
    });
  }

  @override
  void dispose() {
    poll?.cancel();
    message.dispose();
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (refreshing) return;
    refreshing = true;
    final id = selectedId;
    try {
      final results = await Future.wait([
        api.request('$chatRoot/conversations'),
        if (id != null) api.request('$chatRoot/conversations/$id'),
      ]);
      if (!mounted) return;
      setState(() {
        threads = results[0]['items'] as List;
        failure = null;
        loading = false;
        if (id != null && selectedId == id) {
          final detail = Map<String, dynamic>.from(results[1]);
          final old = selected?['messages'] as List? ?? [];
          final byId = {
            for (final row in [...old, ...detail['messages']]) row['id']: row,
          };
          detail['messages'] = byId.values.toList()
            ..sort(
              (a, b) => '${a['published_at'] ?? a['created_at']}:${a['id']}'
                  .compareTo(
                    '${b['published_at'] ?? b['created_at']}:${b['id']}',
                  ),
            );
          if (old.length > 50) detail['next_before'] = selected?['next_before'];
          selected = detail;
        }
      });
      if (id != null && id == selectedId && conversationVisible) {
        final available =
            (selected!['messages'] as List)
                .where((m) => m['status'] == 'available')
                .toList()
              ..sort(
                (a, b) =>
                    '${a['published_at']}'.compareTo('${b['published_at']}'),
              );
        if (available.isNotEmpty) {
          await api.request(
            '$chatRoot/conversations/$id/read',
            method: 'POST',
            data: {'message_id': available.last['id']},
          );
          if (mounted && id == selectedId) {
            setState(() {
              for (final t in threads) {
                if (t['id'] == id) t['unread'] = 0;
              }
            });
          }
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          failure = errorText(e);
          loading = false;
          if (e is DioException &&
              {403, 404}.contains(e.response?.statusCode) &&
              selectedId == id) {
            selected = null;
            selectedId = null;
            drafts.remove(id);
            message.clear();
            attachments = [];
            scheduled = null;
          }
        });
      }
    } finally {
      refreshing = false;
    }
  }

  Future<void> selectThread(String id) async {
    if (busy) return;
    if (selectedId != null) {
      drafts[selectedId!] = {
        'body': message.text,
        'attachments': List.of(attachments),
        'scheduled': scheduled,
        'requestKey': requestKey,
      };
    }
    final draft = drafts[id];
    setState(() {
      selectedId = id;
      selected = null;
      pane = 1;
      requestKey = draft?['requestKey'] as String?;
      message.text = draft?['body'] as String? ?? '';
      attachments = List.of(draft?['attachments'] as List? ?? []);
      scheduled = draft?['scheduled'] as DateTime?;
    });
    while (refreshing && mounted) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    if (mounted) await load();
  }

  Future<void> createThread({bool broadcast = false}) async {
    final id = await showDialog<String>(
      context: context,
      builder: (_) =>
          _NewPlacementChat(isStaff: isStaff, initialBroadcast: broadcast),
    );
    if (id != null && mounted) {
      setState(() {
        broadcasts = broadcast;
        audience = 'all';
      });
      await selectThread(id);
    }
  }

  Future<void> attach() async {
    if (!canSend || busy || attachments.length >= 5) return;
    final id = selectedId!;
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'png', 'jpg', 'jpeg', 'txt'],
    );
    if (picked.isEmpty || !mounted || selectedId != id) return;
    final file = picked.single;
    final size = await file.length();
    if (!mounted || selectedId != id) return;
    if (size == null || size > 10 * 1024 * 1024 || size == 0) {
      toast(context, 'Choose a non-empty file up to 10 MB.');
      return;
    }
    setState(() => busy = true);
    try {
      final result = await api.request(
        '$chatRoot/conversations/$id/attachments',
        method: 'POST',
        data: FormData.fromMap({
          'file': MultipartFile.fromBytes(
            await file.readAsBytes(),
            filename: file.name,
          ),
        }),
      );
      if (mounted && selectedId == id) {
        setState(() {
          attachments.add(result);
          requestKey = null;
        });
      }
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String dateLabel(dynamic value) {
    final d = DateTime.tryParse('$value')?.toLocal();
    return d == null
        ? ''
        : '${d.day}/${d.month}/${d.year} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  }

  Future<void> chooseSchedule() async {
    final day = await showDatePicker(
      context: context,
      initialDate: scheduled ?? DateTime.now(),
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(
        scheduled ?? DateTime.now().add(const Duration(hours: 1)),
      ),
    );
    if (time == null || !mounted) return;
    final value = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
    if (!value.isAfter(DateTime.now())) {
      toast(context, 'Choose a future delivery time.');
      return;
    }
    setState(() {
      scheduled = value;
      requestKey = null;
    });
  }

  Future<void> send({bool review = false}) async {
    if (!canSend ||
        busy ||
        message.text.trim().isEmpty && attachments.isEmpty) {
      return;
    }
    if (scheduled != null && !scheduled!.isAfter(DateTime.now())) {
      toast(context, 'Update the scheduled time.');
      return;
    }
    final id = selectedId!, body = message.text.trim();
    final files = List.of(attachments), deliveryTime = scheduled;
    if (review || selected!['kind'] == 'broadcast' || scheduled != null) {
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(
            deliveryTime == null
                ? 'Review portal message'
                : 'Review scheduled reminder',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${selected!['title']} · ${(selected!['members'] as List).length - 1} recipients',
                ),
                const SizedBox(height: 12),
                Text(body),
                for (final f in files) Text('Attachment: ${f['filename']}'),
                const SizedBox(height: 12),
                Text(
                  deliveryTime == null
                      ? 'Publish in the placement portal now.'
                      : 'Publish ${dateLabel(deliveryTime.toIso8601String())} (device timezone).',
                ),
                if (selected!['kind'] == 'hr')
                  const Text(
                    'This is a private TPO note. Use Open WhatsApp to contact the recruiter.',
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(
                deliveryTime == null ? 'Send to portal' : 'Schedule reminder',
              ),
            ),
          ],
        ),
      );
      if (approved != true || !mounted || id != selectedId) return;
    }
    setState(() => busy = true);
    requestKey ??=
        'chat-${DateTime.now().microsecondsSinceEpoch}-${math.Random.secure().nextInt(1 << 30)}';
    try {
      await api.request(
        '$chatRoot/conversations/$id/messages',
        method: 'POST',
        data: {
          'body': body,
          'attachment_ids': files.map((f) => f['id']).toList(),
          'request_key': requestKey,
          if (deliveryTime != null)
            'scheduled_at': deliveryTime.toUtc().toIso8601String(),
        },
      );
      if (!mounted) return;
      setState(() {
        message.clear();
        attachments = [];
        scheduled = null;
        requestKey = null;
        template = 'Custom message';
        drafts.remove(id);
      });
      await load();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> download(dynamic f) async {
    try {
      final bytes = await api.request(
        '$chatRoot/conversations/$selectedId/attachments/${f['id']}',
        responseType: ResponseType.bytes,
      );
      await saveDownload(List<int>.from(bytes), '${f['filename']}');
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> cancelMessage(dynamic row) async {
    try {
      await api.request(
        '$chatRoot/conversations/$selectedId/messages/${row['id']}/cancel',
        method: 'POST',
        data: {},
      );
      await load();
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> older() async {
    final id = selectedId;
    try {
      final data = await api.request(
        '$chatRoot/conversations/$id',
        query: {'before': selected!['next_before']},
      );
      if (!mounted || selectedId != id) return;
      setState(() {
        selected!['messages'] = [...data['messages'], ...selected!['messages']];
        selected!['next_before'] = data['next_before'];
      });
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Future<void> externalBroadcast() async {
    try {
      final templates = await api.request('$communicationRoot/templates');
      if (mounted) await composeStudentMessage(context, templates);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  Widget surface(Widget child) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: Color(0xFFE1EAE5)),
    ),
    clipBehavior: Clip.antiAlias,
    child: child,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final wide = c.maxWidth >= 1260, desktop = c.maxWidth >= 800;
      conversationVisible = desktop || pane == 1;
      return Theme(
        data: Theme.of(context).copyWith(
          colorScheme: Theme.of(context).colorScheme
              .copyWith(primary: chatGreen, primaryContainer: chatPale),
          textTheme: Theme.of(context).textTheme
              .apply(fontFamily: 'CampusForm'),
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              backgroundColor: chatGreen,
              foregroundColor: Colors.white,
            ),
          ),
          outlinedButtonTheme: OutlinedButtonThemeData(
            style: OutlinedButton.styleFrom(
              foregroundColor: chatGreen,
              side: const BorderSide(color: Color(0xFFB8DEC8)),
            ),
          ),
          textButtonTheme: TextButtonThemeData(
            style: TextButton.styleFrom(foregroundColor: chatGreen),
          ),
          chipTheme: Theme.of(context).chipTheme
              .copyWith(selectedColor: chatPale, checkmarkColor: chatGreen),
          segmentedButtonTheme: SegmentedButtonThemeData(
            style: ButtonStyle(
              foregroundColor: WidgetStateProperty.all(chatGreen),
              backgroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.selected)
                    ? chatPale
                    : Colors.white,
              ),
            ),
          ),
        ),
        child: Padding(
          padding: EdgeInsets.all(desktop ? 16 : 8),
          child: Column(
            children: [
              Row(
                children: [
                  const CircleAvatar(
                    backgroundColor: chatPale,
                    child: Icon(Icons.forum_outlined, color: chatGreen),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Placement Communication',
                          style: TextStyle(
                            fontSize: desktop ? 24 : 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const Text(
                          'Students, TPO teams & recruiter contacts',
                          style: TextStyle(fontSize: 12, color: muted),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh conversations',
                    onPressed: busy ? null : load,
                    icon: const Icon(Icons.refresh),
                  ),
                  if (isStaff)
                    IconButton(
                      tooltip: 'Templates & delivery history',
                      onPressed: () => context.go('/communications/manage'),
                      icon: const Icon(Icons.settings_outlined),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (failure != null)
                MaterialBanner(
                  content: Text(failure!),
                  actions: [
                    TextButton(onPressed: load, child: const Text('Retry')),
                  ],
                ),
              if (!desktop)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final entry in {
                        0: 'Inbox',
                        1: 'Chat',
                        2: 'Studio',
                      }.entries)
                        ChoiceChip(
                          label: Text(entry.value),
                          selected: pane == entry.key,
                          onSelected: (_) => setState(() => pane = entry.key),
                        ),
                    ],
                  ),
                ),
              Expanded(
                child: desktop
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SizedBox(width: 285, child: inbox()),
                          const SizedBox(width: 12),
                          Expanded(child: conversationPane()),
                          if (wide) ...[
                            const SizedBox(width: 12),
                            SizedBox(width: 340, child: studio()),
                          ],
                        ],
                      )
                    : pane == 0
                    ? inbox()
                    : pane == 1
                    ? conversationPane()
                    : studio(),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget inbox() {
    final filtered = threads
        .where(
          (r) =>
              (broadcasts
                  ? r['kind'] == 'broadcast'
                  : r['kind'] != 'broadcast') &&
              (audience == 'all' || r['kind'] == audience) &&
              '${r['title']}'.toLowerCase().contains(search.text.toLowerCase()),
        )
        .toList();
    return surface(
      Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: false,
                  label: Text('Chats'),
                  icon: Icon(Icons.chat_bubble_outline, size: 16),
                ),
                ButtonSegment(
                  value: true,
                  label: Text('Broadcasts'),
                  icon: Icon(Icons.campaign_outlined, size: 16),
                ),
              ],
              selected: {broadcasts},
              onSelectionChanged: (v) => setState(() {
                broadcasts = v.first;
                audience = 'all';
              }),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: TextField(
              controller: search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search conversations',
                isDense: true,
              ),
            ),
          ),
          if (!broadcasts)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: [
                  for (final e in {
                    'all': 'All',
                    'student': 'Students',
                    if (isStaff) 'hr': 'HR',
                    'tpo': 'TPO',
                  }.entries)
                    ChoiceChip(
                      label: Text(e.value),
                      selected: audience == e.key,
                      onSelected: (_) => setState(() => audience = e.key),
                    ),
                ],
              ),
            ),
          if (canWrite)
            Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: busy
                      ? null
                      : () => createThread(broadcast: broadcasts && isStaff),
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(
                    broadcasts && isStaff
                        ? 'New portal broadcast'
                        : 'New conversation',
                  ),
                ),
              ),
            ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : filtered.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'No conversations yet. Start a chat with your placement team.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) =>
                        const Divider(height: 1, indent: 16, endIndent: 16),
                    itemBuilder: (_, i) {
                      final r = filtered[i];
                      return ListTile(
                        selected: r['id'] == selectedId,
                        selectedTileColor: chatPale,
                        onTap: busy ? null : () => selectThread('${r['id']}'),
                        leading: CircleAvatar(
                          backgroundColor: chatPale,
                          foregroundColor: chatGreen,
                          child: Icon(
                            r['kind'] == 'hr'
                                ? Icons.business_center_outlined
                                : r['kind'] == 'broadcast'
                                ? Icons.campaign_outlined
                                : Icons.groups_outlined,
                          ),
                        ),
                        title: Text(
                          '${r['title']}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          '${r['preview']}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: (r['unread'] as num? ?? 0) > 0
                            ? Badge(
                                label: Text('${r['unread']}'),
                                backgroundColor: chatGreen,
                              )
                            : null,
                      );
                    },
                  ),
          ),
          if (isStaff && canWrite)
            Padding(
              padding: const EdgeInsets.all(12),
              child: OutlinedButton.icon(
                onPressed: externalBroadcast,
                icon: const Icon(Icons.send_to_mobile_outlined),
                label: const Text('WhatsApp / email broadcast'),
              ),
            ),
        ],
      ),
    );
  }

  Widget conversationPane() {
    if (selected == null) {
      return surface(
        Center(
          child: selectedId != null && failure == null
              ? const CircularProgressIndicator()
              : const Padding(
                  padding: EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.forum_outlined, size: 64, color: chatGreen),
                      SizedBox(height: 16),
                      Text(
                        'Your placement conversations',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Select a conversation to share updates, documents and reminders.',
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
        ),
      );
    }
    final rows = (selected!['messages'] as List).reversed.toList();
    final hr = selected!['kind'] == 'hr';
    return surface(
      Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const CircleAvatar(
                  backgroundColor: chatPale,
                  child: Icon(Icons.groups_outlined, color: chatGreen),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${selected!['title']}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        '${selected!['member_count'] ?? (selected!['members'] as List).length} members · ${hr
                            ? 'Recruiter coordination'
                            : selected!['kind'] == 'broadcast'
                            ? 'Portal broadcast'
                            : 'Portal chat'}',
                        style: const TextStyle(fontSize: 12, color: muted),
                      ),
                    ],
                  ),
                ),
                if (canSend)
                  IconButton(
                    tooltip: 'Open reminder studio',
                    onPressed: () {
                      showModalBottomSheet(
                        context: context,
                        isScrollControlled: true,
                        builder: (_) => StatefulBuilder(
                          builder: (context, update) => SizedBox(
                            height: MediaQuery.sizeOf(context).height * .85,
                            child: studio(
                              onUpdate: () {
                                if (context.mounted) update(() {});
                              },
                            ),
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.tune),
                  ),
              ],
            ),
          ),
          if (hr)
            Container(
              width: double.infinity,
              color: chatPale,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  const Text(
                    'Private TPO notes. Recruiter replies stay in WhatsApp.',
                    style: TextStyle(fontSize: 12),
                  ),
                  TextButton.icon(
                    onPressed: () async {
                      final number =
                          '${selected!['contact']?['whatsapp_number'] ?? ''}'
                              .replaceAll(RegExp(r'[^0-9]'), '');
                      if (number.length < 8 || number.length > 15) {
                        toast(
                          context,
                          'Add an international WhatsApp number to this HR contact in CRM.',
                        );
                        return;
                      }
                      try {
                        await openCrmLink('https://wa.me/$number');
                      } catch (e) {
                        if (mounted) toast(context, errorText(e));
                      }
                    },
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('Open WhatsApp'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: Container(
              color: const Color(0xFFF3EEE7),
              child: rows.isEmpty
                  ? const Center(
                      child: Text(
                        'Start the conversation with a placement update.',
                      ),
                    )
                  : ListView.builder(
                      reverse: true,
                      padding: const EdgeInsets.all(16),
                      itemCount:
                          rows.length +
                          (selected!['next_before'] != null ? 1 : 0),
                      itemBuilder: (_, i) {
                        if (i == rows.length) {
                          return TextButton(
                            onPressed: older,
                            child: const Text('Load earlier messages'),
                          );
                        }
                        return bubble(rows[i]);
                      },
                    ),
            ),
          ),
          if (attachments.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Wrap(
                spacing: 4,
                children: [
                  for (final f in attachments)
                    InputChip(
                      label: Text('${f['filename']}'),
                      onDeleted: busy
                          ? null
                          : () => setState(() {
                              attachments.remove(f);
                              requestKey = null;
                            }),
                    ),
                ],
              ),
            ),
          if (scheduled != null)
            ListTile(
              dense: true,
              leading: const Icon(Icons.schedule, color: chatGreen),
              title: Text(
                'Scheduled: ${dateLabel(scheduled!.toIso8601String())}',
              ),
              trailing: IconButton(
                tooltip: 'Send now instead',
                onPressed: busy
                    ? null
                    : () => setState(() {
                        scheduled = null;
                        requestKey = null;
                      }),
                icon: const Icon(Icons.close),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: canSend
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      IconButton(
                        tooltip: 'Attach PDF, image or text (10 MB)',
                        onPressed: busy ? null : attach,
                        icon: const Icon(Icons.attach_file),
                      ),
                      Expanded(
                        child: TextField(
                          controller: message,
                          enabled: !busy,
                          minLines: 1,
                          maxLines: 5,
                          onChanged: (_) => setState(() => requestKey = null),
                          decoration: InputDecoration(
                            hintText: hr
                                ? 'Write a private TPO note…'
                                : 'Type a message…',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        tooltip: scheduled == null
                            ? 'Send portal message'
                            : 'Schedule reminder',
                        onPressed: busy ? null : () => send(),
                        icon: busy
                            ? const SizedBox(
                                height: 18,
                                width: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                scheduled == null
                                    ? Icons.send
                                    : Icons.schedule_send,
                              ),
                      ),
                    ],
                  )
                : const Text(
                    'Broadcast updates are posted by the placement team.',
                  ),
          ),
        ],
      ),
    );
  }

  Widget bubble(dynamic row) {
    final own = row['sender_id'] == api.user?['id'];
    final status = '${row['status']}';
    return Align(
      alignment: own ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 500),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: own ? const Color(0xFFDFF5D6) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: status == 'scheduled' ? Border.all(color: chatGreen) : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              own ? 'You' : '${row['sender_name']}',
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12,
                color: chatGreen,
              ),
            ),
            if ('${row['body']}'.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: SelectableText('${row['body']}'),
              ),
            for (final f in row['attachments'])
              OutlinedButton.icon(
                onPressed: () => download(f),
                icon: const Icon(Icons.description_outlined),
                label: Text(
                  '${f['filename']}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            Wrap(
              spacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  status == 'scheduled'
                      ? 'Scheduled ${dateLabel(row['scheduled_at'])}'
                      : '${dateLabel(row['published_at'] ?? row['created_at'])} · ${fieldLabel(status)}',
                  style: const TextStyle(fontSize: 10, color: muted),
                ),
                if (own && status == 'available')
                  Icon(
                    (row['read_count'] as num? ?? 0) > 0
                        ? Icons.done_all
                        : Icons.done,
                    size: 16,
                    color: (row['read_count'] as num? ?? 0) > 0
                        ? const Color(0xFF168BBC)
                        : muted,
                  ),
                if (own && status == 'scheduled')
                  TextButton(
                    onPressed: () => cancelMessage(row),
                    child: const Text('Cancel reminder'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget studio({VoidCallback? onUpdate}) => surface(
    SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.campaign_outlined, color: chatGreen),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Reminder studio',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 21),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Plan clear, timely placement updates.',
            style: TextStyle(color: muted, fontSize: 12),
          ),
          const SizedBox(height: 20),
          const Text(
            'AUDIENCE',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: muted,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            selected?['title'] ?? 'Select a conversation',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          if (selected != null)
            Text(
              '${(selected!['members'] as List).length - 1} recipients · ${selected!['kind'] == 'hr' ? 'Private TPO notes' : 'In-app delivery'}',
              style: const TextStyle(fontSize: 12, color: muted),
            ),
          const SizedBox(height: 18),
          DropdownButtonFormField<String>(
            key: ValueKey(template),
            initialValue: template,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Message template'),
            items: reminders.keys
                .map((k) => DropdownMenuItem(value: k, child: Text(k)))
                .toList(),
            onChanged: !canSend || busy
                ? null
                : (v) {
                    setState(() {
                      template = v!;
                      if (v != 'Custom message') message.text = reminders[v]!;
                      requestKey = null;
                    });
                    onUpdate?.call();
                  },
          ),
          const SizedBox(height: 14),
          TextField(
            controller: message,
            enabled: canSend && !busy,
            maxLines: 6,
            onChanged: (_) {
              setState(() => requestKey = null);
              onUpdate?.call();
            },
            decoration: const InputDecoration(
              labelText: 'Message',
              alignLabelWithHint: true,
              hintText: 'Write your placement update…',
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 4,
            children: [
              OutlinedButton.icon(
                onPressed: canSend && !busy
                    ? () async {
                        await attach();
                        onUpdate?.call();
                      }
                    : null,
                icon: const Icon(Icons.attach_file, size: 18),
                label: Text('Attachments (${attachments.length}/5)'),
              ),
              for (final f in attachments)
                InputChip(
                  label: Text('${f['filename']}'),
                  onDeleted: busy
                      ? null
                      : () {
                          setState(() {
                            attachments.remove(f);
                            requestKey = null;
                          });
                          onUpdate?.call();
                        },
                ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            'MESSAGE PREVIEW',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: muted,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF3EEE7),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFDFF5D6),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                message.text.isEmpty
                    ? 'Your message preview appears here.'
                    : message.text,
              ),
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: canSend && !busy
                ? () async {
                    await chooseSchedule();
                    onUpdate?.call();
                  }
                : null,
            icon: const Icon(Icons.schedule),
            label: Text(
              scheduled == null
                  ? 'Schedule reminder'
                  : dateLabel(scheduled!.toIso8601String()),
            ),
          ),
          if (scheduled != null)
            TextButton(
              onPressed: busy
                  ? null
                  : () {
                      setState(() {
                        scheduled = null;
                        requestKey = null;
                      });
                      onUpdate?.call();
                    },
              child: const Text('Send now instead'),
            ),
          const Text(
            'Times use your device timezone. Scheduled messages appear in the portal when due.',
            style: TextStyle(fontSize: 11, color: muted),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: canSend && !busy
                ? () async {
                    await send(review: true);
                    onUpdate?.call();
                  }
                : null,
            icon: const Icon(Icons.send_outlined),
            label: Text(busy ? 'Saving…' : 'Review & Send'),
          ),
          if (isStaff && canWrite) ...[
            const Divider(height: 32),
            const Text(
              'WhatsApp & email',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            const Text(
              'Use approved templates and opted-in student audiences. Provider delivery is tracked separately from portal chats.',
              style: TextStyle(fontSize: 12, color: muted),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: externalBroadcast,
              child: const Text('Compose provider broadcast'),
            ),
          ],
        ],
      ),
    ),
  );
}

class _NewPlacementChat extends StatefulWidget {
  final bool isStaff, initialBroadcast;
  const _NewPlacementChat({
    required this.isStaff,
    required this.initialBroadcast,
  });
  @override
  State<_NewPlacementChat> createState() => _NewPlacementChatState();
}

class _NewPlacementChatState extends State<_NewPlacementChat> {
  final title = TextEditingController(), query = TextEditingController();
  final selectedUsers = <String, String>{};
  List<dynamic> users = [], contacts = [];
  late String kind = widget.initialBroadcast ? 'broadcast' : 'student';
  String? contactId, error;
  bool loading = true, saving = false;
  int generation = 0;
  Timer? debounce;
  @override
  void initState() {
    super.initState();
    find();
  }

  @override
  void dispose() {
    debounce?.cancel();
    title.dispose();
    query.dispose();
    super.dispose();
  }

  Future<void> find() async {
    final revision = ++generation;
    try {
      final data = await api.request(
        '$chatRoot/directory',
        query: {'q': query.text},
      );
      if (mounted && revision == generation) {
        setState(() {
          users = data['users'];
          contacts = data['contacts'];
          loading = false;
          error = null;
        });
      }
    } catch (e) {
      if (mounted && revision == generation) {
        setState(() {
          error = errorText(e);
          loading = false;
        });
      }
    }
  }

  Future<void> create() async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final data = await api.request(
        '$chatRoot/conversations',
        method: 'POST',
        data: {
          'title': title.text.trim(),
          'kind': kind,
          'user_ids': selectedUsers.keys.toList(),
          if (kind == 'hr') 'contact_id': contactId,
        },
      );
      if (mounted) Navigator.pop(context, '${data['id']}');
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = users
        .where((u) => kind != 'tpo' && kind != 'hr' || u['kind'] == 'tpo')
        .toList();
    return AlertDialog(
      title: Text(
        kind == 'broadcast' ? 'New portal broadcast' : 'New conversation',
      ),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.isStaff)
                DropdownButtonFormField<String>(
                  initialValue: kind,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Audience type'),
                  items: const [
                    DropdownMenuItem(
                      value: 'student',
                      child: Text('Students & placement team'),
                    ),
                    DropdownMenuItem(value: 'tpo', child: Text('TPO team')),
                    DropdownMenuItem(
                      value: 'hr',
                      child: Text('HR contact coordination'),
                    ),
                    DropdownMenuItem(
                      value: 'broadcast',
                      child: Text(
                        'Portal broadcast (up to 200 recipients)',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  onChanged: saving
                      ? null
                      : (v) => setState(() {
                          kind = v!;
                          selectedUsers.clear();
                          contactId = null;
                        }),
                ),
              const SizedBox(height: 12),
              TextField(
                controller: title,
                enabled: !saving,
                maxLength: 160,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Conversation title',
                ),
              ),
              TextField(
                controller: query,
                enabled: !saving,
                decoration: const InputDecoration(
                  labelText: 'Find a person by name',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (_) {
                  debounce?.cancel();
                  debounce = Timer(const Duration(milliseconds: 300), find);
                },
              ),
              const SizedBox(height: 8),
              Text(
                '${selectedUsers.length} selected · Search to find more people',
                style: const TextStyle(fontSize: 12, color: muted),
              ),
              if (selectedUsers.isNotEmpty)
                Wrap(
                  spacing: 4,
                  children: [
                    for (final e in selectedUsers.entries)
                      InputChip(
                        label: Text(e.value),
                        onDeleted: saving
                            ? null
                            : () => setState(() => selectedUsers.remove(e.key)),
                      ),
                  ],
                ),
              if (loading) const LinearProgressIndicator(),
              if (error != null)
                Text(error!, style: const TextStyle(color: Colors.red)),
              if (kind == 'hr') ...[
                const Text(
                  'Recruiter contact (notes stay private to the TPO team)',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                for (final c in contacts)
                  ListTile(
                    dense: true,
                    selected: contactId == c['id'],
                    leading: Icon(
                      contactId == c['id']
                          ? Icons.radio_button_checked
                          : Icons.radio_button_off,
                    ),
                    title: Text('${c['name']}'),
                    subtitle: Text('${c['designation'] ?? 'HR recruiter'}'),
                    onTap: saving
                        ? null
                        : () => setState(() => contactId = '${c['id']}'),
                  ),
                if (contacts.isEmpty)
                  const Text(
                    'No recruiter contacts match. Add HR contacts in Company CRM.',
                  ),
                const Divider(),
                const Text('Include TPO colleagues (optional)'),
              ],
              SizedBox(
                height: 220,
                child: shown.isEmpty
                    ? const Center(child: Text('No matching portal accounts.'))
                    : ListView.builder(
                        itemCount: shown.length,
                        itemBuilder: (_, i) {
                          final u = shown[i];
                          return CheckboxListTile(
                            dense: true,
                            title: Text('${u['name']}'),
                            subtitle: Text(
                              u['kind'] == 'tpo' ? 'Placement team' : 'Student',
                            ),
                            value: selectedUsers.containsKey(u['id']),
                            onChanged: saving
                                ? null
                                : (v) => setState(() {
                                    if (v == true) {
                                      if (!widget.isStaff) {
                                        selectedUsers.clear();
                                      }
                                      if (selectedUsers.length < 200) {
                                        selectedUsers['${u['id']}'] =
                                            '${u['name']}';
                                      }
                                    } else {
                                      selectedUsers.remove(u['id']);
                                    }
                                  }),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed:
              saving ||
                  title.text.trim().isEmpty ||
                  (kind == 'hr' ? contactId == null : selectedUsers.isEmpty)
              ? null
              : create,
          child: Text(saving ? 'Creating…' : 'Create conversation'),
        ),
      ],
    );
  }
}
