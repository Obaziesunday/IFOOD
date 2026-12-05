import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/family_recipe.dart';
import '../state/content_provider.dart';
import '../state/v23_providers.dart';
import '../widgets/family_widgets.dart';
import 'cook_mode_screen.dart';

/// Screen 16 — Grandma Review + Verify. Edit the draft, then send it to Mum.
class GrandmaReviewScreen extends StatefulWidget {
  const GrandmaReviewScreen({super.key, required this.recipeId});
  final String recipeId;
  @override
  State<GrandmaReviewScreen> createState() => _GrandmaReviewScreenState();
}

class _GrandmaReviewScreenState extends State<GrandmaReviewScreen> {
  FamilyProvider get _fam => context.read<FamilyProvider>();

  Future<void> _edit(FamilyRecipe r, void Function() change) async {
    // Editing an approved recipe keeps the old one in recipe_versions.
    final note = r.isVerified ? 'edited after approval' : null;
    change();
    if (r.isVerified) r.status = FamilyStatus.draft;
    await _fam.save(r, versionNote: note);
  }

  Future<void> _editIngredient(FamilyRecipe r, int? index) async {
    final cur = index == null ? null : r.ingredients[index];
    final name = TextEditingController(text: cur?.name ?? '');
    final amount = TextEditingController(text: cur == null ? '' : fmtAmount(cur.amount).replaceAll('½', '.5').replaceAll('¼', '.25').replaceAll('¾', '.75'));
    final unit = TextEditingController(text: cur?.unit ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr(index == null ? 'gm_add_ingredient' : 'gm_edit_ingredient')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, autofocus: index == null, decoration: InputDecoration(labelText: ctx.tr('gm_ingredient'))),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: ctx.tr('gm_amount')))),
            const SizedBox(width: 10),
            Expanded(child: TextField(controller: unit, decoration: InputDecoration(labelText: ctx.tr('gm_unit')))),
          ]),
          if (cur?.originalPhrase.isNotEmpty == true)
            Padding(padding: const EdgeInsets.only(top: 10), child: Text('“${cur!.originalPhrase}”', style: const TextStyle(fontStyle: FontStyle.italic))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('save'))),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    final a = double.tryParse(amount.text.trim().replaceAll(',', '.'));
    final typed = a != null && a > 0;
    final next = FamilyIngredient(
      name: name.text.trim(),
      amount: typed ? a : (cur?.amount ?? 1),
      unit: unit.text.trim().isEmpty ? (cur?.unit ?? 'piece') : unit.text.trim(),
      // A number the family typed is no longer an estimate.
      isEstimated: typed ? false : (cur?.isEstimated ?? true),
      originalPhrase: cur?.originalPhrase ?? '',
    );
    await _edit(r, () {
      final list = [...r.ingredients];
      index == null ? list.add(next) : list[index] = next;
      r.ingredients = list;
    });
  }

  Future<void> _editStep(FamilyRecipe r, int? index) async {
    final cur = index == null ? null : r.steps[index];
    final text = TextEditingController(text: cur?.instruction ?? '');
    final mins = TextEditingController(text: cur == null || cur.timerSec == 0 ? '' : '${(cur.timerSec / 60).ceil()}');
    final tip = TextEditingController(text: cur?.tip ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr(index == null ? 'gm_add_step' : 'gm_edit_step')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: text, maxLines: 4, minLines: 2, autofocus: index == null, decoration: InputDecoration(labelText: ctx.tr('gm_step'))),
            const SizedBox(height: 10),
            TextField(controller: mins, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: ctx.tr('gm_minutes'))),
            const SizedBox(height: 10),
            TextField(controller: tip, decoration: InputDecoration(labelText: ctx.tr('gm_tip'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('save'))),
        ],
      ),
    );
    if (ok != true || text.text.trim().isEmpty) return;
    final step = FamilyStep(
      order: 0,
      instruction: text.text.trim(),
      timerSec: (int.tryParse(mins.text.trim()) ?? 0) * 60,
      tip: tip.text.trim(),
    );
    await _edit(r, () {
      final list = [...r.steps];
      index == null ? list.add(step) : list[index] = step;
      r.steps = [for (final (i, s) in list.indexed) s.copyWith(order: i + 1)];
    });
  }

  Future<void> _send(FamilyRecipe r) async {
    final name = TextEditingController(text: r.mumName.isEmpty ? context.tr('gm_mum') : r.mumName);
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + MediaQuery.of(ctx).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(ctx.tr('gm_send_title'), style: Ds.serif(24)),
          const SizedBox(height: 6),
          Text(ctx.tr('gm_send_body')),
          const SizedBox(height: 14),
          TextField(controller: name, decoration: InputDecoration(labelText: ctx.tr('gm_who_approves'))),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, 'whatsapp'),
            icon: const Icon(Icons.chat_rounded),
            label: Text(ctx.tr('gm_send_whatsapp')),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => Navigator.pop(ctx, 'share'),
            icon: const Icon(Icons.ios_share_rounded),
            label: Text(ctx.tr('gm_send_other')),
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: () => Navigator.pop(ctx, 'here'), child: Text(ctx.tr('gm_mum_is_here'))),
        ]),
      ),
    );
    if (choice == null || !mounted) return;
    final mum = name.text.trim().isEmpty ? context.tr('gm_mum') : name.text.trim();
    if (choice == 'here') {
      await _fam.markSent(r, mum);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => MumApprovalScreen(recipe: r, onThisPhone: true)));
      if (mounted) setState(() {});
      return;
    }
    await _fam.markSent(r, mum);
    if (!mounted) return;
    final msg = context.tr('gm_whatsapp_msg', {'name': mum, 'dish': r.title, 'link': _fam.approvalLink(r)});
    if (choice == 'whatsapp') {
      final ok = await launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(msg)}'), mode: LaunchMode.externalApplication).catchError((_) => false);
      if (!ok) await SharePlus.instance.share(ShareParams(text: msg));
    } else {
      await SharePlus.instance.share(ShareParams(text: msg));
    }
  }

  Future<void> _privacy(FamilyRecipe r, FamilyPrivacy p) async {
    r.privacy = p;
    await _fam.save(r);
    if (p == FamilyPrivacy.family && mounted) {
      final link = _fam.familyLink(r);
      await SharePlus.instance.share(ShareParams(text: context.tr('gm_family_share_msg', {'dish': r.title, 'link': link})));
    }
  }

  @override
  Widget build(BuildContext context) {
    final fam = context.watch<FamilyProvider>();
    final content = context.watch<ContentProvider>();
    final r = fam.byId(widget.recipeId);
    if (r == null) {
      return Scaffold(appBar: AppBar(), body: Center(child: Text(context.tr('gm_not_found'))));
    }
    final countries = [...content.countries]..sort((a, b) => a.name.compareTo(b.name));
    return Scaffold(
      backgroundColor: Ds.cream,
      appBar: AppBar(
        title: Text(context.tr('gm_review_title')),
        actions: [
          IconButton(
            tooltip: context.tr('gm_delete'),
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: () async {
              final yes = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text(ctx.tr('gm_delete_q')),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('cancel'))),
                    FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('gm_delete'))),
                  ],
                ),
              );
              if (yes == true && context.mounted) {
                await fam.remove(r.id);
                if (context.mounted) Navigator.of(context).pop();
              }
            },
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 140), children: [
        Align(alignment: Alignment.centerLeft, child: FamilyStatusBadge(recipe: r)),
        if (r.status == FamilyStatus.changes && r.changeNote.isNotEmpty) ...[
          const SizedBox(height: 10),
          SoftCard(
            color: const Color(0xFFFFF3E0),
            child: Text('🎤 ${context.tr('gm_mum_said', {'name': r.mumName})}\n“${r.changeNote}”'),
          ),
        ],
        const SizedBox(height: 14),
        TextFormField(
          key: ValueKey('title-${r.version}'),
          initialValue: r.title,
          style: Ds.serif(28),
          decoration: InputDecoration(hintText: context.tr('gm_dish_name'), filled: false, border: InputBorder.none),
          onFieldSubmitted: (v) => _edit(r, () => r.title = v.trim().isEmpty ? r.title : v.trim()),
          onTapOutside: (_) => FocusScope.of(context).unfocus(),
          onChanged: (v) => r.title = v,
        ),
        DropdownButtonFormField<String>(
          initialValue: countries.any((c) => c.id == r.countryId) ? r.countryId : null,
          isExpanded: true,
          decoration: InputDecoration(labelText: context.tr('gm_country')),
          items: [for (final c in countries) DropdownMenuItem(value: c.id, child: Text('${c.flagEmoji} ${c.localizedName(context.lang)}'))],
          onChanged: (v) => _edit(r, () => r.countryId = v ?? ''),
        ),
        if (r.estimatedCount > 0) ...[
          const SizedBox(height: 12),
          Text(context.tr('gm_estimated_note', {'n': r.estimatedCount}), style: const TextStyle(color: Ds.grey)),
        ],
        const SizedBox(height: 18),
        Row(children: [
          Expanded(child: Text(context.tr('ingredients'), style: Ds.serif(22))),
          TextButton.icon(onPressed: () => _editIngredient(r, null), icon: const Icon(Icons.add_rounded), label: Text(context.tr('gm_add'))),
        ]),
        if (r.ingredients.isEmpty) Text(context.tr('gm_no_ingredients'), style: const TextStyle(color: Ds.grey)),
        for (final (i, ing) in r.ingredients.indexed)
          FamilyIngredientRow(
            ingredient: ing,
            onTap: () => _editIngredient(r, i),
            onDelete: () => _edit(r, () => r.ingredients = [...r.ingredients]..removeAt(i)),
          ),
        const SizedBox(height: 18),
        Row(children: [
          Expanded(child: Text(context.tr('gm_method'), style: Ds.serif(22))),
          TextButton.icon(onPressed: () => _editStep(r, null), icon: const Icon(Icons.add_rounded), label: Text(context.tr('gm_add'))),
        ]),
        if (r.steps.isEmpty) Text(context.tr('gm_no_steps'), style: const TextStyle(color: Ds.grey)),
        for (final (i, s) in r.steps.indexed)
          FamilyStepRow(
            step: s,
            onTap: () => _editStep(r, i),
            onDelete: () => _edit(r, () {
              final list = [...r.steps]..removeAt(i);
              r.steps = [for (final (n, x) in list.indexed) x.copyWith(order: n + 1)];
            }),
          ),
        const SizedBox(height: 18),
        Text(context.tr('gm_story'), style: Ds.serif(22)),
        const SizedBox(height: 6),
        TextFormField(
          key: ValueKey('story-${r.version}'),
          initialValue: r.story,
          maxLines: null,
          minLines: 2,
          decoration: InputDecoration(hintText: context.tr('gm_story_hint')),
          onChanged: (v) => r.story = v,
          onTapOutside: (_) {
            FocusScope.of(context).unfocus();
            fam.save(r);
          },
        ),
        const SizedBox(height: 22),
        Text(context.tr('gm_who_sees'), style: Ds.serif(22)),
        const SizedBox(height: 8),
        SegmentedButton<FamilyPrivacy>(
          segments: [
            ButtonSegment(value: FamilyPrivacy.private, icon: const Icon(Icons.lock_outline_rounded), label: Text(context.tr('gm_private'))),
            ButtonSegment(value: FamilyPrivacy.family, icon: const Icon(Icons.family_restroom_rounded), label: Text(context.tr('gm_family'))),
            ButtonSegment(value: FamilyPrivacy.community, icon: const Icon(Icons.public_rounded), label: Text(context.tr('gm_community'))),
          ],
          selected: {r.privacy},
          onSelectionChanged: (v) => _privacy(r, v.first),
        ),
        const SizedBox(height: 6),
        Text(context.tr('gm_privacy_${r.privacy.name}'), style: const TextStyle(color: Ds.grey, fontSize: 13)),
        const SizedBox(height: 18),
        if (r.steps.isNotEmpty)
          OutlinedButton.icon(
            onPressed: () => startCooking(context, r.toRecipe()),
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(context.tr('start_cooking')),
          ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  r.privacy = r.privacy == FamilyPrivacy.community ? r.privacy : FamilyPrivacy.private;
                  await fam.save(r);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('gm_saved_private'))));
                    Navigator.of(context).pop();
                  }
                },
                child: Text(context.tr('gm_save_private'), textAlign: TextAlign.center),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: r.isVerified ? null : () => _send(r),
                child: Text(context.tr(r.isVerified ? 'gm_approved' : 'gm_send_to_mum'), textAlign: TextAlign.center),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// What Mum sees from the WhatsApp link (no app, no login): the recipe and two buttons.
