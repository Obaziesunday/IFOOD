import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../widgets/ifee_icon.dart';
import '../core/design.dart';
import '../core/l10n.dart';
import '../services/auth_service.dart';
import '../state/settings_provider.dart';
import '../widgets/sheets.dart';
import 'onboarding_screen.dart';
import 'shell.dart';
import 'splash_screen.dart';

/// Guests can browse; these need an account. Returns true once the user is signed in.
Future<bool> requireLogin(BuildContext context, String reasonKey) async {
  final auth = context.read<AuthService>();
  if (auth.isSignedIn) return true;
  final go = await showModalBottomSheet<bool>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('🔐', textAlign: TextAlign.center, style: TextStyle(fontSize: 44)),
          const SizedBox(height: 8),
          Text(ctx.tr('login_required_title'), textAlign: TextAlign.center, style: Theme.of(ctx).textTheme.titleLarge),
          const SizedBox(height: 6),
          Text(ctx.tr(reasonKey), textAlign: TextAlign.center, style: Theme.of(ctx).textTheme.bodyMedium),
          const SizedBox(height: 18),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('log_in_or_sign_up'))),
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('not_now'))),
        ]),
      ),
    ),
  );
  if (go != true || !context.mounted) return false;
  await Navigator.of(context, rootNavigator: true).push(MaterialPageRoute(builder: (_) => const LoginScreen(returnAfter: true)));
  return context.mounted && context.read<AuthService>().isSignedIn;
}

/// Screen 0 — Welcome to IFOOD.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.returnAfter = false});

  /// Opened from a "log in to …" prompt: pop back instead of starting onboarding.
  final bool returnAfter;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _busy = false;

  void _next() {
    if (widget.returnAfter) {
      Navigator.of(context).pop();
      return;
    }
    final onboarded = context.read<SettingsProvider>().onboarded;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => onboarded ? const Shell() : const OnboardingScreen()),
    );
  }

  Future<void> _run(Future<String?> Function() f) async {
    setState(() => _busy = true);
    final err = await f();
    if (!mounted) return;
    setState(() => _busy = false);
    if (err == null) {
      _next();
    } else if (err == 'login_needs_service') {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(ctx.tr('login_needs_service_title')),
          content: Text(ctx.tr('login_needs_service')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('close'))),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                _email();
              },
              child: Text(ctx.tr('continue_with_email')),
            ),
          ],
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr(err))));
    }
  }

  Future<void> _email() async {
    final ok = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const EmailLoginScreen()));
    if (ok == true && mounted) _next();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final auth = context.read<AuthService>();
    final dark = t.brightness == Brightness.dark;
    Widget btn(String label, Widget icon, VoidCallback onTap, {Color? bg, Color? fg, BorderSide? side}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SizedBox(
            height: 56,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                backgroundColor: bg ?? t.colorScheme.surfaceContainerLowest,
                foregroundColor: fg ?? t.colorScheme.onSurface,
                side: side ?? BorderSide(color: t.colorScheme.outlineVariant),
              ),
              onPressed: _busy ? null : onTap,
              icon: icon,
              label: Text(label, style: t.textTheme.titleSmall?.copyWith(color: fg ?? t.colorScheme.onSurface)),
            ),
          ),
        );
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(24, 12, 24, 24), children: [
          Row(children: [
            const IfoodLogo(size: 26),
            const Spacer(),
            IconButton(
              tooltip: context.tr('language'),
              icon: const Icon(Icons.language_rounded),
              onPressed: () => showLanguageSheet(context),
            ),
          ]),
          const SizedBox(height: 28),
          const Center(child: IfeeIcon(pose: IfeePose.bowl, dimension: 220)),
          const SizedBox(height: 8),
          Text(context.tr('welcome_to_ifood'), textAlign: TextAlign.center, style: t.textTheme.headlineMedium),
          const SizedBox(height: 6),
          Text(context.tr('welcome_sub'), textAlign: TextAlign.center, style: t.textTheme.bodyLarge?.copyWith(color: Ds.grey)),
          const SizedBox(height: 28),
          // Google / Apple need provider keys in the account service; hidden until set up.
          if (AuthService.oauthReady) ...[
          btn(context.tr('continue_with_google'),
              const Text('G', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: Color(0xFF4285F4))),
              () => _run(auth.signInWithGoogle)),
          btn(context.tr('continue_with_apple'), Icon(Icons.apple, color: dark ? Colors.black : Colors.white),
              () => _run(auth.signInWithApple),
              bg: dark ? Colors.white : Colors.black, fg: dark ? Colors.black : Colors.white, side: BorderSide.none),
          ],
          btn(context.tr('continue_with_email'), const Icon(Icons.mail_outline_rounded), _email),
          const SizedBox(height: 4),
          TextButton(
            onPressed: _busy
                ? null
                : () {
                    auth.continueAsGuest();
                    _next();
                  },
            child: Text(context.tr('continue_as_guest')),
          ),
          Text(context.tr('guest_note'), textAlign: TextAlign.center, style: t.textTheme.bodySmall),
          if (_busy) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
        ]),
      ),
    );
  }
}

class EmailLoginScreen extends StatefulWidget {
  const EmailLoginScreen({super.key});
  @override
  State<EmailLoginScreen> createState() => _EmailLoginScreenState();
}

class _EmailLoginScreenState extends State<EmailLoginScreen> {
  bool _create = true;
  bool _busy = false;
  bool _hide = true;
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _pw = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _pw.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_create && _name.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('login_need_name'))));
      return;
    }
    setState(() => _busy = true);
    final err = await context.read<AuthService>().signInWithEmail(
          email: _email.text,
          password: _pw.text,
          name: _create ? _name.text.trim() : null,
          create: _create,
        );
    if (!mounted) return;
    setState(() => _busy = false);
    if (err == null) {
      Navigator.pop(context, true);
    } else if (err == 'login_confirm_email') {
      setState(() => _create = false);
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(ctx.tr('login_confirm_title')),
          content: Text(ctx.tr('login_confirm_email', {'email': _email.text.trim()})),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('ok')))],
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr(err))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final auth = context.read<AuthService>();
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('continue_with_email'))),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: true, label: Text(context.tr('create_account'))),
            ButtonSegment(value: false, label: Text(context.tr('log_in'))),
          ],
          selected: {_create},
          onSelectionChanged: (v) => setState(() => _create = v.first),
        ),
        const SizedBox(height: 20),
        if (_create) ...[
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(labelText: context.tr('your_name'), prefixIcon: const Icon(Icons.person_outline)),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          decoration: InputDecoration(labelText: context.tr('email'), prefixIcon: const Icon(Icons.mail_outline)),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _pw,
          obscureText: _hide,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: context.tr('password'),
            prefixIcon: const Icon(Icons.lock_outline),
            suffixIcon: IconButton(
              icon: Icon(_hide ? Icons.visibility_outlined : Icons.visibility_off_outlined),
              onPressed: () => setState(() => _hide = !_hide),
            ),
          ),
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy
              ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(context.tr(_create ? 'create_account' : 'log_in')),
        ),
        if (!auth.available) ...[
          const SizedBox(height: 16),
          Text(context.tr('device_account_note'), style: t.textTheme.bodySmall, textAlign: TextAlign.center),
        ],
      ]),
    );
  }
}
