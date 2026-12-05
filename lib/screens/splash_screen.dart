import 'link_router.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/design.dart';
import '../widgets/ifee_icon.dart';
import '../services/auth_service.dart';
import '../state/settings_provider.dart';
import 'login_screen.dart';
import 'onboarding_screen.dart';
import 'shell.dart';

class IfoodLogo extends StatelessWidget {
  const IfoodLogo({super.key, this.size = 44, this.color});
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final c = color ?? (Theme.of(context).brightness == Brightness.dark ? Colors.white : Ds.navy);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: size * 1.15,
        height: size * 1.15,
        decoration: BoxDecoration(gradient: Ds.blueGradient, borderRadius: BorderRadius.circular(size * 0.36)),
        alignment: Alignment.center,
        child: IfeeIcon(faceOnly: true, dimension: size * 1.05),
      ),
      SizedBox(width: size * 0.25),
      Text('IFOOD',
          style: TextStyle(
              fontFamily: 'Poppins', fontWeight: FontWeight.w700, fontSize: size * 0.82, color: c, letterSpacing: 1)),
    ]);
  }
}

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});
  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _a =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..forward();

  @override
  void initState() {
    super.initState();
    Future.delayed(const Duration(milliseconds: 1400), () {
      if (!mounted) return;
      final done = context.read<SettingsProvider>().onboarded;
      final chosen = context.read<AuthService>().hasChosen;
      Navigator.of(context).pushReplacement(PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 450),
        pageBuilder: (_, _, _) => !chosen ? const LoginScreen() : (done ? const Shell() : const OnboardingScreen()),
        transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: GradientBackground(child: child)),
      ));
      // Links opened from WhatsApp / a share (no login needed to view).
      final nav = Navigator.of(context);
      Future.delayed(const Duration(milliseconds: 500), () => openIncomingLink(nav, Uri.base));
    });
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Ds.sky, Colors.white]),
        ),
        child: Center(
        child: FadeTransition(
          opacity: CurvedAnimation(parent: _a, curve: Curves.easeOut),
          child: ScaleTransition(
            scale: Tween(begin: 0.9, end: 1.0).animate(CurvedAnimation(parent: _a, curve: Curves.easeOutBack)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const IfeeLoading(size: IfeeSize.large),
              const SizedBox(height: 18),
              const IfoodLogo(size: 40),
              const SizedBox(height: 10),
              Text(context.tr('tagline'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Ds.grey, fontSize: 15, fontWeight: FontWeight.w500)),
            ]),
          ),
        ),
      ),
      ),
    );
  }
}
