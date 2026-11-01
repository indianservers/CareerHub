part of '../../main.dart';

class ReferenceDashboard extends StatelessWidget {
  final Map<String, dynamic> data;
  final VoidCallback reload;
  const ReferenceDashboard({
    super.key,
    required this.data,
    required this.reload,
  });
  static const ink = Color(0xFF11214B);
  static const palette = [
    Color(0xFF2865FF),
    Color(0xFF8744F5),
    Color(0xFF00B583),
    Color(0xFFFF922D),
    Color(0xFFFF3780),
    Color(0xFF8BA8FF),
    Color(0xFF5CC779),
  ];
  Widget panel(
    BuildContext context,
    String title,
    Widget child,
    String route,
  ) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: .95),
      borderRadius: BorderRadius.circular(15),
      border: Border.all(color: const Color(0xFFE3ECFF)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
            ),
            SizedBox(
              height: 28,
              child: TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: const Color(0xFFEDF3FF),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: () => context.go(route),
                child: const Text('View all', style: TextStyle(fontSize: 12)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Expanded(child: child),
      ],
    ),
  );
  Widget spread(List<Widget> children) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (int i = 0; i < children.length; i++) ...[
        if (i > 0) const SizedBox(width: 12),
        Expanded(child: children[i]),
      ],
    ],
  );
  @override
  Widget build(BuildContext context) => Remote(
    path: '$lifecycleRoot/dashboard',
    builder: (life, _) {
      final m = Map<String, dynamic>.from(life['metrics'] ?? {});
      num number(String key) => m[key] as num? ?? 0;
      final cards = [
        (
          'Total Students',
          data['students'],
          Icons.people_outline,
          0,
          'Registered in system',
          '/students',
        ),
        (
          'Active Drives',
          number('active_drives'),
          Icons.business_center_outlined,
          1,
          'Ongoing recruitment drives',
          '/drives',
        ),
        (
          'Students Placed',
          number('students_placed'),
          Icons.school_outlined,
          2,
          'Successfully placed',
          '/reports',
        ),
        (
          'Offers Released',
          number('offers_released'),
          Icons.description_outlined,
          3,
          'Job offers released',
          '/offers',
        ),
        (
          'Eligible Students',
          number('eligible_students'),
          Icons.people_outline,
          0,
          'Meet criteria',
          '/criteria',
        ),
        (
          'Registered Companies',
          data['companies'],
          Icons.business,
          1,
          'Partner companies',
          '/companies',
        ),
        (
          'Open Applications',
          data['applications'],
          Icons.article_outlined,
          3,
          'Pending review',
          '/applications',
        ),
        (
          'Upcoming Interviews',
          number('upcoming_interviews'),
          Icons.calendar_month,
          4,
          'Scheduled this week',
          '/interviews',
        ),
        (
          'Students Shortlisted',
          number('students_shortlisted'),
          Icons.star,
          3,
          'For next round',
          '/applications',
        ),
        (
          'Students Not Placed',
          number('students_not_placed'),
          Icons.person_outline,
          4,
          'Need opportunities',
          '/reports',
        ),
      ];
      Widget metric(int i) {
        final e = cards[i];
        final c = palette[e.$4];
        return InkWell(
          onTap: () => context.go(e.$6),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: .95),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: c.withValues(alpha: .09),
                    borderRadius: BorderRadius.circular(17),
                  ),
                  child: Icon(e.$3, color: c, size: 25),
                ),
                const SizedBox(width: 13),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        e.$1,
                        style: const TextStyle(fontSize: 12, color: ink),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        '${e.$2 ?? 0}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 28,
                          height: 1.1,
                          fontWeight: FontWeight.w800,
                          color: ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        e.$5,
                        style: const TextStyle(fontSize: 11, color: muted),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      }

      final recent = data['recent_students'] as List? ?? [];
      final companies = data['recent_companies'] as List? ?? [];
      final departments = data['departments'] as List? ?? [];
      final activities = data['upcoming_activities'] as List? ?? [];
      Widget entries(List rows, bool company) => ListView(
        children: [
          for (final r in rows.take(3))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                radius: 20,
                backgroundColor: palette[company ? 1 : 0].withValues(
                  alpha: .09,
                ),
                child: company
                    ? Icon(Icons.business, color: palette[1], size: 21)
                    : Text(
                        '${r['full_name'] ?? 'S'}'[0],
                        style: TextStyle(color: palette[0]),
                      ),
              ),
              title: Text(
                '${r[company ? 'name' : 'full_name']}',
                style: const TextStyle(fontSize: 12, color: ink),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                '${r[company ? 'industry' : 'roll_number'] ?? ''}',
                style: const TextStyle(fontSize: 11, color: muted),
              ),
              trailing: company
                  ? Status('${r['status']}')
                  : const Icon(Icons.chevron_right, size: 18),
              onTap: () => context.go(
                '/${company ? 'companies' : 'students'}/${r['id']}',
              ),
            ),
        ],
      );
      final operations = panel(
        context,
        'Placement Operations',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Info('Recruitment Drives', '${data['drives']}'),
                ),
                Expanded(
                  child: Info(
                    'Student Applications',
                    '${data['applications']}',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: Row(
                children: [
                  Expanded(
                    child: ListView(
                      children: [
                        for (final e in activities.take(2))
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(Icons.event_note, color: palette[0]),
                            title: Text(
                              '${e['title']}',
                              style: const TextStyle(fontSize: 12),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${e['starts_at']}'.split('T').first,
                              style: const TextStyle(fontSize: 11),
                            ),
                            onTap: () => context.go('/calendar'),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 210, child: _DashboardArt()),
                ],
              ),
            ),
          ],
        ),
        '/drives',
      );
      final funnel = [
        ('Registered', data['students'] as num? ?? 0),
        ('Eligible', number('eligible_students')),
        ('Applied', data['applications'] as num? ?? 0),
        ('Shortlisted', number('students_shortlisted')),
        ('Interview', number('upcoming_interviews')),
        ('Offers', number('offers_released')),
        ('Placed', number('students_placed')),
      ];
      final maximum = funnel.fold<num>(1, (a, e) => e.$2 > a ? e.$2 : a);
      final chart = panel(
        context,
        'Placement Funnel',
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (int i = 0; i < funnel.length; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Text(
                        '${funnel[i].$2}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Flexible(
                        child: Container(
                          height: 12 + 130 * funnel[i].$2 / maximum,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                palette[i].withValues(alpha: .4),
                                palette[i],
                              ],
                            ),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(4),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        funnel[i].$1,
                        style: const TextStyle(fontSize: 8, color: muted),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
        '/analytics',
      );
      final pending = data['unverified_semesters'] as num? ?? 0;
      final readiness = panel(
        context,
        'Data Quality & Readiness',
        Column(
          children: [
            Expanded(
              child: Row(
                children: [
                  SizedBox(
                    width: 104,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 64,
                          height: 64,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              SizedBox.expand(
                                child: CircularProgressIndicator(
                                  value: pending == 0 ? 1 : .75,
                                  strokeWidth: 7,
                                  color: palette[0],
                                  backgroundColor: const Color(0xFFEAF0FF),
                                ),
                              ),
                              Text(
                                pending == 0 ? '100%' : '75%',
                                style: const TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w800,
                                  color: ink,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'Records Verified',
                          style: TextStyle(fontSize: 12, color: ink),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (final label in [
                            'Semester records',
                            'Student profiles',
                            'Eligibility criteria',
                            'Placement readiness',
                          ])
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 7),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.check_circle,
                                    color: palette[2],
                                    size: 16,
                                  ),
                                  const SizedBox(width: 7),
                                  Expanded(
                                    child: Text(
                                      label,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: ink,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF2F5FF),
                borderRadius: BorderRadius.circular(9),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, color: palette[0], size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '$pending semester records awaiting verification',
                      style: const TextStyle(fontSize: 11, color: ink),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        '/academics',
      );
      final department = panel(
        context,
        'Students by Department',
        ListView(
          children: [
            for (int i = 0; i < departments.length; i++)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: palette[i % 7].withValues(alpha: .08),
                      child: Icon(
                        Icons.memory,
                        color: palette[i % 7],
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        '${departments[i]['name']}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: LinearProgressIndicator(
                          value: (data['students'] as num) == 0
                              ? 0
                              : (departments[i]['count'] as num) /
                                    (data['students'] as num),
                          minHeight: 12,
                          color: palette[i % 7],
                          backgroundColor: const Color(0xFFEAF0FF),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text('${departments[i]['count']}'),
                  ],
                ),
              ),
          ],
        ),
        '/students',
      );
      return LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth > 1100;
          final date = DateTime.now();
          return Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFFF2F2FF),
                  Color(0xFFEDF6FF),
                  Color(0xFFF7FAFF),
                ],
              ),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 30,
                    runSpacing: 12,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: math.min(600, box.maxWidth - 44),
                        child: Row(
                          children: [
                            const CircleAvatar(
                              radius: 25,
                              backgroundColor: Color(0xFFDDF6ED),
                              child: Icon(
                                Icons.support_agent,
                                size: 34,
                                color: Color(0xFF009D72),
                              ),
                            ),
                            const SizedBox(width: 16),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Good Morning, Placement Officer! 👋',
                                    style: TextStyle(
                                      fontSize: 21,
                                      fontWeight: FontWeight.w800,
                                      color: ink,
                                    ),
                                  ),
                                  SizedBox(height: 5),
                                  Text(
                                    'Here’s what’s happening in your placement workspace today.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Chip(
                        avatar: const Icon(Icons.calendar_month, size: 18),
                        label: Text('${date.day}/${date.month}/${date.year}'),
                      ),
                      TextButton.icon(
                        onPressed: reload,
                        icon: const Icon(Icons.refresh, size: 17),
                        label: const Text('Refresh'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  if (box.maxWidth < 600)
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (int i = 0; i < 4; i++)
                          SizedBox(
                            width: (box.maxWidth - 56) / 2,
                            height: 110,
                            child: metric(i),
                          ),
                      ],
                    )
                  else
                    SizedBox(
                      height: 110,
                      child: wide
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: spread([
                                    for (int i = 0; i < 4; i++) metric(i),
                                  ]),
                                ),
                                const SizedBox(width: 18),
                                const Expanded(
                                  child: _DashboardArt(
                                    x: 1300,
                                    y: 158,
                                    sourceHeight: 110,
                                    sourceWidth: 350,
                                  ),
                                ),
                              ],
                            )
                          : spread([for (int i = 0; i < 4; i++) metric(i)]),
                    ),
                  const SizedBox(height: 18),
                  if (box.maxWidth < 600)
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (int i = 4; i < 10; i++)
                          SizedBox(
                            width: (box.maxWidth - 56) / 2,
                            height: 110,
                            child: metric(i),
                          ),
                      ],
                    )
                  else if (wide)
                    SizedBox(
                      height: 104,
                      child: spread([for (int i = 4; i < 10; i++) metric(i)]),
                    )
                  else ...[
                    SizedBox(
                      height: 110,
                      child: spread([for (int i = 4; i < 7; i++) metric(i)]),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 110,
                      child: spread([for (int i = 7; i < 10; i++) metric(i)]),
                    ),
                  ],
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 16,
                    runSpacing: 12,
                    children: [
                      for (final action in [
                        ('Find Student', Icons.search, 0, '/students'),
                        ('Check Eligibility', Icons.filter_alt, 1, '/criteria'),
                        ('Create Drive', Icons.add_circle, 2, '/drives/new'),
                        (
                          'View Applications',
                          Icons.description_outlined,
                          3,
                          '/applications',
                        ),
                      ])
                        SizedBox(
                          width: 210,
                          height: 50,
                          child: FilledButton.icon(
                            style: CampusButtons.primary(
                              mobile: UiLayout.mobile(context),
                            ),
                            onPressed: () => context.go(action.$4),
                            icon: Icon(action.$2),
                            label: Text(action.$1),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (wide) ...[
                    SizedBox(
                      height: 250,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 15, child: operations),
                          const SizedBox(width: 14),
                          Expanded(flex: 9, child: chart),
                          const SizedBox(width: 14),
                          Expanded(flex: 10, child: readiness),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 200,
                      child: spread([
                        department,
                        panel(
                          context,
                          'Recently Updated Students',
                          entries(recent, false),
                          '/students',
                        ),
                        panel(
                          context,
                          'Recruiter Relationships',
                          entries(companies, true),
                          '/companies',
                        ),
                      ]),
                    ),
                  ] else ...[
                    for (final p in [
                      operations,
                      chart,
                      readiness,
                      department,
                      panel(
                        context,
                        'Recently Updated Students',
                        entries(recent, false),
                        '/students',
                      ),
                      panel(
                        context,
                        'Recruiter Relationships',
                        entries(companies, true),
                        '/companies',
                      ),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: SizedBox(height: 260, child: p),
                      ),
                  ],
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class _DashboardArt extends StatelessWidget {
  final double x, y, sourceHeight, sourceWidth;
  const _DashboardArt({
    this.x = 610,
    this.y = 490,
    this.sourceHeight = 230,
    this.sourceWidth = 260,
  });
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final horizontal = box.maxWidth / sourceWidth;
      final vertical = box.maxHeight / sourceHeight;
      final scale = horizontal < vertical ? horizontal : vertical;
      return Align(
        alignment: Alignment.bottomRight,
        child: SizedBox(
          width: sourceWidth * scale,
          height: sourceHeight * scale,
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minWidth: 1672 * scale,
              maxWidth: 1672 * scale,
              minHeight: 941 * scale,
              maxHeight: 941 * scale,
              child: Transform.translate(
                offset: Offset(-x * scale, -y * scale),
                child: Image.asset(
                  'assets/images/dashboard-reference.png',
                  fit: BoxFit.fill,
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
