import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/l10n.dart';
import '../models/recipe.dart';
import '../services/analytics_service.dart';
import '../services/sound_service.dart';
import '../services/tts_service.dart';
import '../services/voice_command_service.dart';
import '../state/cook_session_provider.dart';
import '../state/v23_providers.dart';
import '../models/taste_dna.dart';
import '../state/settings_provider.dart';
import '../widgets/video_player.dart';
import '../widgets/ifee_icon.dart';
import 'cook_feedback_sheet.dart';
import 'cook_finish_screen.dart';
import 'photo_check_screen.dart';
import 'rescue_screen.dart';
import '../services/ifood_assistant.dart';

/// Cooking terms explained in Beginner mode. key → word stems found in English steps.
const kGlossary = <String, List<String>>{
  'saute': ['saut'],
  'simmer': ['simmer'],
  'parboil': ['parboil'],
  'blanch': ['blanch'],
  'fold': ['fold in', 'fold the', 'gently fold'],
  'whisk': ['whisk'],
  'knead': ['knead'],
  'marinate': ['marinat'],
  'sear': ['sear'],
  'deglaze': ['deglaz'],
  'reduce': ['reduce', 'reduc'],
  'al_dente': ['al dente'],
  'braise': ['brais'],
  'temper': ['temper', 'tadka', 'tarka'],
  'caramelise': ['carameli'],
  'rest': ['let it rest', 'rest for', 'rest the', 'leave to rest'],
  'proof': ['proof', 'prove ', 'rise until'],
  'emulsify': ['emulsif'],
  'poach': ['poach'],
  'char': ['char '],
  'render': ['render'],
  'zest': ['zest'],
  'roux': ['roux'],
  'bloom': ['bloom'],
  'steep': ['steep'],
  'mince': ['mince'],
  'dice': ['dice', 'diced'],
  'baste': ['bast'],
  'skim': ['skim'],
  'boil': ['rolling boil'],
  'fry_off': ['fry out', 'fry off', 'oil separates', 'oil rises'],
};

List<String> glossaryFor(RecipeStep s) {
  final text = ' ${s.instruction.toLowerCase()} ';
  return [
    for (final e in kGlossary.entries)
      if (e.value.any(text.contains)) e.key,
  ];
}

/// Entry point: resume an in-progress session or pick Beginner / Chef first.
Future<void> startCooking(BuildContext context, Recipe r) async {
  final session = context.read<CookSessionProvider>();
  final nav = Navigator.of(context, rootNavigator: true);
  if (session.active && session.recipe?.id == r.id) {
    nav.push(MaterialPageRoute(builder: (_) => const CookModeScreen()));
    return;
  }
  if (session.active) {
    final replace = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('replace_session_title')),
        content: Text(ctx.tr('replace_session_body', {'dish': session.recipe!.localizedTitle(ctx.lang)})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('start_new'))),
        ],
      ),
    );
    if (replace != true || !context.mounted) return;
  }
  if (r.steps.isEmpty) return;
  final settings = context.read<SettingsProvider>();
  final chef = await showModalBottomSheet<bool>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(ctx.tr('choose_mode'), style: Theme.of(ctx).textTheme.titleLarge),
          const SizedBox(height: 14),
          _ModeTile(
            emoji: '🧑‍🍳',
            title: ctx.tr('beginner_mode'),
            body: ctx.tr('beginner_mode_desc'),
            selected: !settings.chefMode,
            onTap: () => Navigator.pop(ctx, false),
          ),
          const SizedBox(height: 10),
          _ModeTile(
            emoji: '🔪',
            title: ctx.tr('chef_mode'),
            body: ctx.tr('chef_mode_desc'),
            selected: settings.chefMode,
            onTap: () => Navigator.pop(ctx, true),
          ),
        ]),
      ),
    ),
  );
  if (chef == null || !context.mounted) return;
  settings.setChefMode(chef);
  // Adaptive Cook: cook "Your Version" (Taste DNA + what past cooks taught us) unless turned off.
  final dna = context.read<TasteDnaProvider>();
  final mine = dna.yourVersion && !r.id.startsWith('family-') ? personalise(r, dna.dna, insight: dna.insight(r.id)) : r;
  session.start(mine, chef: chef);
  context.read<AnalyticsService>().cookStarted(r.id, chef ? 'chef' : 'beginner');
  nav.push(MaterialPageRoute(builder: (_) => const CookModeScreen()));
}

