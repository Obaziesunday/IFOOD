import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/l10n.dart';
import '../core/units.dart';
import '../services/shopping_service.dart';
import '../state/library_provider.dart';
import '../state/planner_provider.dart';
import '../state/settings_provider.dart';
import 'planner_screen.dart';

/// Merged weekly shopping list grouped by aisle, with check-off, quantity
/// adjustment, cost estimate and sharing.
class ShoppingListScreen extends StatelessWidget {
  const ShoppingListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final planner = context.watch<PlannerProvider>();
    final settings = context.watch<SettingsProvider>();
    final lib = context.watch<LibraryProvider>();
    final t = Theme.of(context);
    final loc = priceLocation(settings.location);
    final key = '${planner.meals.length}|${lib.myPantry.length}|${planner.multipliers}|${settings.autoSwap}';

    return FutureBuilder<ShoppingData>(
      key: ValueKey(key),
      future: loadShopping(context),
      builder: (ctx, snap) {
        final data = snap.data;
        String text() => ShoppingListBuilder.toText(
              data!.groups,
              title: '🛒 ${context.tr('shopping_list')} — IFOOD',
              aisleLabel: (a) => context.tr('aisle_$a'),
              checked: planner.checked,
              multipliers: planner.multipliers,
            );
        return Scaffold(
          appBar: AppBar(
            title: Text(context.tr('shopping_list')),
            actions: [
              if (data != null) ...[
                IconButton(
                  tooltip: context.tr('share_whatsapp'),
                  icon: const Icon(Icons.chat_rounded),
                  onPressed: () => launchUrl(
                    Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text())}'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
                IconButton(
                  tooltip: context.tr('share'),
                  icon: const Icon(Icons.ios_share_rounded),
                  onPressed: () => SharePlus.instance.share(ShareParams(text: text())),
                ),
              ],
            ],
          ),
          body: data == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.payments_outlined),
                      title: Text(formatMoney(data.total, loc), style: t.textTheme.titleLarge),
                      subtitle: Text(context.tr('cost_basis_$loc')),
                    ),
                  ),
                  SwitchListTile(
                    value: settings.autoSwap,
                    onChanged: settings.setAutoSwap,
                    title: Text(context.tr('auto_swap_list')),
                  ),
                  for (final e in data.groups.entries) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 18, 4, 6),
                      child: Text(context.tr('aisle_${e.key}'), style: t.textTheme.titleMedium),
                    ),
                    Card(
                      child: Column(children: [
                        for (final l in e.value)
                          _LineTile(
                            line: l,
                            checked: planner.checked.contains(l.key),
                            multiplier: planner.multipliers[l.key] ?? 1,
                          ),
                      ]),
                    ),
                  ],
                  if (data.excluded.isNotEmpty)
                    ExpansionTile(
                      title: Text(context.tr('already_in_pantry', {'n': data.excluded.length})),
                      children: [
                        for (final l in data.excluded)
                          ListTile(
                            dense: true,
                            title: Text(l.name),
                            trailing: TextButton(
                              onPressed: () => lib.togglePantry(l.key),
                              child: Text(context.tr('add_back')),
                            ),
                          ),
                      ],
                    ),
                ]),
        );
      },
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
