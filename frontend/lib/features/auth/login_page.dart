part of '../../main.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController(), password = TextEditingController();
  final form = GlobalKey<FormState>();
  bool busy = false, obscure = true;
  String? error;
  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) {
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await api.login(email.text.trim(), password.text);
    } catch (e) {
      if (mounted) {
        setState(() => error = errorText(e));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: LayoutBuilder(
      builder: (_, box) => Row(
        children: [
          if (box.maxWidth > 850)
            Expanded(
              child: Container(
                color: navy,
                padding: const EdgeInsets.all(64),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.school_rounded,
                      size: 48,
                      color: Color(0xFF8EAFFF),
                    ),
                    SizedBox(height: 28),
                    Text(
                      'A brighter future.\nBuilt together.',
                      style: TextStyle(
                        fontSize: 46,
                        height: 1.15,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(height: 24),
                    Text(
                      'One connected workspace for your students,\nrecruiter relationships, and placement team.',
                      style: TextStyle(
                        color: Color(0xFFB2C2DF),
                        fontSize: 17,
                        height: 1.7,
                      ),
                    ),
                    SizedBox(height: 60),
                    Chip(label: Text('TRAINING & PLACEMENT CELL')),
                  ],
                ),
              ),
            ),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Form(
                    key: form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Brand(),
                        const SizedBox(height: 48),
                        Text(
                          'Welcome back',
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          'Sign in to your institution workspace.',
                          style: TextStyle(color: muted),
                        ),
                        const SizedBox(height: 32),
                        TextFormField(
                          controller: email,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                            labelText: 'Institution email',
                          ),
                          validator: (v) => v == null || !v.contains('@')
                              ? 'Enter your email address'
                              : null,
                        ),
                        const SizedBox(height: 18),
                        TextFormField(
                          controller: password,
                          obscureText: obscure,
                          decoration: InputDecoration(
                            labelText: 'Password',
                            suffixIcon: IconButton(
                              onPressed: () =>
                                  setState(() => obscure = !obscure),
                              icon: Icon(
                                obscure
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                            ),
                          ),
                          onFieldSubmitted: (_) => busy ? null : submit(),
                          validator: (v) => v == null || v.isEmpty
                              ? 'Enter your password'
                              : null,
                        ),
                        if (error != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: Text(
                              error!,
                              style: const TextStyle(color: Colors.red),
                            ),
                          ),
                        const SizedBox(height: 24),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: busy ? null : submit,
                            child: Text(
                              busy ? 'Signing in…' : 'Sign in to CampusHub',
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        Wrap(
                          spacing: 12,
                          children: [
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () async {
                                      await showEditor(
                                        context,
                                        'Request password reset',
                                        const [
                                          FieldSpec(
                                            'email',
                                            'Institution email',
                                            required: true,
                                          ),
                                        ],
                                        {'email': email.text},
                                        (values) async {
                                          final response = await api.request(
                                            '/auth/reset-request',
                                            method: 'POST',
                                            data: values,
                                          );
                                          if (context.mounted) {
                                            toast(context, response['message']);
                                          }
                                        },
                                      );
                                    },
                              child: const Text('Request reset'),
                            ),
                            TextButton(
                              onPressed: busy
                                  ? null
                                  : () async {
                                      await showEditor(
                                        context,
                                        'Use reset token',
                                        const [
                                          FieldSpec(
                                            'token',
                                            'Reset token',
                                            required: true,
                                          ),
                                          FieldSpec(
                                            'password',
                                            'New password (12+ characters, uppercase, number)',
                                            required: true,
                                            type: 'password',
                                          ),
                                        ],
                                        {},
                                        (values) => api.request(
                                          '/auth/reset-password',
                                          method: 'POST',
                                          data: values,
                                        ),
                                      );
                                    },
                              child: const Text('Use reset token'),
                            ),
                          ],
                        ),
                        const Text(
                          'Need an account? Contact your institution’s placement administrator.',
                          style: TextStyle(color: muted, height: 1.6),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
