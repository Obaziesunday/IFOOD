import 'package:flutter/foundation.dart' show Uint8List;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../core/text_utils.dart';
import '../models/allergy.dart';
import '../models/recipe.dart';
import '../services/allergen_rules.dart';
import '../services/allergy_checker.dart';
import '../services/auth_service.dart';
import '../state/allergy_provider.dart';
import '../state/content_provider.dart';
import '../widgets/food_image.dart';
import '../widgets/ifee_icon.dart';
import 'login_screen.dart';

const kSafe = Color(0xFF22C55E);
const kCareful = Color(0xFFF59E0B);
const kUnsafe = Color(0xFFEF4444);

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
  final _name = TextEditingController();
  final _nameFocus = FocusNode();
  Uint8List? _photo;
  bool _busy = false;
  AllergyResult? _result;
  Recipe? _matched;
  late final AllergyChecker _checker;

  AllergyProfile get _profile => widget.guestProfile ?? context.read<AllergyProvider>().profile;

  @override
  void initState() {
    super.initState();
    _checker = AllergyChecker(allRecipes: context.read<ContentProvider>().allRecipes);
    if (widget.recipe != null) {
      _name.text = widget.recipe!.localizedTitle('en');
      WidgetsBinding.instance.addPostFrameCallback((_) => _run());
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource src) async {
    try {
      final x = await ImagePicker().pickImage(source: src, maxWidth: 1024, imageQuality: 85);
      if (x == null) return;
      final b = await x.readAsBytes();
      if (mounted) setState(() => _photo = b);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('camera_unavailable'))));
    }
  }

  Future<void> _run() async {
    if (_busy) return;
    if (widget.recipe == null && _photo == null && _name.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('allergy_need_input'))));
      return;
    }
    setState(() {
      _busy = true;
      _result = null;
    });
    final r = await _checker.check(
      name: _name.text,
      photo: _photo,
      recipe: widget.recipe,
      profile: _profile,
      lang: context.lang,
    );
    if (!mounted) return;
    // The IFOOD dish with this name (to show its real photo).
    Recipe? matched;
    final n = normalize(r.dish);
    if (n.isNotEmpty) {
      for (final x in await context.read<ContentProvider>().allRecipes()) {
        if (normalize(x.title) == n || x.aliases.any((a) => normalize(a) == n)) {
          matched = x;
          break;
        }
      }
    }
    if (!mounted) return;
    _matched = matched;
    if (widget.guestProfile != null) context.read<AllergyProvider>().markGuestCheck();
    setState(() {
      _busy = false;
      _result = r;
    });
  }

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
        if (widget.recipe == null) ...[
          Row(children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : () => _pick(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_rounded),
                label: Text(context.tr('allergy_photo')),
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              onPressed: _busy ? null : () => _pick(ImageSource.gallery),
              child: const Icon(Icons.photo_library_outlined),
            ),
          ]),
          if (_photo != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(children: [
                ClipRRect(borderRadius: BorderRadius.circular(14), child: Image.memory(_photo!, width: 72, height: 72, fit: BoxFit.cover)),
                const SizedBox(width: 10),
                Expanded(child: Text(context.tr('allergy_photo_added'))),
                IconButton(onPressed: () => setState(() => _photo = null), icon: const Icon(Icons.close_rounded)),
              ]),
            ),
          const SizedBox(height: 10),
          TextField(
            controller: _name,
            focusNode: _nameFocus,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _run(),
            decoration: InputDecoration(prefixIcon: const Icon(Icons.restaurant_menu_rounded), hintText: context.tr('allergy_dish_hint')),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 54,
            child: FilledButton.icon(
              onPressed: _busy ? null : _run,
              icon: const Icon(Icons.health_and_safety_rounded),
              label: Text(context.tr('check_now')),
            ),
          ),
        ],
        if (_busy) const Padding(padding: EdgeInsets.all(24), child: Center(child: IfeeLoading(size: IfeeSize.small))),
        if (_result != null) AllergyResultView(result: _result!, profile: p, recipe: _matched ?? widget.recipe, photo: _photo, onTypeName: _nameFocus.requestFocus),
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

// ---------------------------------------------------------------------- results

