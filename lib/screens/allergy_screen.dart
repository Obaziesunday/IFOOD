import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/allergy.dart';
import '../models/recipe.dart';
import '../services/allergy_checker.dart';
import '../services/auth_service.dart';
import '../state/allergy_provider.dart';
import '../widgets/ifee_icon.dart';
import 'allergy_scan_flow.dart';
import 'login_screen.dart';


/// Entry point for Check My Allergies (Home button, Profile, recipe pages).
/// Signed-in users set up once (saved); guests get one check without saving.
Future<void> openAllergyCheck(BuildContext context, {Recipe? recipe}) async {
  final auth = context.read<AuthService>();
  final allergies = context.read<AllergyProvider>();
  final nav = Navigator.of(context);
  if (auth.isSignedIn) {
    if (!allergies.setupDone) {
      final ok = await nav.push<bool>(MaterialPageRoute(builder: (_) => const AllergySetupScreen()));
      if (ok != true) return;
    }
    nav.push(MaterialPageRoute(builder: (_) => AllergyCheckScreen(recipe: recipe)));
    return;
  }
  if (allergies.guestChecksUsed >= 1) {
    if (!await requireLogin(context, 'login_reason_allergy')) return;
    if (!context.mounted) return;
    return openAllergyCheck(context, recipe: recipe);
  }
  final temp = await nav.push<AllergyProfile>(MaterialPageRoute(builder: (_) => const AllergySetupScreen(oneTime: true)));
  if (temp == null) return;
  nav.push(MaterialPageRoute(builder: (_) => AllergyCheckScreen(recipe: recipe, guestProfile: temp)));
}

String allergenLabel(BuildContext context, AllergyFinding f) => f.allergen != null ? context.tr(f.allergen!.l10nKey) : f.custom!;

// ---------------------------------------------------------------------- setup form

/// "What are you allergic to?" — checklist + custom + severity. Used for setup and Profile.
class AllergyForm extends StatefulWidget {
  const AllergyForm({super.key, required this.initial, required this.onSave, this.saveLabelKey = 'save_allergies'});
  final AllergyProfile initial;
  final ValueChanged<AllergyProfile> onSave;
  final String saveLabelKey;

  @override
  State<AllergyForm> createState() => _AllergyFormState();
}

class _AllergyFormState extends State<AllergyForm> {
  late final Set<Allergen> _set = {...widget.initial.allergens};
  late List<String> _custom = [...widget.initial.custom];
  late AllergySeverity _severity = widget.initial.severity;
  final _add = TextEditingController();

  @override
  void dispose() {
    _add.dispose();
    super.dispose();
  }

  void _addCustom() {
    final v = _add.text.trim();
    if (v.isEmpty || _custom.any((c) => c.toLowerCase() == v.toLowerCase())) return;
    setState(() => _custom = [..._custom, v]);
    _add.clear();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(context.tr('allergy_question'), style: t.textTheme.headlineSmall),
      const SizedBox(height: 4),
      Text(context.tr('allergy_question_sub'), style: t.textTheme.bodyMedium?.copyWith(color: Ds.grey)),
      const SizedBox(height: 14),
      for (final a in Allergen.values)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SoftCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            onTap: () => setState(() => _set.contains(a) ? _set.remove(a) : _set.add(a)),
            child: Row(children: [
              Text(a.emoji, style: const TextStyle(fontSize: 22)),
              const SizedBox(width: 12),
              Expanded(child: Text(context.tr(a.l10nKey), style: t.textTheme.titleSmall)),
              Checkbox(value: _set.contains(a), onChanged: (v) => setState(() => v == true ? _set.add(a) : _set.remove(a))),
            ]),
          ),
        ),
      const SizedBox(height: 6),
      TextField(
        controller: _add,
        textCapitalization: TextCapitalization.sentences,
        onSubmitted: (_) => _addCustom(),
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.add_rounded),
          hintText: context.tr('add_custom_allergy'),
          suffixIcon: IconButton(icon: const Icon(Icons.check_rounded), onPressed: _addCustom),
        ),
      ),
      if (_custom.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final c in _custom) InputChip(label: Text(c), onDeleted: () => setState(() => _custom = _custom.where((x) => x != c).toList())),
          ]),
        ),
      const SizedBox(height: 18),
      Text(context.tr('allergy_severity_q'), style: t.textTheme.titleMedium),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final s in AllergySeverity.values)
          ChoiceChip(
            label: Text(context.tr('severity_${s.name}')),
            selected: _severity == s,
            onSelected: (_) => setState(() => _severity = s),
          ),
      ]),
      if (_severity == AllergySeverity.anaphylaxis)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(context.tr('anaphylaxis_note'), style: t.textTheme.bodySmall),
        ),
      const SizedBox(height: 18),
      FilledButton(
        onPressed: _set.isEmpty && _custom.isEmpty
            ? null
            : () => widget.onSave(AllergyProfile(allergens: _set, custom: _custom, severity: _severity)),
        child: Text(context.tr(widget.saveLabelKey)),
      ),
    ]);
  }
}

