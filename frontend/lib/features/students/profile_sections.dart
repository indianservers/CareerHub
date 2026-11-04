part of '../../main.dart';

String profileDisplayValue(dynamic value) {
  if (value == null || value == '') return '—';
  if (value is bool) return value ? 'Yes' : 'No';
  if (value is List) {
    return value.isEmpty ? '—' : value.map(profileDisplayValue).join(' · ');
  }
  if (value is Map) {
    if (value.isEmpty) return '—';
    return value.entries
        .map((e) => '${fieldLabel(e.key)}: ${profileDisplayValue(e.value)}')
        .join('\n');
  }
  return '$value';
}

IconData profileSectionIcon(String title) {
  final label = title.toLowerCase();
  if (label.contains('document') || label.contains('certificate')) {
    return Icons.description_outlined;
  }
  if (label.contains('project')) return Icons.code;
  if (label.contains('skill') || label.contains('training')) {
    return Icons.auto_awesome_outlined;
  }
  if (label.contains('history') ||
      label.contains('activity') ||
      label.contains('timeline')) {
    return Icons.history;
  }
  if (label.contains('placement') ||
      label.contains('application') ||
      label.contains('interview') ||
      label.contains('offer')) {
    return Icons.work_outline;
  }
  return Icons.person_outline;
}

String profileSectionName(String key) =>
    const {
      'master': 'Personal information',
      'identity-details': 'Identity documents',
      'profile-consent': 'Privacy & consent',
      'placement-history': 'Placement journey',
      'placement-applications': 'Applications',
      'eligibility-results': 'Eligibility',
      'shortlisted-applications': 'Shortlists',
      'placement-interviews': 'Interviews',
      'placement-offers': 'Offers',
      'correction-requests': 'Corrections',
    }[key] ??
    fieldLabel(key);

class ProfileSectionPanel extends StatelessWidget {
  final String title;
  final Widget child;
  final Widget? trailing;
  final String? subtitle;
  final IconData? icon;
  const ProfileSectionPanel(
    this.title, {
    super.key,
    required this.child,
    this.trailing,
    this.subtitle,
    this.icon,
  });
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    decoration: profileDecoration(),
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: EdgeInsets.all(UiLayout.mobile(context) ? 14 : 20),
        child: LayoutBuilder(
          builder: (context, box) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 16,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: box.maxWidth < 700
                        ? box.maxWidth
                        : math.max(
                            180,
                            box.maxWidth - (trailing == null ? 0 : 340),
                          ),
                    child: Row(
                      children: [
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: const Color(0xFFEDF1FF),
                            borderRadius: BorderRadius.circular(11),
                          ),
                          child: Icon(
                            icon ?? profileSectionIcon(title),
                            color: profileBlue,
                            size: 23,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                title,
                                style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: profileInk,
                                ),
                              ),
                              if (subtitle != null) ...[
                                const SizedBox(height: 3),
                                Text(
                                  subtitle!,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: profileMuted,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  ?trailing,
                ],
              ),
              const SizedBox(height: 18),
              child,
            ],
          ),
        ),
      ),
    ),
  );
}

