part of '../../main.dart';

class SignupPage extends StatefulWidget {
  const SignupPage({super.key});
  @override
  State<SignupPage> createState() => _SignupPageState();
}

class _SignupPageState extends State<SignupPage> {
  Future<void> signup() async {
    final response = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const TpoSignupForm(),
    );
    if (response == null || !mounted) return;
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

class EnrollmentApprovalsPage extends StatefulWidget {
  final bool platform;
  const EnrollmentApprovalsPage({super.key, this.platform = false});

  @override
  State<EnrollmentApprovalsPage> createState() =>
      _EnrollmentApprovalsPageState();
}

class _EnrollmentApprovalsPageState extends State<EnrollmentApprovalsPage> {
  bool get platform => widget.platform;
  String requestStatus = 'pending';
  int revision = 0;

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
    if (saved) {
      reload();
      setState(() => revision++);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        platform
            ? 'Indian Servers - Client administration'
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
        if (platform)
          Wrap(
            spacing: 8,
            children: [
              for (final status in [
                'pending',
                'verification_pending',
                'approved',
                'rejected',
              ])
                ChoiceChip(
                  label: Text(fieldLabel(status)),
                  selected: requestStatus == status,
                  onSelected: (_) => setState(() => requestStatus = status),
                ),
            ],
          ),
        Remote(
          key: ValueKey(requestStatus),
          path:
              '/auth/onboarding/${platform ? 'college' : 'student'}-requests${platform ? '?status=$requestStatus' : ''}',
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
                const Text('No requests in this status.'),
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
                        if (platform) ...[
                          if ('${row['website'] ?? ''}'.isNotEmpty)
                            Text('Website: ${row['website']}'),
                          for (final entry in tpoDetailLabels.entries)
                            if ('${row['professional_details']?[entry.key] ?? ''}'
                                .isNotEmpty)
                              Text(
                                '${entry.value}: ${row['professional_details'][entry.key]}',
                              ),
                        ] else
                          Text(
                            'Roll: ${row['roll_number']} · Registration: ${row['registration_number']}',
                          ),
                        Text('Status: ${fieldLabel(row['status'] ?? 'pending')}'),
                        if ((row['status'] ?? 'pending') == 'pending')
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
            'Client subscriptions and account statistics',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
          ),
          const Text(
            'To pause or cancel a subscription, select Suspended or Closed access. To resume, select Active access and an Active or Trial subscription.',
          ),
          Remote(
            key: ValueKey(revision),
            path: '/auth/onboarding/tenants',
            builder: (data, reload) => Column(
              children: [
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: reload,
                    icon: const Icon(Icons.refresh),
                    label: const Text('Refresh clients'),
                  ),
                ),
                for (final row in data)
                  ListTile(
                    title: Text('${row['name']} (${row['code']})'),
                    subtitle: Text(
                      'Access: ${fieldLabel(row['status'] ?? 'pending')} | Subscription: ${fieldLabel(row['subscription_status'] ?? 'unconfigured')}\nAccounts: ${row['users']} total / ${row['active_users']} enabled',
                    ),
                    isThreeLine: true,
                    trailing: TextButton(
                      onPressed: () async {
                        if (await showEditor(
                          context,
                          'Manage client subscription and access',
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
                            FieldSpec(
                              'subscription_status',
                              'Subscription',
                              options: {
                                'trial': 'Trial',
                                'active': 'Active',
                                'paused': 'Paused',
                                'cancelled': 'Cancelled',
                              },
                            ),
                            FieldSpec('note', 'Reason', required: true),
                          ],
                          {
                            'status': row['status'],
                            if (row['subscription_status'] != 'unconfigured')
                              'subscription_status': row['subscription_status'],
                          },
                          (values) => api.request(
                            '/auth/onboarding/tenants/${row['id']}',
                            method: 'PATCH',
                            data: values,
                          ),
                        )) {
                          reload();
                        }
                      },
                      child: const Text('Manage subscription'),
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

const tpoDetailLabels = <String, String>{
  'address': 'Institute address',
  'city': 'City',
  'state': 'State / Union territory',
  'pincode': 'PIN code',
  'institute_email': 'Institute email',
  'institute_phone': 'Institute phone',
  'contact_designation': 'Point of contact designation',
  'contact_phone': 'Point of contact mobile',
  'principal_name': 'Principal name',
  'principal_email': 'Principal email',
  'principal_phone': 'Principal phone',
};

class TpoSignupForm extends StatefulWidget {
  const TpoSignupForm({super.key});
  @override
  State<TpoSignupForm> createState() => _TpoSignupFormState();
}

class _TpoSignupFormState extends State<TpoSignupForm> {
  static const sections = <String, List<FieldSpec>>{
    'Institute details': [
      FieldSpec('college_name', 'Institute name', required: true),
      FieldSpec('college_code', 'Institute code', required: true),
      FieldSpec('institute_email', 'Institute email', required: true),
      FieldSpec('institute_phone', 'Institute phone', required: true),
      FieldSpec('website', 'Institute website (optional)'),
    ],
    'Institute address': [
      FieldSpec('address', 'Street address / campus address', required: true),
      FieldSpec('city', 'City', required: true),
      FieldSpec('state', 'State / Union territory', required: true),
      FieldSpec('pincode', 'PIN code', required: true),
    ],
    'Point of contact (TPO)': [
      FieldSpec('name', 'Point of contact name', required: true),
      FieldSpec('contact_designation', 'Designation', required: true),
      FieldSpec(
        'email',
        'Point of contact email / sign-in email',
        required: true,
      ),
      FieldSpec('contact_phone', 'Point of contact mobile', required: true),
    ],
    'Principal details': [
      FieldSpec('principal_name', 'Principal name', required: true),
      FieldSpec('principal_email', 'Principal email', required: true),
      FieldSpec('principal_phone', 'Principal phone', required: true),
    ],
    'Account security': [
      FieldSpec('password', 'Password', required: true, type: 'password'),
    ],
  };
  final form = GlobalKey<FormState>();
  final controllers = <String, TextEditingController>{};
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    for (final fields in sections.values) {
      for (final field in fields) {
        controllers[field.key] = TextEditingController();
      }
    }
  }

  @override
  void dispose() {
    for (final controller in controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await api.request(
        '/auth/onboarding/college-signup',
        method: 'POST',
        data: {
          for (final entry in controllers.entries)
            entry.key: entry.key == 'password'
                ? entry.value.text
                : entry.value.text.trim(),
        },
      );
      if (mounted) Navigator.pop(context, Map<String, dynamic>.from(result));
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget input(FieldSpec field) {
    final email = field.key.contains('email');
    final phone = field.key.contains('phone');
    return TextFormField(
      key: ValueKey('tpo-${field.key}'),
      controller: controllers[field.key],
      enabled: !busy,
      obscureText: field.type == 'password',
      maxLines: field.key == 'address' ? 2 : 1,
      keyboardType: email
          ? TextInputType.emailAddress
          : phone
          ? TextInputType.phone
          : field.key == 'pincode'
          ? TextInputType.number
          : TextInputType.text,
      decoration: InputDecoration(
        labelText: '${field.label}${field.required ? ' *' : ''}',
        helperText: field.key == 'password'
            ? '12+ characters, uppercase and number'
            : phone
            ? 'Include country / area code'
            : field.key == 'pincode'
            ? '6-digit Indian postal PIN'
            : null,
        border: const OutlineInputBorder(),
        alignLabelWithHint: field.key == 'address',
      ),
      validator: (raw) {
        final value = field.type == 'password' ? raw ?? '' : (raw ?? '').trim();
        if (field.required && value.isEmpty) return 'Required';
        if (value.isEmpty) return null;
        if (email && !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value)) {
          return 'Enter a valid email address';
        }
        if (field.key == 'pincode' &&
            !RegExp(r'^[1-9][0-9]{5}$').hasMatch(value)) {
          return 'Enter a valid 6-digit PIN code';
        }
        if (field.type == 'password' && value.length < 12) {
          return 'Use at least 12 characters';
        }
        return null;
      },
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: AlertDialog(
      title: const Text('College TPO trial signup'),
      content: SizedBox(
        width: 760,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Provide official institute and contact details for Super Admin review. Fields marked * are required. Website is optional.',
                ),
                const SizedBox(height: 12),
                for (final section in sections.entries) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      section.key,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final twoColumns = constraints.maxWidth >= 600;
                      return Wrap(
                        spacing: 16,
                        runSpacing: 20,
                        children: [
                          for (final field in section.value)
                            SizedBox(
                              width: twoColumns && field.key != 'address'
                                  ? (constraints.maxWidth - 16) / 2
                                  : constraints.maxWidth,
                              child: input(field),
                            ),
                        ],
                      );
                    },
                  ),
                ],
                const SizedBox(height: 20),
                const Text(
                  'Verification is sent to the point of contact email. Access starts only after approval and is limited to your college. No payment is collected.',
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: busy ? null : submit,
          child: Text(busy ? 'Submitting...' : 'Submit signup'),
        ),
      ],
    ),
  );
}
