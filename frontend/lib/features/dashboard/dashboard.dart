part of '../../main.dart';

class Dashboard extends StatelessWidget {
  const Dashboard({super.key});
  @override
  Widget build(BuildContext context) => Remote(
    path: '/dashboard',
    builder: (data, reload) {
      if (data.containsKey('student')) {
        return StudentHome(student: data['student']);
      }
      final metrics = [
        (
          'Registered students',
          data['students'],
          Icons.people_outline,
          const Color(0xFFEEF2FF),
          blue,
        ),
        (
          'Company partners',
          data['companies'],
          Icons.business_outlined,
          const Color(0xFFF3EEFF),
          const Color(0xFF8B5BD7),
        ),
        (
          'Active relationships',
          data['active_companies'],
          Icons.handshake_outlined,
          const Color(0xFFE8F8F2),
          const Color(0xFF159573),
        ),
        (
          'Workspace users',
          data['users'],
          Icons.badge_outlined,
          const Color(0xFFFFF3E5),
          const Color(0xFFD9902B),
        ),
      ];
      return PageContent(
        children: [
          const RecruitmentMetrics(),
          const SizedBox(height: 24),
          Heading(
            'Placement office overview',
            'Your campus. Your students. Their next chapter.',
            action: OutlinedButton.icon(
              onPressed: reload,
              icon: const Icon(Icons.refresh, size: 17),
              label: const Text('Refresh'),
            ),
          ),
          Container(
            padding: const EdgeInsets.all(26),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF183B87), Color(0xFF315ED2)],
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'CONNECT TALENT WITH OPPORTUNITY',
                        style: TextStyle(
                          color: Color(0xFFB8CDFD),
                          fontSize: 10,
                          letterSpacing: 1.8,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Every student’s future starts here.',
                        style: TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Build verified profiles and lasting recruiter relationships.',
                        style: TextStyle(
                          color: Color(0xFFD1DEFB),
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: blue,
                        ),
                        onPressed: () => context.go('/students'),
                        icon: const Icon(Icons.arrow_forward, size: 17),
                        label: const Text('Explore students'),
                      ),
                    ],
                  ),
                ),
                if (MediaQuery.sizeOf(context).width > 850)
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Icon(
                      Icons.school_outlined,
                      size: 100,
                      color: Color(0xFF8FACF2),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          LayoutBuilder(
            builder: (_, box) {
              final columns = box.maxWidth > 850
                  ? 4
                  : box.maxWidth > 450
                  ? 2
                  : 1;
              return Wrap(
                spacing: 16,
                runSpacing: 16,
                children: metrics
                    .map(
                      (m) => SizedBox(
                        width: (box.maxWidth - (columns - 1) * 16) / columns,
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: m.$4,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(m.$3, color: m.$5, size: 23),
                                ),
                                const SizedBox(width: 15),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${m.$2}',
                                        style: const TextStyle(
                                          fontSize: 28,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      Text(
                                        m.$1,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    )
                    .toList(),
              );
            },
          ),
          const SizedBox(height: 24),
          Panel(
            'Placement operations',
            trailing: TextButton(
              onPressed: () => context.go('/drives'),
              child: const Text('Manage drives'),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 24,
                  runSpacing: 16,
                  children: [
                    Info(
                      'Recruitment drives',
                      '${data['drives'] ?? 'Not available'}',
                    ),
                    Info(
                      'Student applications',
                      '${data['applications'] ?? 'Not available'}',
                    ),
                  ],
                ),
                for (final event
                    in (data['upcoming_activities'] as List? ?? []))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event_outlined),
                    title: Text(event['title']),
                    subtitle: Text(
                      '${DateTime.parse(event['starts_at']).toLocal()}',
                    ),
                    onTap: () => context.go('/calendar'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          AdaptivePair(
            left: Panel(
              'Students by department',
              child: (data['departments'] as List).isEmpty
                  ? const Empty(
                      'No departments yet',
                      'Add your institution’s departments in Settings.',
                    )
                  : Column(
                      children: (data['departments'] as List)
                          .map<Widget>(
                            (row) => Padding(
                              padding: const EdgeInsets.only(bottom: 17),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 120,
                                    child: Text(
                                      row['name'],
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ),
                                  Expanded(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(5),
                                      child: LinearProgressIndicator(
                                        value: data['students'] == 0
                                            ? 0
                                            : (row['count'] / data['students'])
                                                  .toDouble(),
                                        minHeight: 10,
                                        backgroundColor: const Color(
                                          0xFFEEF2FA,
                                        ),
                                        color: blue,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  Text(
                                    '${row['count']}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                    ),
            ),
            right: Panel(
              'Data quality & readiness',
              child: Column(
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFFFF5E7),
                      child: Icon(
                        Icons.fact_check_outlined,
                        color: Color(0xFFD9902B),
                      ),
                    ),
                    title: Text(
                      '${data['unverified_semesters']} semester records awaiting verification',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: const Text(
                      'Verified records support reliable eligibility.',
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                  ),
                  const Divider(height: 30),
                  const Text(
                    'Verified academic records support reliable, explainable eligibility decisions for your published drives.',
                    style: TextStyle(color: muted, height: 1.7, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          AdaptivePair(
            left: Panel(
              'Recently updated students',
              trailing: TextButton(
                onPressed: () => context.go('/students'),
                child: const Text('View all'),
              ),
              child: (data['recent_students'] as List).isEmpty
                  ? const Empty(
                      'Your student directory starts here',
                      'Add the first student to begin building verified records.',
                    )
                  : Column(
                      children: (data['recent_students'] as List)
                          .map<Widget>(
                            (s) => ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                backgroundColor: const Color(0xFFEEF2FF),
                                child: Text(
                                  s['full_name'][0],
                                  style: const TextStyle(color: blue),
                                ),
                              ),
                              title: Text(
                                s['full_name'],
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              subtitle: Text(
                                s['roll_number'],
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: muted,
                                ),
                              ),
                              trailing: const Icon(
                                Icons.chevron_right,
                                size: 18,
                              ),
                              onTap: () => context.go('/students/${s['id']}'),
                            ),
                          )
                          .toList(),
                    ),
            ),
            right: Panel(
              'Recruiter relationships',
              trailing: TextButton(
                onPressed: () => context.go('/companies'),
                child: const Text('View all'),
              ),
              child: (data['recent_companies'] as List).isEmpty
                  ? const Empty(
                      'Meet your next hiring partner',
                      'Add company details and HR contacts to build your network.',
                      icon: Icons.business_outlined,
                    )
                  : Column(
                      children: (data['recent_companies'] as List)
                          .map<Widget>(
                            (c) => ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const CircleAvatar(
                                backgroundColor: Color(0xFFF3EEFF),
                                child: Icon(
                                  Icons.business,
                                  color: Color(0xFF8B5BD7),
                                  size: 20,
                                ),
                              ),
                              title: Text(
                                c['name'],
                                style: const TextStyle(fontSize: 13),
                              ),
                              subtitle: Text(
                                c['industry'],
                                style: const TextStyle(fontSize: 11),
                              ),
                              trailing: Status(c['status']),
                              onTap: () => context.go('/companies/${c['id']}'),
                            ),
                          )
                          .toList(),
                    ),
            ),
          ),
        ],
      );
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
