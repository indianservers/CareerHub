part of '../../main.dart';

class SignupPage extends StatefulWidget {
  const SignupPage({super.key});
  @override
  State<SignupPage> createState() => _SignupPageState();
}

class _SignupPageState extends State<SignupPage> {
  final search = TextEditingController();
  List<dynamic> colleges = [];
  Map<String, dynamic>? selected;
  String? error;
  bool searching = false;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> findCollege() async {
    if (search.text.trim().length < 2) {
      setState(() => error = 'Enter at least two characters.');
      return;
    }
    setState(() {
      searching = true;
      error = null;
    });
    try {
      final result = await api.request(
        '/auth/onboarding/colleges',
        query: {'q': search.text.trim()},
      );
      if (mounted) {
        setState(() {
          colleges = result as List;
          selected = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => searching = false);
    }
  }

  Future<void> signup(bool college) async {
    dynamic response;
    final saved = await showEditor(
      context,
      college ? 'Register your college' : 'Join ${selected!['name']}',
      [
        const FieldSpec('name', 'Your full name', required: true),
        const FieldSpec('email', 'Your email address', required: true),
        const FieldSpec(
          'password',
          'Password (12+ characters, uppercase, number)',
          required: true,
          type: 'password',
        ),
        if (college) ...[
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
        ] else ...[
          const FieldSpec('roll_number', 'Roll number', required: true),
          const FieldSpec(
            'registration_number',
            'Registration number',
            required: true,
          ),
        ],
      ],
      {},
      (values) async {
        response = await api.request(
          '/auth/onboarding/${college ? 'college' : 'student'}-signup',
          method: 'POST',
          data: {...values, if (!college) 'college_code': selected!['code']},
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
      title: const Text('Join CampusHub'),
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
              'One platform. Your college workspace.',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            const Text(
              'Find your college to request student access, or register a new college. Email verification and approval are required.',
            ),
            const SizedBox(height: 24),
            Remote(
              path: '/auth/onboarding/availability',
              builder: (data, _) => data['enabled'] == true
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => signup(true),
                          icon: const Icon(Icons.account_balance_outlined),
                          label: const Text('Register your college'),
                        ),
                        const SizedBox(height: 24),
                        TextField(
                          controller: search,
                          decoration: const InputDecoration(
                            labelText: 'College name or code',
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: (_) => findCollege(),
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: searching ? null : findCollege,
                          child: Text(
                            searching ? 'Searching…' : 'Find my college',
                          ),
                        ),
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text(
                              error!,
                              style: const TextStyle(color: Colors.red),
                            ),
                          ),
                        for (final college in colleges)
                          ListTile(
                            selected: selected?['code'] == college['code'],
                            leading: Icon(
                              selected?['code'] == college['code']
                                  ? Icons.radio_button_checked
                                  : Icons.radio_button_unchecked,
                            ),
                            title: Text(
                              '${college['name']} (${college['code']})',
                            ),
                            subtitle: Text(college['location'] ?? ''),
                            onTap: () => setState(
                              () =>
                                  selected = Map<String, dynamic>.from(college),
                            ),
                          ),
                        if (selected != null)
                          FilledButton(
                            onPressed: () => signup(false),
                            child: Text(
                              'Join ${selected!['name']} as a student',
                            ),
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
        FieldSpec(
          'note',
          'Review note (visible to applicant)',
          required: true,
        ),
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
        platform ? 'College administration' : 'Student enrollment approvals',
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
              ? 'Verified college registration requests'
              : '${api.user?['institution_name'] ?? 'Your college'} · Verified student requests',
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 12),
        const Text(
          'Approve only after checking identity and college affiliation. Approval creates access; rejection does not create an account.',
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