class _ModeTile extends StatelessWidget {
  const _ModeTile({required this.emoji, required this.title, required this.body, required this.onTap, this.selected = false});
  final String emoji, title, body;
  final VoidCallback onTap;
  final bool selected;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: selected ? t.colorScheme.primary : t.colorScheme.outlineVariant, width: selected ? 2 : 1),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: Text(emoji, style: const TextStyle(fontSize: 32)),
        title: Text(title, style: t.textTheme.titleMedium),
        subtitle: Text(body),
        onTap: onTap,
      ),
    );
  }
}

class CookModeScreen extends StatefulWidget {
  const CookModeScreen({super.key});
  @override
  State<CookModeScreen> createState() => _CookModeScreenState();
}

class _CookModeScreenState extends State<CookModeScreen> {
  final _tts = TtsService();
  final _feedback = AlertFeedback();
  final _voice = VoiceCommandService();
  StreamSubscription<CookEvent>? _sub;
  int? _spokenStep;
  String? _banner;
  Timer? _bannerTimer;

  CookSessionProvider get _s => context.read<CookSessionProvider>();

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable().catchError((_) {});
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky).catchError((_) {});
    _sub = _s.events.listen(_onEvent);
    _voice.onCommand = _onVoice;
    WidgetsBinding.instance.addPostFrameCallback((_) => _speakCurrent());
  }

  @override
  void dispose() {
    _sub?.cancel();
    _bannerTimer?.cancel();
    _tts.stop();
    _feedback.dispose();
    _voice.dispose();
    WakelockPlus.disable().catchError((_) {});
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge).catchError((_) {});
    super.dispose();
  }

  void _showBanner(String text) {
    _bannerTimer?.cancel();
    setState(() => _banner = text);
    _bannerTimer = Timer(const Duration(seconds: 12), () {
      if (mounted) setState(() => _banner = null);
    });
  }

  void _onEvent(CookEvent e) {
    if (!mounted) return;
    final r = _s.recipe!;
    final lang = context.lang;
    final voiceOn = context.read<SettingsProvider>().voice;
    if (context.read<SettingsProvider>().alerts) _feedback.alert();
    switch (e) {
      case AlertEvent(:final stepIndex, :final alertIndex):
        final msg = r.steps[stepIndex].alertText(alertIndex, lang);
        _showBanner('⏰ ${context.tr('add_now')} $msg');
        if (voiceOn) _tts.speak(msg, lang);
      case TimerDoneEvent(:final stepIndex):
        final msg = context.tr('timer_done_step', {'n': stepIndex + 1});
        _showBanner('✅ $msg');
        if (voiceOn) _tts.speak(msg, lang);
    }
  }

  void _onVoice(VoiceCommand c) {
    final s = _s;
    switch (c) {
      case VoiceCommand.next:
        s.isLastStep ? _finish() : s.next();
      case VoiceCommand.back:
        s.back();
      case VoiceCommand.repeat:
        _spokenStep = null;
        _speakCurrent();
      case VoiceCommand.pause:
        s.pauseTimer(s.stepIndex);
      case VoiceCommand.resume:
        s.startTimer(s.stepIndex);
    }
  }

  void _speakCurrent() {
    final s = _s;
    if (!mounted || s.step == null || _spokenStep == s.stepIndex) return;
    _spokenStep = s.stepIndex;
    if (!context.read<SettingsProvider>().voice) return;
    final lang = context.lang;
    _tts.speak('${context.tr('step_n', {'n': s.stepIndex + 1})}. ${s.step!.text(lang, chef: s.chefMode)}', lang);
  }

  Future<void> _finish() async {
    final s = _s;
    final rec = s.finish();
    _tts.stop();
    if (rec == null || !mounted) return;
    // 10-second feedback sheet before "You did it!".
    final fb = await showCookFeedbackSheet(context, s.recipe!);
    if (!mounted) return;
    if (fb != null) {
      for (final sw in fb.swaps) {
        s.logSwap(sw);
      }
      rec
        ..rating = fb.rating
        ..spiceRating = (3 - fb.spiceFeel).round().clamp(1, 5);
    }
    context.read<TasteDnaProvider>().recordTelemetry(s.recipe!.id, s.telemetry);
    await Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => CookFinishScreen(recipe: s.recipe!, record: rec, feedback: fb)),
    );
  }

  List<Widget> _learntHints(BuildContext context, String recipeId, int step) {
    final ins = context.watch<TasteDnaProvider>().insight(recipeId);
    if (ins == null) return const [];
    return [
      if (ins.needsHint(step))
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text('⏱ ${context.tr('ac_hint_longer', {'n': (ins.averageExtraSec(step) / 60).ceil()})}', style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
      if (ins.confusingSteps.contains(step))
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text('🤔 ${context.tr('ac_hint_confusing')}', style: const TextStyle(fontWeight: FontWeight.w600)),
        ),
    ];
  }

  Future<void> _close() async {
    final keep = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('leave_cook_mode')),
        content: Text(ctx.tr('leave_cook_mode_body')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(ctx.tr('end_session')),
          ),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('keep_cooking_later'))),
        ],
      ),
    );
    if (keep == null || !mounted) return;
    if (!keep) _s.close();
    Navigator.of(context).pop();
  }

  Future<void> _photoCheck() async {
    final s = _s;
    final t = s.currentTimer;
    await Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PhotoCheckScreen(
        recipe: s.recipe!,
        stepIndex: s.stepIndex,
        timerRemainingFraction: t == null || t.status == TimerStatus.done ? null : 1 - t.progress(s.now),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<CookSessionProvider>();
    final settings = context.watch<SettingsProvider>();
    final r = s.recipe;
    if (r == null || s.step == null) {
      return Scaffold(body: Center(child: TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('back')))));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _speakCurrent());
    final t = Theme.of(context);
    final lang = context.lang;
    final step = s.step!;
    final total = r.steps.length;
    final terms = s.chefMode ? const <String>[] : glossaryFor(step);
    final tip = step.tipText(lang);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(children: [
            // Top bar
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 8, 0),
              child: Row(children: [
                IconButton(tooltip: context.tr('close'), icon: const Icon(Icons.close_rounded), onPressed: _close),
                Expanded(
                  child: Text(r.localizedTitle(lang),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium),
                ),
                if (r.hasVideo)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFFF0000),
                        minimumSize: const Size(40, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => showVideoSheet(context, r, onPlayed: s.markVideoWatched),
                      icon: const Icon(Icons.play_arrow_rounded, size: 18),
                      label: Text(context.tr('watch_video')),
                    ),
                  ),
                IconButton(
                  tooltip: context.tr('voice_readout'),
                  icon: Icon(settings.voice ? Icons.volume_up_rounded : Icons.volume_off_rounded),
                  onPressed: () {
                    settings.setVoice(!settings.voice);
                    if (!settings.voice) _tts.stop();
                  },
                ),
                ListenableBuilder(
                  listenable: _voice,
                  builder: (ctx, _) => IconButton(
                    tooltip: context.tr('voice_commands'),
                    icon: Icon(_voice.enabled ? Icons.mic_rounded : Icons.mic_none_rounded,
                        color: _voice.enabled ? t.colorScheme.primary : null),
                    onPressed: () async {
                      final on = await _voice.toggle();
                      if (!mounted) return;
                      ScaffoldMessenger.of(this.context).showSnackBar(SnackBar(
                        content: Text(this.context.tr(on ? 'voice_on_hint' : (_voice.available ? 'voice_off' : 'voice_unavailable'))),
                      ));
                    },
                  ),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(children: [
                Text(context.tr('step_x_of_y', {'x': s.stepIndex + 1, 'y': total}), style: t.textTheme.labelLarge),
                const SizedBox(width: 12),
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(value: (s.stepIndex + 1) / total, minHeight: 6),
                  ),
                ),
                const SizedBox(width: 12),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: [
                    ButtonSegment(value: false, label: Text(context.tr('beginner_short'))),
                    ButtonSegment(value: true, label: Text(context.tr('chef_short'))),
                  ],
                  selected: {s.chefMode},
                  onSelectionChanged: (v) {
                    s.setChefMode(v.first);
                    settings.setChefMode(v.first);
                    _spokenStep = null;
                  },
                ),
              ]),
            ),
            if (_banner != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Material(
                  color: t.colorScheme.secondary,
                  borderRadius: BorderRadius.circular(16),
                  child: ListTile(
                    title: Text(_banner!,
                        style: t.textTheme.titleMedium?.copyWith(color: t.colorScheme.onSecondary)),
                    trailing: IconButton(
                      icon: Icon(Icons.close_rounded, color: t.colorScheme.onSecondary),
                      onPressed: () => setState(() => _banner = null),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: GestureDetector(
                onHorizontalDragEnd: (d) {
                  if ((d.primaryVelocity ?? 0) < -300 && !s.isLastStep) s.next();
                  if ((d.primaryVelocity ?? 0) > 300) s.back();
                },
                child: ListView(padding: const EdgeInsets.fromLTRB(20, 20, 20, 16), children: [
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: Text(
                      step.text(lang, chef: s.chefMode),
                      key: ValueKey('${s.stepIndex}-${s.chefMode}-$lang'),
                      style: (s.chefMode ? t.textTheme.headlineMedium : t.textTheme.headlineSmall)
                          ?.copyWith(height: 1.3, fontWeight: FontWeight.w600),
                    ),
                  ),
                  ..._learntHints(context, r.id, s.stepIndex),
                  if (!s.chefMode && tip.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text('💡 $tip', style: t.textTheme.bodyLarge?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  ],
                  if (terms.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    for (final term in terms)
                      Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: t.colorScheme.primary.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text('📖 ${context.tr('glossary_$term')}', style: t.textTheme.bodyMedium),
                      ),
                  ],
                  const SizedBox(height: 18),
                  _TimerCard(stepIndex: s.stepIndex),
                  if (s.otherRunning.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final e in s.otherRunning)
                        ActionChip(
                          avatar: const Icon(Icons.timer_rounded, size: 18),
                          label: Text(
                              '${context.tr('step_n', {'n': e.key + 1})} · ${formatDuration((e.value.remainingMs(s.now) / 1000).ceil())}'),
                          onPressed: () => s.goTo(e.key),
                        ),
                    ]),
                  ],
                  if (s.nextStep != null) ...[
                    const SizedBox(height: 22),
                    Text(context.tr('next_up'), style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                    const SizedBox(height: 4),
                    Text(s.nextStep!.text(lang, chef: true),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  ],
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: SizedBox(
                width: double.infinity,
                height: 48,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: Ds.mint, foregroundColor: Ds.ink),
                  onPressed: () => showAskChefSheet(context, r),
                  icon: const IfeeIcon(pose: IfeePose.rescue, dimension: 34),
                  label: Text(context.tr('ask_chef_while_cooking')),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(children: [
                IconButton.filledTonal(
                  tooltip: context.tr('previous_step'),
                  iconSize: 28,
                  onPressed: s.stepIndex > 0 ? s.back : null,
                  icon: const Icon(Icons.arrow_back_rounded),
                ),
                const SizedBox(width: 10),
                IconButton.filledTonal(
                  tooltip: context.tr('photo_check'),
                  iconSize: 28,
                  onPressed: _photoCheck,
                  icon: const Icon(Icons.photo_camera_rounded),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 64,
                    child: FilledButton(
                      onPressed: s.isLastStep ? _finish : s.next,
                      child: Text(
                        context.tr(s.isLastStep ? 'finish' : 'next'),
                        style: t.textTheme.titleLarge?.copyWith(color: t.colorScheme.onPrimary),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _TimerCard extends StatelessWidget {
  const _TimerCard({required this.stepIndex});
  final int stepIndex;

  @override
  Widget build(BuildContext context) {
    final s = context.watch<CookSessionProvider>();
    final t = Theme.of(context);
    final timer = s.timers[stepIndex];
    if (timer == null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: () => s.addTime(stepIndex, 120),
          icon: const Icon(Icons.more_time_rounded),
          label: Text(context.tr('add_2_min_timer')),
        ),
      );
    }
    final now = s.now;
    final remaining = (timer.remainingMs(now) / 1000).ceil();
    final done = timer.status == TimerStatus.done;
    final running = timer.status == TimerStatus.running;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          SizedBox(
            width: 120,
            height: 120,
            child: CustomPaint(
              painter: _RingPainter(
                progress: timer.progress(now),
                color: done ? const Color(0xFF2E7D32) : t.colorScheme.primary,
                track: t.colorScheme.outlineVariant.withValues(alpha: 0.5),
              ),
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(done ? '✓' : formatDuration(remaining),
                      style: t.textTheme.headlineSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
                  Text(
                    context.tr(done ? 'timer_done' : (running ? 'timer_running' : 'timer_paused')),
                    style: t.textTheme.labelSmall,
                  ),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (!done)
                FilledButton.tonalIcon(
                  onPressed: () => running ? s.pauseTimer(stepIndex) : s.startTimer(stepIndex),
                  icon: Icon(running ? Icons.pause_rounded : Icons.play_arrow_rounded),
                  label: Text(context.tr(running ? 'pause' : 'resume')),
                ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => s.addTime(stepIndex, 120),
                icon: const Icon(Icons.add_rounded),
                label: Text(context.tr('plus_2_min')),
              ),
              TextButton(onPressed: () => s.resetTimer(stepIndex), child: Text(context.tr('reset'))),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress, required this.color, required this.track});
  final double progress;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 10.0;
    final rect = Offset.zero & size;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect.deflate(stroke / 2), 0, math.pi * 2, false, p..color = track);
    canvas.drawArc(rect.deflate(stroke / 2), -math.pi / 2, math.pi * 2 * progress.clamp(0, 1), false, p..color = color);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.progress != progress || old.color != color;
}

/// "Ask Chef while cooking": quick fixes (too salty, burnt…) answered right here, over the
/// current step — the recipe, step and timers stay exactly where they are.
Future<void> showAskChefSheet(BuildContext context, Recipe r) => showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _AskChefSheet(recipe: r),
    );

class _AskChefSheet extends StatefulWidget {
  const _AskChefSheet({required this.recipe});
  final Recipe recipe;
  @override
  State<_AskChefSheet> createState() => _AskChefSheetState();
}

class _AskChefSheetState extends State<_AskChefSheet> {
  final _q = TextEditingController();
  String? _problem;
  bool _unknown = false;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _ask(String text) {
    final p = IfoodAssistant.rescueProblem(text);
    setState(() {
      _problem = p;
      _unknown = p == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final p = _problem;
    String step(int i) {
      final v = rescueVariant(p!, widget.recipe);
      final k = 'rescue_${p}_${v}_$i';
      final s = context.tr(k);
      return s == k ? context.tr('rescue_${p}_$i') : s;
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, MediaQuery.of(context).viewInsets.bottom + 20),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Row(children: [
            const IfeeIcon(pose: IfeePose.rescue, dimension: 48),
            const SizedBox(width: 10),
            Expanded(child: Text(context.tr('ask_chef_while_cooking'), style: t.textTheme.titleLarge)),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in kRescueProblems.entries)
              ChoiceChip(
                label: Text('${e.value.$1} ${context.tr('rescue_p_${e.key}')}'),
                selected: p == e.key,
                onSelected: (_) => setState(() {
                  _problem = e.key;
                  _unknown = false;
                }),
              ),
          ]),
          const SizedBox(height: 10),
          TextField(
            controller: _q,
            textInputAction: TextInputAction.send,
            onSubmitted: _ask,
            decoration: InputDecoration(
              hintText: context.tr('ask_chef_hint'),
              suffixIcon: IconButton(icon: const Icon(Icons.send_rounded), onPressed: () => _ask(_q.text)),
            ),
          ),
          if (_unknown)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(context.tr('ask_chef_unknown'), style: t.textTheme.bodyMedium),
            ),
          if (p != null) ...[
            const SizedBox(height: 14),
            Text(context.tr('rescue_what_went_wrong'), style: t.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(context.tr('rescue_why_$p'), style: t.textTheme.bodyMedium),
            const SizedBox(height: 12),
            Text(context.tr('rescue_fix_3_steps'), style: t.textTheme.titleSmall),
            for (var i = 1; i <= 3; i++)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  CircleAvatar(radius: 12, backgroundColor: Ds.blue, child: Text('$i', style: const TextStyle(color: Colors.white, fontSize: 12))),
                  const SizedBox(width: 8),
                  Expanded(child: Text(step(i))),
                ]),
              ),
          ],
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('back_to_cooking'))),
          TextButton(
            onPressed: () {
              final nav = Navigator.of(context);
              nav.pop();
              nav.push(MaterialPageRoute(builder: (_) => RescueScreen(recipe: widget.recipe, fromCookMode: true)));
            },
            child: Text(context.tr('rescue_photo')),
          ),
        ]),
      ),
    );
  }
}
