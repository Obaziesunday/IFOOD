import 'package:flutter/material.dart';

/// IFEE — the IFOOD chef. The ONLY mascot in the app: same face everywhere.
///
/// Adult male chef, about 30, warm brown skin, short neat black hair, calm confident
/// smile, small gold hoop earring, tailored deep-navy chef jacket / vest with a white
/// "IFOOD" on the chest, low sleek dark-navy chef hat. High-end 3D render (Pixar
/// quality), soft studio lighting, realistic fabric. Not flat, not 2D, not kawaii.
///
/// Artwork lives in assets/ifee/ (supplied renders, cut out of their white page):
///   waving    — app icon, logo, home header (+ face-only crop for the nav button)
///   fridge    — Fridge To Feast
///   allergies — Check My Allergies (navy + gold shield with a white tick)
///   bowl      — login, Signature / explore hero (holding a bowl of Jollof)
///   rescue    — Rescue My Dish (lifting a silver lid off a steaming plate)
enum IfeePose { waving, fridge, allergies, bowl, rescue }

enum IfeeSize {
  small(56),
  medium(120),
  large(200);

  const IfeeSize(this.px);
  final double px;
}

class IfeeIcon extends StatelessWidget {
  const IfeeIcon({super.key, this.pose = IfeePose.waving, this.size = IfeeSize.medium, this.dimension, this.faceOnly = false});

  final IfeePose pose;
  final IfeeSize size;

  /// Exact pixel size (overrides [size]).
  final double? dimension;

  /// Face-only circular crop of the waving render (bottom-nav button, avatars).
  final bool faceOnly;

  static String asset(IfeePose pose, {bool faceOnly = false}) =>
      faceOnly ? 'assets/ifee/face.webp' : 'assets/ifee/${pose.name}.webp';

  @override
  Widget build(BuildContext context) {
    final d = dimension ?? size.px;
    return Semantics(
      label: 'Ifee',
      image: true,
      child: SizedBox.square(
        dimension: d,
        child: Image.asset(
          asset(pose, faceOnly: faceOnly),
          fit: BoxFit.contain,
          filterQuality: FilterQuality.medium,
          cacheWidth: (d * MediaQuery.devicePixelRatioOf(context)).round().clamp(64, 640),
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}

/// Loading state: Ifee with a small progress ring underneath.
class IfeeLoading extends StatelessWidget {
  const IfeeLoading({super.key, this.size = IfeeSize.medium, this.dimension});
  final IfeeSize size;
  final double? dimension;
  @override
  Widget build(BuildContext context) {
    final d = dimension ?? size.px;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      IfeeIcon(pose: IfeePose.waving, dimension: d),
      SizedBox(height: d * 0.06),
      SizedBox.square(dimension: (d * 0.18).clamp(14, 26), child: const CircularProgressIndicator(strokeWidth: 2.5)),
    ]);
  }
}