class AllergySetupScreen extends StatelessWidget {
  const AllergySetupScreen({super.key, this.oneTime = false});

  /// Guest: return the profile for one check, don't save it.
  final bool oneTime;

  @override
  Widget build(BuildContext context) {
    final provider = context.read<AllergyProvider>();
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('check_my_allergies'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
        const Center(child: IfeeIcon(pose: IfeePose.allergies, dimension: 130)),
        const SizedBox(height: 10),
        if (oneTime)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: SoftCard(
              color: Ds.mint,
              child: Text(context.tr('guest_one_check'), style: Theme.of(context).textTheme.bodyMedium),
            ),
          ),
        AllergyForm(
          initial: provider.profile,
          saveLabelKey: oneTime ? 'continue' : 'save_allergies',
          onSave: (p) {
            if (oneTime) {
              Navigator.pop(context, p);
            } else {
              provider.save(p);
              Navigator.pop(context, true);
            }
          },
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------------- check screen

class AllergyCheckScreen extends StatefulWidget {
  const AllergyCheckScreen({super.key, this.recipe, this.guestProfile, this.asTab = false});
  final Recipe? recipe;
  final AllergyProfile? guestProfile;

  /// Shown as the Allergies tab of the bottom bar.
  final bool asTab;

  @override
  State<AllergyCheckScreen> createState() => _AllergyCheckScreenState();
}

class _AllergyCheckScreenState extends State<AllergyCheckScreen> {
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final p = widget.guestProfile ?? context.watch<AllergyProvider>().profile;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !widget.asTab,
        title: Text(context.tr('check_my_allergies')),
        actions: [
          if (widget.asTab)
            IconButton(
              tooltip: context.tr('edit_allergies'),
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AllergySetupScreen())),
            ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
        Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(context.tr(widget.asTab ? 'allergy_tab_title' : 'allergy_check_title'), style: t.textTheme.headlineSmall),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final a in p.allergens) _Tag('${a.emoji} ${context.tr(a.l10nKey)}'),
                for (final c in p.custom) _Tag(c),
                _Tag(context.tr('severity_${p.severity.name}')),
              ]),
            ]),
          ),
          const IfeeIcon(pose: IfeePose.allergies, dimension: 104),
        ]),
        const SizedBox(height: 16),
        AllergyScanFlow(
          profile: p,
          recipe: widget.recipe,
          onChecked: widget.guestProfile != null ? () => context.read<AllergyProvider>().markGuestCheck() : null,
        ),
        const SizedBox(height: 18),
        _Disclaimer(),
      ]),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: Ds.blue.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(20)),
        child: Text(text, style: const TextStyle(color: Ds.blue, fontWeight: FontWeight.w600, fontSize: 12)),
      );
}

class _Disclaimer extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(Ds.rCard),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.info_outline_rounded, size: 18, color: Ds.grey),
          const SizedBox(width: 8),
          Expanded(child: Text(context.tr('allergy_disclaimer'), style: Theme.of(context).textTheme.bodySmall)),
        ]),
      );
}

/// Allergies tab: "Is this safe for you?" + saved allergies + check a dish by name or photo.
class AllergyTab extends StatelessWidget {
  const AllergyTab({super.key});
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final allergies = context.watch<AllergyProvider>();
    final auth = context.watch<AuthService>();
    if (allergies.setupDone && !allergies.profile.isEmpty) return const AllergyCheckScreen(asTab: true);
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false, title: Text(context.tr('check_my_allergies'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
        const Center(child: IfeeIcon(pose: IfeePose.allergies, dimension: 150)),
        const SizedBox(height: 12),
        Text(context.tr('allergy_tab_title'), textAlign: TextAlign.center, style: t.textTheme.headlineSmall),
        const SizedBox(height: 6),
        Text(context.tr('allergy_tab_intro'), textAlign: TextAlign.center, style: t.textTheme.bodyLarge?.copyWith(color: Ds.grey)),
        const SizedBox(height: 18),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (final (c, k) in const [(kSafe, 'allergy_safe_short'), (kCareful, 'allergy_careful_short'), (kUnsafe, 'allergy_unsafe_short')])
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(20)),
                child: Text(context.tr(k), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
              ),
            ),
        ]),
        const SizedBox(height: 22),
        SizedBox(
          height: 54,
          child: FilledButton.icon(
            onPressed: () {
              if (auth.isSignedIn) {
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AllergySetupScreen()));
              } else {
                openAllergyCheck(context);
              }
            },
            icon: const Icon(Icons.health_and_safety_rounded),
            label: Text(context.tr('set_up_my_allergies')),
          ),
        ),
        const SizedBox(height: 18),
        _Disclaimer(),
      ]),
    );
  }
}
