import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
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
    final c = color ?? Theme.of(context).colorScheme.primary;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        width: size * 1.1,
        height: size * 1.1,
        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(size * 0.34)),
        alignment: Alignment.center,
        child: Text('🌍', style: TextStyle(fontSize: size * 0.62)),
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
        transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
      ));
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
      backgroundColor: kBrandPrimary,
      body: Center(
        child: FadeTransition(
          opacity: CurvedAnimation(parent: _a, curve: Curves.easeOut),
          child: ScaleTransition(
            scale: Tween(begin: 0.9, end: 1.0).animate(CurvedAnimation(parent: _a, curve: Curves.easeOutBack)),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const IfoodLogo(size: 52, color: Colors.white),
              const SizedBox(height: 14),
              Text(context.tr('tagline'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w500)),
            ]),
          ),
        ),
      ),
    );
  }
}
