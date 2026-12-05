import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/recipe.dart';
import '../core/units.dart';
import '../services/shopping_service.dart';
import '../state/content_provider.dart';
import '../state/library_provider.dart';
import '../widgets/food_image.dart';
import '../state/planner_provider.dart';
import '../state/settings_provider.dart';
import 'planner_screen.dart';

/// "Your Grocery List": this week's planned dishes, each expandable to the lines it needs.
/// Edit shows quantity / "I have this" controls; share sends the merged list.
class ShoppingListScreen extends StatefulWidget {
  const ShoppingListScreen({super.key});
  @override
  State<ShoppingListScreen> createState() => _ShoppingListScreenState();
}

class _ShoppingListScreenState extends State<ShoppingListScreen> {
  bool _edit = false;
  final Set<String> _open = {};

  @override
  Widget build(BuildContext context) {
    final planner = context.watch<PlannerProvider>();
    final settings = context.watch<SettingsProvider>();
    final lib = context.watch<LibraryProvider>();
    final content = context.read<ContentProvider>();
    final t = Theme.of(context);
    final loc = priceLocation(settings.location);
    final key = '${planner.meals.length}|${lib.myPantry.length}|${planner.multipliers}|${settings.autoSwap}';


    return FutureBuilder<ShoppingData>(
      key: ValueKey(key),
      future: loadShopping(context),
      builder: (ctx, snap) {
        final data = snap.data;
        // One entry per planned dish (servings summed when planned more than once).
        final dishes = <String, (Recipe?, int)>{};
        for (final m in planner.meals) {
          final r = content.cached(m.recipeId);
          final prev = dishes[m.recipeId];
          dishes[m.recipeId] = (r, (prev?.$2 ?? 0) + (m.servings ?? r?.servings ?? 2));
        }
        final lines = [for (final g in (data?.groups.values ?? const <List<ShoppingLine>>[])) ...g];
        String text() => ShoppingListBuilder.toText(
              data!.groups,
              title: '🛒 ${context.tr('shopping_list')} — IFOOD',
              aisleLabel: (a) => context.tr('aisle_$a'),
              checked: planner.checked,
              multipliers: planner.multipliers,
            );
        void share() => showModalBottomSheet(
              context: context,
              builder: (sheet) => SafeArea(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  ListTile(
                    leading: const Icon(Icons.ios_share_rounded),
                    title: Text(context.tr('share')),
                    onTap: () {
                      Navigator.pop(sheet);
                      SharePlus.instance.share(ShareParams(text: text()));
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.chat_rounded),
                    title: Text(context.tr('share_whatsapp')),
                    onTap: () {
                      Navigator.pop(sheet);
                      launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text())}'), mode: LaunchMode.externalApplication);
                    },
                  ),
                ]),
              ),
            );
        return Scaffold(
          backgroundColor: Ds.cream,
          appBar: AppBar(
            backgroundColor: Colors.white,
            centerTitle: true,
            title: Text(context.tr('your_grocery_list'), style: const TextStyle(fontFamily: 'Inter', fontSize: 19, fontWeight: FontWeight.w600, color: Ds.ink)),
            actions: [
              if (data != null && lines.isNotEmpty) ...[
                IconButton(tooltip: context.tr('share'), icon: const Icon(Icons.ios_share_rounded), onPressed: share),
                TextButton(
                  onPressed: () => setState(() => _edit = !_edit),
                  child: Text(context.tr(_edit ? 'done' : 'edit'), style: const TextStyle(color: Ds.ink, fontSize: 16)),
                ),
              ],
            ],
          ),
          body: data == null
              ? const Center(child: CircularProgressIndicator())
              : lines.isEmpty && data.excluded.isEmpty && planner.extras.isEmpty
                  ? ListView(padding: const EdgeInsets.all(28), children: [
                      const Icon(Icons.shopping_cart_outlined, size: 56, color: Ds.grey),
                      const SizedBox(height: 12),
                      Text(context.tr('grocery_empty'), textAlign: TextAlign.center, style: t.textTheme.bodyLarge),
                      const SizedBox(height: 16),
                      Center(
                        child: FilledButton(
                          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PlannerScreen())),
                          child: Text(context.tr('nav_planner')),
                        ),
                      ),
                    ])
                  : ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
                      for (final e in dishes.entries) ...[
                        _DishGroup(
                          recipe: e.value.$1,
                          servings: e.value.$2,
                          open: _open.contains(e.key) || (_open.isEmpty && e.key == dishes.keys.first),
                          onToggle: () => setState(() {
                            if (_open.isEmpty) _open.add(dishes.keys.first);
                            _open.contains(e.key) ? _open.remove(e.key) : _open.add(e.key);
                            if (_open.isEmpty) _open.add('__none__');
                          }),
                          lines: [
                            for (final l in lines)
                              if (e.value.$1 != null && l.recipeTitles.contains(e.value.$1!.title)) l,
                          ],
                          edit: _edit,
                        ),
                        const SizedBox(height: 14),
                      ],
                      if (planner.extras.isNotEmpty) ...[
                        _ExtrasGroup(
                          extras: [
                            for (final x in planner.extras)
                              // Already on a planned dish's list → not shown twice.
                              if (!lines.any((l) => l.name.toLowerCase() == '${x['name']}'.toLowerCase())) x,
                          ],
                        ),
                        const SizedBox(height: 14),
                      ],
                      // Estimated cost + swaps (unchanged features), in a cream card.
                      Container(
                        decoration: BoxDecoration(color: Ds.creamDeep, borderRadius: BorderRadius.circular(Ds.rCard)),
                        child: Column(children: [
                          ListTile(
                            leading: const Icon(Icons.payments_outlined, color: Ds.ink),
                            title: Text(formatMoney(data.total, loc), style: Ds.serif(22)),
                            subtitle: Text(context.tr('cost_basis_$loc')),
                          ),
                          SwitchListTile(
                            value: settings.autoSwap,
                            onChanged: settings.setAutoSwap,
                            title: Text(context.tr('auto_swap_list')),
                          ),
                        ]),
                      ),
                      if (data.excluded.isNotEmpty)
                        ExpansionTile(
                          title: Text(context.tr('already_in_pantry', {'n': data.excluded.length})),
                          children: [
                            for (final l in data.excluded)
                              ListTile(
                                dense: true,
                                title: Text(l.name),
                                trailing: TextButton(onPressed: () => lib.togglePantry(l.key), child: Text(context.tr('add_back'))),
                              ),
                          ],
                        ),
                    ]),
        );
      },
    );
  }
}