class ProfileSectionNav extends StatelessWidget {
  final String group, selected;
  final dynamic counts;
  final ValueChanged<String> onSelected;
  const ProfileSectionNav({
    super.key,
    required this.group,
    required this.selected,
    required this.counts,
    required this.onSelected,
  });
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(7),
    decoration: profileDecoration(),
    child: SingleChildScrollView(
      key: PageStorageKey('profile-sections-$group'),
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final key in studentGroups[group]!)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: selected == key
                      ? profileBlue
                      : Colors.transparent,
                  foregroundColor: selected == key
                      ? Colors.white
                      : profileMuted,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 13,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(9),
                  ),
                ),
                onPressed: () => onSelected(key),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(profileSectionIcon(key), size: 16),
                    const SizedBox(width: 8),
                    Text(
                      profileSectionName(key),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (counts[key] != null) ...[
                      const SizedBox(width: 7),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: selected == key
                              ? Colors.white.withValues(alpha: .2)
                              : const Color(0xFFEDF2FB),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${counts[key]}',
                          style: const TextStyle(fontSize: 10),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class ProfilePropertyGrid extends StatelessWidget {
  final Map<String, dynamic> values;
  final dynamic labels;
  const ProfilePropertyGrid({super.key, required this.values, this.labels});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (c, b) {
      final n = b.maxWidth >= 1050
          ? 4
          : b.maxWidth >= 650
          ? 3
          : b.maxWidth >= 400
          ? 2
          : 1;
      return Wrap(
        spacing: 20,
        runSpacing: 18,
        children: [
          for (final entry in values.entries)
            SizedBox(
              width: (b.maxWidth - (n - 1) * 20) / n,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fieldLabel(entry.key.replaceAll('_id', '')),
                    style: const TextStyle(fontSize: 11, color: profileMuted),
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    profileDisplayValue(labels?[entry.key] ?? entry.value),
                    style: const TextStyle(
                      fontSize: 14,
                      color: profileInk,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

class ProfilePersonalDetails extends StatelessWidget {
  final dynamic student, properties, labels;
  const ProfilePersonalDetails({
    super.key,
    required this.student,
    required this.properties,
    required this.labels,
  });
  @override
  Widget build(BuildContext context) {
    final available = <String, dynamic>{
      for (final key in (properties as Map).keys)
        if (student[key] != null) '$key': student[key],
    };
    final groups = <(String, IconData, List<String>)>[
      (
        'Identity & personal information',
        Icons.badge_outlined,
        [
          'first_name',
          'middle_name',
          'last_name',
          'preferred_name',
          'full_name',
          'gender',
          'date_of_birth',
          'nationality',
          'blood_group',
        ],
      ),
      (
        'Enrollment & institution',
        Icons.school_outlined,
        [
          'student_code',
          'roll_number',
          'registration_number',
          'university_registration_number',
          'admission_number',
          'department_id',
          'course_id',
          'batch_id',
          'academic_batch_id',
          'campus_id',
          'specialization_id',
          'branch',
          'current_year',
          'current_semester',
          'admission_year',
          'expected_graduation_year',
          'student_status',
          'enrollment_status',
          'admission_mode',
          'admission_category',
          'lateral_entry_flag',
          'transfer_status',
          'actual_graduation_date',
        ],
      ),
    ];
    final used = <String>{};
    final sections = <Widget>[];
    for (final group in groups) {
      final values = <String, dynamic>{
        for (final key in group.$3)
          if (available.containsKey(key)) key: available[key],
      };
      used.addAll(values.keys);
      if (values.isNotEmpty) {
        sections.add(personalGroup(group.$1, group.$2, values));
      }
    }
    final other = <String, dynamic>{
      for (final entry in available.entries)
        if (!used.contains(entry.key)) entry.key: entry.value,
    };
    if (other.isNotEmpty) {
      sections.add(
        personalGroup(
          'Additional information',
          Icons.manage_accounts_outlined,
          other,
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: sections.isEmpty
          ? [
              const Empty(
                'No personal information recorded',
                'Authorized student information will appear here.',
              ),
            ]
          : sections,
    );
  }

  Widget personalGroup(
    String title,
    IconData icon,
    Map<String, dynamic> values,
  ) => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: const Color(0xFFFAFCFF),
      border: Border.all(color: profileBorder),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: profileBlue),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: profileInk,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        ProfilePropertyGrid(values: values, labels: labels),
      ],
    ),
  );
}

class ProfileRecordCard extends StatelessWidget {
  final String title;
  final Widget? subtitle;
  final List<Widget> children;
  final IconData icon;
  final Color color;
  const ProfileRecordCard({
    super.key,
    required this.title,
    this.subtitle,
    required this.children,
    this.icon = Icons.article_outlined,
    this.color = profileBlue,
  });
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    decoration: profileDecoration(),
    clipBehavior: Clip.antiAlias,
    child: Material(
      color: Colors.transparent,
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
        childrenPadding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: color.withValues(alpha: .09),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: color, size: 22),
        ),
        title: Tooltip(
          message: title,
          child: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 15,
              color: profileInk,
            ),
          ),
        ),
        subtitle: subtitle,
        children: children,
      ),
    ),
  );
}

Widget profileRecordSubtitle(String section, dynamic row) => Padding(
  padding: const EdgeInsets.only(top: 7),
  child: Wrap(
    spacing: 8,
    runSpacing: 5,
    children: [
      if (row['verification'] != null)
        profileTag(
          fieldLabel(row['verification']),
          color: row['verification'] == 'verified'
              ? const Color(0xFF079669)
              : row['verification'] == 'rejected'
              ? const Color(0xFFC43636)
              : profileMuted,
        ),
      for (final key in switch (section) {
        'skills' => ['proficiency', 'last_used_year'],
        'projects' => ['technologies', 'role'],
        'certifications' => ['issuer', 'issue_date'],
        'internships' => ['position', 'start_date', 'end_date'],
        'contacts' => ['contact_type', 'label'],
        'documents' => ['document_type_code'],
        _ => <String>[],
      })
        if (row[key] != null)
          profileTag(
            key == 'document_type_code' || key == 'proficiency'
                ? fieldLabel(row[key])
                : profileDisplayValue(row[key]),
            color: const Color(0xFF7444F4),
          ),
    ],
  ),
);

