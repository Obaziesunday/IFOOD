import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';

import '../core/l10n.dart';

/// Full-screen "working on it" overlay for Check My Allergies. It appears at once, shows
/// what is happening (a new line every 2 seconds), a progress bar and a Cancel button,
/// then fades away as soon as the answer is on screen underneath — no blank screen.
class ScanLoader {
  static const steps = ['load_scanning_photo', 'load_identifying', 'load_listing', 'load_checking'];

  OverlayEntry? _entry;
  _LoaderController? _c;

  bool get showing => _entry != null;

  void show(BuildContext context, {Uint8List? photo, required int firstStep, required int waitStep, VoidCallback? onCancel}) {
    cancel();
    final c = _c = _LoaderController(firstStep: firstStep, waitStep: waitStep);
    _entry = OverlayEntry(
      builder: (_) => _LoaderView(
        controller: c,
        photo: photo,
        onCancel: () {
          cancel();
          onCancel?.call();
        },
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(_entry!);
  }

  /// Runs through the remaining steps quickly, fills the bar and fades out.
  Future<void> finish({required int lastStep}) async {
    final c = _c, e = _entry;
    if (c == null || e == null) return;
    await c.finish(lastStep);
    if (_entry == e) {
      e.remove();
      _entry = null;
      _c = null;
    }
  }

  void cancel() {
    _entry?.remove();
    _entry = null;
    _c?.dispose();
    _c = null;
  }
}

class _LoaderController extends ChangeNotifier {
  _LoaderController({required this.firstStep, required this.waitStep}) : step = firstStep {
    _sw.start();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) => _tick());
  }

  final int firstStep, waitStep;
  final _sw = Stopwatch();
  Timer? _timer;
  int step;
  double progress = 0.02;
  bool fadingOut = false;
  bool _finishing = false;
  bool _disposed = false;

  double get _span => (waitStep - firstStep + 1) / ScanLoader.steps.length;
  double get _base => firstStep / ScanLoader.steps.length;

  void _tick() {
    if (_finishing || _disposed) return;
    final t = _sw.elapsedMilliseconds / 1000;
    // New line every 2 seconds while waiting (stops at the last waiting step).
    step = math.min(waitStep, firstStep + (t ~/ 2));
    // Eases towards 90% of this stage's share of the bar, never stalls at 0.
    progress = _base + _span * 0.9 * (1 - math.exp(-t / 2.2));
    notifyListeners();
  }

  Future<void> finish(int lastStep) async {
    if (_disposed) return;
    _finishing = true;
    while (step < lastStep && !_disposed) {
      step++;
      progress = (step + 0.5) / ScanLoader.steps.length;
      notifyListeners();
      await Future<void>.delayed(const Duration(milliseconds: 220));
    }
    if (_disposed) return;
    progress = 1;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 180));
    if (_disposed) return;
    fadingOut = true;
    notifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    dispose();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

class _LoaderView extends StatefulWidget {
  const _LoaderView({required this.controller, this.photo, required this.onCancel});
  final _LoaderController controller;
  final Uint8List? photo;
  final VoidCallback onCancel;
  @override
  State<_LoaderView> createState() => _LoaderViewState();
}

class _LoaderViewState extends State<_LoaderView> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();
  bool _shown = false;

  @override
  void initState() {
    super.initState();
    // Fade in on the next frame (well under 200 ms).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _shown = true);
    });
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF141210);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final c = widget.controller;
        return AnimatedOpacity(
          opacity: _shown && !c.fadingOut ? 1 : 0,
          duration: const Duration(milliseconds: 160),
          child: Material(
            color: bg,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(children: [
                  const Spacer(flex: 2),
                  SizedBox(
                    width: 220,
                    height: 220,
                    child: AnimatedBuilder(
                      animation: _pulse,
                      builder: (_, child) => CustomPaint(painter: _PulsePainter(_pulse.value), child: child),
                      child: Center(
                        child: ClipOval(
                          child: SizedBox(
                            width: 120,
                            height: 120,
                            child: widget.photo != null
                                ? Image.memory(widget.photo!, fit: BoxFit.cover, gaplessPlayback: true)
                                : const ColoredBox(color: Color(0xFF2A2622), child: Icon(Icons.restaurant_rounded, size: 56, color: Colors.white)),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: Text(
                      context.tr(ScanLoader.steps[c.step]),
                      key: ValueKey(c.step),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
                    ),
                  ),
                  const SizedBox(height: 18),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: c.progress.clamp(0, 1)),
                      duration: const Duration(milliseconds: 200),
                      builder: (_, v, _) => LinearProgressIndicator(
                        value: v,
                        minHeight: 8,
                        backgroundColor: Colors.white12,
                        valueColor: const AlwaysStoppedAnimation(Color(0xFF22C55E)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text('${(c.progress.clamp(0, 1) * 100).round()}%', style: const TextStyle(color: Colors.white70)),
                  const Spacer(flex: 3),
                  Text(context.tr('load_usually'), style: const TextStyle(color: Colors.white60, fontSize: 13)),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    onPressed: widget.onCancel,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.transparent,
                      side: const BorderSide(color: Colors.white54),
                      minimumSize: const Size(160, 48),
                    ),
                    child: Text(context.tr('cancel'), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(height: 24),
                ]),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _PulsePainter extends CustomPainter {
  _PulsePainter(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    for (final phase in [0.0, 0.5]) {
      final p = (t + phase) % 1;
      final r = 62 + 48 * p;
      canvas.drawCircle(center, r, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0xFF22C55E).withValues(alpha: (1 - p) * 0.8));
    }
    // Scanning sweep around the photo.
    canvas.drawArc(Rect.fromCircle(center: center, radius: 66), t * 2 * math.pi, math.pi / 2, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..color = Colors.white);
  }

  @override
  bool shouldRepaint(_PulsePainter old) => old.t != t;
}
