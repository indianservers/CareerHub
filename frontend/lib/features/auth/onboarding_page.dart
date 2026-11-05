part of '../../main.dart';

class SignupPage extends StatefulWidget {
  const SignupPage({super.key});
  @override
  State<SignupPage> createState() => _SignupPageState();
}

class _SignupPageState extends State<SignupPage> {
  Future<void> signup() async {
    dynamic response;
    final saved = await showEditor(
      context,
      'College TPO trial signup',
      [
        const FieldSpec('name', 'Your full name', required: true),
        const FieldSpec('email', 'Your email address', required: true),
        const FieldSpec(
          'password',
          'Password (12+ characters, uppercase, number)',
          required: true,
          type: 'password',
        ),
        ...[
          const FieldSpec(
            'college_name',
            'Official college name',
            required: true,
          ),
          const FieldSpec(
            'college_code',
            'Unique college code',
            required: true,
          ),
          const FieldSpec('location', 'City and state', required: true),
          const FieldSpec('website', 'Official website'),
        ],
      ],
      {},
      (values) async {
        response = await api.request(
          '/auth/onboarding/college-signup',
          method: 'POST',
          data: values,
        );
      },
    );
    if (!saved || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Verify your email'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(response['message']),
              const SizedBox(height: 16),
              const Text('Save your private status receipt:'),
              SelectableText(response['receipt']),
              const SizedBox(height: 12),
              const Text(
                'Use the token from your email in “Verify signup email”. Approval is required before you can sign in.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Saved receipt'),
          ),
        ],
      ),
    );
  }

  Future<void> tokenAction(bool verify, {bool resend = false}) async {
    dynamic result;
    final saved = await showEditor(
      context,
      resend
          ? 'Resend verification email'
          : verify
          ? 'Verify signup email'
          : 'Check enrollment status',
      [
        FieldSpec(
          'token',
          verify ? 'Email verification token' : 'Private status receipt',
          required: true,
        ),
      ],
      {},
      (values) async {
        result = await api.request(
          '/auth/onboarding/${resend
              ? 'resend-verification'
              : verify
              ? 'verify-email'
              : 'status'}',
          method: 'POST',
          data: values,
        );
      },
    );
    if (!saved || !mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
          resend
              ? 'Verification email'
              : verify
              ? 'Email verified'
              : 'Enrollment status',
        ),
        content: Text(
          (verify || resend)
              ? result['message']
              : '${fieldLabel(result['status'])}\n${result['college_name']}\n${result['review_note'] ?? ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('College TPO signup'),
      leading: IconButton(
        tooltip: 'Back to sign in',
        onPressed: () => context.go('/login'),
        icon: const Icon(Icons.arrow_back),
      ),
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Text(
              'Try CampusHub for your college.',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            const Text(
              'For College Training & Placement Officers only. Verify your email and request Super Admin approval for a private college trial workspace. Students cannot sign up here.',
            ),
            const SizedBox(height: 24),
            Remote(
              path: '/auth/onboarding/availability',
              builder: (data, _) => data['enabled'] == true
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton.icon(
                          onPressed: signup,
                          icon: const Icon(Icons.account_balance_outlined),
                          label: const Text('Sign up for a College TPO trial'),
                        ),
                        const SizedBox(height: 20),
                        const Text(
                          'Submit your TPO and college details, verify your email, then await Super Admin approval. Once approved, administer your own college workspace.',
                        ),
                        const SizedBox(height: 16),
                        const Text(
                          'Your workspace starts empty. Manage only your own college students, HR contacts and records. Other colleges data remains private.',
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'Try the software and decide whether to buy. No payment is collected at signup and there is no automatic purchase.',
                        ),
                      ],
                    )
                  : const Text(
                      'Signup is currently closed. Contact your college administrator.',
                    ),
            ),
            const SizedBox(height: 24),
            OutlinedButton(
              onPressed: () => tokenAction(true),
              child: const Text('Verify signup email'),
            ),
            TextButton(
              onPressed: () => tokenAction(false),
              child: const Text('Check enrollment status'),
            ),
            TextButton(
              onPressed: () => tokenAction(false, resend: true),
              child: const Text('Resend verification email'),
            ),
            TextButton(
              onPressed: () => context.go('/login'),
              child: const Text('Already approved? Sign in'),
            ),
          ],
        ),
      ),
    ),
  );
}