/// One planned dish: thumbnail, title, servings, chevron; expands to its grocery lines.
class _DishGroup extends StatelessWidget {
  const _DishGroup({required this.recipe, required this.servings, required this.open, required this.onToggle, required this.lines, required this.edit});
  final Recipe? recipe;
  final int servings;
  final bool open;
  final VoidCallback onToggle;
  final List<ShoppingLine> lines;
  final bool edit;

  @override
  Widget build(BuildContext context) {
    final planner = context.watch<PlannerProvider>();
    final r = recipe;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Ds.rCard)),
      child: Column(children: [
        Material(
          color: Ds.creamDeep,
          child: InkWell(
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(children: [
                if (r != null) FoodImage(recipe: r, width: 60, height: 60, radius: 12, emojiSize: 26),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(r?.localizedTitle(context.lang) ?? '…', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 3),
                    Text(context.tr('n_servings', {'n': servings}), style: const TextStyle(color: Ds.grey, fontSize: 14.5)),
                  ]),
                ),
                Icon(open ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded, color: Ds.ink),
              ]),
            ),
          ),
        ),
        if (open)
          for (var i = 0; i < lines.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 18, endIndent: 18),
            edit
                ? _LineTile(line: lines[i], checked: planner.checked.contains(lines[i].key), multiplier: planner.multipliers[lines[i].key] ?? 1)
                : InkWell(
                    onTap: () => planner.toggleChecked(lines[i].key),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                      child: Row(children: [
                        Expanded(
                          child: Text(
                            [lines[i].amountLabel(planner.multipliers[lines[i].key] ?? 1), lines[i].name, if (lines[i].swapNote != null) '(${lines[i].swapNote})']
                                .where((x) => x.isNotEmpty)
                                .join(' '),
                            style: TextStyle(
                              fontSize: 16,
                              decoration: planner.checked.contains(lines[i].key) ? TextDecoration.lineThrough : null,
                              color: planner.checked.contains(lines[i].key) ? Ds.grey : Ds.ink,
                            ),
                          ),
                        ),
                        if (planner.checked.contains(lines[i].key)) const Icon(Icons.check_rounded, color: Ds.grey, size: 20),
                      ]),
                    ),
                  ),
          ],
      ]),
    );
  }
}

