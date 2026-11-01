part of '../../main.dart';

mixin StudentLiveRefresh<T extends StatefulWidget> on State<T> {
  Timer? _poll, _boundary;
  AppLifecycleListener? _lifecycle;
  void refreshStudentData();
  void startStudentRefresh() {
    _lifecycle = AppLifecycleListener(onResume: refreshStudentData);
    _poll = Timer.periodic(const Duration(seconds: 30), (_) {
      if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed ||
          WidgetsBinding.instance.lifecycleState == null) {
        refreshStudentData();
      }
    });
  }

  void scheduleStudentBoundary(Iterable<dynamic> values) {
    _boundary?.cancel();
    final now = DateTime.now();
    final future =
        values
            .map((v) => DateTime.tryParse('$v'))
            .whereType<DateTime>()
            .where((v) => v.isAfter(now))
            .toList()
          ..sort();
    if (future.isNotEmpty) {
      _boundary = Timer(
        future.first.difference(now) + const Duration(milliseconds: 10),
        () {
          if (mounted) {
            setState(() {});
            refreshStudentData();
          }
        },
      );
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _boundary?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard>
    with StudentLiveRefresh<Dashboard> {
  int revision = 0;
  @override
  void initState() {
    super.initState();
    if (api.user?['student_id'] != null) startStudentRefresh();
  }

  @override
  void refreshStudentData() {
    if (mounted) setState(() => revision++);
  }

  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey(revision),
    path: '/dashboard',
    builder: (data, reload) {
      if (data.containsKey('student')) {
        return StudentHome(student: data['student']);
      }
      return ReferenceDashboard(data: data, reload: reload);
    },
  );
}

class StudentHome extends StatelessWidget {
  final dynamic student;
  const StudentHome({super.key, required this.student});
  @override
  Widget build(BuildContext context) {
    if (student == null) {
      return const Empty(
        'Your profile is being prepared',
        'Ask your placement administrator to link your student record.',
      );
    }
    final semesters = student['semesters'] as List;
    final summaries = student['academic_summaries'] as List? ?? [];
    semesters.sort((a, b) => (a['number'] as int).compareTo(b['number']));
    return PageContent(
      children: [
        Heading(
          'Hello, ${student['full_name']}',
          'Your academic journey and placement readiness in one place.',
        ),
        if ((student['required_actions'] as List? ?? []).isNotEmpty) ...[
          Panel(
            'Upcoming deadlines & actions',
            child: Column(
              children: [
                for (final action in student['required_actions'])
                  ListTile(
                    leading: Icon(
                      action['kind'] == 'interview'
                          ? Icons.event_available
                          : action['kind'] == 'offer'
                          ? Icons.verified_outlined
                          : Icons.work_outline,
                    ),
                    title: Text(action['title']),
                    subtitle: Text(
                      '${action['kind'] == 'interview' ? 'Interview' : 'Deadline'}: ${localTime(action['at'])} (local time)',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.go(action['route']),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],
        Panel(
          'Academic snapshot',
          child: Wrap(
            spacing: 32,
            runSpacing: 20,
            children: [
              Info(
                'Current CGPA',
                summaries.isNotEmpty
                    ? '${summaries.first['cgpa'] ?? 'Not computed'} / ${summaries.first['scale']}'
                    : semesters.isEmpty
                    ? 'Not recorded'
                    : '${semesters.last['cgpa'] ?? 'Not recorded'}',
              ),
              Info(
                'Active backlogs',
                summaries.isNotEmpty
                    ? '${summaries.first['active_backlogs']}'
                    : semesters.isEmpty
                    ? 'Not recorded'
                    : '${(student['backlogs'] as List).where((x) => x['cleared_at'] == null).length}',
              ),
              Info('Skills', '${student['skills'].length}'),
              Info('Certifications', '${student['certifications'].length}'),
            ],
          ),
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: () => context.go('/students/${student['id']}'),
          icon: const Icon(Icons.person_outline),
          label: const Text('View my complete profile'),
        ),
        const SizedBox(height: 24),
        Panel(
          'Placement journey',
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              FilledButton.icon(
                onPressed: () => context.go('/opportunities'),
                icon: const Icon(Icons.work_outline),
                label: const Text('Explore eligible opportunities'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/applications'),
                icon: const Icon(Icons.assignment_outlined),
                label: const Text('My applications'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/interviews'),
                icon: const Icon(Icons.event_available_outlined),
                label: const Text('Interview schedule'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/offers'),
                icon: const Icon(Icons.verified_outlined),
                label: const Text('My offers'),
              ),
              OutlinedButton.icon(
                onPressed: () => context.go('/timeline'),
                icon: const Icon(Icons.timeline),
                label: const Text('Placement timeline'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
