import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../services/ifood_assistant.dart';
import '../state/content_provider.dart';
import '../state/settings_provider.dart';
import '../widgets/ifee_mascot.dart';
import '../widgets/recipe_card.dart';
import 'budget_screen.dart';
import 'fridge_screen.dart';
import 'login_screen.dart';
import 'pantry_search_screen.dart';
import 'rescue_screen.dart';
import 'search_screen.dart';
import 'shell.dart';

/// IFOOD AI: "Hi, What Shall We Cook Today?" — chat with Ifee.
class AiChatScreen extends StatefulWidget {
  const AiChatScreen({super.key});
  @override
  State<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends State<AiChatScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  final List<ChatTurn> _turns = [];
  bool _busy = false;
  late final IfoodAssistant _ai;

  static const _tryKeys = ['ai_try_1', 'ai_try_2', 'ai_try_3', 'ai_try_4', 'ai_try_5'];

  @override
  void initState() {
    super.initState();
    final content = context.read<ContentProvider>();
    final s = context.read<SettingsProvider>();
    _ai = IfoodAssistant(content.repo, allRecipes: content.allRecipes, location: s.location, lang: s.lang);
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send(String text) async {
    final q = text.trim();
    if (q.isEmpty || _busy) return;
    _input.clear();
    setState(() {
      _turns.add(ChatTurn.user(q));
      _busy = true;
    });
    _toEnd();
    final reply = await _ai.ask(q, _turns.sublist(0, _turns.length - 1));
    if (!mounted) return;
    context.read<ContentProvider>().remember(reply.recipes);
    setState(() {
      _turns.add(ChatTurn.ifee(reply));
      _busy = false;
    });
    _toEnd();
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
        }
      });

  Future<void> _act(AssistantAction a) async {
    final nav = Navigator.of(context);
    switch (a) {
      case AssistantAction.rescue:
        nav.push(MaterialPageRoute(builder: (_) => const RescueScreen()));
      case AssistantAction.fridge:
        if (await requireLogin(context, 'login_reason_fridge')) nav.push(MaterialPageRoute(builder: (_) => const FridgeScreen()));
      case AssistantAction.budget:
        if (await requireLogin(context, 'login_reason_budget')) nav.push(MaterialPageRoute(builder: (_) => const BudgetScreen()));
      case AssistantAction.pantry:
        nav.push(MaterialPageRoute(builder: (_) => const PantrySearchScreen()));
      case AssistantAction.planner:
        nav.popUntil((r) => r.isFirst);
        if (mounted) Shell.goToTab(context, 1);
      case AssistantAction.search:
        nav.push(MaterialPageRoute(builder: (_) => const SearchScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.auto_awesome_rounded, color: Ds.blue, size: 20),
          const SizedBox(width: 8),
          Text(context.tr('ifood_ai')),
        ]),
      ),
      body: Column(children: [
        Expanded(
          child: ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 4, 16, 16), children: [
            if (_turns.isEmpty) ...[
              const SizedBox(height: 8),
              const Center(child: IfeeMascot(pose: IfeePose.thinking, size: IfeeSize.large)),
              const SizedBox(height: 8),
              Text(context.tr('ai_hi'), textAlign: TextAlign.center, style: t.textTheme.headlineMedium),
              const SizedBox(height: 22),
              Center(child: CapsLabel(context.tr('try_asking'))),
              const SizedBox(height: 10),
              Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
                for (final k in _tryKeys)
                  ActionChip(
                    avatar: const Icon(Icons.auto_awesome_outlined, size: 16, color: Ds.blue),
                    label: Text(context.tr(k)),
                    onPressed: () => _send(context.tr(k)),
                  ),
              ]),
            ],
            for (final turn in _turns)
              if (turn.userText != null) _UserBubble(turn.userText!) else _IfeeBubble(reply: turn.reply!, onAction: _act),
            if (_busy)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  const IfeeMascot(pose: IfeePose.cooking, dimension: 48),
                  const SizedBox(width: 8),
                  Text(context.tr('ai_thinking'), style: t.textTheme.bodyMedium?.copyWith(color: Ds.grey)),
                ]),
              ),
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: Container(
              decoration: BoxDecoration(
                color: t.colorScheme.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(Ds.rPill),
                boxShadow: Ds.shadow(context),
              ),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _input,
                    textInputAction: TextInputAction.send,
                    onSubmitted: _send,
                    decoration: InputDecoration(
                      hintText: context.tr('ask_ifood_anything'),
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(6),
                  child: Material(
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: Ink(
                      decoration: const BoxDecoration(gradient: Ds.blueGradient, shape: BoxShape.circle),
                      child: IconButton(
                        tooltip: context.tr('send'),
                        onPressed: _busy ? null : () => _send(_input.text),
                        icon: const Icon(Icons.arrow_upward_rounded, color: Colors.white),
                      ),
                    ),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.only(top: 10, left: 60),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: const BoxDecoration(
            color: Ds.navy,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
              bottomLeft: Radius.circular(20),
              bottomRight: Radius.circular(6),
            ),
          ),
          child: Text(text, style: const TextStyle(color: Colors.white, fontSize: 15)),
        ),
      );
}

class _IfeeBubble extends StatelessWidget {
  const _IfeeBubble({required this.reply, required this.onAction});
  final AssistantReply reply;
  final void Function(AssistantAction) onAction;

  String _line(BuildContext context, String spec) {
    for (final k in spec.split('|')) {
      final v = context.tr(k);
      if (v != k) return v;
    }
    return spec;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final args = {
      ...reply.args,
      if (reply.args['problem'] != null) 'problem': context.tr('rescue_p_${reply.args['problem']}'),
    };
    final text = reply.text.isNotEmpty ? reply.text : context.tr(reply.textKey ?? '', args);
    return Padding(
      padding: const EdgeInsets.only(top: 12, right: 24),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 38,
          height: 38,
          decoration: const BoxDecoration(shape: BoxShape.circle, gradient: Ds.blueGradient),
          child: const IfeeMascot(pose: IfeePose.face, dimension: 36, animate: false),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.colorScheme.surfaceContainerLowest,
              boxShadow: Ds.shadow(context),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(6),
                topRight: Radius.circular(20),
                bottomLeft: Radius.circular(20),
                bottomRight: Radius.circular(20),
              ),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(text, style: t.textTheme.bodyLarge),
              for (var i = 0; i < reply.lines.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    CircleAvatar(radius: 11, backgroundColor: Ds.blue, child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700))),
                    const SizedBox(width: 8),
                    Expanded(child: Text(_line(context, reply.lines[i]))),
                  ]),
                ),
              for (final r in reply.recipes)
                Padding(padding: const EdgeInsets.only(top: 10), child: RecipeTile(recipe: r)),
              if (reply.actions.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final a in reply.actions)
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(minimumSize: const Size(40, 40)),
                        onPressed: () => onAction(a),
                        child: Text(context.tr('ai_action_${a.name}')),
                      ),
                  ]),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}
