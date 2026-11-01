part of '../../main.dart';

class CRMRelationshipsDialog extends StatefulWidget {
  final String id;
  final bool company;
  const CRMRelationshipsDialog({
    super.key,
    required this.id,
    required this.company,
  });
  @override
  State<CRMRelationshipsDialog> createState() => _CRMRelationshipsDialogState();
}

class _CRMRelationshipsDialogState extends State<CRMRelationshipsDialog> {
  dynamic detail, catalog;
  List<dynamic> engagements = [];
  String? error;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final result = await api.request(
        '$crmRoot/${widget.company ? 'companies' : 'contacts'}/${widget.id}',
      );
      final choices = await api.request('$operationsRoot/catalog');
      final events = widget.company
          ? await api.request('$crmRoot/companies/${widget.id}/engagements')
          : null;
      if (mounted) {
        setState(() {
          detail = result;
          catalog = choices;
          engagements = events?['items'] ?? [];
          error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    }
  }

  Future<void> action(Future<void> Function() task) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await task();
      await load();
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> association(bool move) async {
    await showEditor(
      context,
      move ? 'Transfer to a new company' : 'Map another company',
      [
        FieldSpec(
          'company_id',
          'Company / business unit',
          required: true,
          options: {
            for (final c in catalog['companies'])
              if (c['id'] != detail['company_id']) c['id']: c['name'],
          },
        ),
        const FieldSpec('designation', 'Designation'),
        const FieldSpec('business_unit', 'Business unit / department'),
        const FieldSpec(
          'responsibilities',
          'Responsibilities',
          type: 'multiline',
        ),
        const FieldSpec('official_email', 'New company work email'),
        const FieldSpec('business_phone', 'New company work phone'),
        const FieldSpec(
          'reason',
          'Reason for this relationship change',
          required: true,
          type: 'multiline',
        ),
      ],
      {'designation': detail['designation'] ?? ''},
      (v) => api.request(
        '$crmRoot/contacts/${widget.id}/associations',
        method: 'POST',
        data: {
          ...v,
          'move': move,
          'expected_version': detail['record_version'],
        },
      ),
    );
  }

  Future<void> relationAction(Map row, String command) async {
    final company = await api.request(
      '$crmRoot/companies/${row['company_id']}',
    );
    if (!mounted) return;
    await showEditor(
      context,
      '${fieldLabel(command)} company relationship',
      [
        const FieldSpec(
          'reason',
          'Verification evidence / decision reason',
          required: true,
          type: 'multiline',
        ),
        if (command == 'deactivate')
          FieldSpec(
            'replacement_id',
            'Replacement contact',
            options: {
              for (final r in company['contacts'])
                if (r['id'] != row['id'] && r['contact_status'] == 'active')
                  r['id']: r['full_name'],
            },
          ),
      ],
      {},
      (v) => api.request(
        '$crmRoot/contacts/${row['id']}/relationship-action',
        method: 'POST',
        data: {
          ...v,
          'action': command,
          'expected_version': row['record_version'],
        },
      ),
    );
  }

  Future<void> editAssociation(Map row) async {
    await showEditor(
      context,
      'Edit company association',
      const [
        FieldSpec('full_name', 'Name', required: true),
        FieldSpec('designation', 'Designation'),
        FieldSpec('department', 'Business unit / department'),
        FieldSpec('responsibilities', 'Responsibilities', type: 'multiline'),
        FieldSpec('reporting_to', 'Reports to'),
        FieldSpec('official_email', 'Company work email'),
        FieldSpec('business_phone', 'Company work phone'),
        FieldSpec(
          'preferred_channel',
          'Preferred channel',
          options: {
            'email': 'Email',
            'phone': 'Phone',
            'whatsapp': 'WhatsApp',
            'other': 'Other',
          },
        ),
        FieldSpec('availability', 'Preferred outreach hours and timezone'),
      ],
      row,
      (values) => api.request(
        '$crmRoot/contacts/${row['id']}',
        method: 'PATCH',
        data: {
          ...values,
          'company_id': row['company_id'],
          'expected_version': row['record_version'],
        },
      ),
    );
  }

  Future<void> merge() async {
    String? retainedId;
    final saved = await showEditor(
      context,
      'Review duplicate company merge',
      [
        FieldSpec(
          'target_id',
          'Keep this company profile',
          required: true,
          options: {
            for (final c in catalog['companies'])
              if (c['id'] != widget.id) c['id']: c['name'],
          },
        ),
        const FieldSpec(
          'reason',
          'Duplicate evidence and reconciliation reason',
          required: true,
          type: 'multiline',
        ),
      ],
      {},
      (v) async {
        final preview = await api.request(
          '$crmRoot/companies/${widget.id}/merge/preview',
          method: 'POST',
          data: v,
        );
        if (!mounted) return;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Confirm reviewed company consolidation'),
            content: SizedBox(
              width: 600,
              child: SingleChildScrollView(
                child: Text(
                  '${preview['source_name']} → ${preview['target_name']}\n\n${preview['notice']}\n\nLinked records:\n${(preview['references'] as Map).entries.map((e) => '${fieldLabel(e.key)}: ${e.value}').join('\n')}\n\nReason: ${preview['reason']}',
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Confirm merge'),
              ),
            ],
          ),
        );
        if (confirmed != true) {
          throw StateError('Merge cancelled; no records changed.');
        }
        await api.request(
          '$crmRoot/company-merges/${preview['token']}/confirm',
          method: 'POST',
        );
        retainedId = preview['target_id'];
        if (mounted) {
          toast(
            context,
            'Company records consolidated. Source details remain in the archived profile.',
          );
        }
      },
    );
    if (saved && retainedId != null && mounted) {
      Navigator.pop(context);
      context.go('/companies?selected=$retainedId');
    }
  }

