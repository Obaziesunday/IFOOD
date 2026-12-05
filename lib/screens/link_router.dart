import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../models/family_recipe.dart';
import '../state/v23_providers.dart';
import 'grandma_review_screen.dart';
import 'taste_passport_screen.dart';

/// Opens what a shared IFOOD link points to:
///   ?approve=…            Mum's approval page (Grandma Mode)
///   ?approved=id&by=Name  Mum said yes → "Verified by Mama — Name"
///   ?changes=id&note=…    Mum asked for a change
///   ?family=…             read-only family recipe
///   ?passport=…           read-only Taste Passport
Future<void> openIncomingLink(NavigatorState nav, Uri uri) async {
  final q = uri.queryParameters;
  final ctx = nav.context;
  if (!ctx.mounted || q.isEmpty) return;
  Map<String, dynamic>? data(String k) => q[k] == null ? null : decodeLinkData(q[k]!);

  FamilyRecipe? recipe(Map<String, dynamic> d) {
    try {
      return FamilyRecipe.fromShareJson(d);
    } catch (_) {
      return null;
    }
  }

  if (data('approve') case final d? when recipe(d) != null) {
    nav.push(MaterialPageRoute(builder: (_) => MumApprovalScreen(recipe: recipe(d)!)));
  } else if (data('family') case final d? when recipe(d) != null) {
    nav.push(MaterialPageRoute(builder: (_) => FamilyRecipeViewScreen(recipe: recipe(d)!)));
  } else if (data('passport') case final d?) {
    nav.push(MaterialPageRoute(builder: (_) => PassportViewScreen(data: d)));
  } else if (q['approved'] != null || q['changes'] != null) {
    final fam = ctx.read<FamilyProvider>();
    final messenger = ScaffoldMessenger.maybeOf(ctx);
    final notFound = ctx.tr('gm_link_other_phone');
    final id = q['approved'] ?? q['changes']!;
    final ok = q['approved'] != null ? await fam.approve(id, q['by'] ?? '') : await fam.requestChanges(id, q['note'] ?? '');
    if (!nav.context.mounted) return;
    if (ok) {
      nav.push(MaterialPageRoute(builder: (_) => GrandmaReviewScreen(recipeId: id)));
    } else {
      messenger?.showSnackBar(SnackBar(content: Text(notFound)));
    }
  }
}
