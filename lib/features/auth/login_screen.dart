import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/session_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common.dart';
import '../../widgets/open_in_odoo.dart';
import '../../l10n/l10n.dart';

InputDecoration _darkInput(String label, {Widget? suffix}) => InputDecoration(
  labelText: label,
  suffixIcon: suffix,
  filled: true,
  fillColor: const Color(0xFF33231E),
  labelStyle: AppText.body(14, color: const Color(0xFFD9CFC3)),
  floatingLabelStyle: AppText.body(14, color: AppColors.gold),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: const BorderSide(color: AppColors.espressoLine),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: const BorderSide(color: AppColors.gold, width: 1.5),
  ),
  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
);

class _DarkScaffold extends StatelessWidget {
  const _DarkScaffold({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.espresso,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 40),
                  Center(
                    child: Image.asset(
                      'assets/images/margins_wordmark_gold.png',
                      width: 210,
                      semanticLabel: 'Margins',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: Text(
                      'ERP',
                      style: AppText.display(
                        13,
                        color: AppColors.gold,
                      ).copyWith(letterSpacing: 4.2),
                    ),
                  ),
                  const SizedBox(height: 56),
                  ...children,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The user is signed in, but the server does not answer: his session waits
/// for the connection. Tried again when he is back in the app.
class UnreachableScreen extends StatefulWidget {
  const UnreachableScreen({super.key});

  @override
  State<UnreachableScreen> createState() => _UnreachableScreenState();
}

class _UnreachableScreenState extends State<UnreachableScreen> {
  late final _back = AppLifecycleListener(onShow: _retry);

  void _retry() => context.read<SessionController>().retry();

  @override
  void initState() {
    super.initState();
    _back; // listens from now on
  }

  @override
  void dispose() {
    _back.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final session = context.read<SessionController>();
    return _DarkScaffold(
      children: [
        const Icon(Icons.cloud_off_rounded, size: 40, color: AppColors.gold),
        const SizedBox(height: 16),
        Text(
          errorText(session.startError ?? ''),
          style: AppText.body(15, color: AppColors.cream, height: 1.45),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          tr('You stay signed in.'),
          style: AppText.body(14, color: AppColors.mutedOnDark),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 24),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.gold,
            foregroundColor: AppColors.espresso,
          ),
          onPressed: _retry,
          child: Text(tr('Try again')),
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: session.signInAgain,
          child: Text(
            tr('Back to sign in'),
            style: AppText.body(14, color: AppColors.mutedOnDark),
          ),
        ),
      ],
    );
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _login = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hidePassword = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final session = context.read<SessionController>();
    if (session.expired) {
      _error = tr('Your session has expired. Please sign in again.');
    }
  }

  @override
  void dispose() {
    _login.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<SessionController>().signIn(
        login: _login.text,
        password: _password.text,
      );
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Required' : null;

  @override
  Widget build(BuildContext context) {
    final textStyle = AppText.body(
      16,
      color: AppColors.cream,
      weight: FontWeight.w500,
    );
    return _DarkScaffold(
      children: [
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _login,
                  style: textStyle,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.username],
                  decoration: _darkInput('Login (email or mobile)'),
                  validator: _required,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _password,
                  style: textStyle,
                  obscureText: _hidePassword,
                  autofillHints: const [AutofillHints.password],
                  onFieldSubmitted: (_) => _submit(),
                  decoration: _darkInput(
                    'Password',
                    suffix: IconButton(
                      tooltip: _hidePassword
                          ? tr('Show password')
                          : tr('Hide password'),
                      icon: Icon(
                        _hidePassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        color: AppColors.mutedOnDark,
                      ),
                      onPressed: () =>
                          setState(() => _hidePassword = !_hidePassword),
                    ),
                  ),
                  validator: _required,
                ),
              ],
            ),
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 14),
          Text(
            _error!,
            style: AppText.body(14, color: const Color(0xFFF2A68C)),
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: 24),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.gold,
            foregroundColor: AppColors.espresso,
          ),
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: AppColors.espresso,
                  ),
                )
              : Text(tr('Sign in')),
        ),
        const SizedBox(height: 10),
        Text(
          'Users with WhatsApp verification receive a code after signing in.',
          textAlign: TextAlign.center,
          style: AppText.body(12, color: AppColors.mutedOnDark),
        ),
        const SizedBox(height: 28),
        TextButton(
          onPressed: _busy
              ? null
              : () => context.read<SessionController>().startDemo(),
          child: Text(
            'Try the demo (sample data)',
            style: AppText.body(
              14,
              color: AppColors.gold,
              weight: FontWeight.w600,
            ),
          ),
        ),
        TextButton(
          onPressed: () => openPrivacyPolicy(context),
          child: Text(
            tr('Privacy policy'),
            style: AppText.body(13, color: AppColors.mutedOnDark),
          ),
        ),
      ],
    );
  }
}

class OtpScreen extends StatefulWidget {
  const OtpScreen({super.key});

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_code.text.trim().length < 4) {
      setState(() => _error = 'Type the code you received on WhatsApp.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await context.read<SessionController>().verifyOtp(_code.text);
    } catch (error) {
      if (mounted) setState(() => _error = errorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return _DarkScaffold(
      children: [
        Text(
          'WhatsApp verification',
          style: AppText.display(24, color: AppColors.cream),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          'We sent a code to your WhatsApp number.',
          style: AppText.body(14, color: AppColors.mutedOnDark),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 28),
        TextField(
          controller: _code,
          autofocus: true,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          autofillHints: const [AutofillHints.oneTimeCode],
          style: AppText.display(
            28,
            color: AppColors.cream,
          ).copyWith(letterSpacing: 8),
          decoration: _darkInput('Code'),
          onSubmitted: (_) => _verify(),
        ),
        if (_error != null) ...[
          const SizedBox(height: 14),
          Text(
            _error!,
            style: AppText.body(14, color: const Color(0xFFF2A68C)),
            textAlign: TextAlign.center,
          ),
        ],
        const SizedBox(height: 24),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.gold,
            foregroundColor: AppColors.espresso,
          ),
          onPressed: _busy ? null : _verify,
          child: _busy
              ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.4,
                    color: AppColors.espresso,
                  ),
                )
              : Text(tr('Verify')),
        ),
        const SizedBox(height: 12),
        TextButton(
          onPressed: _busy
              ? null
              : () => context.read<SessionController>().cancelOtp(),
          child: Text(
            tr('Back to sign in'),
            style: AppText.body(14, color: AppColors.mutedOnDark),
          ),
        ),
      ],
    );
  }
}
