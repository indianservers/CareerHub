part of '../../main.dart';

class RecruitmentHeading extends StatelessWidget {
  final String title, subtitle;
  final Widget? action;
  final IconData icon;
  const RecruitmentHeading(
    this.title,
    this.subtitle, {
    super.key,
    this.action,
    this.icon = Icons.work_outline,
  });
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(22),
    margin: const EdgeInsets.only(bottom: 18),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFFEDF3FF), Color(0xFFF7F5FF), Color(0xFFF5FCFF)],
      ),
      border: Border.all(color: profileBorder),
      borderRadius: BorderRadius.circular(16),
    ),
    child: LayoutBuilder(
      builder: (context, box) => Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 20,
        runSpacing: 16,
        children: [
          SizedBox(
            width: box.maxWidth < 700
                ? box.maxWidth
                : box.maxWidth - (action == null ? 0 : 230),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  child: Icon(icon, color: profileBlue, size: 27),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w800,
                          color: profileInk,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: profileMuted,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          ?action,
        ],
      ),
    ),
  );
}

/// A wrapping record header keeps status and actions usable on small screens.
class RecruitmentRecord extends StatelessWidget {
  final Widget title;
  final Widget? leading, subtitle, trailing;
  final List<Widget>? children;
  const RecruitmentRecord({
    super.key,
    required this.title,
    this.leading,
    this.subtitle,
    this.trailing,
    this.children,
  });
  @override
  Widget build(BuildContext context) {
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DefaultTextStyle.merge(
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: profileInk,
          ),
          child: title,
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 8),
          DefaultTextStyle.merge(
            style: const TextStyle(
              fontSize: 13,
              color: profileMuted,
              height: 1.55,
            ),
            child: subtitle!,
          ),
        ],
        if (trailing != null) ...[const SizedBox(height: 12), trailing!],
      ],
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: profileDecoration(),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: children == null
            ? Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (leading != null) ...[
                      leading!,
                      const SizedBox(width: 14),
                    ],
                    Expanded(child: header),
                  ],
                ),
              )
            : ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                childrenPadding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
                shape: const Border(),
                collapsedShape: const Border(),
                leading: leading,
                title: header,
                children: [
                  const Divider(color: profileBorder),
                  const SizedBox(height: 12),
                  ...children!,
                ],
              ),
      ),
    );
  }
}

class RecruitmentSummary extends StatelessWidget {
  final dynamic data;
  final String kind;
  const RecruitmentSummary({super.key, required this.data, required this.kind});
  @override
  Widget build(BuildContext context) {
    final rows = data['items'] as List? ?? [];
    int count(List<String> states) => rows
        .where(
          (r) => states.contains('${r['effective_status'] ?? r['status']}'),
        )
        .length;
    final metrics = <(String, String, IconData, Color)>[
      (
        'Matching $kind',
        '${data['total'] ?? 0}',
        Icons.folder_copy_outlined,
        profileBlue,
      ),
      (
        'On this page',
        '${rows.length}',
        Icons.view_list_outlined,
        const Color(0xFF7444F4),
      ),
      if (kind == 'applications') ...[
        (
          'Shortlisted · this page',
          '${count(['shortlisted'])}',
          Icons.person_search_outlined,
          const Color(0xFF079669),
        ),
        (
          'Selected · this page',
          '${count(['selected', 'offer_released'])}',
          Icons.verified_outlined,
          const Color(0xFFD17B15),
        ),
      ] else if (kind == 'offers') ...[
        (
          'Accepted · this page',
          '${count(['accepted'])}',
          Icons.handshake_outlined,
          const Color(0xFF079669),
        ),
        (
          'Joined · this page',
          '${count(['joined'])}',
          Icons.apartment_outlined,
          const Color(0xFFD17B15),
        ),
      ] else ...[
        (
          'Scheduled · this page',
          '${count(['scheduled'])}',
          Icons.event_available_outlined,
          const Color(0xFF079669),
        ),
        (
          rows.any((r) => r.containsKey('attendance'))
              ? 'Present · this page'
              : 'Completed · this page',
          rows.any((r) => r.containsKey('attendance'))
              ? '${rows.where((r) => r['attendance'] == 'present').length}'
              : '${count(['completed'])}',
          Icons.how_to_reg_outlined,
          const Color(0xFFD17B15),
        ),
      ],
    ];
    return ProfileStatsStrip(metrics: metrics);
  }
}