class EnrollmentApprovalsPage extends StatelessWidget {
  final bool platform;
  const EnrollmentApprovalsPage({super.key, this.platform = false});

  Future<void> decide(
    BuildContext context,
    dynamic row,
    bool approve,
    VoidCallback reload,
  ) async {
    final saved = await showEditor(
      context,
      '${approve ? 'Approve' : 'Reject'} ${row['name']}',
      const [
        FieldSpec('note', 'Review note (visible to applicant)', required: true),
      ],
      {},
      (values) => api.request(
        '/auth/onboarding/${platform ? 'college' : 'student'}-requests/${row['id']}/review',
        method: 'POST',
        data: {...values, 'decision': approve ? 'approve' : 'reject'},
      ),
    );
    if (saved) reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        platform
            ? 'Super Admin - TPO approvals'
            : 'Student enrollment approvals',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      leading: platform
          ? null
          : IconButton(
              tooltip: 'Back to institution settings',
              onPressed: () => context.go('/settings'),
              icon: const Icon(Icons.arrow_back),
            ),
      actions: [
        TextButton(
          onPressed: () => api.logout(),
          child: const Text('Sign out'),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          platform
              ? 'College TPO trial requests'
              : '${api.user?['institution_name'] ?? 'Your college'} · Verified student requests',
          style: TextStyle(
            fontSize: UiLayout.section(context),
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Approve only after checking identity and college affiliation. College approval creates an empty, separate workspace with college administrator access. Applicants do not receive platform Super Admin access.',
        ),
        const SizedBox(height: 20),
        Remote(
          path: '/auth/onboarding/${platform ? 'college' : 'student'}-requests',
          builder: (data, reload) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: reload,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Refresh requests'),
                ),
              ),
              if ((data as List).isEmpty)
                const Text('No verified requests awaiting review.'),
              for (final row in data)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${row['name']} · ${row['email']}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          '${row['college_name']} (${row['college_code']}) · ${row['location']}',
                        ),
                        if (platform)
                          Text(row['website'] ?? '')
                        else
                          Text(
                            'Roll: ${row['roll_number']} · Registration: ${row['registration_number']}',
                          ),
                        Wrap(
                          spacing: 12,
                          children: [
                            FilledButton(
                              onPressed: () =>
                                  decide(context, row, true, reload),
                              child: const Text('Approve'),
                            ),
                            OutlinedButton(
                              onPressed: () =>
                                  decide(context, row, false, reload),
                              child: const Text('Reject'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (platform) ...[
          const SizedBox(height: 32),
          const Text(
            'Registered colleges',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
          ),
          Remote(
            path: '/auth/onboarding/tenants',
            builder: (data, reload) => Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: reload,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Refresh colleges'),
                  ),
                ),
                for (final row in data)
                  ListTile(
                    title: Text('${row['name']} (${row['code']})'),
                    subtitle: Text(fieldLabel(row['status'])),
                    trailing: TextButton(
                      onPressed: () async {
                        if (await showEditor(
                          context,
                          'Change college access',
                          const [
                            FieldSpec(
                              'status',
                              'Status',
                              required: true,
                              options: {
                                'active': 'Active',
                                'suspended': 'Suspended',
                                'closed': 'Closed',
                              },
                            ),
                            FieldSpec('note', 'Reason', required: true),
                          ],
                          {'status': row['status']},
                          (values) => api.request(
                            '/auth/onboarding/tenants/${row['id']}',
                            method: 'PATCH',
                            data: values,
                          ),
                        )) {
                          reload();
                        }
                      },
                      child: const Text('Manage access'),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}
