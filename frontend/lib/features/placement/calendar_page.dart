part of '../../main.dart';

Future<DateTime?> pickRecruitmentTime(
  BuildContext context,
  DateTime initial,
) async {
  final day = await showDatePicker(
    context: context,
    initialDate: initial,
    firstDate: DateTime(2020),
    lastDate: DateTime(2040),
  );
  if (day == null || !context.mounted) {
    return null;
  }
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initial),
  );
  return time == null
      ? null
      : DateTime(day.year, day.month, day.day, time.hour, time.minute);
}

class RecruitmentCalendar extends StatefulWidget {
  const RecruitmentCalendar({super.key});
  @override
  State<RecruitmentCalendar> createState() => _RecruitmentCalendarState();
}

class _RecruitmentCalendarState extends State<RecruitmentCalendar> {
  static const root = '/v1/operations/calendar-workspace';
  DateTime anchor = calendarDate(calendarWall(DateTime.now(), 'Asia/Kolkata'));
  String view = 'week', zone = 'Asia/Kolkata', query = '';
  final filters = <String, String>{};
  Map<String, dynamic> catalog = {}, workspace = {};
  List<Map<String, dynamic>> events = [];
  bool loading = true, sidebar = true;
  String? error;
  int generation = 0, preferenceVersion = 0, workStart = 9, workEnd = 18;
  List<int> workDays = [1, 2, 3, 4, 5];
  Timer? ticker, saveTimer;
  final timelineScroll = ScrollController(initialScrollOffset: 540);
  Future<void> preferenceWrites = Future.value();
  DateTime wall(dynamic value) =>
      calendarWall(value is DateTime ? value : DateTime.parse('$value'), zone);
  DateTime instant(DateTime value) => calendarInstant(value, zone);
  String stamp(DateTime value) =>
      '${calendarDateLabel(value)} ${calendarClock(value)} ${zone == 'Asia/Kolkata' ? 'IST' : zone}';
  bool get canWrite => api.can('companies.write');
  DateTime get from => view == 'month'
      ? DateTime.utc(anchor.year, anchor.month, 1).subtract(
          Duration(
            days: DateTime.utc(anchor.year, anchor.month, 1).weekday - 1,
          ),
        )
      : view == 'week'
      ? anchor.subtract(Duration(days: anchor.weekday - 1))
      : anchor;
  DateTime get until => from.add(
    Duration(
      days: view == 'month'
          ? 42
          : view == 'week'
          ? 7
          : view == 'agenda'
          ? 30
          : 1,
    ),
  );
  List<Map<String, dynamic>> get visible =>
      [...events, ...blocks].where((event) {
        final text =
            '${event['title']} ${event['event_type']} ${event['status']}'
                .toLowerCase();
        if (query.isNotEmpty && !text.contains(query.toLowerCase())) {
          return false;
        }
        if (filters['mine'] == 'true' &&
            event['coordinator_id'] != api.user?['id']) {
          return false;
        }
        return true;
      }).toList()..sort(
        (a, b) =>
            DateTime.parse(a['starts_at'])
                .compareTo(DateTime.parse(b['starts_at'])),
      );
  List<Map<String, dynamic>> get blocks => [
    for (final row in workspace['blocks'] as List? ?? [])
      if (calendarOverlaps(
        DateTime.parse(row['data']['starts_at']),
        DateTime.parse(row['data']['ends_at']),
        instant(from),
        instant(until),
      ))
        {
          'id': row['id'],
          'title': row['title'],
          'starts_at': row['data']['starts_at'],
          'ends_at': row['data']['ends_at'],
          'event_type': 'blackout',
          'status': row['data']['kind'],
          'read_only': true,
          'block': true,
          ...Map<String, dynamic>.from(row['data']),
        },
  ];
  List<Map<String, dynamic>> onDay(DateTime day) => visible
      .where(
        (event) => calendarOverlaps(
          wall(event['starts_at']),
          wall(event['ends_at']),
          day,
          day.add(const Duration(days: 1)),
        ),
      )
      .toList();

  @override
  void initState() {
    super.initState();
    initialize();
    ticker = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    timelineScroll.dispose();
    ticker?.cancel();
    saveTimer?.cancel();
    generation++;
    super.dispose();
  }