/// Her answer goes back to the sender as a WhatsApp reply containing a link that
/// updates the recipe on the sender's phone (and Firestore when online).
class MumApprovalScreen extends StatefulWidget {
  const MumApprovalScreen({super.key, required this.recipe, this.onThisPhone = false});
  final FamilyRecipe recipe;

  /// Mum is approving on the sender's own phone: apply directly.
  final bool onThisPhone;
  @override
  State<MumApprovalScreen> createState() => _MumApprovalScreenState();
}

class _MumApprovalScreenState extends State<MumApprovalScreen> {
  String? _done;

  Future<void> _reply({required bool approve}) async {
    final r = widget.recipe;
    final name = TextEditingController(text: r.mumName);
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr(approve ? 'gm_yes_title' : 'gm_change_title')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: InputDecoration(labelText: ctx.tr('gm_your_name'))),
          if (!approve) ...[
            const SizedBox(height: 10),
            TextField(controller: note, autofocus: true, maxLines: 4, minLines: 2, decoration: InputDecoration(labelText: ctx.tr('gm_what_change'))),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('gm_send'))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final by = name.text.trim().isEmpty ? context.tr('gm_mum') : name.text.trim();
    if (widget.onThisPhone) {
      final fam = context.read<FamilyProvider>();
      approve ? await fam.approve(r.id, by) : await fam.requestChanges(r.id, note.text.trim());
      if (mounted) Navigator.of(context).pop();
      return;
    }
    final base = appBaseUrl();
    final link = approve
        ? '$base?approved=${Uri.encodeComponent(r.id)}&by=${Uri.encodeComponent(by)}'
        : '$base?changes=${Uri.encodeComponent(r.id)}&note=${Uri.encodeComponent(note.text.trim())}';
    final msg = approve
        ? context.tr('gm_reply_yes', {'dish': r.title, 'link': link})
        : context.tr('gm_reply_change', {'dish': r.title, 'note': note.text.trim(), 'link': link});
    final sent = await launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(msg)}'), mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!sent) await SharePlus.instance.share(ShareParams(text: msg));
    if (mounted) setState(() => _done = approve ? 'gm_thanks_yes' : 'gm_thanks_change');
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.recipe;
    final country = context.read<ContentProvider>().country(r.countryId);
    return Scaffold(
      backgroundColor: Ds.cream,
      appBar: AppBar(title: Text(context.tr('gm_approval_title'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
        Text(context.tr('gm_approval_intro', {'name': r.authorName.isEmpty ? context.tr('gm_family_member') : r.authorName}), style: const TextStyle(fontSize: 16)),
        const SizedBox(height: 16),
        FamilyRecipeBody(recipe: r, countryName: country?.localizedName(context.lang) ?? ''),
        const SizedBox(height: 24),
        if (_done != null)
          SoftCard(color: Ds.mint, child: Text(context.tr(_done!, {'name': r.authorName}), style: const TextStyle(fontSize: 16)))
        else ...[
          SizedBox(
            height: 58,
            child: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: kVerifiedGreen),
              onPressed: () => _reply(approve: true),
              child: Text('✅ ${context.tr('gm_yes_my_recipe')}', style: const TextStyle(fontSize: 17)),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 54,
            child: OutlinedButton(onPressed: () => _reply(approve: false), child: Text('🎤 ${context.tr('gm_change_something')}', style: const TextStyle(fontSize: 16))),
          ),
        ],
      ]),
    );
  }
}

/// Read-only family recipe (share link, or a Community recipe on Country Detail).
class FamilyRecipeViewScreen extends StatelessWidget {
  const FamilyRecipeViewScreen({super.key, required this.recipe});
  final FamilyRecipe recipe;
  @override
  Widget build(BuildContext context) {
    final country = context.read<ContentProvider>().country(recipe.countryId);
    return Scaffold(
      backgroundColor: Ds.cream,
      appBar: AppBar(title: Text(context.tr('gm_family_recipe'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
        if (recipe.authorName.isNotEmpty)
          Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(context.tr('gm_shared_by', {'name': recipe.authorName}), style: const TextStyle(color: Ds.grey))),
        FamilyRecipeBody(recipe: recipe, countryName: country?.localizedName(context.lang) ?? ''),
        const SizedBox(height: 24),
        if (recipe.steps.isNotEmpty)
          FilledButton.icon(
            onPressed: () => startCooking(context, recipe.toRecipe()),
            icon: const Icon(Icons.play_arrow_rounded),
            label: Text(context.tr('start_cooking')),
          ),
      ]),
    );
  }
}
