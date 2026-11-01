part of '../../main.dart';

Future<DateTime?> calendarPickWall(BuildContext context, DateTime value) async {
  final day = await showDatePicker(
    context: context,
    initialDate: value,
    firstDate: DateTime(2020),
    lastDate: DateTime(2040),
  );
  if (day == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(value),
  );
  return time == null
      ? null
      : DateTime.utc(day.year, day.month, day.day, time.hour, time.minute);
}

class CalendarRemoteChoice extends StatefulWidget {
  final String label, path;
  final String? value, collection;
  final ValueChanged<String?> onChanged;
  const CalendarRemoteChoice({
    super.key,
    required this.label,
    required this.path,
    required this.onChanged,
    this.value,
    this.collection,
  });
  @override
  State<CalendarRemoteChoice> createState() => _CalendarRemoteChoiceState();
}

class _CalendarRemoteChoiceState extends State<CalendarRemoteChoice> {
  String? caption;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: () async {
      final row = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (_) => _CalendarChoiceDialog(
          path: widget.path,
          label: widget.label,
          collection: widget.collection,
        ),
      );
      if (row != null && mounted) {
        setState(
          () => caption =
              row['name'] ?? row['full_name'] ?? row['title'] ?? row['id'],
        );
        widget.onChanged(row['id']);
      }
    },
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: widget.label,
        suffixIcon: const Icon(Icons.search),
      ),
      child: Text(
        widget.value == null || widget.value!.isEmpty
            ? 'Choose ${widget.label.toLowerCase()}'
            : caption ??
                  'Selected · ${widget.value!.substring(0, math.min(8, widget.value!.length))}',
      ),
    ),
  );
}

class _CalendarChoiceDialog extends StatefulWidget {
  final String path, label;
  final String? collection;
  const _CalendarChoiceDialog({
    required this.path,
    required this.label,
    this.collection,
  });
  @override
  State<_CalendarChoiceDialog> createState() => _CalendarChoiceDialogState();
}