class ProfileStatsStrip extends StatelessWidget {
  final List<(String, String, IconData, Color)> metrics;
  const ProfileStatsStrip({super.key, required this.metrics});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (c, b) {
      final n = b.maxWidth >= 1050
          ? 4
          : b.maxWidth >= 650
          ? 3
          : 2;
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final m in metrics)
              SizedBox(
                width: (b.maxWidth - (n - 1) * 12) / n,
                child: ProfileMetric(
                  label: m.$1,
                  value: m.$2,
                  icon: m.$3,
                  color: m.$4,
                ),
              ),
          ],
        ),
      );
    },
  );
}

class ProfilePlacementMetrics extends StatelessWidget {
  final Map metrics;
  const ProfilePlacementMetrics({super.key, required this.metrics});
  @override
  Widget build(BuildContext context) {
    const preferred = [
      'companies_applied_to',
      'interviews_attended',
      'offers_received',
      'joined_companies',
    ];
    final all = metrics.entries.toList();
    final available = all
        .where((entry) => preferred.contains(entry.key))
        .toList();
    final primary = available.isEmpty ? all.take(4).toList() : available;
    final remaining = all
        .where((entry) => !primary.any((p) => p.key == entry.key))
        .toList();
    Widget cards(List<MapEntry<dynamic, dynamic>> entries) => ProfileStatsStrip(
      metrics: [
        for (final (index, entry) in entries.indexed)
          (
            fieldLabel(entry.key),
            profileDisplayValue(entry.value),
            switch (entry.key) {
              'interviews_attended' => Icons.calendar_month_outlined,
              'offers_received' => Icons.emoji_events_outlined,
              'joined_companies' => Icons.business_outlined,
              _ => Icons.work_outline,
            },
            [
              profileBlue,
              const Color(0xFF7444F4),
              const Color(0xFF079669),
              const Color(0xFFEA790A),
            ][index % 4],
          ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        cards(primary),
        if (remaining.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            dense: true,
            title: const Text(
              'More recruitment metrics',
              style: TextStyle(fontSize: 13, color: profileMuted),
            ),
            children: [cards(remaining)],
          ),
      ],
    );
  }
}

class ProfileActivityEvent extends StatelessWidget {
  final dynamic row;
  const ProfileActivityEvent({super.key, required this.row});
  @override
  Widget build(BuildContext context) {
    final before = row['before_values'] as Map? ?? {},
        after = row['after_values'] as Map? ?? {};
    final changed = <String>{
      ...List<String>.from(row['changed_fields'] ?? []),
      ...before.keys.cast<String>(),
      ...after.keys.cast<String>(),
    };
    return ProfileRecordCard(
      title: '${fieldLabel(row['section'])} · ${fieldLabel(row['action'])}',
      icon: Icons.history,
      color: row['action'] == 'verify' ? const Color(0xFF079669) : profileBlue,
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              localTime(row['created_at']),
              style: const TextStyle(fontSize: 11, color: profileMuted),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 5,
              children: [
                for (final key in changed.take(6)) profileTag(fieldLabel(key)),
                if (changed.length > 6)
                  profileTag('+${changed.length - 6} fields'),
              ],
            ),
          ],
        ),
      ),
      children: [
        if (changed.isEmpty) const Text('No field changes recorded.'),
        for (final key in changed)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: profileBorder)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  profileSectionName(key),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: profileInk,
                  ),
                ),
                const SizedBox(height: 7),
                if (before.containsKey(key) || after.containsKey(key))
                  ProfilePropertyGrid(
                    values: {
                      if (before.containsKey(key))
                        'previous_value': before[key],
                      if (after.containsKey(key)) 'updated_value': after[key],
                    },
                  )
                else
                  const Text(
                    'Field updated',
                    style: TextStyle(color: profileMuted, fontSize: 12),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class ProfileJourneyEvent extends StatelessWidget {
  final dynamic row;
  const ProfileJourneyEvent({super.key, required this.row});
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(16),
    decoration: profileDecoration(),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: const Color(0xFFEAF1FF),
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Icon(
            Icons.work_history_outlined,
            size: 20,
            color: profileBlue,
          ),
        ),
        const SizedBox(width: 15),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 7,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${row['company_name'] ?? 'Recruitment'}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                      color: profileInk,
                    ),
                  ),
                  profileTag(fieldLabel(row['status'] ?? 'not_recorded')),
                ],
              ),
              const SizedBox(height: 6),
              if (row['drive_title'] != null)
                Text(
                  '${row['drive_title']}',
                  style: const TextStyle(color: profileMuted, fontSize: 12),
                ),
              if (row['detail'] != null) ...[
                const SizedBox(height: 6),
                Text(
                  profileDisplayValue(row['detail']),
                  style: const TextStyle(color: profileInk, fontSize: 13),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  const Icon(Icons.schedule, size: 13, color: profileMuted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      localTime(row['at']),
                      style: const TextStyle(color: profileMuted, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