  Future<void> engagement(String type, [Map? existing]) async {
    final contacts = await outreachSelectRecords(
      context,
      'Recruiter participants',
      {
        for (final r in detail['contacts'])
          if (r['contact_status'] == 'active') r['id']: r['full_name'],
      },
      initial: List<String>.from(
        existing?['participants']?['contact_ids'] ?? [],
      ),
    );
    if (contacts == null || !mounted) return;
    final users = await outreachSelectRecords(
      context,
      'Internal participants',
      {for (final u in catalog['users']) u['id']: u['name']},
      initial: List<String>.from(
        existing?['participants']?['user_ids'] ?? [api.user?['id']],
      ),
    );
    if (users == null || !mounted) return;
    final resources = await outreachSelectRecords(
      context,
      'Facilities and rooms',
      {for (final r in catalog['resources']) r['id']: r['name']},
      initial: List<String>.from(existing?['resource_ids'] ?? []),
    );
    if (resources == null || !mounted) return;
    final jobs = await api.request(
      '$operationsRoot/jobs?company_id=${widget.id}&size=100',
    );
    if (!mounted) return;
    final outcomes = await outreachSelectRecords(
      context,
      'Resulting hiring opportunities',
      {for (final r in jobs['items']) r['id']: r['job_title']},
      initial: List<String>.from(existing?['participants']?['job_ids'] ?? []),
    );
    if (outcomes == null || !mounted) return;
    final start = DateTime.now().toUtc().add(const Duration(days: 2));
    await showEditor(
      context,
      type == 'campus_visit'
          ? 'Campus visit arrangements'
          : 'Company engagement meeting',
      [
        const FieldSpec('title', 'Purpose / title', required: true),
        const FieldSpec(
          'starts_at',
          'Start time with UTC offset',
          required: true,
        ),
        const FieldSpec('ends_at', 'End time with UTC offset', required: true),
        const FieldSpec('location', 'Meeting / visit location'),
        const FieldSpec(
          'status',
          'Status',
          options: {
            'draft': 'Draft',
            'scheduled': 'Internally scheduled',
            'completed': 'Completed',
            'cancelled': 'Cancelled',
          },
        ),
        const FieldSpec(
          'notes',
          'Agenda, facilities and arrangements',
          type: 'multiline',
        ),
        const FieldSpec(
          'outcome',
          'Actual outcomes and hiring opportunities',
          type: 'multiline',
        ),
        const FieldSpec('follow_title', 'Follow-up task (optional)'),
        const FieldSpec('follow_due', 'Follow-up due time with UTC offset'),
        FieldSpec(
          'follow_owner',
          'Follow-up owner',
          options: {for (final u in catalog['users']) u['id']: u['name']},
        ),
      ],
      {
        'title':
            existing?['title'] ??
            (type == 'campus_visit'
                ? 'Campus hiring visit'
                : 'Placement engagement'),
        'starts_at': existing?['starts_at'] ?? start.toIso8601String(),
        'ends_at':
            existing?['ends_at'] ??
            start.add(const Duration(hours: 1)).toIso8601String(),
        'location': existing?['location'] ?? '',
        'status': existing?['status'] ?? 'scheduled',
        'notes': existing?['notes'] ?? '',
        'outcome': existing?['outcome'] ?? '',
        'follow_owner': api.user?['id'],
      },
      (v) {
        final title = '${v.remove('follow_title') ?? ''}'.trim();
        final due = v.remove('follow_due'), owner = v.remove('follow_owner');
        return api.request(
          existing == null
              ? '$crmRoot/companies/${widget.id}/engagements'
              : '$crmRoot/engagements/${existing['id']}',
          method: existing == null ? 'POST' : 'PUT',
          data: {
            ...v,
            'event_type': type,
            'timezone': 'Asia/Kolkata',
            'contact_ids': contacts,
            'user_ids': users,
            'resource_ids': resources,
            'job_ids': outcomes,
            'request_key': existing?['request_key'] ?? outreachId(),
            if (existing != null)
              'expected_version': existing['record_version'],
            if (title.isNotEmpty)
              'follow_up': {
                'company_id': widget.id,
                'contact_id': contacts.firstOrNull,
                'title': title,
                'due_at': due,
                'assigned_to': owner,
              },
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.company
          ? 'Company engagement & records'
          : 'HR company relationships',
    ),
    content: SizedBox(
      width: 850,
      height: 600,
      child: detail == null
          ? (error == null
                ? const Center(child: CircularProgressIndicator())
                : Text(error!))
          : SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.company ? detail['name'] : detail['full_name'],
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        error!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  const SizedBox(height: 12),
                  if (widget.company) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () =>
                                    action(() => engagement('company_meeting')),
                          child: const Text('Schedule engagement meeting'),
                        ),
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => action(() => engagement('campus_visit')),
                          child: const Text('Record campus visit'),
                        ),
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () => action(() async {
                                  await prepareOutreach(
                                    context,
                                    companyId: widget.id,
                                  );
                                }),
                          child: const Text('Prepare reengagement campaign'),
                        ),
                        if (api.can('admin.write'))
                          OutlinedButton(
                            onPressed: busy ? null : () => action(merge),
                            child: const Text('Merge duplicate company'),
                          ),
                      ],
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'Meetings and visits reserve internal participants and selected facilities. Invitations and messages require separate reviewed communication.',
                      ),
                    ),
                    for (final e in engagements)
                      ListTile(
                        title: Text(e['title']),
                        subtitle: Text(
                          '${e['starts_at']} · ${e['status']}\n${e['outcome'] ?? ''}',
                        ),
                        trailing: TextButton(
                          onPressed: busy
                              ? null
                              : () => action(
                                  () =>
                                      engagement(e['event_type'], Map.from(e)),
                                ),
                          child: const Text('Review / update'),
                        ),
                      ),
                  ] else ...[
                    if (api.can('admin.write'))
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: busy
                                ? null
                                : () => action(() => association(false)),
                            child: const Text('Map another company'),
                          ),
                          OutlinedButton(
                            onPressed: busy
                                ? null
                                : () => action(() => association(true)),
                            child: const Text('Transfer company'),
                          ),
                        ],
                      ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'Each company association has its own work contacts, verification and responsibilities. Historical drives and correspondence retain the association used at the time.',
                      ),
                    ),
                    for (final r in detail['relationships'] ?? [])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${r['company_name'] ?? 'Independent contact'} · ${r['designation'] ?? ''}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              '${r['contact_status']} · ${r['verified_at'] == null ? 'Unverified' : 'Verified'}${r['is_primary'] == true ? ' · Primary' : ''}\n${r['official_email'] ?? 'Email not recorded'} · ${r['business_phone'] ?? 'Phone not recorded'}\n${r['responsibilities'] ?? ''}',
                            ),
                            if (api.can('admin.write') &&
                                r['contact_status'] == 'active')
                              Wrap(
                                spacing: 8,
                                children: [
                                  TextButton(
                                    onPressed: busy
                                        ? null
                                        : () => action(
                                            () => editAssociation(Map.from(r)),
                                          ),
                                    child: const Text('Edit association'),
                                  ),
                                  for (final command in [
                                    'verify',
                                    if (r['company_id'] != null) 'primary',
                                    'deactivate',
                                  ])
                                    TextButton(
                                      onPressed: busy
                                          ? null
                                          : () => action(
                                              () => relationAction(
                                                Map.from(r),
                                                command,
                                              ),
                                            ),
                                      child: Text(fieldLabel(command)),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    const Text(
                      'Engagement history across companies',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    for (final e in detail['activity'] ?? [])
                      ListTile(
                        title: Text(fieldLabel(e['event_type'])),
                        subtitle: Text(
                          '${e['notes']}\n${e['occurred_at'] ?? e['created_at']}',
                        ),
                      ),
                  ],
                ],
              ),
            ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}