class _CalendarChoiceDialogState extends State<_CalendarChoiceDialog> {
  List<Map<String, dynamic>> rows = [];
  String query = '', error = '';
  int page = 1, total = 0, generation = 0;
  bool busy = true;
  Timer? debounce;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    debounce?.cancel();
    generation++;
    super.dispose();
  }

  Future<void> load({bool more = false}) async {
    final g = ++generation;
    setState(() => busy = true);
    try {
      final uri = Uri.parse(widget.path);
      final path = widget.collection != null
          ? widget.path
          : uri
                .replace(
                  queryParameters: {
                    ...uri.queryParameters,
                    'q': query,
                    'page': '$page',
                    'size': '100',
                  },
                )
                .toString();
      final data = await api.request(path);
      if (!mounted || g != generation) return;
      final list = List<Map<String, dynamic>>.from(
        data[widget.collection ?? 'items'] ?? [],
      );
      setState(() {
        rows = more ? [...rows, ...list] : list;
        total = data['total'] ?? rows.length;
        busy = false;
        error = '';
      });
    } catch (e) {
      if (mounted && g == generation) {
        setState(() {
          busy = false;
          error = errorText(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.collection != null
        ? rows
              .where(
                (r) => '${r['name']} ${r['title']}'.toLowerCase().contains(
                  query.toLowerCase(),
                ),
              )
              .toList()
        : rows;
    return AlertDialog(
      title: Text(widget.label),
      content: SizedBox(
        width: 460,
        height: 430,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search all records',
              ),
              onChanged: (value) {
                query = value;
                page = 1;
                debounce?.cancel();
                debounce = Timer(
                  const Duration(milliseconds: 300),
                  () => load(),
                );
              },
            ),
            if (busy) const LinearProgressIndicator(),
            if (error.isNotEmpty) Text(error),
            Expanded(
              child: ListView(
                children: [
                  ListTile(
                    title: const Text('None / all'),
                    onTap: () => Navigator.pop(context, {
                      'id': '',
                      'name': 'None / all',
                    }),
                  ),
                  for (final row in visible)
                    ListTile(
                      title: Text(
                        row['name'] ??
                            row['full_name'] ??
                            row['title'] ??
                            row['id'],
                      ),
                      onTap: () => Navigator.pop(context, row),
                    ),
                  if (rows.length < total)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () {
                              page++;
                              load(more: true);
                            },
                      child: Text('Load more · ${rows.length} of $total'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

class CalendarActivityEditor extends StatefulWidget {
  final DateTime start;
  final DateTime? end;
  final String zone;
  final Map<String, dynamic> catalog;
  final String? resource;
  final String? drive, coordinator;
  final int buffer;
  const CalendarActivityEditor({
    super.key,
    required this.start,
    required this.zone,
    required this.catalog,
    this.resource,
    this.end,
    this.drive,
    this.coordinator,
    this.buffer = 0,
  });
  @override
  State<CalendarActivityEditor> createState() => _CalendarActivityEditorState();
}

class _CalendarActivityEditorState extends State<CalendarActivityEditor> {
  final form = GlobalKey<FormState>();
  final activityScroll = ScrollController();
  final title = TextEditingController();
  late DateTime start = widget.start,
      end = widget.end ?? widget.start.add(const Duration(hours: 1));
  String? drive, coordinator, hr, companyId;
  String type = 'company_visit', repeat = 'none';
  final resources = <String>{}, departments = <String>{};
  int count = 2;
  int expectedAttendees = 0;
  bool busy = false, dirty = false;
  String? error;
  late final String keyValue =
      'calendar-${DateTime.now().microsecondsSinceEpoch}-${intakeUuid()}';
  @override
  void initState() {
    super.initState();
    drive = widget.drive;
    coordinator = widget.coordinator;
    if (widget.resource?.isNotEmpty == true) resources.add(widget.resource!);
    workspaceDrafts[this] = (dirty: () => dirty, busy: () => busy);
  }

  @override
  void dispose() {
    title.dispose();
    activityScroll.dispose();
    workspaceDrafts.remove(this);
    super.dispose();
  }

  Future<void> close() async {
    if (busy) return;
    if (dirty && !await confirmDiscardChanges(context)) return;
    if (mounted) Navigator.pop(context, false);
  }

  Future<void> save() async {
    if (!form.currentState!.validate()) return;
    if (drive == null || drive!.isEmpty) {
      setState(() => error = 'Choose a recruitment drive');
      return;
    }
    if (!end.isAfter(start)) {
      setState(() => error = 'End time must be after start time');
      return;
    }
    if (!calendarValidWall(start, widget.zone) ||
        !calendarValidWall(end, widget.zone)) {
      setState(
        () => error = 'This local time does not exist because of a daylight-saving change. Choose another time.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await api.request(
        '/v1/operations/calendar-workspace/series',
        method: 'POST',
        data: {
          'event': {
            'drive_id': drive,
            'title': title.text.trim(),
            'event_type': type,
            'starts_at': calendarInstant(start, widget.zone).toIso8601String(),
            'ends_at': calendarInstant(end, widget.zone).toIso8601String(),
            'resource_ids': resources.toList(),
            'expected_attendees': expectedAttendees,
            'department_ids': departments.toList(),
            if (coordinator?.isNotEmpty == true) 'coordinator_id': coordinator,
            if (hr?.isNotEmpty == true) 'hr_contact_id': hr,
          },
          'count': repeat == 'none' ? 1 : count,
          'interval_days': repeat == 'daily' ? 1 : 7,
          'idempotency_key': keyValue,
          'buffer_minutes': widget.buffer,
        },
      );
      dirty = false;
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        final payload = e is DioException ? e.response?.data : null;
        final detail = payload is Map ? payload['detail'] : null;
        final conflicts = detail is Map ? detail['conflicts'] as List? : null;
        setState(
          () => error = [
            errorText(e),
            for (final row in conflicts ?? [])
              '${row['title'] ?? 'Reserved resource'}${row['reason'] == null ? '' : ': ${row['reason']}'}',
          ].join('\n'),
        );
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && activityScroll.hasClients) activityScroll.jumpTo(0);
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget timeButton(
    String label,
    DateTime value,
    ValueChanged<DateTime> update,
  ) => OutlinedButton.icon(
    onPressed: busy
        ? null
        : () async {
            final selected = await calendarPickWall(context, value);
            if (selected != null) {
              setState(() {
                update(selected);
                dirty = true;
              });
            }
          },
    icon: const Icon(Icons.schedule),
    label: Text('$label: ${calendarDateLabel(value)} ${calendarClock(value)}'),
  );
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy && !dirty,
    onPopInvokedWithResult: (popped, _) {
      if (!popped) close();
    },
    child: AlertDialog(
      title: const Text('Schedule recruitment activity'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          controller: activityScroll,
          child: Form(
            key: form,
            onChanged: () => dirty = true,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (busy) const LinearProgressIndicator(),
                if (error != null)
                  Text(error!, style: const TextStyle(color: Colors.red)),
                CalendarRemoteChoice(
                  label: 'Recruitment drive',
                  path: '$operationsRoot/drives',
                  value: drive,
                  onChanged: (value) async {
                    setState(() {
                      drive = value;
                      hr = null;
                      companyId = null;
                      dirty = true;
                    });
                    if (value?.isNotEmpty != true) return;
                    try {
                      final selected = await api.request(
                        '$operationsRoot/drives/$value',
                      );
                      if (mounted && drive == value) {
                        setState(() {
                          companyId = selected['company_id'];
                          hr = selected['hr_contact_id'];
                        });
                      }
                    } catch (e) {
                      if (mounted && drive == value) {
                        setState(() => error = errorText(e));
                      }
                    }
                  },
                ),
                const SizedBox(height: 14),
                TextFormField(
                  controller: title,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Activity title',
                  ),
                  validator: (value) => (value?.trim().length ?? 0) < 3
                      ? 'Enter at least 3 characters'
                      : null,
                ),
                const SizedBox(height: 14),
                SearchableOptionField(
                  value: type,
                  label: 'Activity type',
                  options: {
                    for (final entry in calendarTypes.entries)
                      if (![
                        'offer_deadline',
                        'joining_date',
                      ].contains(entry.key))
                        entry.key: entry.value,
                  },
                  onChanged: (value) => setState(() {
                    type = value!;
                    dirty = true;
                  }),
                ),
                const SizedBox(height: 14),
                Text(
                  'Timezone: ${widget.zone}',
                  style: const TextStyle(color: muted),
                ),
                timeButton('Starts', start, (value) {
                  final duration = end.difference(start);
                  start = value;
                  end = value.add(duration);
                }),
                timeButton('Ends', end, (value) => end = value),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final minutes in [15, 30, 45, 60, 90])
                      ActionChip(
                        label: Text('$minutes min'),
                        onPressed: () => setState(() {
                          end = start.add(Duration(minutes: minutes));
                          dirty = true;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                SearchableOptionField(
                  value: coordinator,
                  label: 'Coordinator',
                  options: {
                    for (final user in widget.catalog['users'] as List? ?? [])
                      user['id']: user['name'],
                  },
                  onChanged: (value) => setState(() {
                    coordinator = value;
                    dirty = true;
                  }),
                ),
                const SizedBox(height: 14),
                CalendarRemoteChoice(
                  key: ValueKey('calendar-hr-$companyId'),
                  label: 'HR contact',
                  path:
                      '$operationsRoot/contacts${companyId == null ? '' : '?company_id=$companyId'}',
                  value: hr,
                  onChanged: (value) => setState(() {
                    hr = value;
                    dirty = true;
                  }),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Venues & resources',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                TextFormField(
                  initialValue: '0',
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Expected attendees (0 if not yet known)',
                  ),
                  validator: (v) =>
                      int.tryParse(v ?? '') == null || int.parse(v!) < 0
                      ? 'Enter a non-negative attendee count'
                      : null,
                  onChanged: (v) => setState(() {
                    expectedAttendees = int.tryParse(v) ?? 0;
                    dirty = true;
                  }),
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final row
                        in widget.catalog['resources'] as List? ?? [])
                      FilterChip(
                        label: Text(
                          '${row['name']}${row['capacity'] == null ? '' : ' · capacity ${row['capacity']}'}',
                        ),
                        selected: resources.contains(row['id']),
                        onSelected: (value) => setState(() {
                          value
                              ? resources.add(row['id'])
                              : resources.remove(row['id']);
                          dirty = true;
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                SearchableOptionField(
                  label: 'Repeat',
                  value: repeat,
                  options: const {
                    'none': 'Does not repeat',
                    'daily': 'Daily',
                    'weekly': 'Weekly',
                  },
                  onChanged: (value) => setState(() {
                    repeat = value!;
                    dirty = true;
                  }),
                ),
                if (repeat != 'none')
                  DropdownButtonFormField<int>(
                    initialValue: count,
                    decoration: const InputDecoration(labelText: 'Occurrences'),
                    items: [
                      for (var i = 2; i <= 52; i++)
                        DropdownMenuItem(
                          value: i,
                          child: Text('$i occurrences'),
                        ),
                    ],
                    onChanged: (value) => setState(() => count = value!),
                  ),
                const SizedBox(height: 10),
                const Text(
                  'Every occurrence is validated together. Rescheduling one occurrence creates an exception without moving the others.',
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: busy ? null : close, child: const Text('Cancel')),
        FilledButton(
          onPressed: busy ? null : save,
          child: Text(repeat == 'none' ? 'Create activity' : 'Create series'),
        ),
      ],
    ),
  );
}

class CalendarEventPanel extends StatefulWidget {
  final Map<String, dynamic> event, catalog;
  final String zone;
  final Future<void> Function() onReschedule;
  final Future<void> Function(DateTime)? onChangeEnd;
  const CalendarEventPanel({
    super.key,
    required this.event,
    required this.catalog,
    required this.zone,
    required this.onReschedule,
    this.onChangeEnd,
  });
  @override
  State<CalendarEventPanel> createState() => _CalendarEventPanelState();
}

class _CalendarEventPanelState extends State<CalendarEventPanel> {
  Map<String, dynamic> data = {}, planning = {};
  List<dynamic> syncRecords = [];
  final notes = TextEditingController(), meeting = TextEditingController();
  final checklist = <String, bool>{
    for (final name in [
      'Panel confirmed',
      'Room ready',
      'Candidate list ready',
      'Meeting link tested',
      'Documents ready',
      'Approval received',
    ])
      name: false,
  };
  final rsvp = <String, String>{};
  List<String> predecessors = [];
  int version = 0, buffer = 0, reminder = 30;
  String live = 'scheduled', error = '';
  bool loading = true, busy = false, changed = false;
  String initialValues = '';
  Map<String, dynamic> get values => {
    'notes': notes.text,
    'meeting_url': meeting.text,
    'checklist': checklist,
    'rsvp': rsvp,
    'predecessor_ids': predecessors,
    'buffer_minutes': buffer,
    'reminder_minutes': [reminder],
    'live_state': live,
    'series_id': planning['series_id'] ?? '',
  };
  bool get dirty =>
      !loading &&
      initialValues.isNotEmpty &&
      jsonEncode(values) != initialValues;
  bool get editable =>
      api.can('companies.write') && widget.event['read_only'] != true;
  @override
  void initState() {
    super.initState();
    workspaceDrafts[this] = (dirty: () => dirty, busy: () => busy);
    notes.addListener(onTextChanged);
    meeting.addListener(onTextChanged);
    load();
  }

  void onTextChanged() {
    if (mounted && !loading) {
      setState(() {});
    }
  }

  Future<void> close() async {
    if (busy) return;
    if (dirty && !await confirmDiscardChanges(context)) return;
    if (mounted) Navigator.pop(context, changed);
  }

  @override
  void dispose() {
    workspaceDrafts.remove(this);
    notes.dispose();
    meeting.dispose();
    super.dispose();
  }

  Future<void> load() async {
    if (widget.event['read_only'] == true) {
      setState(() => loading = false);
      return;
    }
    try {
      final result = await api.request(
        '/v1/operations/calendar-workspace/events/${widget.event['id']}',
      );
      if (!mounted) return;
      data = Map<String, dynamic>.from(result);
      widget.event.addAll(Map<String, dynamic>.from(data['event']));
      final detail = data['detail'];
      planning = Map<String, dynamic>.from(detail?['data'] ?? {});
      version = detail?['record_version'] ?? 0;
      notes.text = planning['notes'] ?? '';
      meeting.text =
          planning['meeting_url'] ?? data['interview']?['meeting_url'] ?? '';
      checklist.addAll(Map<String, bool>.from(planning['checklist'] ?? {}));
      rsvp.addAll(Map<String, String>.from(planning['rsvp'] ?? {}));
      predecessors = List<String>.from(planning['predecessor_ids'] ?? []);
      buffer = planning['buffer_minutes'] ?? 0;
      reminder =
          (planning['reminder_minutes'] as List? ?? [30]).firstOrNull ?? 30;
      live = planning['live_state'] ?? 'scheduled';
      final sync = await api.request(
        '/v1/operations/calendar-connections/events/${widget.event['id']}',
      );
      if (!mounted) return;
      syncRecords = sync['items'];
      initialValues = jsonEncode(values);
      setState(() => loading = false);
    } catch (e) {
      if (mounted) {
        setState(() {
          loading = false;
          error = errorText(e);
        });
      }
    }
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      final row = await api.request(
        '/v1/operations/calendar-workspace/events/${widget.event['id']}',
        method: 'PUT',
        data: {
          'expected_version': version,
          'notes': notes.text,
          'meeting_url': meeting.text,
          'checklist': checklist,
          'rsvp': rsvp,
          'predecessor_ids': predecessors,
          'buffer_minutes': buffer,
          'reminder_minutes': [reminder],
          'live_state': live,
          'series_id': planning['series_id'] ?? '',
        },
      );
      version = row['record_version'];
      changed = true;
      initialValues = jsonEncode(values);
      if (mounted) toast(context, 'Event details saved');
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> publish(String provider) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('Publish to ${fieldLabel(provider)}?'),
        content: Text(
          '${widget.event['title']}\n${widget.event['starts_at']} – ${widget.event['ends_at']}\n\nCreate or update a private copy in the connected institution account. No attendees or student records are included.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Publish reviewed event'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => busy = true);
    try {
      await api.request(
        '/v1/operations/calendar-connections/$provider/events/${widget.event['id']}/publish',
        method: 'POST',
        data: {
          'expected_version':
              data['event']?['record_version'] ??
              widget.event['record_version'],
        },
      );
      final result = await api.request(
        '/v1/operations/calendar-connections/events/${widget.event['id']}',
      );
      if (mounted) setState(() => syncRecords = result['items']);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String label(String collection, String? id) {
    for (final row in widget.catalog[collection] as List? ?? []) {
      if (row['id'] == id) return row['name'] ?? row['full_name'] ?? id;
    }
    return id ?? 'Unassigned';
  }

  @override
  Widget build(BuildContext context) {
    final start = calendarWall(
          DateTime.parse(widget.event['starts_at']),
          widget.zone,
        ),
        end = calendarWall(
          DateTime.parse(widget.event['ends_at']),
          widget.zone,
        );
    final completed = checklist.values.where((v) => v).length;
    return PopScope(
      canPop: !dirty && !busy,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) close();
      },
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .9,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.event['title'],
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close details',
                    onPressed: close,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            if (loading || busy) const LinearProgressIndicator(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${calendarDateLabel(start)} · ${calendarClock(start)} – ${calendarDateLabel(end)} ${calendarClock(end)} · ${widget.zone}',
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      children: [
                        Chip(
                          label: Text(
                            calendarTypes[widget.event['event_type']] ??
                                fieldLabel(widget.event['event_type']),
                          ),
                        ),
                        Chip(
                          label: Text(
                            fieldLabel(widget.event['status'] ?? 'scheduled'),
                          ),
                        ),
                      ],
                    ),
                    if (error.isNotEmpty)
                      Text(error, style: const TextStyle(color: Colors.red)),
                    Text(
                      'Coordinator: ${label('users', widget.event['coordinator_id'])}',
                    ),
                    Text(
                      'Resources: ${(widget.event['resource_ids'] as List? ?? []).map((id) => label('resources', id)).join(', ')}',
                    ),
                    if ((widget.event['participants']?['expected_attendees'] ??
                            0) >
                        0)
                      Text(
                        'Expected attendees: ${widget.event['participants']['expected_attendees']}',
                      ),
                    Text(
                      'Company: ${label('companies', widget.event['company_id'])}',
                    ),
                    Wrap(
                      spacing: 10,
                      children: [
                        if (widget.event['drive_id'] != null)
                          TextButton.icon(
                            onPressed: () {
                              Navigator.pop(context, changed);
                              context.go('/drives/${widget.event['drive_id']}');
                            },
                            icon: const Icon(Icons.open_in_new),
                            label: const Text('Open recruitment drive'),
                          ),
                        if ([
                          'offer_deadline',
                          'joining_date',
                        ].contains(widget.event['event_type']))
                          TextButton(
                            onPressed: () {
                              Navigator.pop(context, changed);
                              context.go('/offers');
                            },
                            child: const Text('Open offers workflow'),
                          ),
                        if (editable)
                          TextButton.icon(
                            onPressed: () async {
                              await widget.onReschedule();
                              if (mounted) {
                                changed = true;
                                setState(() {});
                              }
                            },
                            icon: const Icon(Icons.edit_calendar),
                            label: const Text('Reschedule'),
                          ),
                      ],
                    ),
                    if (editable && widget.onChangeEnd != null)
                      TextButton.icon(
                        onPressed: () async {
                          final picked = await calendarPickWall(context, end);
                          if (picked != null) {
                            await widget.onChangeEnd!(picked);
                            await load();
                            changed = true;
                          }
                        },
                        icon: const Icon(Icons.more_time),
                        label: const Text('Change duration'),
                      ),
                    if (widget.event['read_only'] == true)
                      const Text(
                        'This milestone is derived from its source workflow. Update that workflow to change it.',
                      ),
                    if (!loading && widget.event['read_only'] != true) ...[
                      const Text(
                        'External calendar copies',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      for (final record in syncRecords)
                        Text(
                          '${fieldLabel(record['provider'])}: ${record['outdated'] == true ? 'Changes pending publication' : 'Published'} · ${record['synced_at']}',
                        ),
                      if (editable)
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final provider in ['google', 'outlook'])
                              OutlinedButton(
                                onPressed: busy
                                    ? null
                                    : () => publish(provider),
                                child: Text(
                                  'Publish to ${fieldLabel(provider)}',
                                ),
                              ),
                          ],
                        ),
                      const Text(
                        'Manual one-way publication. Provider edits are not imported; no attendee invitations are sent.',
                        style: TextStyle(fontSize: 11, color: muted),
                      ),
                      const Divider(),
                      Text(
                        'Readiness · $completed / ${checklist.length}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      LinearProgressIndicator(
                        value: completed / checklist.length,
                      ),
                      for (final key in checklist.keys)
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(key),
                          value: checklist[key],
                          onChanged: editable
                              ? (value) =>
                                    setState(() => checklist[key] = value!)
                              : null,
                        ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: meeting,
                        readOnly: !editable,
                        decoration: const InputDecoration(
                          labelText: 'HTTPS meeting link',
                        ),
                      ),
                      if (meeting.text.startsWith('https://'))
                        TextButton.icon(
                          onPressed: () => openCrmLink(meeting.text),
                          icon: const Icon(Icons.video_call_outlined),
                          label: const Text('Join meeting'),
                        ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: notes,
                        readOnly: !editable,
                        minLines: 2,
                        maxLines: 5,
                        decoration: const InputDecoration(
                          labelText: 'Preparation notes',
                        ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                        initialValue: buffer,
                        decoration: const InputDecoration(
                          labelText: 'Preparation / travel buffer',
                        ),
                        items: [
                          for (final value in {
                            0,
                            5,
                            10,
                            15,
                            30,
                            45,
                            60,
                            90,
                            120,
                            180,
                            buffer,
                          })
                            DropdownMenuItem(
                              value: value,
                              child: Text('$value minutes'),
                            ),
                        ],
                        onChanged: editable
                            ? (value) => setState(() => buffer = value!)
                            : null,
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<int>(
                        initialValue: reminder,
                        decoration: const InputDecoration(
                          labelText: 'In-app reminder',
                        ),
                        items: [
                          for (final value in {
                            0,
                            5,
                            15,
                            30,
                            60,
                            1440,
                            reminder,
                          })
                            DropdownMenuItem(
                              value: value,
                              child: Text(
                                value == 0
                                    ? 'At start'
                                    : '$value minutes before',
                              ),
                            ),
                        ],
                        onChanged: editable
                            ? (value) => setState(() => reminder = value!)
                            : null,
                      ),
                      const Text(
                        'Reminders appear while the calendar is open. External and background delivery require a connected provider.',
                        style: TextStyle(color: muted, fontSize: 11),
                      ),
                      const SizedBox(height: 12),
                      CalendarRemoteChoice(
                        label: 'Required predecessor activity',
                        path: '$operationsRoot/calendar',
                        onChanged: (id) {
                          if (id != null &&
                              id.isNotEmpty &&
                              id != widget.event['id']) {
                            setState(() => predecessors.add(id));
                          }
                        },
                      ),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final id in predecessors)
                            InputChip(
                              label: Text('Predecessor ${id.substring(0, 8)}'),
                              onDeleted: editable
                                  ? () =>
                                        setState(() => predecessors.remove(id))
                                  : null,
                            ),
                        ],
                      ),
                      const Divider(),
                      const Text(
                        'Recruiter RSVP · manually recorded',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      for (final entry in rsvp.entries)
                        DropdownButtonFormField<String>(
                          initialValue: entry.value,
                          decoration: InputDecoration(labelText: entry.key),
                          items: [
                            for (final state in [
                              'pending',
                              'accepted',
                              'declined',
                              'tentative',
                            ])
                              DropdownMenuItem(
                                value: state,
                                child: Text(fieldLabel(state)),
                              ),
                          ],
                          onChanged: editable
                              ? (value) =>
                                    setState(() => rsvp[entry.key] = value!)
                              : null,
                        ),
                      if (editable)
                        TextButton(
                          onPressed: () async {
                            await showEditor(
                              context,
                              'Add RSVP contact',
                              const [
                                FieldSpec(
                                  'name',
                                  'Contact name or email',
                                  required: true,
                                ),
                              ],
                              {},
                              (values) async {
                                setState(
                                  () => rsvp[values['name']] = 'pending',
                                );
                              },
                            );
                          },
                          child: const Text('Add RSVP contact'),
                        ),
                      if ((data['affected_students'] as List? ?? []).isNotEmpty)
                        ExpansionTile(
                          title: Text(
                            '${(data['affected_students'] as List).length} affected students',
                          ),
                          children: [
                            for (final student
                                in (data['affected_students'] as List).take(
                                  100,
                                ))
                              ListTile(
                                title: Text(student['name']),
                                subtitle: Text(student['roll_number']),
                              ),
                          ],
                        ),
                      if (planning['series_id']?.isNotEmpty == true)
                        const Text(
                          'Part of a recurring series. This occurrence can be rescheduled independently.',
                        ),
                    ],
                  ],
                ),
              ),
            ),
            if (editable)
              Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: busy || loading ? null : save,
                  child: const Text('Save event details'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String calendarIcsEscape(String value) => value
    .replaceAll('\\', '\\\\')
    .replaceAll('\r', '')
    .replaceAll('\n', r'\n')
    .replaceAll(',', r'\,')
    .replaceAll(';', r'\;');
String calendarIcsStamp(dynamic value) =>
    '${DateTime.parse('$value').toUtc().toIso8601String().replaceAll(RegExp(r'[-:]'), '').split('.').first}Z';
String calendarIcsFold(String line) {
  final chunks = <String>[];
  var current = '';
  var bytes = 0;
  for (final rune in line.runes) {
    final char = String.fromCharCode(rune);
    final length = utf8.encode(char).length;
    if (bytes + length > 74) {
      chunks.add(current);
      current = ' ';
      bytes = 1;
    }
    current += char;
    bytes += length;
  }
  chunks.add(current);
  return chunks.join('\r\n');
}

Future<void> exportCalendarIcs(List<Map<String, dynamic>> events) async {
  final lines = <String>[
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//CampusHub//Placement Calendar//EN',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
  ];
  for (final event in events) {
    lines.addAll([
      'BEGIN:VEVENT',
      'UID:${event['id']}@campushub',
      'DTSTAMP:${calendarIcsStamp(DateTime.now())}',
      'DTSTART:${calendarIcsStamp(event['starts_at'])}',
      'DTEND:${calendarIcsStamp(event['ends_at'])}',
      'SUMMARY:${calendarIcsEscape(event['title'])}',
      'STATUS:${event['status'] == 'cancelled' ? 'CANCELLED' : 'CONFIRMED'}',
      'END:VEVENT',
    ]);
  }
  lines.add('END:VCALENDAR');
  await saveDownload(
    utf8.encode('${lines.map(calendarIcsFold).join('\r\n')}\r\n'),
    'recruitment-calendar.ics',
  );
}

class CalendarToolsDialog extends StatefulWidget {
  final String tool, zone;
  final DateTime anchor;
  final Map<String, dynamic> catalog, workspace, preference;
  const CalendarToolsDialog({
    super.key,
    required this.tool,
    required this.zone,
    required this.anchor,
    required this.catalog,
    required this.workspace,
    required this.preference,
  });
  @override
  State<CalendarToolsDialog> createState() => _CalendarToolsDialogState();
}

class _CalendarToolsDialogState extends State<CalendarToolsDialog> {
  bool changed = false;
  final root = '/v1/operations/calendar-workspace';
  @override
  Widget build(BuildContext context) => Dialog(
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 1000,
        maxHeight: MediaQuery.sizeOf(context).height * .88,
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    switch (widget.tool) {
                      'slots' => 'Find the best available slot',
                      'batch' => 'Batch interview scheduler',
                      'live' => 'Interview-day desk',
                      'blocks' => 'Academic blackouts & tentative holds',
                      'settings' => 'Calendar preferences',
                      'import' => 'Import calendar events',
                      _ => 'Calendar connections',
                    },
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close calendar tools',
                  onPressed: () => Navigator.pop(context, changed),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: switch (widget.tool) {
                'settings' => CalendarPreferencesEditor(
                  preference: widget.preference,
                  version:
                      widget.workspace['preference']?['record_version'] ?? 0,
                  onSaved: () {
                    changed = true;
                    Navigator.pop(context, true);
                  },
                ),
                'slots' => CalendarSlotFinder(
                  anchor: widget.anchor,
                  zone: widget.zone,
                  catalog: widget.catalog,
                  preference: widget.preference,
                  onChanged: () => changed = true,
                ),
                'blocks' => CalendarBlockEditor(
                  anchor: widget.anchor,
                  zone: widget.zone,
                  catalog: widget.catalog,
                  initial: widget.workspace['blocks'] as List? ?? [],
                  onChanged: () => changed = true,
                ),
                'live' => CalendarLiveDesk(
                  anchor: widget.anchor,
                  zone: widget.zone,
                  onChanged: () => changed = true,
                ),
                'batch' => CalendarBatchEditor(
                  anchor: widget.anchor,
                  zone: widget.zone,
                  catalog: widget.catalog,
                  preference: widget.preference,
                  onChanged: () => changed = true,
                ),
                'import' => CalendarIcsImport(
                  zone: widget.zone,
                  onChanged: () => changed = true,
                ),
                _ => const CalendarConnectionsPanel(),
              },
            ),
          ),
        ],
      ),
    ),
  );
}

class CalendarPreferencesEditor extends StatefulWidget {
  final Map<String, dynamic> preference;
  final int version;
  final VoidCallback onSaved;
  const CalendarPreferencesEditor({
    super.key,
    required this.preference,
    required this.version,
    required this.onSaved,
  });
  @override
  State<CalendarPreferencesEditor> createState() =>
      _CalendarPreferencesEditorState();
}

class _CalendarPreferencesEditorState extends State<CalendarPreferencesEditor> {
  late Map<String, dynamic> data = Map<String, dynamic>.from(widget.preference);
  late Set<int> days = Set<int>.from(data['work_days']);
  bool busy = false;
  String error = '';
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SearchableOptionField(
          label: 'Display timezone',
          value: data['timezone'],
          options: calendarTimezones(),
          onChanged: (value) => setState(() => data['timezone'] = value),
        ),
        const SizedBox(height: 18),
        for (final key in ['work_start', 'work_end'])
          DropdownButtonFormField<int>(
            initialValue: data[key],
            decoration: InputDecoration(
              labelText: key == 'work_start'
                  ? 'Workday starts'
                  : 'Workday ends',
            ),
            items: [
              for (
                var i = key == 'work_start' ? 0 : 1;
                i <= (key == 'work_start' ? 23 : 24);
                i++
              )
                DropdownMenuItem(
                  value: i,
                  child: Text('${i.toString().padLeft(2, '0')}:00'),
                ),
            ],
            onChanged: (value) => setState(() => data[key] = value),
          ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 8,
          children: [
            for (var i = 1; i <= 7; i++)
              FilterChip(
                label: Text(
                  ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][i - 1],
                ),
                selected: days.contains(i),
                onSelected: (value) =>
                    setState(() => value ? days.add(i) : days.remove(i)),
              ),
          ],
        ),
        if (error.isNotEmpty)
          Text(error, style: const TextStyle(color: Colors.red)),
        const SizedBox(height: 18),
        FilledButton(
          onPressed: busy
              ? null
              : () async {
                  setState(() => busy = true);
                  try {
                    await api.request(
                      '/v1/operations/calendar-workspace/preferences',
                      method: 'PUT',
                      data: {
                        ...data,
                        'work_days': days.toList(),
                        'expected_version': widget.version,
                      },
                    );
                    widget.onSaved();
                  } catch (e) {
                    if (mounted) setState(() => error = errorText(e));
                  } finally {
                    if (mounted) setState(() => busy = false);
                  }
                },
          child: const Text('Save preferences'),
        ),
      ],
    ),
  );
}

class CalendarSlotFinder extends StatefulWidget {
  final DateTime anchor;
  final String zone;
  final Map<String, dynamic> catalog, preference;
  final VoidCallback onChanged;
  const CalendarSlotFinder({
    super.key,
    required this.anchor,
    required this.zone,
    required this.catalog,
    required this.preference,
    required this.onChanged,
  });
  @override
  State<CalendarSlotFinder> createState() => _CalendarSlotFinderState();
}

class _CalendarSlotFinderState extends State<CalendarSlotFinder> {
  String? drive, coordinator, resource;
  int duration = 30, buffer = 5;
  List<dynamic> slots = [];
  bool busy = false;
  String error = '';
  Future<void> bookingLink() async {
    if (drive == null) return;
    try {
      final row = await api.request(
        '/v1/operations/calendar-workspace/bookings',
        method: 'POST',
        data: {
          'drive_id': drive,
          'title': 'Recruiter planning meeting',
          'starts_at': calendarInstant(
            widget.anchor.add(
              Duration(hours: widget.preference['work_start'] ?? 9),
            ),
            widget.zone,
          ).toIso8601String(),
          'ends_at': calendarInstant(
            widget.anchor.add(const Duration(days: 7)),
            widget.zone,
          ).toIso8601String(),
          'duration_minutes': duration,
          'buffer_minutes': buffer,
          'resource_ids': [if (resource?.isNotEmpty == true) resource],
          if (coordinator?.isNotEmpty == true) 'coordinator_id': coordinator,
          'timezone': widget.zone,
          'work_start': widget.preference['work_start'],
          'work_end': widget.preference['work_end'],
          'work_days': widget.preference['work_days'],
        },
      );
      if (!mounted) return;
      final link = calendarBookingUrl(Uri.base, row['path']);
      await showDialog(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('Recruiter booking link'),
          content: SelectableText(
            '$link\n\nExpires: ${row['expires_at']}\nAnyone with this link can respond to this invitation. No invitation has been sent.',
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: link));
              },
              child: const Text('Copy link'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Done'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> search() async {
    if (drive?.isNotEmpty != true) {
      setState(() => error = 'Choose a drive first');
      return;
    }
    setState(() {
      busy = true;
      error = '';
      slots = [];
    });
    try {
      final data = await api.request(
        '/v1/operations/calendar-workspace/slots',
        method: 'POST',
        data: {
          'drive_id': drive,
          'starts_at': calendarInstant(
            widget.anchor.add(
              Duration(hours: widget.preference['work_start'] ?? 9),
            ),
            widget.zone,
          ).toIso8601String(),
          'ends_at': calendarInstant(
            widget.anchor.add(const Duration(days: 7)),
            widget.zone,
          ).toIso8601String(),
          'duration_minutes': duration,
          'buffer_minutes': buffer,
          'resource_ids': [if (resource?.isNotEmpty == true) resource],
          if (coordinator?.isNotEmpty == true) 'coordinator_id': coordinator,
          'timezone': widget.zone,
          'work_start': widget.preference['work_start'],
          'work_end': widget.preference['work_end'],
          'work_days': widget.preference['work_days'],
        },
      );
      if (mounted) setState(() => slots = data['items']);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Search the next seven days using recorded candidate, room, coordinator and blackout availability. External recruiter availability is not connected.',
        ),
        const SizedBox(height: 16),
        CalendarRemoteChoice(
          label: 'Recruitment drive',
          path: '$operationsRoot/drives',
          value: drive,
          onChanged: (value) => setState(() => drive = value),
        ),
        const SizedBox(height: 12),
        SearchableOptionField(
          label: 'Coordinator / interviewer',
          value: coordinator,
          options: {
            for (final user in widget.catalog['users'] as List? ?? [])
              user['id']: user['name'],
          },
          onChanged: (value) => setState(() => coordinator = value),
        ),
        const SizedBox(height: 12),
        SearchableOptionField(
          label: 'Resource',
          value: resource,
          options: {
            for (final row in widget.catalog['resources'] as List? ?? [])
              row['id']: row['name'],
          },
          onChanged: (value) => setState(() => resource = value),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: duration,
          decoration: const InputDecoration(labelText: 'Duration'),
          items: [
            for (final value in [15, 30, 45, 60, 90, 120])
              DropdownMenuItem(value: value, child: Text('$value minutes')),
          ],
          onChanged: (value) => setState(() => duration = value!),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: buffer,
          decoration: const InputDecoration(
            labelText: 'Buffer before and after',
          ),
          items: [
            for (final value in [0, 5, 10, 15, 30, 60])
              DropdownMenuItem(value: value, child: Text('$value minutes')),
          ],
          onChanged: (value) => setState(() => buffer = value!),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: busy ? null : search,
          child: Text(busy ? 'Finding slots…' : 'Find available slots'),
        ),
        if (slots.isNotEmpty && api.can('companies.write'))
          TextButton.icon(
            onPressed: busy ? null : bookingLink,
            icon: const Icon(Icons.link),
            label: const Text(
              'Create recruiter booking link · valid for 24 hours',
            ),
          ),
        if (error.isNotEmpty)
          Text(error, style: const TextStyle(color: Colors.red)),
        for (final row in slots)
          ListTile(
            title: Text(
              '${calendarDateLabel(calendarWall(DateTime.parse(row['starts_at']), widget.zone))} · ${calendarClock(calendarWall(DateTime.parse(row['starts_at']), widget.zone))} – ${calendarClock(calendarWall(DateTime.parse(row['ends_at']), widget.zone))}',
            ),
            subtitle: Text(row['reason']),
            trailing: api.can('companies.write')
                ? TextButton(
                    onPressed: () async {
                      final saved = await showDialog<bool>(
                        context: context,
                        barrierDismissible: false,
                        builder: (_) => CalendarActivityEditor(
                          start: calendarWall(
                            DateTime.parse(row['starts_at']),
                            widget.zone,
                          ),
                          zone: widget.zone,
                          catalog: widget.catalog,
                          resource: resource,
                          drive: drive,
                          coordinator: coordinator,
                          buffer: buffer,
                          end: calendarWall(
                            DateTime.parse(row['ends_at']),
                            widget.zone,
                          ),
                        ),
                      );
                      if (saved == true) {
                        widget.onChanged();
                        search();
                      }
                    },
                    child: const Text('Schedule'),
                  )
                : null,
          ),
        if (!busy && slots.isEmpty && drive != null)
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Run the search to see available slots. If no slots appear, change the resource, duration or working hours.',
            ),
          ),
      ],
    ),
  );
}

