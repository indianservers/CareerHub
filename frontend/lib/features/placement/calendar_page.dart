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
  DateTime anchor = DateTime.now();
  String view = 'month',
      company = '',
      department = '',
      status = '',
      eventType = '',
      hr = '',
      studentFilter = '';
  int revision = 0;
  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey('catalog-$revision'),
    path: '$operationsRoot/catalog',
    builder: (catalog, _) => Remote(
      key: ValueKey(revision),
      path:
          '$operationsRoot/calendar?${Uri(queryParameters: {'date_from': DateTime(anchor.year, anchor.month - 1, 1).toUtc().toIso8601String(), 'date_to': DateTime(anchor.year, anchor.month + 2, 1).toUtc().toIso8601String(), if (company.isNotEmpty) 'company_id': company, if (department.isNotEmpty) 'department_id': department, if (status.isNotEmpty) 'status': status, if (eventType.isNotEmpty) 'event_type': eventType, if (hr.isNotEmpty) 'hr_contact_id': hr, if (studentFilter.isNotEmpty) 'student_id': studentFilter}).query}',
      builder: (data, reload) {
        final events = data['items'] as List;
        return PageContent(
          children: [
            if (data['truncated'] == true)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'Showing a bounded calendar page. Narrow the date range or filters to see remaining records (${data['total']}).',
                ),
              ),
            if (api.can('companies.write'))
              OutlinedButton.icon(
                icon: const Icon(Icons.meeting_room_outlined),
                label: const Text('Add venue / resource'),
                onPressed: () async {
                  await showEditor(
                    context,
                    'Calendar resource',
                    const [
                      FieldSpec('name', 'Resource name', required: true),
                      FieldSpec(
                        'kind',
                        'Kind (venue / lab / equipment)',
                        required: true,
                      ),
                    ],
                    {'kind': 'venue'},
                    (values) => api.request(
                      '$operationsRoot/calendar/resources',
                      method: 'POST',
                      data: values,
                    ),
                  );
                  if (mounted) setState(() => revision++);
                },
              ),
            Heading(
              'Recruitment calendar',
              'Coordinate venues, resources and recruitment schedules.',
              action: !api.can('companies.write')
                  ? const Tooltip(
                      message: 'Scheduling requires placement staff permission',
                      child: Text('View-only calendar'),
                    )
                  : FilledButton.icon(
                      onPressed: () => addEvent(catalog),
                      icon: const Icon(Icons.add),
                      label: const Text('Add activity'),
                    ),
            ),
            Panel(
              'Calendar views & filters',
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  IconButton(
                    tooltip: 'Previous period',
                    onPressed: () => setState(
                      () => anchor = view == 'month'
                          ? DateTime(anchor.year, anchor.month - 1, 1)
                          : anchor.subtract(
                              Duration(days: view == 'week' ? 7 : 1),
                            ),
                    ),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Text(
                    '${anchor.year}-${anchor.month.toString().padLeft(2, '0')}-${anchor.day.toString().padLeft(2, '0')}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  IconButton(
                    tooltip: 'Next period',
                    onPressed: () => setState(
                      () => anchor = view == 'month'
                          ? DateTime(anchor.year, anchor.month + 1, 1)
                          : anchor.add(Duration(days: view == 'week' ? 7 : 1)),
                    ),
                    icon: const Icon(Icons.chevron_right),
                  ),
                  TextButton(
                    onPressed: () => setState(() => anchor = DateTime.now()),
                    child: const Text('Today'),
                  ),
                  for (final key in ['month', 'week', 'day', 'agenda'])
                    ChoiceChip(
                      label: Text(fieldLabel(key)),
                      selected: view == key,
                      onSelected: (_) => setState(() => view = key),
                    ),
                  SizedBox(
                    width: 190,
                    child: SearchableOptionField(
                      value: company,
                      label: 'Company',
                      options: {
                        '': 'All companies',
                        for (final row in catalog['companies'])
                          '${row['id']}': '${row['name']}',
                      },
                      onChanged: (v) => setState(() => company = v ?? ''),
                    ),
                  ),
                  SizedBox(
                    width: 180,
                    child: DropdownButtonFormField<String>(
                      initialValue: eventType,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Event type',
                      ),
                      items:
                          [
                                '',
                                'company_visit',
                                'pre_placement_talk',
                                'application_deadline',
                                'online_assessment',
                                'aptitude_test',
                                'group_discussion',
                                'technical_interview',
                                'hr_interview',
                                'offer_announcement',
                                'joining_deadline',
                              ]
                              .map(
                                (key) => DropdownMenuItem(
                                  value: key,
                                  child: Text(
                                    key.isEmpty
                                        ? 'All events'
                                        : fieldLabel(key),
                                  ),
                                ),
                              )
                              .toList(),
                      onChanged: (v) => setState(() => eventType = v!),
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: filterEditor,
                    icon: const Icon(Icons.tune),
                    label: const Text('More filters'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final id = await selectCalendarStudent(context);
                      if (id != null) setState(() => studentFilter = id);
                    },
                    icon: const Icon(Icons.person_search_outlined),
                    label: Text(
                      studentFilter.isEmpty
                          ? 'Student-wise view'
                          : 'Change student',
                    ),
                  ),
                  if (studentFilter.isNotEmpty)
                    TextButton(
                      onPressed: () => setState(() => studentFilter = ''),
                      child: const Text('All students'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            LayoutBuilder(
              builder: (context, box) {
                if (view == 'agenda' || box.maxWidth < 650) {
                  return Panel(
                    'Recruitment agenda',
                    child: events.isEmpty
                        ? const Empty(
                            'No scheduled activities',
                            'Add a drive activity or adjust the calendar filters.',
                          )
                        : Column(
                            children: events
                                .map<Widget>((event) => eventTile(event))
                                .toList(),
                          ),
                  );
                }
                if (view == 'day') {
                  final daily = events
                      .where(
                        (event) => sameDate(
                          DateTime.parse(event['starts_at']).toLocal(),
                          anchor,
                        ),
                      )
                      .toList();
                  return Panel(
                    'Day schedule',
                    child: Column(
                      children: [
                        for (final event in daily) eventTile(event),
                        if (daily.isEmpty)
                          const Empty(
                            'No activities this day',
                            'Choose another date or add an activity.',
                          ),
                      ],
                    ),
                  );
                }
                final start = view == 'week'
                    ? DateTime(
                        anchor.year,
                        anchor.month,
                        anchor.day,
                      ).subtract(Duration(days: anchor.weekday - 1))
                    : DateTime(anchor.year, anchor.month, 1).subtract(
                        Duration(
                          days:
                              DateTime(anchor.year, anchor.month, 1).weekday -
                              1,
                        ),
                      );
                final length = view == 'week' ? 7 : 42;
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      children: [
                        Row(
                          children:
                              ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']
                                  .map(
                                    (name) => Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.all(10),
                                        child: Text(
                                          name,
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: muted,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                        ),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 7,
                                childAspectRatio: view == 'week' ? 0.5 : 0.85,
                              ),
                          itemCount: length,
                          itemBuilder: (context, index) {
                            final date = start.add(Duration(days: index));
                            final daily = events
                                .where(
                                  (event) => sameDate(
                                    DateTime.parse(event['starts_at'])
                                        .toLocal(),
                                    date,
                                  ),
                                )
                                .toList();
                            return DragTarget<Map<String, dynamic>>(
                              onWillAcceptWithDetails: (_) => true,
                              onAcceptWithDetails: (details) =>
                                  moveEvent(details.data, date),
                              builder: (context, candidates, rejected) => Container(
                                padding: const EdgeInsets.all(7),
                                decoration: BoxDecoration(
                                  color: candidates.isNotEmpty
                                      ? const Color(0xFFDDE8FF)
                                      : date.month == anchor.month
                                      ? Colors.white
                                      : const Color(0xFFF5F7FC),
                                  border: Border.all(
                                    color: const Color(0xFFE7ECF4),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${date.day}',
                                      style: TextStyle(
                                        fontWeight:
                                            sameDate(date, DateTime.now())
                                            ? FontWeight.w800
                                            : FontWeight.normal,
                                        color: sameDate(date, DateTime.now())
                                            ? blue
                                            : muted,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Expanded(
                                      child: SingleChildScrollView(
                                        child: Column(
                                          children: daily
                                              .map<Widget>(
                                                (
                                                  event,
                                                ) => Draggable<Map<String, dynamic>>(
                                                  maxSimultaneousDrags:
                                                      event['read_only'] == true
                                                      ? 0
                                                      : 1,
                                                  data:
                                                      Map<String, dynamic>.from(
                                                        event,
                                                      ),
                                                  feedback: Material(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          8,
                                                        ),
                                                    color: blue,
                                                    child: Padding(
                                                      padding:
                                                          const EdgeInsets.all(
                                                            12,
                                                          ),
                                                      child: Text(
                                                        event['title'],
                                                        style: const TextStyle(
                                                          color: Colors.white,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                  child: InkWell(
                                                    onTap: () =>
                                                        eventDetails(event),
                                                    child: Container(
                                                      width: double.infinity,
                                                      margin:
                                                          const EdgeInsets.only(
                                                            bottom: 5,
                                                          ),
                                                      padding:
                                                          const EdgeInsets.all(
                                                            6,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: const Color(
                                                          0xFFEAF0FF,
                                                        ),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              6,
                                                            ),
                                                      ),
                                                      child: Text(
                                                        event['title'],
                                                        maxLines: 3,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: const TextStyle(
                                                          fontSize: 10,
                                                          color: blue,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              )
                                              .toList(),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 16),
            const Text(
              'Drag an activity to preview a reschedule. The confirmation shows affected students, HR contacts and conflicts. External notifications are not sent.',
              style: TextStyle(color: muted, height: 1.6),
            ),
          ],
        );
      },
    ),
  );
  bool sameDate(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
  Widget eventTile(dynamic event) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const CircleAvatar(child: Icon(Icons.event_outlined)),
    title: Text(event['title']),
    subtitle: Text(
      '${localTime(event['starts_at'])}\n${fieldLabel(event['event_type'])}',
    ),
    isThreeLine: true,
    trailing: event['read_only'] == true || !api.can('companies.write')
        ? const Tooltip(
            message: 'Edit this milestone in its drive or offer workflow.',
            child: Icon(Icons.link),
          )
        : TextButton(
            onPressed: () async {
              final target = await pickRecruitmentTime(
                context,
                DateTime.parse(event['starts_at']).toLocal(),
              );
              if (target != null) {
                await moveEvent(
                  Map<String, dynamic>.from(event),
                  target,
                  exactTime: true,
                );
              }
            },
            child: const Text('Reschedule'),
          ),
    onTap: () => eventDetails(event),
  );
  Future<void> eventDetails(dynamic event) async {
    await showDialog(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(event['title']),
        content: Text(
          '${fieldLabel(event['event_type'])}\nStarts: ${localTime(event['starts_at'])}\nEnds: ${localTime(event['ends_at'])}\nStatus: ${fieldLabel(event['status'])}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> moveEvent(
    Map<String, dynamic> event,
    DateTime day, {
    bool exactTime = false,
  }) async {
    if (!api.can('companies.write')) {
      toast(context, 'Scheduling requires placement staff permission.');
      return;
    }
    if (event['read_only'] == true) {
      await eventDetails(event);
      return;
    }
    final oldStart = DateTime.parse(event['starts_at']).toLocal(),
        oldEnd = DateTime.parse(event['ends_at']).toLocal();
    final start = exactTime
        ? day
        : DateTime(
            day.year,
            day.month,
            day.day,
            oldStart.hour,
            oldStart.minute,
          );
    final end = start.add(oldEnd.difference(oldStart));
    try {
      final proposal = await api.request(
        '$operationsRoot/calendar/${event['id']}/reschedule-preview',
        method: 'POST',
        data: {
          'starts_at': start.toUtc().toIso8601String(),
          'ends_at': end.toUtc().toIso8601String(),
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
                Text('${event['title']}\n$start → $end'),
                const SizedBox(height: 16),
                Text(
                  'Affected students: ${(proposal['affected_students'] as List).length}',
                ),
                for (final student
                    in (proposal['affected_students'] as List).take(10))
                  Text('${student['name']} · ${student['roll_number']}'),
                const SizedBox(height: 12),
                const Text('HR contacts:'),
                for (final hr in proposal['hr_contacts'])
                  Text('${hr['name']} · ${hr['email']}'),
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
          setState(() => revision++);
        }
      }
    } catch (e) {
      if (mounted) {
        toast(context, errorText(e));
      }
    }
  }

  Future<void> addEvent(dynamic catalog) async {
    final drives = await api.request('$operationsRoot/drives?size=100');
    if (!mounted) {
      return;
    }
    if (await showEditor(
      context,
      'Schedule recruitment activity',
      [
        FieldSpec(
          'drive_id',
          'Recruitment drive',
          required: true,
          options: {
            for (final drive in drives['items']) drive['id']: drive['title'],
          },
        ),
        const FieldSpec('title', 'Activity title', required: true),
        const FieldSpec(
          'event_type',
          'Activity type',
          required: true,
          options: {
            'company_visit': 'Company visit',
            'pre_placement_talk': 'Pre-placement talk',
            'application_deadline': 'Application deadline',
            'online_assessment': 'Online assessment',
            'aptitude_test': 'Aptitude test',
            'group_discussion': 'Group discussion',
            'technical_interview': 'Technical interview',
            'hr_interview': 'HR interview',
            'offer_announcement': 'Offer announcement',
            'joining_deadline': 'Joining deadline',
          },
        ),
        FieldSpec(
          'resource',
          'Venue / resource',
          options: {for (final r in catalog['resources']) r['id']: r['name']},
        ),
        FieldSpec(
          'coordinator_id',
          'Coordinator',
          options: {
            for (final user in catalog['users']) user['id']: user['name'],
          },
        ),
        const FieldSpec(
          'starts_at',
          'Starts (ISO date/time with timezone)',
          required: true,
        ),
        const FieldSpec(
          'ends_at',
          'Ends (ISO date/time with timezone)',
          required: true,
        ),
      ],
      {
        'starts_at': anchor
            .add(const Duration(days: 1))
            .toUtc()
            .toIso8601String(),
        'ends_at': anchor
            .add(const Duration(days: 1, hours: 1))
            .toUtc()
            .toIso8601String(),
      },
      (values) {
        final resource = values.remove('resource');
        values['resource_ids'] = resource == null ? [] : [resource];
        return api.request(
          '$operationsRoot/calendar',
          method: 'POST',
          data: values,
        );
      },
    )) {
      setState(() => revision++);
    }
  }

  Future<void> filterEditor() async {
    final reference = await api.request('/catalog');
    final contacts = await api.request('$operationsRoot/contacts?size=100');
    if (!mounted) return;
    await showEditor(
      context,
      'Calendar filters',
      [
        FieldSpec(
          'department',
          'Department',
          options: {
            for (final row in reference['departments']) row['id']: row['name'],
          },
        ),
        FieldSpec(
          'hr',
          'HR contact',
          options: {
            for (final row in contacts['items']) row['id']: row['full_name'],
          },
        ),
        const FieldSpec(
          'status',
          'Drive status',
          options: {
            'draft': 'Draft',
            'scheduled': 'Scheduled',
            'published': 'Published',
            'applications_open': 'Applications open',
            'applications_closed': 'Applications closed',
            'in_progress': 'In progress',
            'completed': 'Completed',
            'cancelled': 'Cancelled',
          },
        ),
      ],
      {
        'department': department,
        'hr': hr,
        'status': status.isEmpty ? null : status,
      },
      (values) async {
        setState(() {
          department = values['department'] ?? '';
          hr = values['hr'] ?? '';
          status = values['status'] ?? '';
        });
      },
    );
  }
}
