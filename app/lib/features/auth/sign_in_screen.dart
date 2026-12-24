import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/classic_theme.dart';
import '../../state/app_state.dart';
import '../../widgets/brand_mark.dart';
import '../../widgets/status_badge.dart';

class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key});

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  String _friendlyAuthError(FirebaseAuthException e) {
    return switch (e.code) {
      'invalid-credential' ||
      'wrong-password' ||
      'user-not-found' =>
        'Invalid email or password.',
      'user-disabled' =>
        'This account has been disabled. Contact the workshop owner.',
      'too-many-requests' => 'Too many sign-in attempts. Wait a moment and retry.',
      'network-request-failed' => 'Network unavailable. Check internet connection.',
      'invalid-email' => 'Enter a valid staff email address.',
      'operation-not-allowed' || 'configuration-not-found' =>
        'Staff sign-in is unavailable for this build. Contact the workshop owner.',
      _ => 'Unable to sign in. Try again or contact the workshop owner.',
    };
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );
      if (!mounted) return;
      ref.invalidate(bootstrapProvider);
      ref.invalidate(overviewProvider);
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _error = _friendlyAuthError(e));
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to sign in. Check the connection and try again.');
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(appConfigProvider);
    return Scaffold(
      backgroundColor: ClassicColors.cream,
      body: SafeArea(
        child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              child: Padding(
              padding: const EdgeInsets.all(28),
                child: Form(
                  key: _formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const ClassicBrandMark(textColor: ClassicColors.ink),
                          StatusBadge(
                            label: config.environment.name.toUpperCase(),
                            tone: StatusTone.teal,
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      const Text(
                        'Staff sign in',
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: ClassicColors.ink,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Authorized workshop staff only. Contact the owner for account access.',
                        style: TextStyle(
                          fontSize: 13,
                          color: ClassicColors.muted,
                        ),
                      ),
                      const SizedBox(height: 18),
                      TextFormField(
                        controller: _emailController,
                        enabled: !_submitting,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        autofillHints: const [AutofillHints.email],
                        decoration: const InputDecoration(labelText: 'Email'),
                        validator: (val) {
                          final v = (val ?? '').trim();
                          if (v.isEmpty || !v.contains('@')) {
                            return 'Enter your staff email address.';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _passwordController,
                        enabled: !_submitting,
                        obscureText: _obscurePassword,
                        textInputAction: TextInputAction.done,
                        autofillHints: const [AutofillHints.password],
                        decoration: InputDecoration(
                          labelText: 'Password',
                          suffixIcon: IconButton(
                            tooltip: _obscurePassword
                                ? 'Show password'
                                : 'Hide password',
                            onPressed: _submitting
                                ? null
                                : () => setState(
                                      () => _obscurePassword = !_obscurePassword,
                                    ),
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                          ),
                        ),
                        validator: (val) => (val == null || val.length < 6)
                            ? 'Enter your password.'
                            : null,
                        onFieldSubmitted: (_) {
                          if (!_submitting) _submit();
                        },
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Semantics(liveRegion: true, child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: ClassicColors.dangerPale,
                            borderRadius:
                                BorderRadius.circular(ClassicRadii.control),
                          ),
                          child: Text(
                            _error!,
                            style: const TextStyle(
                              color: ClassicColors.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        )),
                      ],
                      const SizedBox(height: 18),
                      FilledButton(
                        onPressed: _submitting ? null : _submit,
                        child: Text(_submitting ? 'Signing in...' : 'Sign in'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        ),
      ),
    );
  }
}