class CalendarBlockEditor extends StatefulWidget {
  final DateTime anchor;
  final String zone;
  final Map<String, dynamic> catalog;
  final List<dynamic> initial;
  final VoidCallback onChanged;
  const CalendarBlockEditor({
    super.key,
    required this.anchor,
    required this.zone,
    required this.catalog,
    required this.initial,
    required this.onChanged,
  });
  @override
  State<CalendarBlockEditor> createState() => _CalendarBlockEditorState();
}

class _CalendarBlockEditorState extends State<CalendarBlockEditor> {
  late List<dynamic> rows = [...widget.initial];
  final title = TextEditingController();
  late DateTime start = widget.anchor.add(const Duration(hours: 9)),
      end = widget.anchor.add(const Duration(hours: 10));
  String kind = 'exam', error = '';
  String? resource, department, coordinator;
  bool busy = false;
  @override
  void dispose() {
    title.dispose();
    super.dispose();
  }

  Future<void> refresh() async {
    final data = await api.request('/v1/operations/calendar-workspace/state');
    if (mounted) setState(() => rows = data['blocks']);
  }

  Future<void> save() async {
    setState(() => busy = true);
    try {
      await api.request(
        '/v1/operations/calendar-workspace/blocks',
        method: 'POST',
        data: {
          'title': title.text.trim(),
          'kind': kind,
          'starts_at': calendarInstant(start, widget.zone).toIso8601String(),
          'ends_at': calendarInstant(end, widget.zone).toIso8601String(),
          'resource_ids': [if (resource?.isNotEmpty == true) resource],
          'department_ids': [if (department?.isNotEmpty == true) department],
          if (coordinator?.isNotEmpty == true) 'coordinator_id': coordinator,
        },
      );
      widget.onChanged();
      title.clear();
      await refresh();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Unscoped blocks apply institution-wide. Select a department, coordinator or resource to restrict their scope. Existing events remain visible so conflicts can be resolved.',
        ),
        if (api.can('companies.write')) ...[
          const SizedBox(height: 12),
          TextField(
            controller: title,
            decoration: const InputDecoration(labelText: 'Block title'),
          ),
          const SizedBox(height: 12),
          SearchableOptionField(
            label: 'Block type',
            value: kind,
            options: const {
              'exam': 'Exam',
              'class': 'Class',
              'holiday': 'Holiday',
              'break': 'Break',
              'focus': 'Focus time',
              'out_of_office': 'Out of office',
              'hold': 'Tentative recruiter hold',
            },
            onChanged: (value) => setState(() => kind = value!),
          ),
          for (final isStart in [true, false])
            TextButton.icon(
              onPressed: () async {
                final selected = await calendarPickWall(
                  context,
                  isStart ? start : end,
                );
                if (selected != null) {
                  setState(() => isStart ? start = selected : end = selected);
                }
              },
              icon: const Icon(Icons.schedule),
              label: Text(
                '${isStart ? 'Starts' : 'Ends'}: ${calendarDateLabel(isStart ? start : end)} ${calendarClock(isStart ? start : end)} ${widget.zone}',
              ),
            ),
          SearchableOptionField(
            label: 'Resource (optional)',
            value: resource,
            options: {
              for (final row in widget.catalog['resources'] as List? ?? [])
                row['id']: row['name'],
            },
            onChanged: (value) => setState(() => resource = value),
          ),
          const SizedBox(height: 12),
          CalendarRemoteChoice(
            label: 'Department (optional)',
            path: '/catalog',
            collection: 'departments',
            value: department,
            onChanged: (value) => setState(() => department = value),
          ),
          const SizedBox(height: 12),
          SearchableOptionField(
            label: 'Coordinator (optional)',
            value: coordinator,
            options: {
              for (final row in widget.catalog['users'] as List? ?? [])
                row['id']: row['name'],
            },
            onChanged: (value) => setState(() => coordinator = value),
          ),
          const SizedBox(height: 12),
          if (error.isNotEmpty)
            Text(error, style: const TextStyle(color: Colors.red)),
          FilledButton(
            onPressed: busy ? null : save,
            child: const Text('Create blackout / hold'),
          ),
        ],
        const Divider(),
        for (final row in rows)
          ListTile(
            title: Text(row['title']),
            subtitle: Text(
              '${fieldLabel(row['data']['kind'])} · ${calendarDateLabel(calendarWall(DateTime.parse(row['data']['starts_at']), widget.zone))}',
            ),
            trailing: api.can('companies.write')
                ? IconButton(
                    tooltip: 'Remove block',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: busy
                        ? null
                        : () async {
                            final yes = await showDialog<bool>(
                              context: context,
                              builder: (dialog) => AlertDialog(
                                title: Text('Remove ${row['title']}?'),
                                content: const Text(
                                  'This time will become available for scheduling.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.pop(dialog, false),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(dialog, true),
                                    child: const Text('Remove'),
                                  ),
                                ],
                              ),
                            );
                            if (yes == true) {
                              try {
                                await api.request(
                                  '/v1/operations/calendar-workspace/blocks/${row['id']}',
                                  method: 'DELETE',
                                );
                                widget.onChanged();
                                await refresh();
                              } catch (e) {
                                if (mounted) {
                                  setState(() => error = errorText(e));
                                }
                              }
                            }
                          },
                  )
                : null,
          ),
      ],
    ),
  );
}