  Future<void> initialize() async {
    try {
      final result = await Future.wait([
        api.request('$root/catalog'),
        api.request('$root/state'),
      ]);
      if (!mounted) return;
      catalog = Map<String, dynamic>.from(result[0]);
      workspace = Map<String, dynamic>.from(result[1]);
      final pref = workspace['preference'];
      if (pref != null) {
        preferenceVersion = pref['record_version'];
        restore(Map<String, dynamic>.from(pref['data']));
      }
      await load();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = errorText(e);
          loading = false;
        });
      }
    }
  }

  void restore(Map<String, dynamic> data) {
    view = data['view'] ?? 'week';
    zone = calendarTimezones().containsKey(data['timezone'])
        ? data['timezone']
        : 'Asia/Kolkata';
    anchor = calendarDate(
      DateTime.tryParse(data['date'] ?? '') ?? wall(DateTime.now()),
    );
    workStart = data['work_start'] ?? 9;
    workEnd = data['work_end'] ?? 18;
    workDays = List<int>.from(data['work_days'] ?? [1, 2, 3, 4, 5]);
    filters
      ..clear()
      ..addAll(Map<String, String>.from(data['filters'] ?? {}));
    query = filters.remove('q') ?? '';
  }

  Map<String, dynamic> get preference => {
    'date': anchor.toIso8601String(),
    'view': view,
    'timezone': zone,
    'work_start': workStart,
    'work_end': workEnd,
    'work_days': workDays,
    'filters': {...filters, 'q': query},
  };
  void remember() {
    saveTimer?.cancel();
    saveTimer = Timer(const Duration(milliseconds: 500), savePreference);
  }

  void savePreference() {
    final data = Map<String, dynamic>.from(preference);
    preferenceWrites = preferenceWrites.then((_) async {
      if (!mounted) return;
      try {
        final row = await api.request(
          '$root/preferences',
          method: 'PUT',
          data: {...data, 'expected_version': preferenceVersion},
        );
        preferenceVersion = row['record_version'];
      } catch (e) {
        if (mounted) {
          toast(
            context,
            'Calendar preferences were not saved: ${errorText(e)}',
          );
        }
      }
    });
  }

  Future<void> load() async {
    final requestGeneration = ++generation;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final all = <Map<String, dynamic>>[];
      var page = 1;
      while (true) {
        final data = await api.request(
          '$operationsRoot/calendar?${Uri(queryParameters: {'date_from': instant(from).toIso8601String(), 'date_to': instant(until).toIso8601String(), 'page': '$page', 'size': '1000', for (final e in filters.entries)
            if (e.value.isNotEmpty && e.key != 'mine') switch (e.key) {
                'company' => 'company_id',
                'department' => 'department_id',
                'hr' => 'hr_contact_id',
                'student' => 'student_id',
                _ => e.key,
              }: e.value}).query}',
        );
        if (!mounted || requestGeneration != generation) return;
        all.addAll(
          (data['items'] as List).map((e) => Map<String, dynamic>.from(e)),
        );
        if (data['truncated'] != true) {
          break;
        }
        page++;
      }
      if (mounted && requestGeneration == generation) {
        setState(() {
          events = all;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted && requestGeneration == generation) {
        setState(() {
          error = errorText(e);
          loading = false;
        });
      }
    }
  }

  void change(VoidCallback update) {
    setState(update);
    remember();
    load();
  }

  void navigate(int direction) => change(
    () => anchor = view == 'month'
        ? DateTime.utc(anchor.year, anchor.month + direction, 1)
        : anchor.add(
            Duration(
              days:
                  direction *
                  (view == 'week'
                      ? 7
                      : view == 'agenda'
                      ? 30
                      : 1),
            ),
          ),
  );
  Future<void> chooseDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: anchor,
      firstDate: DateTime(2020),
      lastDate: DateTime(2040),
    );
    if (date != null) change(() => anchor = calendarDate(date));
  }

  @override
  Widget build(BuildContext context) => Shortcuts(
    shortcuts: const {
      SingleActivator(LogicalKeyboardKey.arrowLeft, alt: true): _CalendarIntent(
        'previous',
      ),
      SingleActivator(LogicalKeyboardKey.arrowRight, alt: true):
          _CalendarIntent('next'),
      SingleActivator(LogicalKeyboardKey.keyT, alt: true): _CalendarIntent(
        'today',
      ),
      SingleActivator(LogicalKeyboardKey.keyN, alt: true): _CalendarIntent(
        'new',
      ),
    },
    child: Actions(
      actions: {
        _CalendarIntent: CallbackAction<_CalendarIntent>(
          onInvoke: (intent) {
            if (intent.action == 'previous') {
              navigate(-1);
            }
            if (intent.action == 'next') {
              navigate(1);
            }
            if (intent.action == 'today') {
              change(() => anchor = calendarDate(wall(DateTime.now())));
            }
            if (intent.action == 'new' && canWrite) {
              addEvent();
            }
            return null;
          },
        ),
      },
      child: Focus(
        autofocus: true,
        child: PageContent(
          children: [
            Heading(
              'Recruitment calendar',
              'Schedules, readiness and interview operations in one place.',
              action: canWrite
                  ? FilledButton.icon(
                      onPressed: () => addEvent(),
                      icon: const Icon(Icons.add),
                      label: const Text('Create activity'),
                    )
                  : const Text('View-only calendar'),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Show date navigator',
                  onPressed: () => setState(() => sidebar = !sidebar),
                  icon: const Icon(Icons.calendar_view_month),
                ),
                OutlinedButton(
                  onPressed: () =>
                      change(() => anchor = calendarDate(wall(DateTime.now()))),
                  child: const Text('Today'),
                ),
                IconButton(
                  tooltip: 'Previous period · Alt+Left',
                  onPressed: () => navigate(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                TextButton(
                  onPressed: chooseDate,
                  child: Text(
                    view == 'month'
                        ? calendarDateLabel(
                            DateTime.utc(anchor.year, anchor.month, 1),
                          ).substring(2)
                        : calendarDateLabel(anchor),
                  ),
                ),
                IconButton(
                  tooltip: 'Next period · Alt+Right',
                  onPressed: () => navigate(1),
                  icon: const Icon(Icons.chevron_right),
                ),
                for (final mode in [
                  'month',
                  'week',
                  'day',
                  'agenda',
                  'resources',
                ])
                  ChoiceChip(
                    label: Text(fieldLabel(mode)),
                    selected: view == mode,
                    onSelected: (_) => change(() => view = mode),
                  ),
                SizedBox(
                  width: 200,
                  child: TextFormField(
                    initialValue: query,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search loaded events',
                    ),
                    onChanged: (value) {
                      setState(() => query = value);
                      remember();
                    },
                  ),
                ),
                IconButton(
                  tooltip: 'Filters and saved views',
                  onPressed: filterEditor,
                  icon: const Icon(Icons.tune),
                ),
                IconButton(
                  tooltip: 'Refresh calendar',
                  onPressed: loading ? null : load,
                  icon: const Icon(Icons.refresh),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Calendar tools',
                  onSelected: openTool,
                  itemBuilder: (_) => [
                    for (final tool in {
                      'slots': 'Find a slot',
                      'batch': 'Batch interviews',
                      'live': 'Interview-day desk',
                      'blocks': 'Blackouts & holds',
                      if (canWrite) 'resource': 'Add venue / resource',
                      'settings': 'Working hours & timezone',
                      'export': 'Export ICS',
                      'import': 'Import ICS',
                      'integrations': 'Calendar connections',
                    }.entries)
                      PopupMenuItem(value: tool.key, child: Text(tool.value)),
                  ],
                ),
              ],
            ),
            if (filters.isNotEmpty || query.isNotEmpty)
              Wrap(
                spacing: 6,
                children: [
                  for (final entry in filters.entries.where(
                    (e) => e.value.isNotEmpty,
                  ))
                    InputChip(
                      label: Text(
                        '${fieldLabel(entry.key)}: ${labelFor(entry.key, entry.value)}',
                      ),
                      onDeleted: () => change(() => filters.remove(entry.key)),
                    ),
                  TextButton(
                    onPressed: () => change(() {
                      filters.clear();
                      query = '';
                    }),
                    child: const Text('Clear all'),
                  ),
                ],
              ),
            const SizedBox(height: 12),
            Text(
              '${calendarDateLabel(from)} – ${calendarDateLabel(until.subtract(const Duration(days: 1)))} · ${zone == 'Asia/Kolkata' ? 'IST · UTC+05:30' : zone} · ${visible.length} activities',
              style: const TextStyle(color: muted),
            ),
            for (final event
                in events
                    .where((event) {
                      final starts = DateTime.parse(event['starts_at']);
                      final minutes = starts
                          .difference(DateTime.now())
                          .inMinutes;
                      return event['status'] != 'cancelled' &&
                          starts.isAfter(DateTime.now()) &&
                          (event['planning']?['reminder_minutes'] as List? ??
                                  [])
                              .any((m) => minutes <= (m as int));
                    })
                    .take(5))
              ListTile(
                leading: const Icon(
                  Icons.notifications_active_outlined,
                  color: blue,
                ),
                title: Text('Starting soon: ${event['title']}'),
                subtitle: Text(stamp(wall(event['starts_at']))),
                onTap: () => eventDetails(event),
              ),
            if (loading) const LinearProgressIndicator(),
            if (error != null)
              MaterialBanner(
                content: Text(error!),
                actions: [
                  TextButton(onPressed: load, child: const Text('Retry')),
                ],
              ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, box) => Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (sidebar && box.maxWidth >= 1100) ...[
                    SizedBox(width: 220, child: miniNavigator()),
                    const SizedBox(width: 16),
                  ],
                  Expanded(
                    child: box.maxWidth < 700 || view == 'agenda'
                        ? agenda()
                        : view == 'month'
                        ? monthGrid()
                        : timeline(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                for (final type in [
                  'technical_interview',
                  'application_deadline',
                  'company_visit',
                  'blackout',
                ])
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.circle, size: 9, color: calendarColor(type)),
                      const SizedBox(width: 5),
                      Text(
                        type == 'blackout'
                            ? 'Blackouts / holds'
                            : calendarTypes[type]!,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ],
                  ),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Alt+Left/Right: navigate · Alt+T: today · Alt+N: create. Drag events to preview a move. Publish external calendar copies explicitly from event details.',
              style: TextStyle(color: muted, fontSize: 11),
            ),
          ],
        ),
      ),
    ),
  );
  String labelFor(String key, String value) {
    final collection = switch (key) {
      'company' => 'companies',
      'department' => 'departments',
      'hr' => 'contacts',
      'student' => 'students',
      _ => '',
    };
    for (final row in catalog[collection] as List? ?? []) {
      if (row['id'] == value) return row['name'] ?? row['full_name'] ?? value;
    }
    return key == 'mine' ? 'My coordination' : fieldLabel(value);
  }

  Widget miniNavigator() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      CalendarDatePicker(
        key: ValueKey(anchor),
        initialDate: anchor,
        firstDate: DateTime(2020),
        lastDate: DateTime(2040),
        onDateChanged: (date) => change(() => anchor = calendarDate(date)),
      ),
      const Divider(),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('My coordination'),
        value: filters['mine'] == 'true',
        onChanged: (value) => change(
          () =>
              value == true ? filters['mine'] = 'true' : filters.remove('mine'),
        ),
      ),
      TextButton.icon(
        onPressed: saveView,
        icon: const Icon(Icons.bookmark_add_outlined),
        label: const Text('Save this view'),
      ),
      for (final row in workspace['views'] as List? ?? [])
        ListTile(
          dense: true,
          leading: const Icon(Icons.bookmark_outline),
          title: Text(row['name']),
          onTap: () => change(
            () => restore(Map<String, dynamic>.from(row['filters']['state'])),
          ),
        ),
    ],
  );
  Widget agenda() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (visible.isEmpty)
        const Empty(
          'No activities in this period',
          'Choose another date, clear filters, or create an activity.',
        ),
      for (
        var day = from;
        day.isBefore(until);
        day = day.add(const Duration(days: 1))
      )
        if (onDay(day).isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              '${['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][day.weekday - 1]} · ${calendarDateLabel(day)}',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          for (final event in onDay(day))
            ListTile(
              leading: Icon(
                event['block'] == true
                    ? Icons.block
                    : event['read_only'] == true
                    ? Icons.flag_outlined
                    : Icons.event_outlined,
                color: calendarColor(event['event_type']),
              ),
              title: Text(event['title']),
              subtitle: Text(
                '${calendarClock(wall(event['starts_at']))} – ${calendarClock(wall(event['ends_at']))} · ${fieldLabel(event['status'] ?? 'scheduled')}',
              ),
              trailing: canWrite && event['read_only'] != true
                  ? IconButton(
                      tooltip: 'Reschedule',
                      icon: const Icon(Icons.edit_calendar),
                      onPressed: () => reschedulePicker(event),
                    )
                  : null,
              onTap: () => eventDetails(event),
            ),
        ],
    ],
  );
  Widget monthGrid() => Column(
    children: [
      Row(
        children: [
          for (final day in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'])
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  day,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: muted),
                ),
              ),
            ),
        ],
      ),
      for (var week = 0; week < 6; week++)
        SizedBox(
          height: 160,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var day = 0; day < 7; day++)
                Expanded(
                  child: monthCell(from.add(Duration(days: week * 7 + day))),
                ),
            ],
          ),
        ),
    ],
  );
  Widget monthCell(DateTime day) {
    final rows = onDay(day);
    return DragTarget<Map<String, dynamic>>(
      onWillAcceptWithDetails: (_) => canWrite,
      onAcceptWithDetails: (details) => moveEvent(details.data, day),
      builder: (context, candidates, rejected) => Container(
        decoration: BoxDecoration(
          color: candidates.isNotEmpty
              ? const Color(0xFFE8F0FE)
              : day.month == anchor.month
              ? Colors.white
              : const Color(0xFFF5F7FA),
          border: Border.all(color: workspaceLine),
        ),
        padding: const EdgeInsets.all(5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () => change(() {
                anchor = day;
                view = 'day';
              }),
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: Text(
                  '${day.day}',
                  style: TextStyle(
                    color:
                        calendarDate(day) == calendarDate(wall(DateTime.now()))
                        ? blue
                        : navy,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            for (final event in rows.take(3)) eventChip(event),
            if (rows.length > 3)
              InkWell(
                onTap: () => change(() {
                  anchor = day;
                  view = 'day';
                }),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Text(
                    '+${rows.length - 3} more',
                    style: const TextStyle(color: blue, fontSize: 11),
                  ),
                ),
              )
            else if (canWrite)
              Expanded(
                child: InkWell(
                  onTap: () =>
                      addEvent(start: day.add(Duration(hours: workStart))),
                  child: const SizedBox.expand(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget eventChip(Map<String, dynamic> event) =>
      Draggable<Map<String, dynamic>>(
        data: event,
        maxSimultaneousDrags: canWrite && event['read_only'] != true ? 1 : 0,
        feedback: Material(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Text(event['title']),
          ),
        ),
        child: Semantics(
          button: true,
          label: '${event['title']}, ${stamp(wall(event['starts_at']))}',
          child: InkWell(
            onTap: () => eventDetails(event),
            child: Container(
              margin: const EdgeInsets.only(bottom: 3),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: calendarColor(event['event_type'])
                    .withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                '${calendarClock(wall(event['starts_at']))} ${event['title']}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: calendarColor(event['event_type']),
                ),
              ),
            ),
          ),
        ),
      );
  Widget timeline() {
    final lanes = <({String title, DateTime day, String? resource})>[];
    if (view == 'resources') {
      for (final resource in catalog['resources'] as List? ?? []) {
        lanes.add((
          title: resource['name'] as String,
          day: anchor,
          resource: resource['id'] as String,
        ));
      }
      lanes.add((title: 'Unassigned', day: anchor, resource: ''));
    } else {
      for (var i = 0; i < (view == 'week' ? 7 : 1); i++) {
        final day = from.add(Duration(days: i));
        lanes.add((
          title:
              '${['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][day.weekday - 1]} ${day.day}',
          day: day,
          resource: null,
        ));
      }
    }
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: math.max(box.maxWidth, lanes.length * 125.0 + 52),
          child: Column(
            children: [
              Row(
                children: [
                  const SizedBox(width: 52),
                  for (final lane in lanes)
                    Expanded(
                      child: InkWell(
                        onTap: () => change(() {
                          anchor = lane.day;
                          view = 'day';
                        }),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Text(lane.title, textAlign: TextAlign.center),
                        ),
                      ),
                    ),
                ],
              ),
              SizedBox(
                height: 640,
                child: SingleChildScrollView(
                  controller: timelineScroll,
                  child: SizedBox(
                    height: 1440,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 52,
                          child: Stack(
                            children: [
                              for (var hour = 0; hour < 24; hour++)
                                Positioned(
                                  top: hour * 60.0,
                                  left: 0,
                                  child: Text(
                                    '${hour.toString().padLeft(2, '0')}:00',
                                    style: const TextStyle(
                                      color: muted,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        for (final lane in lanes)
                          Expanded(child: timeLane(lane.day, lane.resource)),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget timeLane(DateTime day, String? resource) {
    final rows = onDay(day)
        .where(
          (e) =>
              resource == null ||
              (resource.isEmpty
                  ? (e['resource_ids'] as List? ?? []).isEmpty
                  : (e['resource_ids'] as List? ?? []).contains(resource)),
        )
        .toList();
    final layout = calendarColumns(rows);
    final current = wall(DateTime.now());
    double? rangeStart, rangeEnd;
    return LayoutBuilder(
      builder: (context, box) => DragTarget<Map<String, dynamic>>(
        onWillAcceptWithDetails: (_) => canWrite,
        onAcceptWithDetails: (details) {
          final render = context.findRenderObject() as RenderBox;
          final y = render.globalToLocal(details.offset).dy;
          moveEvent(
            details.data,
            day.add(Duration(minutes: (y / 15).round().clamp(0, 95) * 15)),
            exactTime: true,
          );
        },
        builder: (context, candidates, rejected) => GestureDetector(
          onVerticalDragStart: canWrite
              ? (details) {
                  rangeStart = details.localPosition.dy;
                  rangeEnd = rangeStart;
                }
              : null,
          onVerticalDragUpdate: canWrite
              ? (details) => rangeEnd = details.localPosition.dy
              : null,
          onVerticalDragEnd: canWrite
              ? (details) {
                  if (rangeStart != null) {
                    final minutes =
                        (math.min(rangeStart!, rangeEnd ?? rangeStart!) / 15)
                            .floor()
                            .clamp(0, 95) *
                        15;
                    addEvent(
                      start: day.add(Duration(minutes: minutes)),
                      end: day.add(
                        Duration(
                          minutes:
                              (math.max(rangeStart!, rangeEnd ?? rangeStart!) /
                                      15)
                                  .ceil()
                                  .clamp(1, 96) *
                              15,
                        ),
                      ),
                      resource: resource,
                    );
                  }
                }
              : null,
          child: Stack(
            children: [
              for (var half = 0; half < 48; half++)
                Positioned(
                  top: half * 30.0,
                  left: 0,
                  right: 0,
                  height: 30,
                  child: Semantics(
                    label:
                        'Create activity ${stamp(day.add(Duration(minutes: half * 30)))}',
                    button: canWrite,
                    child: InkWell(
                      onTap: canWrite
                          ? () => addEvent(
                              start: day.add(Duration(minutes: half * 30)),
                              resource: resource,
                            )
                          : null,
                      child: Container(
                        decoration: BoxDecoration(
                          color:
                              !workDays.contains(day.weekday) ||
                                  half / 2 < workStart ||
                                  half / 2 >= workEnd
                              ? const Color(0xFFF3F5F8)
                              : Colors.white,
                          border: Border(
                            top: BorderSide(
                              color: half.isEven
                                  ? workspaceLine
                                  : const Color(0xFFF0F2F5),
                            ),
                            left: const BorderSide(color: workspaceLine),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              for (final row in layout) ...[
                () {
                  final event = row.event;
                  final start = wall(event['starts_at']);
                  final end = wall(event['ends_at']);
                  final top = math
                      .max(0, start.difference(day).inMinutes)
                      .toDouble();
                  final bottom = math
                      .min(1440, end.difference(day).inMinutes)
                      .toDouble();
                  final width = box.maxWidth / row.columns;
                  double resizeDelta = 0;
                  return Positioned(
                    top: top,
                    left: row.column * width + 2,
                    width: math.max(20, width - 4),
                    height: math.max(22, bottom - top),
                    child: Draggable<Map<String, dynamic>>(
                      data: event,
                      maxSimultaneousDrags:
                          canWrite && event['read_only'] != true ? 1 : 0,
                      feedback: Material(
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Text(event['title']),
                        ),
                      ),
                      child: Material(
                        color: calendarColor(event['event_type'])
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(4),
                        child: InkWell(
                          onTap: () => eventDetails(event),
                          child: Stack(
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(4),
                                child: Text(
                                  '${calendarClock(start)} ${event['title']}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: calendarColor(event['event_type']),
                                  ),
                                  overflow: TextOverflow.fade,
                                ),
                              ),
                              if (canWrite && event['read_only'] != true)
                                Positioned(
                                  bottom: 0,
                                  left: 0,
                                  right: 0,
                                  height: 8,
                                  child: GestureDetector(
                                    onVerticalDragStart: (_) => resizeDelta = 0,
                                    onVerticalDragUpdate: (details) =>
                                        resizeDelta += details.delta.dy,
                                    onVerticalDragEnd: (_) {
                                      final minutes =
                                          (resizeDelta / 15).round() * 15;
                                      if (minutes != 0) {
                                        moveEvent(
                                          event,
                                          start,
                                          exactTime: true,
                                          resizedEnd: end.add(
                                            Duration(minutes: minutes),
                                          ),
                                        );
                                      }
                                    },
                                    child: const MouseRegion(
                                      cursor: SystemMouseCursors.resizeUpDown,
                                      child: Center(
                                        child: Icon(
                                          Icons.drag_handle,
                                          size: 10,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }(),
              ],
              if (calendarDate(day) == calendarDate(current))
                Positioned(
                  top: current.hour * 60.0 + current.minute,
                  left: 0,
                  right: 0,
                  child: Container(height: 2, color: const Color(0xFFBD3232)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> reschedulePicker(Map<String, dynamic> event) async {
    final picked = await pickRecruitmentTime(context, wall(event['starts_at']));
    if (picked != null) {
      await moveEvent(
        event,
        DateTime.utc(
          picked.year,
          picked.month,
          picked.day,
          picked.hour,
          picked.minute,
        ),
        exactTime: true,
      );
    }
  }

  Future<void> moveEvent(
    Map<String, dynamic> event,
    DateTime day, {
    bool exactTime = false,
    DateTime? resizedEnd,
  }) async {
    if (!api.can('companies.write')) {
      toast(context, 'Scheduling requires placement staff permission.');
      return;
    }
    if (event['read_only'] == true) {
      await eventDetails(event);
      return;
    }
    final oldStart = wall(event['starts_at']), oldEnd = wall(event['ends_at']);
    final start = exactTime
        ? day
        : DateTime(
            day.year,
            day.month,
            day.day,
            oldStart.hour,
            oldStart.minute,
          );
    final end = resizedEnd ?? start.add(oldEnd.difference(oldStart));
    try {
      final proposal = await api.request(
        '$operationsRoot/calendar/${event['id']}/reschedule-preview',
        method: 'POST',
        data: {
          'starts_at': instant(start).toIso8601String(),
          'ends_at': instant(end).toIso8601String(),
        },
      );
      if (!mounted) {
        return;
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Review recruitment reschedule'),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${event['title']}\n$start â†’ $end'),
                const SizedBox(height: 16),
                Text(
                  'Affected students: ${(proposal['affected_students'] as List).length}',
                ),
                for (final student
                    in (proposal['affected_students'] as List).take(10))
                  Text('${student['name']} Â· ${student['roll_number']}'),
                const SizedBox(height: 12),
                const Text('HR contacts:'),
                for (final hr in proposal['hr_contacts'])
                  Text('${hr['name']} Â· ${hr['email']}'),
                const SizedBox(height: 12),
                Text('Conflicts: ${(proposal['conflicts'] as List).length}'),
                for (final conflict in proposal['conflicts'])
                  Text(
                    conflict['title'],
                    style: const TextStyle(color: Colors.red),
                  ),
                const SizedBox(height: 12),
                const Text(
                  'No external notifications will be sent.',
                  style: TextStyle(color: muted),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: (proposal['conflicts'] as List).isEmpty
                  ? () => Navigator.pop(c, true)
                  : null,
              child: const Text('Confirm reschedule'),
            ),
          ],
        ),
      );
      if (confirmed == true) {
        await api.request(
          '$operationsRoot/calendar/${event['id']}/reschedule',
          method: 'POST',
          data: {'proposal_id': proposal['proposal_id']},
        );
        if (mounted) {
          await load();
          if (mounted) toast(context, 'Schedule updated');
        }
      }
    } catch (e) {
      if (mounted) {
        toast(context, errorText(e));
      }
    }
  }

  Future<void> addEvent({
    DateTime? start,
    DateTime? end,
    String? resource,
  }) async {
    if (!canWrite) return;
    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CalendarActivityEditor(
        start: start ?? anchor.add(Duration(hours: workStart)),
        end: end,
        zone: zone,
        catalog: catalog,
        resource: resource,
      ),
    );
    if (saved == true && mounted) await load();
  }

  Future<void> eventDetails(dynamic raw) async {
    final event = Map<String, dynamic>.from(raw);
    if (event['block'] == true) {
      await showDialog(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(event['title']),
          content: Text(
            '${stamp(wall(event['starts_at']))} – ${stamp(wall(event['ends_at']))}\n${fieldLabel(event['status'])}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      return;
    }
    Widget panel() => CalendarEventPanel(
      event: event,
      catalog: catalog,
      zone: zone,
      onReschedule: () => reschedulePicker(event),
      onChangeEnd: (end) => moveEvent(
        event,
        wall(event['starts_at']),
        exactTime: true,
        resizedEnd: end,
      ),
    );
    final changed = MediaQuery.sizeOf(context).width >= 900
        ? await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (_) => Align(
              alignment: Alignment.centerRight,
              child: SizedBox(width: 650, child: Material(child: panel())),
            ),
          )
        : await showModalBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            isDismissible: false,
            enableDrag: false,
            builder: (_) => panel(),
          );
    if (changed == true && mounted) await load();
  }

  Future<void> saveView() async {
    final saved = await showEditor(
      context,
      'Save calendar view',
      const [FieldSpec('name', 'View name', required: true)],
      {},
      (values) => api.request(
        '$root/views',
        method: 'POST',
        data: {'name': values['name'], 'state': preference},
      ),
    );
    if (saved && mounted) {
      workspace = Map<String, dynamic>.from(await api.request('$root/state'));
      if (mounted) setState(() {});
    }
  }

  Future<void> filterEditor() async {
    await showDialog(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Calendar filters'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final field in {
                  'company': 'companies',
                  'hr': 'contacts',
                  'department': 'departments',
                }.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: CalendarRemoteChoice(
                      label: fieldLabel(field.key),
                      path: field.key == 'company'
                          ? '$operationsRoot/companies'
                          : field.key == 'hr'
                          ? '$operationsRoot/contacts'
                          : '/catalog',
                      collection: field.key == 'department'
                          ? 'departments'
                          : null,
                      value: filters[field.key],
                      onChanged: (id) =>
                          change(() => filters[field.key] = id ?? ''),
                    ),
                  ),
                SearchableOptionField(
                  label: 'Activity type',
                  value: filters['event_type'],
                  options: {'': 'All types', ...calendarTypes},
                  onChanged: (id) =>
                      change(() => filters['event_type'] = id ?? ''),
                ),
                const SizedBox(height: 12),
                SearchableOptionField(
                  label: 'Status',
                  value: filters['status'],
                  options: {
                    '': 'All statuses',
                    for (final status in [
                      'scheduled',
                      'published',
                      'applications_open',
                      'applications_closed',
                      'in_progress',
                      'completed',
                      'cancelled',
                    ])
                      status: fieldLabel(status),
                  },
                  onChanged: (id) => change(() => filters['status'] = id ?? ''),
                ),
                TextButton(
                  onPressed: () async {
                    final id = await selectCalendarStudent(context);
                    if (id != null && mounted) {
                      change(() => filters['student'] = id);
                    }
                  },
                  child: const Text('Choose student'),
                ),
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialog);
                    saveView();
                  },
                  child: const Text('Save current view'),
                ),
                for (final row in workspace['views'] as List? ?? [])
                  ListTile(
                    title: Text(row['name']),
                    onTap: () {
                      Navigator.pop(dialog);
                      change(
                        () => restore(
                          Map<String, dynamic>.from(row['filters']['state']),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> openTool(String tool) async {
    if (tool == 'settings') {
      saveTimer?.cancel();
      savePreference();
      await preferenceWrites;
      if (!mounted) return;
    }
    if (tool == 'resource') {
      final saved = await showEditor(
        context,
        'Add venue / resource',
        const [
          FieldSpec('name', 'Name', required: true),
          FieldSpec(
            'kind',
            'Kind',
            options: {'venue': 'Venue', 'lab': 'Lab', 'equipment': 'Equipment'},
          ),
        ],
        {'kind': 'venue'},
        (values) => api.request(
          '$operationsRoot/calendar/resources',
          method: 'POST',
          data: values,
        ),
      );
      if (saved && mounted) {
        final data = await api.request('$root/catalog');
        if (mounted) setState(() => catalog = Map<String, dynamic>.from(data));
      }
      return;
    }
    if (tool == 'export') {
      await exportCalendarIcs(events);
      return;
    }
    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CalendarToolsDialog(
        tool: tool,
        anchor: anchor,
        zone: zone,
        catalog: catalog,
        workspace: {
          ...workspace,
          'preference': {'record_version': preferenceVersion},
        },
        preference: preference,
      ),
    );
    if (changed == true && mounted) {
      final state = await api.request('$root/state');
      if (!mounted) return;
      setState(() => workspace = Map<String, dynamic>.from(state));
      if (tool == 'settings') {
        final pref = workspace['preference'];
        if (pref != null) {
          preferenceVersion = pref['record_version'];
          restore(Map<String, dynamic>.from(pref['data']));
        }
      }
      await load();
    }
  }
}

class _CalendarIntent extends Intent {
  final String action;
  const _CalendarIntent(this.action);
}
