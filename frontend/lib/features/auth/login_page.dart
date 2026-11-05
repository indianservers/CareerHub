part of '../../main.dart';

const loginBlue = Color(0xFF1553FF),
    loginInk = Color(0xFF0C113C),
    loginMuted = Color(0xFF596984);

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});
  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final email = TextEditingController(), password = TextEditingController();
  final form = GlobalKey<FormState>();
  bool busy = false, obscure = true, remember = true;
  String? error;
  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      unawaited(
        GoogleSignIn.prepare().then<void>((_) {}, onError: (Object _) {}),
      );
    }
  }

  Future<void> googleSignIn() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await api.loginWithGoogle(
        remember: remember,
        mfaCode: (challenge) => mfaCodeDialog(context, challenge),
        recoveryCodes: (codes) => showMfaRecoveryCodes(context, codes),
      );
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is DioException
              ? errorText(e)
              : e.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await api.login(
        email.text.trim(),
        password.text,
        remember: remember,
        mfaCode: (challenge) => mfaCodeDialog(context, challenge),
        recoveryCodes: (codes) => showMfaRecoveryCodes(context, codes),
      );
    } catch (e) {
      if (mounted) setState(() => error = errorText(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> requestReset() async {
    await showEditor(
      context,
      'Request password reset',
      const [FieldSpec('email', 'Institution email', required: true)],
      {'email': email.text},
      (values) async {
        final result = await api.request(
          '/auth/reset-request',
          method: 'POST',
          data: values,
        );
        if (mounted) toast(context, result['message']);
      },
    );
  }

  Future<void> useResetToken() async {
    await showEditor(
      context,
      'Use reset token',
      const [
        FieldSpec('token', 'Reset token', required: true),
        FieldSpec(
          'password',
          'New password (12+ characters, uppercase, number)',
          required: true,
          type: 'password',
        ),
      ],
      {},
      (values) =>
          api.request('/auth/reset-password', method: 'POST', data: values),
    );
  }

  void information(String title, String message) => showDialog<void>(
    context: context,
    builder: (dialog) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('Close'),
        ),
      ],
    ),
  );

  bool get compact => MediaQuery.sizeOf(context).width < 600;

  InputDecoration input(String hint, IconData icon, {Widget? suffix}) =>
      InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(color: loginMuted, fontSize: 14),
        prefixIcon: Padding(
          padding: EdgeInsets.only(
            left: compact ? 12 : 17,
            right: compact ? 10 : 15,
          ),
          child: Icon(
            icon,
            size: compact ? 20 : 23,
            color: const Color(0xFF596482),
          ),
        ),
        prefixIconConstraints: BoxConstraints(minWidth: compact ? 44 : 62),
        suffixIcon: suffix,
        filled: true,
        constraints: BoxConstraints(minHeight: compact ? 48 : 58),
        fillColor: const Color(0xFFFBFCFF),
        contentPadding: EdgeInsets.symmetric(
          horizontal: compact ? 14 : 20,
          vertical: compact ? 12 : 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFDCE3F2)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFDCE3F2)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: loginBlue, width: 1.5),
        ),
      );

  Widget loginForm(double width) => AutofillGroup(
    child: Form(
      key: form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!compact) ...[
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: const Color(0xFFDCE3F2)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.school_rounded,
                    size: 24,
                    color: loginBlue,
                  ),
                ),
                const SizedBox(width: 18),
                const Flexible(
                  child: Text(
                    'Institution workspace',
                    style: TextStyle(
                      fontSize: 14,
                      color: loginMuted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],
          Text(
            'Welcome back',
            style: TextStyle(
              fontSize: width < 600 ? 20 : 24,
              height: 1.13,
              fontWeight: FontWeight.w700,
              letterSpacing: -.3,
              color: loginInk,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Sign in to your CampusHub account.',
            style: TextStyle(fontSize: 14, height: 1.4, color: loginMuted),
          ),
          SizedBox(height: compact ? 12 : 16),
          if (!compact) ...[
            const Text(
              'Institution email',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Color(0xFF182850),
              ),
            ),
            const SizedBox(height: 10),
          ],
          TextFormField(
            key: const ValueKey('login-email'),
            controller: email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.username],
            textInputAction: TextInputAction.next,
            style: const TextStyle(fontSize: 14, color: loginInk),
            decoration: input('you@college.edu', Icons.mail_outline_rounded)
                .copyWith(
                  labelText: compact ? 'Institution email' : null,
                  labelStyle: const TextStyle(fontSize: 13),
                ),
            validator: (value) => value == null || !value.contains('@')
                ? 'Enter your institution email address'
                : null,
          ),
          const SizedBox(height: 12),
          if (!compact) ...[
            const Text(
              'Password',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: Color(0xFF182850),
              ),
            ),
            const SizedBox(height: 10),
          ],
          TextFormField(
            key: const ValueKey('login-password'),
            controller: password,
            obscureText: obscure,
            autofillHints: const [AutofillHints.password],
            style: const TextStyle(fontSize: 14, color: loginInk),
            decoration:
                input(
                  '••••••••',
                  Icons.lock_outline_rounded,
                  suffix: IconButton(
                    tooltip: obscure ? 'Show password' : 'Hide password',
                    onPressed: () => setState(() => obscure = !obscure),
                    icon: Icon(
                      obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      color: const Color(0xFF596482),
                      size: 24,
                    ),
                  ),
                ).copyWith(
                  labelText: compact ? 'Password' : null,
                  labelStyle: const TextStyle(fontSize: 13),
                ),
            onFieldSubmitted: (_) {
              if (!busy) submit();
            },
            validator: (value) =>
                value == null || value.isEmpty ? 'Enter your password' : null,
          ),
          const SizedBox(height: 15),
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 4,
              children: [
                InkWell(
                  onTap: busy
                      ? null
                      : () => setState(() => remember = !remember),
                  borderRadius: BorderRadius.circular(6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 25,
                        height: 30,
                        child: Checkbox(
                          value: remember,
                          onChanged: busy
                              ? null
                              : (value) =>
                                    setState(() => remember = value == true),
                          activeColor: loginBlue,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(5),
                          ),
                          side: const BorderSide(color: Color(0xFFCFD8EC)),
                        ),
                      ),
                      const SizedBox(width: 10),
                      const Flexible(
                        child: Text(
                          'Keep me signed in',
                          style: TextStyle(
                            fontSize: 14,
                            color: Color(0xFF34456D),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: busy ? null : requestReset,
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: loginBlue,
                  ),
                  child: const Text(
                    'Forgot password?',
                    style: TextStyle(fontSize: 14),
                  ),
                ),
              ],
            ),
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(error!, style: const TextStyle(color: Colors.red)),
            ),
          const SizedBox(height: 16),
          Container(
            width: double.infinity,
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: loginBlue.withValues(alpha: .14),
                  blurRadius: 20,
                  offset: const Offset(0, 9),
                ),
              ],
            ),
            child: FilledButton(
              onPressed: busy ? null : submit,
              style: CampusButtons.primary(mobile: UiLayout.mobile(context)),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (busy) ...[
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        busy ? 'Signing in…' : 'Sign in to CampusHub',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 23),
                  const Icon(Icons.arrow_forward, size: 23),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: OutlinedButton.icon(
              key: const ValueKey('google-sign-in'),
              onPressed: busy ? null : googleSignIn,
              icon: const Icon(Icons.account_circle_outlined),
              label: const Text('Continue with Google'),
            ),
          ),
          if (!compact) ...[
            const SizedBox(height: 26),
            const Row(
              children: [
                Expanded(child: Divider(color: Color(0xFFDCE3F2))),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    'OR',
                    style: TextStyle(color: loginMuted, fontSize: 13),
                  ),
                ),
                Expanded(child: Divider(color: Color(0xFFDCE3F2))),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: busy ? null : useResetToken,
                style: CampusButtons.secondary(mobile: UiLayout.mobile(context))
                    .copyWith(
                      padding: const WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 24, vertical: 17),
                      ),
                    ),
                child: const Row(
                  children: [
                    Icon(Icons.key_outlined, color: loginBlue, size: 29),
                    SizedBox(width: 25),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Have a reset token?',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          SizedBox(height: 5),
                          Text(
                            'Reset your password',
                            style: TextStyle(fontSize: 14, color: loginMuted),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.arrow_forward, color: loginBlue, size: 22),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ] else
            TextButton.icon(
              onPressed: busy ? null : useResetToken,
              icon: const Icon(Icons.key_outlined, size: 18),
              label: const Text(
                'Use a reset token',
                style: TextStyle(fontSize: 13),
              ),
            ),
          TextButton(
            onPressed: busy ? null : () => context.go('/signup'),
            child: const Text('Register your college or join as a student'),
          ),
        ],
      ),
    ),
  );

  Widget footer(double width) {
    final legal = Wrap(
      spacing: 16,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text(
          '© 2026 CampusHub',
          style: TextStyle(fontSize: 11, color: loginMuted),
        ),
        const Text('|', style: TextStyle(color: Color(0xFFCFD8EC))),
        TextButton(
          onPressed: () => information(
            'Privacy',
            'Contact your institution’s placement administrator for the privacy notice and data handling policy that apply to this workspace.',
          ),
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 22),
            foregroundColor: loginMuted,
          ),
          child: const Text('Privacy', style: TextStyle(fontSize: 11)),
        ),
        const Text('|', style: TextStyle(color: Color(0xFFCFD8EC))),
        TextButton(
          onPressed: () => information(
            'Terms',
            'Your institution manages access to this workspace. Contact your placement administrator for its applicable terms of use.',
          ),
          style: TextButton.styleFrom(
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 22),
            foregroundColor: loginMuted,
          ),
          child: const Text('Terms', style: TextStyle(fontSize: 11)),
        ),
      ],
    );
    const secure = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.lock_outline_rounded, size: 16, color: loginMuted),
        SizedBox(width: 8),
        Flexible(
          child: Text(
            'Secure institution access',
            style: TextStyle(fontSize: 11, color: loginMuted),
          ),
        ),
      ],
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: width < 600 ? 24 : 55),
      child: Center(
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 20,
          runSpacing: 9,
          children: [legal, secure],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context)
        .copyWith(scaffoldBackgroundColor: const Color(0xFFFCFDFF)),
    child: Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (_, box) {
            final wide = box.maxWidth >= 1100;
            final rightWidth = wide ? box.maxWidth * 652 / 1586 : box.maxWidth;
            return Row(
              children: [
                if (wide)
                  const Expanded(flex: 934, child: LoginReferenceArtwork()),
                Expanded(
                  flex: wide ? 652 : 1,
                  child: LayoutBuilder(
                    builder: (context, right) => SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: right.maxHeight),
                        child: Column(
                          mainAxisAlignment: compact
                              ? MainAxisAlignment.start
                              : MainAxisAlignment.spaceBetween,
                          children: [
                            SizedBox(
                              height: compact ? 52 : 88,
                              child: Padding(
                                padding: EdgeInsets.only(
                                  left: compact ? 20 : 24,
                                  right: wide
                                      ? 48
                                      : compact
                                      ? 20
                                      : 24,
                                  top: compact ? 8 : 26,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    if (!wide)
                                      Flexible(
                                        child: Row(
                                          children: [
                                            Icon(
                                              Icons.school_rounded,
                                              color: loginBlue,
                                              size: compact ? 22 : 28,
                                            ),
                                            const SizedBox(width: 8),
                                            Flexible(
                                              child: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Text(
                                                  'CampusHub',
                                                  style: TextStyle(
                                                    color: loginInk,
                                                    fontSize: compact ? 18 : 22,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    else
                                      const SizedBox.shrink(),
                                    TextButton.icon(
                                      onPressed: () => information(
                                        'Help & support',
                                        'For account access, contact your institution’s placement administrator. If you forgot your password, choose “Forgot password?” to request a reset, or use your reset token below.',
                                      ),
                                      icon: const Icon(
                                        Icons.help_outline_rounded,
                                        color: Color(0xFF344D80),
                                        size: 20,
                                      ),
                                      label: Text(
                                        rightWidth < 360
                                            ? 'Help'
                                            : 'Help & support',
                                      ),
                                      style: TextButton.styleFrom(
                                        foregroundColor: loginBlue,
                                        padding: EdgeInsets.zero,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.only(
                                top: compact ? 8 : 20,
                                bottom: compact ? 12 : 20,
                                left: wide
                                    ? rightWidth * .14
                                    : compact
                                    ? 20
                                    : 24,
                                right: wide
                                    ? rightWidth * .094
                                    : compact
                                    ? 20
                                    : 24,
                              ),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 500,
                                  ),
                                  child: loginForm(rightWidth),
                                ),
                              ),
                            ),
                            SizedBox(
                              height: compact ? 64 : 88,
                              child: footer(rightWidth),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

/// Crop the supplied marketing panel at render time; authentication stays live.
class LoginReferenceArtwork extends StatelessWidget {
  const LoginReferenceArtwork({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'CampusHub. The campus placement workspace. Great talent. Brighter futures. Connect students, opportunities and your placement team.',
    image: true,
    child: ClipRect(
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 934,
            height: 992,
            child: ClipRect(
              child: OverflowBox(
                alignment: Alignment.topLeft,
                minWidth: 1586,
                maxWidth: 1586,
                minHeight: 992,
                maxHeight: 992,
                child: Image.asset(
                  'assets/images/login-reference.png',
                  width: 1586,
                  height: 992,
                  fit: BoxFit.fill,
                  excludeFromSemantics: true,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<String?> mfaCodeDialog(BuildContext context, dynamic challenge) async {
  final controller = TextEditingController();
  final result = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      title: const Text('Authenticator verification'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (challenge['verification_error'] != null)
                Text(
                  '${challenge['verification_error']}',
                  style: const TextStyle(color: Colors.red),
                ),
              if (challenge['enrollment_secret'] != null) ...[
                const Text(
                  'Add this setup key to your authenticator app, then enter the current six-digit code.',
                ),
                SelectableText(challenge['enrollment_secret']),
                const SizedBox(height: 16),
              ],
              TextField(
                controller: controller,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Authentication code or recovery code',
                ),
                onSubmitted: (v) => Navigator.pop(c, v.trim()),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, controller.text.trim()),
          child: const Text('Verify'),
        ),
      ],
    ),
  );
  controller.dispose();
  return result;
}

Future<void> showMfaRecoveryCodes(
  BuildContext context,
  List<dynamic> codes,
) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (c) => AlertDialog(
    title: const Text('Save your recovery codes'),
    content: SingleChildScrollView(
      child: SelectableText(
        'Store these codes securely. Each can be used once if you lose your authenticator.\n\n${codes.join('\n')}',
      ),
    ),
    actions: [
      FilledButton(
        onPressed: () => Navigator.pop(c),
        child: const Text('I saved my codes'),
      ),
    ],
  ),
);
