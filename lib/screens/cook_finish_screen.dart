import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../widgets/ifee_mascot.dart';
import '../core/l10n.dart';
import '../models/plan.dart';
import '../models/recipe.dart';
import '../services/analytics_service.dart';
import '../services/nutrition_service.dart';
import '../state/cook_session_provider.dart';
import '../state/library_provider.dart';
import '../state/taste_provider.dart';
import '../widgets/nutrition_bars.dart';

/// "You did it!" — rate, spice level, photo, nutrition. Feeds the Taste Profile.
class CookFinishScreen extends StatefulWidget {
  const CookFinishScreen({super.key, required this.recipe, required this.record});
  final Recipe recipe;
  final CookSessionRecord record;
  @override
  State<CookFinishScreen> createState() => _CookFinishScreenState();
}

class _CookFinishScreenState extends State<CookFinishScreen> {
  String? _rating;
  double _spice = 3;
  bool _photoAdded = false;

  Future<void> _addPhoto() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1280, imageQuality: 85);
      if (x != null && mounted) setState(() => _photoAdded = true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('camera_unavailable'))));
      }
    }
  }

  void _done() {
    final rec = widget.record
      ..rating = _rating
      ..spiceRating = _spice.round();
    context.read<LibraryProvider>().addHistory(rec);
    final session = context.read<CookSessionProvider>();
    session.saveRemote(rec);
    session.close();
    if (_rating != null) {
      context.read<TasteProvider>().recordCook(widget.recipe, rating: _rating!, spice: _spice.round());
    }
    context.read<AnalyticsService>().cookCompleted(widget.recipe.id, _rating);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final mins = widget.record.endTime?.difference(widget.record.startTime).inMinutes ?? 0;
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(24), children: [
          const Center(child: IfeeMascot(pose: IfeePose.happy, size: IfeeSize.large)),
          Text(context.tr('you_did_it'), textAlign: TextAlign.center, style: t.textTheme.displaySmall),
          const SizedBox(height: 6),
          Text(
            context.tr('you_cooked', {'dish': widget.recipe.localizedTitle(context.lang), 'n': mins}),
            textAlign: TextAlign.center,
            style: t.textTheme.bodyLarge,
          ),
          const SizedBox(height: 24),
          Text(context.tr('did_you_like_it'), style: t.textTheme.titleMedium),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            emptySelectionAllowed: true,
            segments: [
              ButtonSegment(value: 'love', label: Text('😍 ${context.tr('rating_love')}')),
              ButtonSegment(value: 'ok', label: Text('🙂 ${context.tr('rating_ok')}')),
              ButtonSegment(value: 'no', label: Text('😕 ${context.tr('rating_no')}')),
            ],
            selected: {?_rating},
            onSelectionChanged: (v) => setState(() => _rating = v.isEmpty ? null : v.first),
          ),
          const SizedBox(height: 20),
          Text(context.tr('spice_level_q'), style: t.textTheme.titleMedium),
          Slider(
            value: _spice,
            min: 1,
            max: 5,
            divisions: 4,
            label: '🌶️' * _spice.round(),
            onChanged: (v) => setState(() => _spice = v),
          ),
          Text('🌶️' * _spice.round(), textAlign: TextAlign.center, style: const TextStyle(fontSize: 22)),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _addPhoto,
            icon: Icon(_photoAdded ? Icons.check_circle_rounded : Icons.add_a_photo_outlined),
            label: Text(context.tr(_photoAdded ? 'photo_added' : 'upload_photo')),
          ),
          const SizedBox(height: 22),
          Text(context.tr('nutrition'), style: t.textTheme.titleLarge),
          const SizedBox(height: 8),
          NutritionPanel(
            perServing: context.read<NutritionCalculator>().perServing(widget.recipe),
            servings: widget.recipe.servings,
          ),
          const SizedBox(height: 24),
          FilledButton(onPressed: _done, child: Text(context.tr('done'))),
        ]),
      ),
    );
  }
}