class CalendarLiveDesk extends StatefulWidget {
  final DateTime anchor;
  final String zone;
  final VoidCallback onChanged;
  const CalendarLiveDesk({
    super.key,
    required this.anchor,
    required this.zone,
    required this.onChanged,
  });
  @override
  State<CalendarLiveDesk> createState() => _CalendarLiveDeskState();
}

class _CalendarLiveDeskState extends State<CalendarLiveDesk> {
  List<Map<String, dynamic>> interviews = [];
  final planning = <String, Map<String, dynamic>>{};
  bool busy = true;
  String error = '';
  Timer? refresh;
  @override
  void initState() {
    super.initState();
    load();
    refresh = Timer.periodic(const Duration(seconds: 30), (_) => load());
  }

  @override
  void dispose() {
    refresh?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final all = <Map<String, dynamic>>[];
      var page = 1;
      while (true) {
        final result = await api.request(
          '$lifecycleRoot/interviews?${Uri(queryParameters: {'date_from': calendarInstant(widget.anchor, widget.zone).toIso8601String(), 'date_to': calendarInstant(widget.anchor.add(const Duration(days: 1)), widget.zone).toIso8601String(), 'page': '$page', 'size': '100'}).query}',
        );
        if (!mounted) return;
        all.addAll(List<Map<String, dynamic>>.from(result['items']));
        if (all.length >= (result['total'] as int)) {
          break;
        }
        page++;
      }
      final newPlanning = <String, Map<String, dynamic>>{};
      page = 1;
      while (true) {
        final result = await api.request(
          '$operationsRoot/calendar?${Uri(queryParameters: {'date_from': calendarInstant(widget.anchor, widget.zone).toIso8601String(), 'date_to': calendarInstant(widget.anchor.add(const Duration(days: 1)), widget.zone).toIso8601String(), 'size': '1000', 'page': '$page'}).query}',
        );
        if (!mounted) return;
        for (final event in result['items']) {
          newPlanning[event['id']] = Map<String, dynamic>.from(
            event['planning'] ?? {},
          );
        }
        if (result['truncated'] != true) {
          break;
        }
        page++;
      }
      if (mounted) {
        setState(() {
          interviews = all;
          planning
            ..clear()
            ..addAll(newPlanning);
          busy = false;
          error = '';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = errorText(e);
          busy = false;
        });
      }
    }
  }

  String status(Map<String, dynamic> row) {
    if (row['status'] == 'completed') return 'completed';
    if (row['attendance'] == 'absent') return 'absent';
    return planning[row['calendar_event_id']]?['live_state'] ??
        (['present', 'late'].contains(row['attendance'])
            ? 'waiting'
            : 'scheduled');
  }

  Future<void> update(Map<String, dynamic> row, String target) async {
    setState(() => busy = true);
    try {
      if (['present', 'absent', 'late'].contains(target)) {
        await api.request(
          '$lifecycleRoot/interviews/${row['id']}/attendance',
          method: 'POST',
          data: {
            'status': target,
            'expected_version': row['attendance_version'],
            'reason': 'Calendar interview-day desk',
          },
        );
      } else {
        final event = await api.request(
          '/v1/operations/calendar-workspace/events/${row['calendar_event_id']}',
        );
        final detail = event['detail'];
        await api.request(
          '/v1/operations/calendar-workspace/events/${row['calendar_event_id']}',
          method: 'PUT',
          data: {
            ...Map<String, dynamic>.from(detail?['data'] ?? {}),
            'expected_version': detail?['record_version'] ?? 0,
            'live_state': target,
          },
        );
      }
      widget.onChanged();
      await load();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        '${calendarDateLabel(widget.anchor)} · Refreshes every 30 seconds. Wait estimates use scheduled times; they are not live tracking.',
        style: const TextStyle(color: muted),
      ),
      Wrap(
        spacing: 8,
        children: [
          for (final state in [
            'scheduled',
            'waiting',
            'interviewing',
            'completed',
            'delayed',
            'absent',
          ])
            Chip(
              label: Text(
                '${fieldLabel(state)} ${interviews.where((r) => status(r) == state).length}',
              ),
            ),
        ],
      ),
      if (busy) const LinearProgressIndicator(),
      if (error.isNotEmpty)
        Text(error, style: const TextStyle(color: Colors.red)),
      Expanded(
        child: ListView(
          children: [
            if (interviews.isEmpty && !busy)
              const Empty(
                'No interviews on this date',
                'Select another calendar date or schedule interviews.',
              ),
            for (final row in interviews)
              ListTile(
                title: Text('${row['student_name']} · ${row['company_name']}'),
                subtitle: Text(
                  '${calendarClock(calendarWall(DateTime.parse(row['scheduled_at']), widget.zone))} · ${row['round_name']} · ${fieldLabel(status(row))} · ${fieldLabel(row['attendance'])}\nScheduled wait: ${math.max(0, DateTime.parse(row['scheduled_at']).difference(DateTime.now()).inMinutes)} min',
                ),
                trailing: api.can('companies.write')
                    ? PopupMenuButton<String>(
                        tooltip: 'Update candidate status',
                        onSelected: (value) => update(row, value),
                        itemBuilder: (_) => [
                          for (final item in {
                            'present': 'Check in',
                            'late': 'Mark late',
                            'absent': 'Mark absent',
                            'waiting': 'Waiting',
                            'interviewing': 'Interviewing',
                            'delayed': 'Delayed',
                          }.entries)
                            PopupMenuItem(
                              value: item.key,
                              enabled: !busy,
                              child: Text(item.value),
                            ),
                        ],
                      )
                    : null,
              ),
          ],
        ),
      ),
      const Text(
        'Interview completion and results remain in the reviewed interview workflow.',
        style: TextStyle(fontSize: 12, color: muted),
      ),
    ],
  );
}

