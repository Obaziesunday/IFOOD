import 'dart:math' as math;

import 'package:flutter/material.dart';

/// IFEE — the IFOOD mascot. One reusable component, same face everywhere.
///
/// Character brief (keep in sync with design; a designer can swap this painter for
/// final artwork without touching call sites):
///   Name: Ifee. Cute, friendly baby chef. Round soft body like a dumpling / rice ball.
///   Big round head, tiny body. Big kind eyes, small smile, rosy cheeks. Tiny cute hands.
///   Colours: cream / warm white skin (#FFF6E9); soft blue chef hat (#4A7DFF → #6BA8E8
///   gradient), slightly too big and flopping to one side; small blue scarf / apron with
///   a white "IFOOD" logo; small wooden spoon in one hand.
///   Style: flat, modern, soft 3D — not realistic, not anime, not scary. Kawaii, premium,
///   friendly. White outline, soft shadow. Helpful, hungry, cheerful. Always smiling —
///   never sad, never angry.
///
/// Poses: wave (home header), cooking (loading: stirring a pot, steam hearts),
/// shopping (Eat On A Budget: bag with coins), rescue (Rescue My Dish: firefighter helmet
/// over the chef hat, pot-lid shield, brave face), happy (cook complete: jumping,
/// confetti, thumbs up), empty (empty states: holding an empty plate), thinking,
/// fridge (Fridge To Feast: peeking into a fridge), jollof (login: holding a bowl of
/// Jollof), face (bottom-nav button: face only).
enum IfeePose { wave, cooking, shopping, rescue, happy, empty, thinking, fridge, jollof, face }

enum IfeeSize {
  small(56),
  medium(120),
  large(200);

  const IfeeSize(this.px);
  final double px;
}

class IfeeMascot extends StatefulWidget {
  const IfeeMascot({super.key, this.pose = IfeePose.wave, this.size = IfeeSize.medium, this.dimension, this.animate = true});

  final IfeePose pose;
  final IfeeSize size;

  /// Overrides [size] with an exact pixel size.
  final double? dimension;

  /// Gentle floating bob (and stirring / steam for [IfeePose.cooking]).
  final bool animate;

  @override
  State<IfeeMascot> createState() => _IfeeMascotState();
}

class _IfeeMascotState extends State<IfeeMascot> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2400));

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.dimension ?? widget.size.px;
    return Semantics(
      label: 'Ifee',
      image: true,
      child: SizedBox.square(
        dimension: d,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (_, _) => CustomPaint(painter: _IfeePainter(widget.pose, widget.animate ? _c.value : 0)),
          ),
        ),
      ),
    );
  }
}

const _cream = Color(0xFFFFF6E9);
const _creamShade = Color(0xFFF2DFC6);
const _blue = Color(0xFF4A7DFF);
const _blueLight = Color(0xFF6BA8E8);
const _navy = Color(0xFF1A2A4A);
const _cheek = Color(0xFFFFB2AE);
const _wood = Color(0xFFC98B4E);
const _woodDark = Color(0xFFA86C35);
const _outline = Colors.white;

class _IfeePainter extends CustomPainter {
  _IfeePainter(this.pose, this.t);
  final IfeePose pose;
  final double t;

  late Canvas c;
  late double u; // 1 unit = size / 200

  Paint _fill(Color col) => Paint()..color = col;
  Paint get _stroke => Paint()
    ..color = _outline
    ..style = PaintingStyle.stroke
    ..strokeWidth = 4.5 * u
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round;
  Offset o(double x, double y) => Offset(x * u, y * u);
  Rect r(double l, double t_, double w, double h) => Rect.fromLTWH(l * u, t_ * u, w * u, h * u);

  void _outlined(Path p, Paint fill, {bool shadow = false}) {
    if (shadow) c.drawShadow(p, _navy.withValues(alpha: 0.35), 3 * u, false);
    c.drawPath(p, _stroke);
    c.drawPath(p, fill);
  }

  Paint _skin(Rect bounds) => Paint()
    ..shader = RadialGradient(
      center: const Alignment(-0.3, -0.4),
      radius: 1.0,
      colors: const [Colors.white, _cream, _creamShade],
      stops: const [0, 0.55, 1],
    ).createShader(bounds);

