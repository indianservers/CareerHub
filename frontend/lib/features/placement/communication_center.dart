part of '../../main.dart';

const communicationRoot = '/v1/communications';

class CommunicationCenter extends StatefulWidget {
  const CommunicationCenter({super.key});
  @override
  State<CommunicationCenter> createState() => _CommunicationCenterState();
}

class _CommunicationCenterState extends State<CommunicationCenter> {
  int revision = 0, page = 1;
  Future<void> action(Future<dynamic> Function() run) async {
    try {
      await run();
      if (mounted) setState(() => revision++);
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey(revision),
    path: '$communicationRoot/templates',
    builder: (templates, _) => PageContent(
      children: [
        Heading(
          'Communication center',
          'Reusable templates, reviewed audiences and delivery history.',
          action: FilledButton.icon(
            onPressed: () => compose(templates),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Compose'),
          ),
        ),
        Remote(
          path: '$communicationRoot/configuration',
          builder: (configuration, _) => Panel(
            'Delivery configuration',
            child: Text(
              configuration['external_delivery_enabled'] == true
                  ? 'External delivery is available for channels configured in external mode. Provider acceptance and delivery are tracked separately.'
                  : 'External delivery is disabled. Email and WhatsApp remain local previews. In-app messages appear in the recipient inbox.',
            ),
          ),
        ),
        const SizedBox(height: 16),
        TextButton.icon(
          onPressed: () => context.go('/placement/outreach'),
          icon: const Icon(Icons.mark_email_read_outlined),
          label: const Text(
            'Company outreach and reviewed candidate submissions',
          ),
        ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            if (api.can('admin.write'))
              OutlinedButton(
                onPressed: () => action(
                  () => api.request(
                    '$communicationRoot/templates/initialize',
                    method: 'POST',
                    data: {},
                  ),
                ),
                child: const Text('Initialize 12 standard templates'),
              ),
            if (api.can('admin.write'))
              OutlinedButton(
                onPressed: configure,
                child: const Text('Provider configuration'),
              ),
            if (api.can('admin.write'))
              OutlinedButton(
                onPressed: createTemplate,
                child: const Text('Create template'),
              ),
            OutlinedButton(
              onPressed: () => context.go('/communications/drafts'),
              child: const Text('Existing drive drafts'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Panel(
          'Message templates · ${(templates['items'] as List).length}',
          child: SizedBox(
            height: 300,
            child: ListView(
              children: [
                for (final row in templates['items'])
                  ExpansionTile(
                    title: Text(row['name']),
                    subtitle: Text(
                      '${row['channel']} · ${row['approved'] == true ? 'Approved' : 'Approval required'}',
                    ),
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: SelectableText(
                          '${row['subject']}\n\n${row['body']}',
                        ),
                      ),
                      if (api.can('admin.write'))
                        TextButton(
                          onPressed: () =>
                              createTemplate(Map<String, dynamic>.from(row)),
                          child: const Text('Edit template'),
                        ),
                    ],
                  ),
                if ((templates['items'] as List).isEmpty)
                  const Empty(
                    'No templates yet',
                    'An officer can initialize the standard templates.',
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Remote(
          path: '$communicationRoot/history?page=$page',
          builder: (history, _) => Panel(
            'Outbox and notification history',
            child: Column(
              children: [
                for (final row in history['items'])
                  ExpansionTile(
                    title: Text(row['subject']),
                    subtitle: Text(
                      '${row['channel']} · ${row['status']} · attempts ${row['attempts']}',
                    ),
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: SelectableText(
                          '${row['body']}\n${row['error_code'] ?? ''}',
                        ),
                      ),
                      if (row['status'] == 'reconciliation_required' &&
                          api.can('admin.write'))
                        TextButton(
                          onPressed: () async {
                            await showEditor(
                              context,
                              'Reconcile provider outcome',
                              const [
                                FieldSpec(
                                  'outcome',
                                  'Confirmed outcome',
                                  required: true,
                                  options: {
                                    'not_sent': 'Confirmed not sent: retry',
                                    'submitted': 'Provider accepted',
                                    'delivered': 'Confirmed delivered',
                                    'failed': 'Confirmed failed',
                                  },
                                ),
                                FieldSpec('provider_id', 'Provider reference'),
                                FieldSpec(
                                  'evidence',
                                  'Provider evidence / review note',
                                  required: true,
                                  type: 'multiline',
                                ),
                              ],
                              {},
                              (values) => api.request(
                                '$communicationRoot/deliveries/${row['id']}/reconcile',
                                method: 'POST',
                                data: {
                                  ...values,
                                  'expected_status': 'reconciliation_required',
                                },
                              ),
                            );
                            if (mounted) setState(() => revision++);
                          },
                          child: const Text('Reconcile provider outcome'),
                        ),
                      if (row['status'] == 'failed' &&
                          (row['attempts'] as num) < 3)
                        TextButton(
                          onPressed: () => action(
                            () => api.request(
                              '$communicationRoot/deliveries/${row['id']}/retry',
                              method: 'POST',
                              data: {},
                            ),
                          ),
                          child: const Text('Retry with backoff'),
                        ),
                    ],
                  ),
                if ((history['items'] as List).isEmpty)
                  const Empty(
                    'No messages',
                    'Compose a message and review its audience before queuing.',
                  ),
                lifecyclePager(
                  page,
                  history['total'],
                  (value) => setState(() => page = value),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
  Future<void> compose(dynamic templates) => composeStudentMessage(
    context,
    templates,
    onQueued: () => setState(() => revision++),
  );

  Future<void> configure() async {
    final data = await api.request('$communicationRoot/configuration');
    if (!mounted) return;
    final existingEmail = (data['items'] as List)
        .where((r) => r['channel'] == 'email')
        .firstOrNull;
    await showEditor(
      context,
      'Provider configuration',
      [
        FieldSpec(
          'mode',
          'Delivery mode',
          required: true,
          options: {
            'local': 'Local preview',
            if (data['external_delivery_enabled'] == true)
              'external': 'External provider',
          },
        ),
        FieldSpec(
          'channel',
          'Channel',
          required: true,
          options: {'email': 'Email', 'whatsapp': 'WhatsApp Business'},
          selectionValues: {
            for (final channel in ['email', 'whatsapp'])
              channel: {
                'mode':
                    ((data['items'] as List)
                                .where((r) => r['channel'] == channel)
                                .firstOrNull?['mode'] ??
                            'local')
                        .toString(),
                'sender':
                    ((data['items'] as List)
                                .where((r) => r['channel'] == channel)
                                .firstOrNull?['sender'] ??
                            '')
                        .toString(),
                'enabled':
                    ((data['items'] as List)
                                .where((r) => r['channel'] == channel)
                                .firstOrNull?['enabled'] ??
                            true)
                        .toString(),
              },
          },
        ),
        FieldSpec('sender', 'Sender label (no credentials)'),
        FieldSpec(
          'enabled',
          'Channel state',
          options: {'true': 'Enabled', 'false': 'Disabled'},
        ),
      ],
      {
        'channel': 'email',
        'enabled': '${existingEmail?['enabled'] ?? true}',
        'mode': existingEmail?['mode'] ?? 'local',
        'sender': existingEmail?['sender'] ?? '',
      },
      (values) async {
        final existing = (data['items'] as List).where(
          (r) => r['channel'] == values['channel'],
        );
        return api.request(
          '$communicationRoot/configuration',
          method: 'POST',
          data: {
            ...values,
            'enabled': values['enabled'] != 'false',
            if (existing.isNotEmpty)
              'expected_version': existing.first['record_version'],
          },
        );
      },
    );
  }

  Future<void> createTemplate([Map<String, dynamic>? existing]) async {
    await showEditor(
      context,
      existing == null ? 'Create reusable template' : 'Edit reusable template',
      const [
        FieldSpec(
          'key',
          'Unique key (lowercase / underscores)',
          required: true,
        ),
        FieldSpec('name', 'Name', required: true),
        FieldSpec(
          'channel',
          'Channel',
          required: true,
          options: {
            'email': 'Email',
            'in_app': 'In-app',
            'whatsapp': 'WhatsApp Business',
          },
        ),
        FieldSpec(
          'provider_template',
          'Official WhatsApp approved template name (optional)',
        ),
        FieldSpec(
          'approved',
          'Record existing provider approval',
          options: {'false': 'Not approved', 'true': 'Approved by provider'},
        ),
        FieldSpec('subject', 'Subject', required: true),
        FieldSpec(
          'body',
          'Body: {student_name}, {company}, {job_role}, {drive_date}, {venue}, {application_deadline}',
          required: true,
          type: 'multiline',
        ),
      ],
      {
        'channel': 'email',
        'approved': 'false',
        ...?existing,
        if (existing != null) 'approved': '${existing['approved']}',
      },
      (values) => api.request(
        existing == null
            ? '$communicationRoot/templates'
            : '$communicationRoot/templates/${existing['id']}?expected_version=${existing['record_version']}',
        method: existing == null ? 'POST' : 'PUT',
        data: {...values, 'approved': values['approved'] == 'true'},
      ),
    );
    if (mounted) setState(() => revision++);
  }
}

class NotificationInbox extends StatefulWidget {
  const NotificationInbox({super.key});
  @override
  State<NotificationInbox> createState() => _NotificationInboxState();
}

class _NotificationInboxState extends State<NotificationInbox> {
  int revision = 0, page = 1;
  @override
  Widget build(BuildContext context) => Remote(
    key: ValueKey('$revision:$page'),
    path: '$communicationRoot/inbox?page=$page',
    builder: (data, _) => PageContent(
      children: [
        Heading(
          'Notifications',
          '${data['unread']} unread · Updates available to your account.',
          action: OutlinedButton(
            onPressed: () => setState(() => revision++),
            child: const Text('Refresh'),
          ),
        ),
        if (api.user?['student_id'] != null)
          Wrap(
            spacing: 12,
            children: [
              for (final channel in ['email', 'whatsapp'])
                OutlinedButton(
                  onPressed: () => consent(channel),
                  child: Text('$channel preferences'),
                ),
            ],
          ),
        for (final row in data['items'])
          Panel(
            row['subject'],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Status(row['priority']),
                Text(row['body']),
                Text('${row['category']} · ${row['created_at']}'),
                if (row['read_at'] == null)
                  TextButton(
                    onPressed: () async {
                      try {
                        await api.request(
                          '$communicationRoot/inbox/${row['id']}/read',
                          method: 'POST',
                          data: {},
                        );
                        if (mounted) setState(() => revision++);
                      } catch (e) {
                        if (context.mounted) toast(context, errorText(e));
                      }
                    },
                    child: const Text('Mark read'),
                  ),
              ],
            ),
          ),
        if ((data['items'] as List).isEmpty)
          const Empty(
            'No notifications',
            'New authorized placement updates will appear here.',
          ),
        lifecyclePager(
          page,
          data['total'],
          (value) => setState(() => page = value),
        ),
      ],
    ),
  );
  Future<void> consent(String channel) async {
    final allowed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text('$channel communication consent'),
        content: const Text(
          'Choose whether this institution may contact you through this channel. Local mode does not send externally. You may opt out at any time.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Opt out'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Allow'),
          ),
        ],
      ),
    );
    if (allowed == null) return;
    try {
      await api.request(
        '$communicationRoot/consent',
        method: 'POST',
        data: {
          'channel': channel,
          'allowed': allowed,
          'source': 'Student portal explicit preference',
        },
      );
      if (mounted) toast(context, 'Preference saved.');
    } catch (e) {
      if (mounted) toast(context, errorText(e));
    }
  }
}

class AccountSecurityPage extends StatelessWidget {
  const AccountSecurityPage({super.key});
  @override
  Widget build(BuildContext context) => PageContent(
    children: [
      Heading(
        'Account security',
        'Changing your password signs out all active sessions.',
      ),
      FilledButton(
        onPressed: () async {
          final saved = await showEditor(
            context,
            'Change password',
            const [
              FieldSpec(
                'current_password',
                'Current password',
                required: true,
                type: 'password',
              ),
              FieldSpec(
                'new_password',
                'New password (12+ characters, uppercase and digit)',
                required: true,
                type: 'password',
              ),
            ],
            {},
            (values) => api.request(
              '/auth/change-password',
              method: 'POST',
              data: values,
            ),
          );
          if (saved) {
            await api.logout().catchError((_) {});
            if (context.mounted) context.go('/login');
          }
        },
        child: const Text('Change password'),
      ),
      const SizedBox(height: 16),
      Remote(
        path: '/auth/mfa/status',
        builder: (status, reload) => Panel(
          'Authenticator protection',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                status['enabled'] == true
                    ? 'Multi-factor authentication is enabled.'
                    : 'Protect sign-in with an authenticator app.',
              ),
              if (status['enabled'] != true && status['configured'] == true)
                FilledButton(
                  onPressed: () async {
                    dynamic challenge;
                    final ready = await showEditor(
                      context,
                      'Confirm your password',
                      const [
                        FieldSpec(
                          'password',
                          'Current password',
                          required: true,
                          type: 'password',
                        ),
                      ],
                      {},
                      (values) async {
                        challenge = await api.request(
                          '/auth/mfa/enroll',
                          method: 'POST',
                          data: values,
                        );
                      },
                    );
                    if (!ready || !context.mounted) return;
                    final code = await mfaCodeDialog(context, challenge);
                    if (code == null) return;
                    try {
                      final result = await api.finishMfa(
                        challenge['challenge'],
                        code,
                      );
                      if (context.mounted && result['recovery_codes'] != null) {
                        await showMfaRecoveryCodes(
                          context,
                          result['recovery_codes'],
                        );
                      }
                      reload();
                    } catch (e) {
                      if (context.mounted) toast(context, errorText(e));
                    }
                  },
                  child: const Text('Set up authenticator'),
                ),
              if (status['enabled'] == true) ...[
                Text(
                  '${status['recovery_codes_remaining'] ?? 0} recovery codes remaining',
                ),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: () =>
                          manageMfa(context, 'recovery-codes', reload),
                      child: const Text('Renew recovery codes'),
                    ),
                    if (status['can_disable'] == true)
                      OutlinedButton(
                        onPressed: () => manageMfa(context, 'disable', reload),
                        child: const Text('Turn off authenticator'),
                      ),
                  ],
                ),
              ],
              if (status['configured'] != true)
                const Text(
                  'An administrator must configure the MFA encryption key.',
                ),
            ],
          ),
        ),
      ),
    ],
  );
}

Future<void> manageMfa(
  BuildContext context,
  String action,
  VoidCallback reload,
) async {
  dynamic result;
  final saved = await showEditor(
    context,
    action == 'disable'
        ? 'Turn off authenticator and sign out'
        : 'Replace recovery codes',
    const [
      FieldSpec(
        'password',
        'Current password',
        required: true,
        type: 'password',
      ),
      FieldSpec(
        'code',
        'Fresh authenticator code or unused recovery code',
        required: true,
      ),
    ],
    {},
    (values) async {
      result = await api.request(
        '/auth/mfa/$action',
        method: 'POST',
        data: values,
      );
    },
  );
  if (!saved || !context.mounted) return;
  if (result['recovery_codes'] != null) {
    await showMfaRecoveryCodes(context, result['recovery_codes']);
    reload();
  }
  if (result['sign_in_required'] == true) {
    await api.logout().catchError((_) {});
    if (context.mounted) GoRouter.maybeOf(context)?.go('/login');
  }
}

Future<void> composeStudentMessage(
  BuildContext context,
  dynamic templates, {
  String? studentId,
  String? studentName,
  VoidCallback? onQueued,
}) async {
  final rows = templates['items'] as List;
  if (rows.isEmpty) {
    toast(context, 'Initialize or create a template first.');
    return;
  }
  final key = 'local-${DateTime.now().microsecondsSinceEpoch}';
  await showEditor(
    context,
    studentId == null ? 'Compose and preview' : 'Message $studentName',
    [
      FieldSpec(
        'template_id',
        'Template',
        required: true,
        options: {
          for (final r in rows) r['id']: '${r['name']} · ${r['channel']}',
        },
      ),
      if (studentId == null)
        const FieldSpec(
          'kind',
          'Audience',
          required: true,
          options: {
            'individual': 'Selected student IDs',
            'department': 'Department',
            'batch': 'Batch',
            'applicants': 'Drive applicants',
            'company': 'Company applicants',
            'eligible': 'Saved eligible results',
            'shortlist': 'Finalized shortlist',
            'interview': 'Interview candidates',
            'selected': 'Selected candidates',
          },
        ),
      if (studentId == null)
        const FieldSpec(
          'audience_id',
          'Student IDs (comma separated), department, batch, drive or shortlist ID',
          required: true,
        ),
      const FieldSpec('company', 'Company'),
      const FieldSpec('job_role', 'Job role'),
      const FieldSpec('drive_date', 'Drive / interview date'),
      const FieldSpec('venue', 'Venue'),
      const FieldSpec('application_deadline', 'Application deadline'),
      const FieldSpec(
        'scheduled_at',
        'Schedule (optional: 2026-11-12 10:00, device time)',
      ),
    ],
    {'kind': 'individual'},
    (values) async {
      final template = rows.firstWhere((r) => r['id'] == values['template_id']);
      final kind = studentId == null ? values['kind'] : 'individual';
      final id = studentId ?? '${values['audience_id']}'.trim();
      final audience = <String, dynamic>{'kind': kind};
      if (kind == 'individual') {
        audience['student_ids'] = id
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList();
      } else {
        audience[{
                  'department': 'department_id',
                  'batch': 'batch_id',
                  'shortlist': 'shortlist_id',
                  'company': 'company_id',
                }[kind] ??
                'drive_id'] =
            id;
      }
      final scheduleText = '${values['scheduled_at'] ?? ''}'.trim();
      final schedule = scheduleText.isEmpty
          ? null
          : DateTime.tryParse(scheduleText);
      if (scheduleText.isNotEmpty &&
          (schedule == null || !schedule.isAfter(DateTime.now()))) {
        throw Exception(
          'Enter a future date and time, for example 2026-11-12 10:00.',
        );
      }
      final payload = {
        'template_id': template['id'],
        'channel': template['channel'],
        'audience': audience,
        'variables': {
          for (final k in [
            'company',
            'job_role',
            'drive_date',
            'venue',
            'application_deadline',
          ])
            if ('${values[k] ?? ''}'.isNotEmpty) k: '${values[k]}',
        },
        'idempotency_key': key,
        if (schedule != null)
          'scheduled_at': schedule.toUtc().toIso8601String(),
      };
      final preview = await api.request(
        '$communicationRoot/audience-preview',
        method: 'POST',
        data: payload,
      );
      if (!context.mounted) return;
      final approved = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text('Review ${preview['count']} recipients'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Messages use the configured channel. WhatsApp and email require opt-in consent; external sending requires an enabled provider. Attachments can be shared in portal conversations.',
                  ),
                  for (final row in preview['items'])
                    Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: SelectableText(
                        '${row['student_name']}\n${row['subject']}\n${row['body']}',
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('Queue reviewed messages'),
            ),
          ],
        ),
      );
      if (approved != true) throw Exception('Message was not queued.');
      final result = await api.request(
        '$communicationRoot/batches',
        method: 'POST',
        data: {...payload, 'review_token': preview['review_token']},
      );
      if (context.mounted) {
        onQueued?.call();
        toast(
          context,
          schedule == null
              ? 'Messages queued. See delivery history for outcomes.'
              : 'Reminders scheduled. See delivery history for outcomes.',
        );
      }
      return result;
    },
  );
}