class CalendarBatchEditor extends StatefulWidget {
  final DateTime anchor;
  final String zone;
  final Map<String, dynamic> catalog, preference;
  final VoidCallback onChanged;
  const CalendarBatchEditor({
    super.key,
    required this.anchor,
    required this.zone,
    required this.catalog,
    required this.preference,
    required this.onChanged,
  });
  @override
  State<CalendarBatchEditor> createState() => _CalendarBatchEditorState();
}

class _CalendarBatchEditorState extends State<CalendarBatchEditor> {
  List<dynamic> rounds = [], applications = [];
  final selected = <String>{};
  final panels = <Map<String, String>>[{}];
  String? roundId;
  late DateTime start = widget.anchor.add(
    Duration(hours: widget.preference['work_start'] ?? 9),
  );
  int days = 1, buffer = 5;
  bool busy = false;
  String error = '';
  Map<String, dynamic>? preview;
  @override
  void initState() {
    super.initState();
    loadRounds();
  }

  Future<void> loadRounds() async {
    try {
      final data = await api.request('$lifecycleRoot/catalog');
      if (mounted) setState(() => rounds = data['rounds'] ?? []);
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> loadCandidates(String id) async {
    setState(() {
      roundId = id;
      selected.clear();
      preview = null;
      busy = true;
      applications = [];
    });
    try {
      final round = rounds.firstWhere((r) => r['id'] == id);
      final all = <dynamic>[];
      var page = 1;
      while (true) {
        final result = await api.request(
          '$lifecycleRoot/applications?${Uri(queryParameters: {'job_role_id': '${round['job_role_id']}', 'page': '$page', 'size': '100'}).query}',
        );
        all.addAll(result['items']);
        if (all.length >= (result['total'] as int)) {
          break;
        }
        page++;
      }
      if (mounted && roundId == id) {
        setState(
          () => applications = all
              .where(
                (r) => [
                  'shortlisted',
                  'assessment_completed',
                  'interviewed',
                  'interviewing',
                ].contains(r['status']),
              )
              .toList(),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = errorText(e));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Future<void> makePreview() async {
    setState(() {
      busy = true;
      error = '';
      preview = null;
    });
    try {
      final data = await api.request(
        '/v1/operations/calendar-workspace/batch/preview',
        method: 'POST',
        data: {
          'round_id': roundId,
          'application_ids': selected.toList(),
          'starts_at': calendarInstant(start, widget.zone).toIso8601String(),
          'ends_at': calendarInstant(
            calendarDate(start).add(Duration(days: days)),
            widget.zone,
          ).toIso8601String(),
          'buffer_minutes': buffer,
          'panels': panels,
          'timezone': widget.zone,
          'work_start': widget.preference['work_start'],
          'work_end': widget.preference['work_end'],
          'work_days': widget.preference['work_days'],
        },
      );
      if (mounted) setState(() => preview = Map<String, dynamic>.from(data));
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Assign candidates in selection order across available panels. Previous-round clearance, room conflicts, student availability and blackouts are checked. Up to 200 candidates per reviewed batch.',
        ),
        if (busy) const LinearProgressIndicator(),
        if (error.isNotEmpty)
          Text(error, style: const TextStyle(color: Colors.red)),
        const SizedBox(height: 12),
        SearchableOptionField(
          label: 'Interview round',
          value: roundId,
          options: {
            for (final row in rounds)
              row['id']: '${row['name']} · ${row['duration_minutes']} min',
          },
          onChanged: (id) {
            if (id != null) loadCandidates(id);
          },
        ),
        const SizedBox(height: 12),
        TextButton.icon(
          onPressed: () async {
            final value = await calendarPickWall(context, start);
            if (value != null) {
              setState(() {
                start = value;
                preview = null;
              });
            }
          },
          icon: const Icon(Icons.schedule),
          label: Text(
            'From ${calendarDateLabel(start)} ${calendarClock(start)}',
          ),
        ),
        DropdownButtonFormField<int>(
          initialValue: days,
          decoration: const InputDecoration(labelText: 'Scheduling window'),
          items: [
            for (final i in [1, 2, 3, 5, 7, 14])
              DropdownMenuItem(value: i, child: Text('$i days')),
          ],
          onChanged: (value) => setState(() {
            days = value!;
            preview = null;
          }),
        ),
        DropdownButtonFormField<int>(
          initialValue: buffer,
          decoration: const InputDecoration(
            labelText: 'Break between candidates',
          ),
          items: [
            for (final i in [0, 5, 10, 15, 30])
              DropdownMenuItem(value: i, child: Text('$i minutes')),
          ],
          onChanged: (value) => setState(() {
            buffer = value!;
            preview = null;
          }),
        ),
        const SizedBox(height: 12),
        for (var index = 0; index < panels.length; index++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Panel ${index + 1}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                SearchableOptionField(
                  label: 'Interviewer',
                  value: panels[index]['interviewer_id'],
                  options: {
                    for (final user in widget.catalog['users'] as List? ?? [])
                      user['id']: user['name'],
                  },
                  onChanged: (value) => setState(() {
                    panels[index]['interviewer_id'] = value ?? '';
                    preview = null;
                  }),
                ),
                const SizedBox(height: 10),
                SearchableOptionField(
                  label: 'Room / resource',
                  value: panels[index]['resource_id'],
                  options: {
                    for (final row
                        in widget.catalog['resources'] as List? ?? [])
                      row['id']: row['name'],
                  },
                  onChanged: (value) => setState(() {
                    panels[index]['resource_id'] = value ?? '';
                    final resource =
                        (widget.catalog['resources'] as List? ?? [])
                            .where((r) => r['id'] == value)
                            .firstOrNull;
                    panels[index]['venue'] = resource?['name'] ?? '';
                    preview = null;
                  }),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  decoration: const InputDecoration(
                    labelText: 'Online meeting link (if no room)',
                  ),
                  onChanged: (value) {
                    panels[index]['meeting_url'] = value;
                    preview = null;
                  },
                ),
              ],
            ),
          ),
        if (panels.length < 12)
          TextButton.icon(
            onPressed: () => setState(() {
              panels.add({});
              preview = null;
            }),
            icon: const Icon(Icons.add),
            label: const Text('Add panel'),
          ),
        Text('${selected.length} candidates selected'),
        if (applications.isNotEmpty)
          TextButton(
            onPressed: () => setState(() {
              selected
                ..clear()
                ..addAll(applications.take(200).map((r) => r['id'] as String));
              preview = null;
            }),
            child: const Text('Select first 200 eligible-status candidates'),
          ),
        SizedBox(
          height: 200,
          child: ListView(
            children: [
              for (final row in applications)
                CheckboxListTile(
                  title: Text(
                    row['student_name'] ?? row['full_name'] ?? row['id'],
                  ),
                  subtitle: Text(fieldLabel(row['status'])),
                  value: selected.contains(row['id']),
                  onChanged: (value) => setState(() {
                    value == true
                        ? selected.add(row['id'])
                        : selected.remove(row['id']);
                    preview = null;
                  }),
                ),
            ],
          ),
        ),
        if (api.can('companies.write'))
          FilledButton(
            onPressed: busy || selected.isEmpty || roundId == null
                ? null
                : makePreview,
            child: const Text('Preview batch schedule'),
          ),
        if (preview != null) ...[
          const SizedBox(height: 16),
          Text(
            'Review ${(preview!['preview'] as List).length} assignments · expires in 5 minutes',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          for (final row in preview!['preview'])
            ListTile(
              title: Text(
                '${applications.where((a) => a['id'] == row['application_id']).firstOrNull?['student_name'] ?? row['student_id']}',
              ),
              subtitle: Text(
                '${calendarDateLabel(calendarWall(DateTime.parse(row['scheduled_at']), widget.zone))} ${calendarClock(calendarWall(DateTime.parse(row['scheduled_at']), widget.zone))} · ${row['venue'] ?? 'Online'}',
              ),
            ),
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setState(() => busy = true);
                    try {
                      await api.request(
                        '/v1/operations/calendar-workspace/batch/${preview!['id']}/confirm',
                        method: 'POST',
                      );
                      widget.onChanged();
                      if (mounted && context.mounted) {
                        toast(context, 'Interview batch scheduled');
                        setState(() => preview = null);
                      }
                    } catch (e) {
                      if (mounted) setState(() => error = errorText(e));
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
            child: const Text('Confirm reviewed assignments'),
          ),
        ],
      ],
    ),
  );
}

class CalendarIcsImport extends StatefulWidget {
  final String zone;
  final VoidCallback onChanged;
  const CalendarIcsImport({
    super.key,
    required this.zone,
    required this.onChanged,
  });
  @override
  State<CalendarIcsImport> createState() => _CalendarIcsImportState();
}

class _CalendarIcsImportState extends State<CalendarIcsImport> {
  String? drive;
  String error = '';
  bool busy = false;
  List<dynamic> rows = [];
  String content = '';
  Future<void> pick() async {
    final result = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['ics'],
    );
    if (result == null || !mounted) return;
    final size = await result.length();
    if (!mounted) return;
    if (size == null || size > 1000000) {
      setState(() => error = 'Choose an ICS file up to 1 MB');
      return;
    }
    setState(() => busy = true);
    try {
      final bytes = await result.readAsBytes();
      content = utf8.decode(bytes);
      final preview = await api.request(
        '/v1/operations/calendar-workspace/ics/preview',
        method: 'POST',
        data: {'content': content, 'drive_id': drive},
      );
      if (mounted) {
        setState(() {
          rows = preview['items'];
          error = '';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = errorText(e));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Import up to 200 concrete events into a selected drive. Review before committing. Recurrence rules and unsupported timezone definitions must be expanded by the source calendar first.',
        ),
        const SizedBox(height: 12),
        CalendarRemoteChoice(
          label: 'Target recruitment drive',
          path: '$operationsRoot/drives',
          value: drive,
          onChanged: (value) => setState(() {
            drive = value;
            rows = [];
          }),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: busy || drive == null ? null : pick,
          icon: const Icon(Icons.upload_file),
          label: const Text('Choose ICS and preview'),
        ),
        if (busy) const LinearProgressIndicator(),
        if (error.isNotEmpty)
          Text(error, style: const TextStyle(color: Colors.red)),
        for (final row in rows)
          ListTile(
            title: Text(row['title']),
            subtitle: Text(
              '${calendarDateLabel(calendarWall(DateTime.parse(row['starts_at']), widget.zone))} ${calendarClock(calendarWall(DateTime.parse(row['starts_at']), widget.zone))}',
            ),
          ),
        if (rows.isNotEmpty && api.can('companies.write'))
          FilledButton(
            onPressed: busy
                ? null
                : () async {
                    setState(() => busy = true);
                    try {
                      await api.request(
                        '/v1/operations/calendar-workspace/ics/commit',
                        method: 'POST',
                        data: {'content': content, 'drive_id': drive},
                      );
                      widget.onChanged();
                      if (mounted && context.mounted) {
                        setState(() => rows = []);
                        toast(context, 'Calendar events imported');
                      }
                    } catch (e) {
                      if (mounted) setState(() => error = errorText(e));
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
            child: Text('Import ${rows.length} reviewed events'),
          ),
      ],
    ),
  );
}

class CalendarPublicBooking extends StatefulWidget {
  final String token;
  const CalendarPublicBooking({super.key, required this.token});
  @override
  State<CalendarPublicBooking> createState() => _CalendarPublicBookingState();
}

class _CalendarPublicBookingState extends State<CalendarPublicBooking> {
  Map<String, dynamic>? data;
  String error = '';
  final name = TextEditingController();
  int selected = 0;
  bool busy = false;
  String get path =>
      '/v1/operations/calendar-workspace/booking/public/${widget.token}';
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final result = await api.request(path);
      if (mounted) setState(() => data = Map<String, dynamic>.from(result));
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> respond(String response) async {
    if (name.text.trim().length < 2) {
      setState(() => error = 'Enter your name');
      return;
    }
    setState(() => busy = true);
    try {
      await api.request(
        path,
        method: 'POST',
        data: {
          'name': name.text.trim(),
          'slot': selected,
          'response': response,
        },
      );
      await load();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'CampusHub · Recruiter scheduling',
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 16),
              Text(
                data?['title'] ?? 'Recruitment invitation',
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (error.isNotEmpty)
                Text(error, style: const TextStyle(color: Colors.red)),
              if (data == null && error.isEmpty)
                const LinearProgressIndicator(),
              if (data != null) ...[
                Text(
                  'Timezone: ${data!['timezone']} · ${fieldLabel(data!['status'])}',
                ),
                if (!['accepted', 'declined'].contains(data!['status'])) ...[
                  const SizedBox(height: 16),
                  TextField(
                    controller: name,
                    decoration: const InputDecoration(labelText: 'Your name'),
                  ),
                  for (
                    var index = 0;
                    index < (data!['slots'] as List).length;
                    index++
                  )
                    ListTile(
                      leading: Icon(
                        selected == index
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: blue,
                      ),
                      title: Text(
                        '${calendarDateLabel(calendarWall(DateTime.parse(data!['slots'][index]['starts_at']), data!['timezone']))} · ${calendarClock(calendarWall(DateTime.parse(data!['slots'][index]['starts_at']), data!['timezone']))} – ${calendarClock(calendarWall(DateTime.parse(data!['slots'][index]['ends_at']), data!['timezone']))}',
                      ),
                      selected: selected == index,
                      onTap: () => setState(() => selected = index),
                    ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: busy ? null : () => respond('accepted'),
                    child: const Text('Confirm selected slot'),
                  ),
                  TextButton(
                    onPressed: busy ? null : () => respond('tentative'),
                    child: const Text('Tentative · ask organizer to follow up'),
                  ),
                  TextButton(
                    onPressed: busy ? null : () => respond('declined'),
                    child: const Text('Decline invitation'),
                  ),
                  const Text(
                    'The selected slot is checked again when you confirm. This link does not expose other calendar events.',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ] else
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      'Your response has been recorded. Contact the placement office if you need to change it.',
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

class CalendarConnectionsPanel extends StatefulWidget {
  const CalendarConnectionsPanel({super.key});
  @override
  State<CalendarConnectionsPanel> createState() =>
      _CalendarConnectionsPanelState();
}

class _CalendarConnectionsPanelState extends State<CalendarConnectionsPanel> {
  Map<String, dynamic> connections = {};
  final attempts = <String, String>{};
  String error = '';
  bool busy = false;
  final root = '/v1/operations/calendar-connections';
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final result = await api.request(root);
      if (mounted) {
        setState(() => connections = Map<String, dynamic>.from(result));
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> action(String provider, String operation) async {
    setState(() => busy = true);
    try {
      if (operation == 'connect') {
        final result = await api.request(
          '$root/$provider/connect',
          method: 'POST',
        );
        attempts[provider] = result['attempt'];
        await openCrmLink(result['url']);
      } else if (operation == 'complete') {
        await api.request(
          '$root/$provider/complete',
          method: 'POST',
          data: {'attempt': attempts[provider]},
        );
        attempts.remove(provider);
      } else {
        await api.request('$root/$provider', method: 'DELETE');
      }
      await load();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Connect an institution account, then publish individual events from their details. Publication is manual and one way. Provider changes are not imported. ICS import/export is also available.',
        ),
        if (busy) const LinearProgressIndicator(),
        if (error.isNotEmpty)
          Text(error, style: const TextStyle(color: Colors.red)),
        for (final provider in ['google', 'outlook'])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  provider == 'google'
                      ? 'Google Calendar'
                      : 'Microsoft Outlook',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                  ),
                ),
                Text(
                  connections[provider]?['connected'] == true
                      ? 'Connected'
                      : connections[provider]?['configured'] == true
                      ? 'Ready to connect'
                      : 'Server OAuth configuration required',
                ),
                if (api.can('admin.write'))
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed:
                            busy || connections[provider]?['configured'] != true
                            ? null
                            : () => action(provider, 'connect'),
                        child: const Text('Connect account'),
                      ),
                      if (attempts[provider] != null)
                        FilledButton(
                          onPressed: busy
                              ? null
                              : () => action(provider, 'complete'),
                          child: const Text('Finish connection'),
                        ),
                      if (connections[provider]?['connected'] == true)
                        TextButton(
                          onPressed: busy
                              ? null
                              : () => action(provider, 'disconnect'),
                          child: const Text(
                            'Disconnect · keep published copies',
                          ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        const Text(
          'An administrator must configure each OAuth client and callback URI plus CALENDAR_ENCRYPTION_KEY on the server. Credentials are encrypted and never shown in the app.',
          style: TextStyle(color: muted, fontSize: 12),
        ),
      ],
    ),
  );
}