  Paint _hatPaint(Rect bounds) => Paint()
    ..shader = const LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [_blueLight, _blue],
    ).createShader(bounds);

  @override
  void paint(Canvas canvas, Size size) {
    c = canvas;
    u = size.width / 200;
    final bob = math.sin(t * 2 * math.pi) * 3;
    switch (pose) {
      case IfeePose.face:
        _face(size);
        return;
      case IfeePose.happy:
        _confetti();
        c.save();
        c.translate(0, (-10 + bob * 2) * u);
        _character(jump: true);
        c.restore();
        _shadow(scale: 0.7);
        return;
      case IfeePose.fridge:
        _fridgeBack();
        c.save();
        c.translate(18 * u, bob * u);
        _character();
        c.restore();
        _fridgeDoor();
        return;
      default:
        _shadow();
        c.save();
        c.translate(0, bob * u);
        _character();
        c.restore();
    }
  }

  void _shadow({double scale = 1}) {
    c.drawOval(
      Rect.fromCenter(center: o(100, 188), width: 96 * u * scale, height: 12 * u * scale),
      Paint()
        ..color = _navy.withValues(alpha: 0.12)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 3 * u),
    );
  }

  // ---------------------------------------------------------------- character
  void _character({bool jump = false}) {
    // Back props
    if (pose == IfeePose.rescue) _lidShield(back: true);

    // Body (dumpling)
    final body = Path()
      ..moveTo(58 * u, 168 * u)
      ..cubicTo(52 * u, 132 * u, 72 * u, 120 * u, 100 * u, 120 * u)
      ..cubicTo(128 * u, 120 * u, 148 * u, 132 * u, 142 * u, 168 * u)
      ..cubicTo(140 * u, 182 * u, 60 * u, 182 * u, 58 * u, 168 * u)
      ..close();
    _outlined(body, _skin(r(52, 118, 96, 66)), shadow: true);

    // Apron with IFOOD logo
    final apron = Path()
      ..moveTo(78 * u, 140 * u)
      ..lineTo(122 * u, 140 * u)
      ..quadraticBezierTo(124 * u, 168 * u, 118 * u, 174 * u)
      ..quadraticBezierTo(100 * u, 179 * u, 82 * u, 174 * u)
      ..quadraticBezierTo(76 * u, 168 * u, 78 * u, 140 * u)
      ..close();
    c.drawPath(apron, _hatPaint(r(76, 140, 48, 38)));
    _text('IFOOD', o(100, 158), 9 * u, Colors.white, FontWeight.w800);

    // Scarf
    final scarf = RRect.fromRectAndRadius(r(66, 124, 68, 14), Radius.circular(7 * u));
    c.drawRRect(scarf, _stroke..strokeWidth = 3 * u);
    c.drawRRect(scarf, _hatPaint(scarf.outerRect));
    final tail = Path()
      ..moveTo(124 * u, 134 * u)
      ..quadraticBezierTo(136 * u, 146 * u, 132 * u, 156 * u)
      ..lineTo(124 * u, 150 * u)
      ..close();
    c.drawPath(tail, _fill(_blue));

    // Head
    final head = Path()..addOval(Rect.fromCircle(center: o(100, 86), radius: 50 * u));
    _outlined(head, _skin(Rect.fromCircle(center: o(100, 86), radius: 50 * u)), shadow: true);

    // Hat (or helmet)
    if (pose == IfeePose.rescue) {
      _chefHat(small: true);
      _helmet();
    } else {
      _chefHat();
    }

    _faceFeatures(happy: pose == IfeePose.happy, brave: pose == IfeePose.rescue, lookUp: pose == IfeePose.thinking);

    // Arms + props
    switch (pose) {
      case IfeePose.wave:
        _hand(o(54, 112), raised: true);
        _waveLines();
        _spoon(o(146, 152), angle: 0.45);
        _hand(o(146, 152));
      case IfeePose.cooking:
        _pot();
        _spoon(o(118 + math.sin(t * 2 * math.pi) * 6, 146), angle: -0.9 + math.sin(t * 2 * math.pi) * 0.15);
        _hand(o(118 + math.sin(t * 2 * math.pi) * 6, 146));
        _hand(o(64, 156));
        _steamHearts();
      case IfeePose.shopping:
        _spoon(o(56, 152), angle: -0.45);
        _hand(o(56, 152));
        _bag();
      case IfeePose.rescue:
        _hand(o(146, 150));
        _spoon(o(146, 150), angle: 0.45);
        _lidShield(back: false);
      case IfeePose.happy:
        _hand(o(50, 104), raised: true);
        _thumbsUp(o(152, 104));
      case IfeePose.empty:
        _plate(empty: true);
      case IfeePose.jollof:
        _plate(empty: false);
      case IfeePose.thinking:
        _hand(o(86, 122));
        _thoughtDots();
        _spoon(o(146, 152), angle: 0.45);
        _hand(o(146, 152));
      case IfeePose.fridge:
        _hand(o(56, 140));
        _spoon(o(146, 152), angle: 0.45);
        _hand(o(146, 152));
      case IfeePose.face:
        break;
    }
  }

  void _chefHat({bool small = false}) {
    // Puffy toque, a little too big, flopping to the right.
    final band = RRect.fromRectAndRadius(r(58, 40, 84, 20), Radius.circular(9 * u));
    final puff = Path()
      ..addOval(Rect.fromCircle(center: o(74, 26), radius: 20 * u))
      ..addOval(Rect.fromCircle(center: o(100, 16), radius: 24 * u))
      ..addOval(Rect.fromCircle(center: o(128, 24), radius: 22 * u))
      ..addOval(Rect.fromCircle(center: o(150, 38), radius: 16 * u)); // the floppy side
    if (small) {
      c.save();
      c.translate(0, 10 * u);
    }
    final all = Path.combine(PathOperation.union, puff, Path()..addRRect(band));
    _outlined(all, _hatPaint(r(50, -10, 120, 72)));
    // band highlight + pleats
    c.drawRRect(band, Paint()..color = Colors.white.withValues(alpha: 0.18));
    final pleat = Paint()
      ..color = Colors.white.withValues(alpha: 0.35)
      ..strokeWidth = 2 * u
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    c.drawLine(o(84, 30), o(86, 42), pleat);
    c.drawLine(o(106, 26), o(106, 40), pleat);
    c.drawLine(o(128, 30), o(126, 42), pleat);
    c.drawOval(Rect.fromCenter(center: o(92, 10), width: 18 * u, height: 8 * u), Paint()..color = Colors.white.withValues(alpha: 0.45));
    if (small) c.restore();
  }

  void _helmet() {
    // Firefighter helmet over the chef hat (soft coral, brim + shield badge).
    final dome = Path()
      ..moveTo(52 * u, 56 * u)
      ..quadraticBezierTo(56 * u, 12 * u, 100 * u, 12 * u)
      ..quadraticBezierTo(144 * u, 12 * u, 148 * u, 56 * u)
      ..close();
    final brim = RRect.fromRectAndRadius(r(40, 50, 120, 12), Radius.circular(6 * u));
    final helmet = Path.combine(PathOperation.union, dome, Path()..addRRect(brim));
    _outlined(
        helmet,
        Paint()
          ..shader = const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFF8A7A), Color(0xFFE96B5C)],
          ).createShader(r(40, 12, 120, 50)));
    // ridge + badge
    c.drawLine(o(100, 14), o(100, 50), Paint()
      ..color = Colors.white.withValues(alpha: 0.45)
      ..strokeWidth = 4 * u
      ..strokeCap = StrokeCap.round);
    final badge = Path()
      ..moveTo(100 * u, 24 * u)
      ..lineTo(110 * u, 30 * u)
      ..lineTo(106 * u, 42 * u)
      ..lineTo(94 * u, 42 * u)
      ..lineTo(90 * u, 30 * u)
      ..close();
    c.drawPath(badge, _fill(const Color(0xFFFFD66B)));
    // a tuft of the blue chef hat peeking out
    c.drawCircle(o(150, 40), 9 * u, _stroke);
    c.drawCircle(o(150, 40), 9 * u, _hatPaint(r(140, 30, 20, 20)));
  }

  void _faceFeatures({bool happy = false, bool brave = false, bool lookUp = false}) {
    final dy = lookUp ? -3.0 : 0.0;
    // Eyes
    if (happy) {
      final p = Paint()
        ..color = _navy
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4 * u
        ..strokeCap = StrokeCap.round;
      c.drawArc(Rect.fromCenter(center: o(82, 92), width: 18 * u, height: 14 * u), math.pi, math.pi, false, p);
      c.drawArc(Rect.fromCenter(center: o(118, 92), width: 18 * u, height: 14 * u), math.pi, math.pi, false, p);
    } else {
      for (final x in [82.0, 118.0]) {
        c.drawOval(Rect.fromCenter(center: o(x, 92 + dy), width: 17 * u, height: 20 * u), _fill(_navy));
        c.drawCircle(o(x + 3, 87 + dy), 4 * u, _fill(Colors.white));
        c.drawCircle(o(x - 3, 96 + dy), 1.8 * u, _fill(Colors.white.withValues(alpha: 0.8)));
      }
      if (brave) {
        final brow = Paint()
          ..color = _navy
          ..strokeWidth = 3 * u
          ..strokeCap = StrokeCap.round;
        c.drawLine(o(73, 76), o(89, 79), brow); // determined, still kind
        c.drawLine(o(127, 76), o(111, 79), brow);
      }
    }
    // Cheeks
    c.drawOval(Rect.fromCenter(center: o(68, 108), width: 16 * u, height: 9 * u), _fill(_cheek.withValues(alpha: 0.75)));
    c.drawOval(Rect.fromCenter(center: o(132, 108), width: 16 * u, height: 9 * u), _fill(_cheek.withValues(alpha: 0.75)));
    // Mouth — always smiling
    if (happy) {
      final m = Path()
        ..moveTo(90 * u, 106 * u)
        ..quadraticBezierTo(100 * u, 122 * u, 110 * u, 106 * u)
        ..close();
      c.drawPath(m, _fill(_navy));
      c.drawOval(Rect.fromCenter(center: o(100, 113), width: 9 * u, height: 4 * u), _fill(const Color(0xFFFF8E8E)));
    } else {
      c.drawArc(
        Rect.fromCenter(center: o(100, 106), width: (brave ? 10 : 14) * u, height: (brave ? 6 : 10) * u),
        0.15,
        math.pi - 0.3,
        false,
        Paint()
          ..color = _navy
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3 * u
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _hand(Offset at, {bool raised = false}) {
    final p = Path()..addOval(Rect.fromCircle(center: at, radius: (raised ? 11 : 10) * u));
    _outlined(p, _skin(Rect.fromCircle(center: at, radius: 12 * u)));
  }

  void _spoon(Offset hand, {double angle = 0}) {
    c.save();
    c.translate(hand.dx, hand.dy);
    c.rotate(angle);
    final handle = RRect.fromRectAndRadius(Rect.fromLTWH(-3 * u, -44 * u, 6 * u, 46 * u), Radius.circular(3 * u));
    c.drawRRect(handle, _stroke..strokeWidth = 3 * u);
    c.drawRRect(handle, _fill(_wood));
    final bowl = Rect.fromCenter(center: Offset(0, -50 * u), width: 16 * u, height: 22 * u);
    c.drawOval(bowl, _stroke..strokeWidth = 3 * u);
    c.drawOval(bowl, _fill(_wood));
    c.drawOval(bowl.deflate(4 * u), _fill(_woodDark));
    c.restore();
  }

  void _waveLines() {
    final p = Paint()
      ..color = _blueLight
      ..strokeWidth = 3 * u
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final a = math.sin(t * 4 * math.pi) * 0.15;
    c.drawArc(Rect.fromCircle(center: o(54, 112), radius: 20 * u), -2.6 + a, 0.8, false, p);
    c.drawArc(Rect.fromCircle(center: o(54, 112), radius: 28 * u), -2.6 + a, 0.8, false, p..color = _blueLight.withValues(alpha: 0.6));
  }

  void _pot() {
    final pot = RRect.fromRectAndCorners(r(46, 144, 108, 44), bottomLeft: Radius.circular(18 * u), bottomRight: Radius.circular(18 * u), topLeft: Radius.circular(6 * u), topRight: Radius.circular(6 * u));
    final p = Path()..addRRect(pot);
    _outlined(p, Paint()..shader = const LinearGradient(colors: [_navy, Color(0xFF2E4A7A)]).createShader(pot.outerRect), shadow: true);
    c.drawRRect(RRect.fromRectAndRadius(r(40, 140, 120, 10), Radius.circular(5 * u)), _fill(const Color(0xFF2E4A7A)));
    c.drawRRect(RRect.fromRectAndRadius(r(32, 150, 16, 8), Radius.circular(4 * u)), _fill(_navy));
    c.drawRRect(RRect.fromRectAndRadius(r(152, 150, 16, 8), Radius.circular(4 * u)), _fill(_navy));
    // soup surface
    c.drawOval(Rect.fromCenter(center: o(100, 144), width: 96 * u, height: 8 * u), _fill(const Color(0xFFF4A259)));
  }

  void _steamHearts() {
    for (var i = 0; i < 3; i++) {
      final ph = (t + i / 3) % 1;
      final x = 70.0 + i * 30 + math.sin((ph + i) * 2 * math.pi) * 5;
      final y = 132 - ph * 60;
      _heart(o(x, y), (7 - ph * 2) * u, const Color(0xFFFF8FA3).withValues(alpha: 1 - ph));
    }
  }

  void _heart(Offset at, double s, Color col) {
    final p = Path()
      ..moveTo(at.dx, at.dy + s * 0.9)
      ..cubicTo(at.dx - s * 1.6, at.dy - s * 0.2, at.dx - s * 0.6, at.dy - s * 1.3, at.dx, at.dy - s * 0.4)
      ..cubicTo(at.dx + s * 0.6, at.dy - s * 1.3, at.dx + s * 1.6, at.dy - s * 0.2, at.dx, at.dy + s * 0.9)
      ..close();
    c.drawPath(p, _fill(col));
  }

  void _bag() {
    // Shopping bag with coins, held in the right hand.
    final bag = RRect.fromRectAndRadius(r(124, 132, 50, 50), Radius.circular(8 * u));
    // coins peeking out
    for (final (x, y) in [(136.0, 130.0), (150.0, 126.0), (162.0, 132.0)]) {
      c.drawCircle(o(x, y), 8 * u, _stroke..strokeWidth = 2.5 * u);
      c.drawCircle(o(x, y), 8 * u, _fill(const Color(0xFFFFC84A)));
      c.drawCircle(o(x, y), 4.5 * u, _fill(const Color(0xFFF2A818)));
    }
    _outlined(Path()..addRRect(bag), _hatPaint(bag.outerRect), shadow: true);
    c.drawArc(r(136, 118, 26, 26), math.pi, math.pi, false, Paint()
      ..color = _navy
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3 * u);
    _text('£', o(149, 160), 16 * u, Colors.white, FontWeight.w800);
    _hand(o(128, 140));
  }

  void _lidShield({required bool back}) {
    if (back) return;
    // Pot lid held up like a shield, front-left.
    final lid = Rect.fromCircle(center: o(56, 146), radius: 28 * u);
    c.drawCircle(lid.center, lid.width / 2, _stroke);
    c.drawCircle(
        lid.center,
        lid.width / 2,
        Paint()
          ..shader = const RadialGradient(
            center: Alignment(-0.3, -0.3),
            colors: [Color(0xFFF1F4F9), Color(0xFFB9C3D3)],
          ).createShader(lid));
    c.drawCircle(lid.center, 18 * u, Paint()
      ..color = Colors.white.withValues(alpha: 0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2 * u);
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: lid.center, width: 16 * u, height: 7 * u), Radius.circular(3 * u)),
        _fill(_navy));
    _hand(o(70, 160));
  }

  void _thumbsUp(Offset at) {
    _hand(at, raised: true);
    final thumb = RRect.fromRectAndRadius(Rect.fromCenter(center: at.translate(0, -14 * u), width: 8 * u, height: 14 * u), Radius.circular(4 * u));
    c.drawRRect(thumb, _stroke..strokeWidth = 3 * u);
    c.drawRRect(thumb, _fill(_cream));
  }

  void _plate({required bool empty}) {
    final plate = Rect.fromCenter(center: o(100, 156), width: 92 * u, height: 26 * u);
    c.drawOval(plate.inflate(2 * u), _stroke);
    c.drawOval(plate, _fill(Colors.white));
    c.drawOval(plate.deflate(9 * u), _fill(const Color(0xFFE9EEF6)));
    if (!empty) {
      // bowl of Jollof
      final bowl = Path()
        ..moveTo(66 * u, 140 * u)
        ..quadraticBezierTo(100 * u, 186 * u, 134 * u, 140 * u)
        ..close();
      _outlined(bowl, _hatPaint(r(66, 140, 68, 30)), shadow: true);
      final rice = Path()
        ..moveTo(68 * u, 141 * u)
        ..quadraticBezierTo(100 * u, 112 * u, 132 * u, 141 * u)
        ..close();
      c.drawPath(rice, _fill(const Color(0xFFE8622C)));
      for (final (x, y) in [(84.0, 134.0), (96.0, 128.0), (108.0, 131.0), (118.0, 136.0), (92.0, 137.0)]) {
        c.drawOval(Rect.fromCenter(center: o(x, y), width: 5 * u, height: 3 * u), _fill(const Color(0xFFFFB27A)));
      }
      c.drawCircle(o(104, 126), 3 * u, _fill(const Color(0xFF5FB35F)));
      for (var i = 0; i < 2; i++) {
        final ph = (t + i / 2) % 1;
        _heart(o(92 + i * 18, 116 - ph * 30), (5 - ph) * u, const Color(0xFFFF8FA3).withValues(alpha: 1 - ph));
      }
    }
    _hand(o(56, 150));
    _hand(o(144, 150));
  }

  void _thoughtDots() {
    for (final (x, y, rad) in [(150.0, 66.0, 4.0), (162.0, 52.0, 6.0), (176.0, 34.0, 10.0)]) {
      c.drawCircle(o(x, y), rad * u, _stroke..strokeWidth = 2 * u);
      c.drawCircle(o(x, y), rad * u, _fill(const Color(0xFFE6EEFB)));
    }
  }

  void _confetti() {
    final rnd = math.Random(7);
    const cols = [_blue, _blueLight, Color(0xFFFFC84A), Color(0xFFFF8FA3), Color(0xFF7ED3B2)];
    for (var i = 0; i < 22; i++) {
      final x = rnd.nextDouble() * 200;
      final y = (rnd.nextDouble() * 130 + t * 40 + i * 3) % 150;
      c.save();
      c.translate(x * u, y * u);
      c.rotate(rnd.nextDouble() * math.pi + t * 6);
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 7 * u, height: 3.5 * u), Radius.circular(1.5 * u)),
          _fill(cols[i % cols.length]));
      c.restore();
    }
  }

  void _fridgeBack() {
    final body = RRect.fromRectAndRadius(r(6, 30, 72, 160), Radius.circular(12 * u));
    _outlined(Path()..addRRect(body), Paint()..color = const Color(0xFFEAF1FB), shadow: true);
    c.drawRect(r(14, 40, 56, 140), _fill(const Color(0xFFFFFBF2)));
    // shelves + food
    final shelf = Paint()
      ..color = const Color(0xFFCAD8EC)
      ..strokeWidth = 2 * u;
    for (final y in [86.0, 132.0]) {
      c.drawLine(o(14, y), o(70, y), shelf);
    }
    c.drawCircle(o(28, 78), 7 * u, _fill(const Color(0xFFFF7A6B)));
    c.drawCircle(o(44, 80), 6 * u, _fill(const Color(0xFF7ED36A)));
    c.drawOval(Rect.fromCenter(center: o(58, 124), width: 16 * u, height: 12 * u), _fill(const Color(0xFFFFE3A6)));
    c.drawRRect(RRect.fromRectAndRadius(r(22, 140, 14, 24), Radius.circular(3 * u)), _fill(_blueLight));
    c.drawOval(Rect.fromCenter(center: o(52, 160), width: 18 * u, height: 10 * u), _fill(const Color(0xFFF4A259)));
  }

  void _fridgeDoor() {
    final door = Path()
      ..moveTo(6 * u, 30 * u)
      ..lineTo(-10 * u, 22 * u)
      ..lineTo(-10 * u, 196 * u)
      ..lineTo(6 * u, 190 * u)
      ..close();
    c.drawPath(door, _fill(const Color(0xFFD4E2F4)));
  }

  void _face(Size size) {
    // Face-only (nav button): head + hat, centred and cropped.
    c.save();
    c.translate(0, 10 * u);
    final head = Path()..addOval(Rect.fromCircle(center: o(100, 96), radius: 56 * u));
    _outlined(head, _skin(Rect.fromCircle(center: o(100, 96), radius: 56 * u)));
    c.save();
    c.translate(0, 6 * u);
    _chefHat();
    c.restore();
    c.translate(0, 2 * u);
    _faceFeatures();
    c.restore();
  }

  void _text(String s, Offset center, double fontSize, Color color, FontWeight w) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(fontFamily: 'Poppins', fontSize: fontSize, color: color, fontWeight: w, letterSpacing: 0.5)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(c, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _IfeePainter old) => old.pose != pose || old.t != t;
}
