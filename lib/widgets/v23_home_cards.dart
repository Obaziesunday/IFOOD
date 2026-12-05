import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../screens/fridge_screen.dart';
import '../screens/grandma_capture_screen.dart';
import '../screens/login_screen.dart' show requireLogin;
import '../state/v23_providers.dart';

/// Home: "Save Family Recipe" (Grandma Mode) and "What can I cook tonight? Snap your fridge".
class V23HomeCards extends StatelessWidget {
  const V23HomeCards({super.key});
  @override
  Widget build(BuildContext context) {
    final expiring = context.watch<PantryInventoryProvider>().expiring(days: 1);
    Widget card({required Color bg, required IconData icon, required String title, required String sub, required VoidCallback onTap}) => Expanded(
          child: Material(
            color: bg,
            borderRadius: BorderRadius.circular(Ds.rCard),
            child: InkWell(
              borderRadius: BorderRadius.circular(Ds.rCard),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  CircleAvatar(radius: 20, backgroundColor: Ds.ink, child: Icon(icon, color: Colors.white, size: 21)),
                  const SizedBox(height: 12),
                  Text(title, style: Ds.serif(18)),
                  const SizedBox(height: 4),
                  Text(sub, style: const TextStyle(color: Ds.grey, fontSize: 13, height: 1.3)),
                ]),
              ),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          card(
            bg: Ds.peach,
            icon: Icons.mic_rounded,
            title: context.tr('home_save_family'),
            sub: context.tr('home_save_family_sub'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const GrandmaCaptureScreen())),
          ),
          const SizedBox(width: 12),
          card(
            bg: Ds.mint,
            icon: Icons.photo_camera_rounded,
            title: context.tr('home_cook_tonight'),
            sub: expiring.isEmpty ? context.tr('home_snap_fridge') : context.tr('home_expiring', {'x': expiring.first.name.toLowerCase()}),
            onTap: () async {
              if (!await requireLogin(context, 'login_reason_fridge')) return;
              if (context.mounted) Navigator.of(context).push(MaterialPageRoute(builder: (_) => const FridgeScreen()));
            },
          ),
        ]),
      ),
    );
  }
}