class AllergyResultView extends StatelessWidget {
  const AllergyResultView({super.key, required this.result, required this.profile, this.recipe, this.photo, this.onTypeName});
  final AllergyResult result;

  /// Jumps to the dish-name box (shown when the photo couldn't be recognised).
  final VoidCallback? onTypeName;
  final AllergyProfile profile;

  /// The matching IFOOD dish (for its real photo) and/or the photo the user took.
  final Recipe? recipe;
  final Uint8List? photo;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final r = result;
    // Nothing recognised: never claim the dish "contains your allergens" — say we couldn't check it.
    final unknown = r.ingredients.isEmpty && r.danger.isEmpty && (r.dish.isEmpty || r.dishConfidence == 0);
    final (color, titleKey, subKey) = unknown
        ? (r.strictApplied || r.verdict == AllergyVerdict.unsafe ? kUnsafe : kCareful, 'verdict_unknown_title', 'verdict_unknown_sub')
        : switch (r.verdict) {
            AllergyVerdict.safe => (kSafe, 'verdict_safe_title', 'verdict_safe_sub'),
            AllergyVerdict.careful => (kCareful, 'verdict_careful_title', 'verdict_careful_sub'),
            AllergyVerdict.unsafe => (kUnsafe, 'verdict_unsafe_title', 'verdict_unsafe_sub'),
          };
    final dish = r.dish.isEmpty ? context.tr('unknown_dish') : r.dish;
    final whys = _whys(context, dish);
    final swaps = _swaps(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 18),
      // Big banner — one of three colours only.
      Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(Ds.rHero), boxShadow: Ds.shadow(context)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(context.tr(titleKey), style: const TextStyle(fontFamily: 'Poppins', fontWeight: FontWeight.w800, fontSize: 26, color: Colors.white)),
          const SizedBox(height: 4),
          Text(context.tr(subKey), style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500)),
          if (r.strictApplied)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(context.tr(unknown ? 'strict_unknown' : 'strict_applied'), style: const TextStyle(color: Colors.white, fontSize: 13)),
            ),
        ]),
      ),
      const SizedBox(height: 12),
      SoftCard(
        child: Row(children: [
          if (photo != null)
            ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(photo!, width: 64, height: 64, fit: BoxFit.cover))
          else if (recipe != null)
            FoodImage(recipe: recipe!, width: 64, height: 64, radius: 12)
          else
            const Icon(Icons.restaurant_rounded, color: Ds.blue),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CapsLabel(context.tr('dish_identified')),
              Text(dish, style: t.textTheme.titleMedium),
              if (!r.knownDish && r.dish.isNotEmpty) Text(context.tr('dish_guessed_from_name'), style: t.textTheme.bodySmall),
              if (r.photoUnsure) Text(context.tr('photo_unsure_note'), style: t.textTheme.bodySmall),
            ]),
          ),
          if (!unknown)
            Column(children: [
              Text('${(r.dishConfidence * 100).round()}%', style: t.textTheme.titleLarge?.copyWith(color: Ds.blue)),
              CapsLabel(context.tr('confidence'), size: 9.5),
            ]),
        ]),
      ),
      if (r.danger.isNotEmpty) ..._group(context, 'danger_for_you', r.danger.map((f) => _FindingCard(f, kUnsafe)).toList()),
      if (r.hidden.isNotEmpty) ..._group(context, 'hidden_risk', r.hidden.map((f) => _FindingCard(f, kCareful)).toList()),
      if (r.safe.isNotEmpty)
        ..._group(context, 'safe_for_you', [
          for (final i in r.safe)
            _LineCard(
              color: kSafe,
              title: i.name,
              subtitle: context.tr('conf_${i.confidence.name}'),
            ),
        ]),
      if (r.ingredients.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: SoftCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(context.tr('allergy_type_name_hint')),
              if (onTypeName != null) ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(onPressed: onTypeName, icon: const Icon(Icons.keyboard_rounded), label: Text(context.tr('type_dish_name'))),
              ],
            ]),
          ),
        ),
      if (whys.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text(context.tr('why'), style: t.textTheme.titleMedium),
        const SizedBox(height: 6),
        for (final w in whys) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('• $w', style: t.textTheme.bodyMedium)),
      ],
      if (swaps.isNotEmpty) ...[
        const SizedBox(height: 10),
        OutlinedButton.icon(
          icon: const Icon(Icons.swap_horiz_rounded),
          label: Text(context.tr('safe_swap')),
          onPressed: () => showModalBottomSheet(
            context: context,
            builder: (ctx) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(ctx.tr('safe_swap'), style: Theme.of(ctx).textTheme.titleLarge),
                  const SizedBox(height: 8),
                  Text(ctx.tr('try_dish_with', {'dish': dish, 'swaps': swaps.values.toSet().join(' + ')}),
                      style: Theme.of(ctx).textTheme.titleMedium),
                  const SizedBox(height: 10),
                  for (final e in swaps.entries)
                    Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('• ${e.key} → ${e.value}')),
                  const SizedBox(height: 8),
                  Text(ctx.tr('swap_disclaimer'), style: Theme.of(ctx).textTheme.bodySmall),
                ]),
              ),
            ),
          ),
        ),
      ],
    ]);
  }

  List<Widget> _group(BuildContext context, String key, List<Widget> cards) => [
        const SizedBox(height: 16),
        CapsLabel(context.tr(key), color: Theme.of(context).colorScheme.onSurface),
        const SizedBox(height: 8),
        for (final c in cards) Padding(padding: const EdgeInsets.only(bottom: 8), child: c),
      ];

  /// One "Why?" line per allergen.
  List<String> _whys(BuildContext context, String dish) {
    final out = <String>[];
    final byAllergen = <String, (bool, List<String>)>{};
    for (final f in [...result.danger, ...result.hidden]) {
      final label = allergenLabel(context, f);
      final cur = byAllergen[label] ?? (false, <String>[]);
      byAllergen[label] = (cur.$1 || f.danger, [...cur.$2, if (!cur.$2.contains(f.ingredient.name)) f.ingredient.name]);
    }
    byAllergen.forEach((label, v) {
      final names = v.$2.map((n) => n.toLowerCase()).toList();
      final list = names.length <= 1 ? names.join() : '${names.sublist(0, names.length - 1).join(', ')} ${context.tr('and')} ${names.last}';
      out.add(context.tr(v.$1 ? 'why_unsafe' : 'why_careful', {'dish': dish, 'allergen': label, 'ingredients': list}));
    });
    if (result.photoUnsure) out.add(context.tr('why_photo_unsure'));
    if (!result.knownDish && result.dish.isNotEmpty) out.add(context.tr('why_unknown_dish'));
    return out;
  }

  /// ingredient → swap suggestion text.
  Map<String, String> _swaps(BuildContext context) {
    final out = <String, String>{};
    for (final f in [...result.danger, ...result.hidden]) {
      if (f.allergen == null) continue;
      out[f.ingredient.name] = context.tr(swapFor(f.ingredient.name, f.allergen!));
    }
    return out;
  }
}

class _FindingCard extends StatelessWidget {
  const _FindingCard(this.f, this.color);
  final AllergyFinding f;
  final Color color;
  @override
  Widget build(BuildContext context) {
    final note = f.ingredient.note.isNotEmpty ? f.ingredient.note : context.tr(f.danger ? 'in_the_dish' : 'may_be_hidden');
    return _LineCard(
      color: color,
      title: '${f.ingredient.name} — ${allergenLabel(context, f)}',
      subtitle: '$note · ${context.tr('conf_${f.ingredient.confidence.name}')}',
    );
  }
}

class _LineCard extends StatelessWidget {
  const _LineCard({required this.color, required this.title, required this.subtitle});
  final Color color;
  final String title, subtitle;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      decoration: BoxDecoration(
        color: t.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(Ds.rCard),
        boxShadow: Ds.shadow(context),
        border: Border(left: BorderSide(color: color, width: 5)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: t.textTheme.titleSmall),
        const SizedBox(height: 2),
        Text(titleCase(subtitle.isEmpty ? '' : subtitle[0]) + (subtitle.length > 1 ? subtitle.substring(1) : ''), style: t.textTheme.bodySmall),
      ]),
    );
  }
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