class _LineTile extends StatelessWidget {
  const _LineTile({required this.line, required this.checked, required this.multiplier});
  final ShoppingLine line;
  final bool checked;
  final double multiplier;

  @override
  Widget build(BuildContext context) {
    final planner = context.read<PlannerProvider>();
    final t = Theme.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.only(left: 4, right: 4),
      leading: Checkbox(value: checked, onChanged: (_) => planner.toggleChecked(line.key)),
      title: Text(
        line.name,
        style: t.textTheme.bodyLarge?.copyWith(
          decoration: checked ? TextDecoration.lineThrough : null,
          color: checked ? t.colorScheme.onSurfaceVariant : null,
        ),
      ),
      subtitle: Text([
        line.amountLabel(multiplier),
        if (line.swapNote != null) line.swapNote!,
      ].join(' · ')),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
          tooltip: context.tr('less'),
          visualDensity: VisualDensity.compact,
          onPressed: multiplier > 0.5 ? () => planner.adjust(line.key, -0.5) : null,
          icon: const Icon(Icons.remove_circle_outline_rounded),
        ),
        IconButton(
          tooltip: context.tr('more'),
          visualDensity: VisualDensity.compact,
          onPressed: () => planner.adjust(line.key, 0.5),
          icon: const Icon(Icons.add_circle_outline_rounded),
        ),
        PopupMenuButton<String>(
          onSelected: (_) => context.read<LibraryProvider>().togglePantry(line.key),
          itemBuilder: (_) => [PopupMenuItem(value: 'have', child: Text(context.tr('i_have_this')))],
        ),
      ]),
    );
  }
}


/// Items added from Fridge-to-Plate ("Add missing to shopping list").
class _ExtrasGroup extends StatelessWidget {
  const _ExtrasGroup({required this.extras});
  final List<Map<String, dynamic>> extras;
  @override
  Widget build(BuildContext context) {
    final planner = context.watch<PlannerProvider>();
    String amt(Map x) {
      final a = (x['amount'] as num?)?.toDouble() ?? 0;
      final n = a == a.roundToDouble() ? '${a.toInt()}' : a.toStringAsFixed(1);
      return a > 0 ? '$n ${x['unit'] ?? ''}'.trim() : '';
    }
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Ds.rCard)),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.tr('extra_items'), style: Ds.serif(19)),
        for (final x in extras)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            onTap: () => planner.toggleChecked('extra:${x['name']}'),
            leading: Icon(planner.checked.contains('extra:${x['name']}') ? Icons.check_circle_rounded : Icons.radio_button_unchecked, color: Ds.ink),
            title: Text([amt(x), '${x['name']}'].where((e) => e.isNotEmpty).join(' '),
                style: TextStyle(decoration: planner.checked.contains('extra:${x['name']}') ? TextDecoration.lineThrough : null)),
            subtitle: '${x['from'] ?? ''}'.isEmpty ? null : Text('${x['from']}'),
            trailing: IconButton(
              tooltip: context.tr('remove'),
              icon: const Icon(Icons.close_rounded, size: 20),
              onPressed: () => planner.removeExtra('${x['name']}'),
            ),
          ),
      ]),
    );
  }
}
