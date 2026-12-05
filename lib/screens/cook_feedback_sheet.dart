import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/recipe.dart';
import '../services/fridge_matcher.dart' show isStaple;
import '../state/v23_providers.dart';

class CookFeedback {
  const CookFeedback({required this.spiceFeel, required this.saltFeel, required this.thickFeel, required this.swaps, required this.stove, this.photo = false});

  /// -2 (needed more) … 0 (just right) … +2 (too much)
  final double spiceFeel;
  final double saltFeel;

  /// -1 too thin, 0 right, +1 too thick
  final int thickFeel;
  final List<String> swaps;
  final String stove;
  final bool photo;

  Map<String, dynamic> toJson() => {'spiceFeel': spiceFeel, 'saltFeel': saltFeel, 'thickFeel': thickFeel, 'swaps': swaps, 'stove': stove, 'photo': photo};

  /// For the old love / ok rating: "just right" everywhere = love.
  String get rating => spiceFeel.abs() <= 0.5 && saltFeel.abs() <= 0.5 && thickFeel == 0 ? 'love' : 'ok';
}

/// Screen 20 — the 10-second feedback sheet shown before "You did it!".
/// Teaches the Taste DNA (replaces the old Love / OK / No buttons).
Future<CookFeedback?> showCookFeedbackSheet(BuildContext context, Recipe r) => showModalBottomSheet<CookFeedback>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _FeedbackSheet(recipe: r),
    );

class _FeedbackSheet extends StatefulWidget {
  const _FeedbackSheet({required this.recipe});
  final Recipe recipe;
  @override
  State<_FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends State<_FeedbackSheet> {
  double _spice = 0, _salt = 0;
  int _thick = 0;
  final Set<String> _swapped = {};
  final _swapText = TextEditingController();
  late String _stove = context.read<TasteDnaProvider>().dna.stoveType;
  bool _photo = false;

  @override
  void dispose() {
    _swapText.dispose();
    super.dispose();
  }

  Future<void> _addPhoto() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1280, imageQuality: 85);
      if (x != null && mounted) setState(() => _photo = true);
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('camera_unavailable'))));
    }
  }

  Widget _slider(String label, double v, ValueChanged<double> on, String low, String high) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const Spacer(),
          Text(v == 0 ? context.tr('fb_just_right') : (v < 0 ? low : high), style: const TextStyle(color: Ds.grey)),
        ]),
        Slider(value: v, min: -2, max: 2, divisions: 4, label: v == 0 ? context.tr('fb_just_right') : (v < 0 ? low : high), onChanged: on),
      ]);

  void _save() {
    final swaps = [..._swapped.map((s) => context.tr('fb_swapped_x', {'x': s})), if (_swapText.text.trim().isNotEmpty) _swapText.text.trim()];
    final fb = CookFeedback(spiceFeel: _spice, saltFeel: _salt, thickFeel: _thick, swaps: swaps, stove: _stove, photo: _photo);
    context.read<TasteDnaProvider>().learn(spiceFeel: _spice, saltFeel: _salt, thickFeel: _thick, swaps: swaps.length, stove: _stove);
    Navigator.pop(context, fb);
  }

  @override
  Widget build(BuildContext context) {
    final chips = widget.recipe.ingredients.where((i) => !isStaple(i)).map((i) => i.name).take(8).toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(context.tr('fb_title'), style: Ds.serif(26)),
          Text(context.tr('fb_sub'), style: const TextStyle(color: Ds.grey)),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _addPhoto,
            icon: Icon(_photo ? Icons.check_circle_rounded : Icons.add_a_photo_outlined),
            label: Text(context.tr(_photo ? 'photo_added' : 'upload_photo')),
          ),
          const SizedBox(height: 10),
          _slider('🌶️ ${context.tr('fb_spice')}', _spice, (v) => setState(() => _spice = v), context.tr('fb_needed_more'), context.tr('fb_too_hot')),
          _slider('🧂 ${context.tr('fb_salt')}', _salt, (v) => setState(() => _salt = v), context.tr('fb_needed_more'), context.tr('fb_too_salty')),
          Text('🥣 ${context.tr('fb_thickness')}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const SizedBox(height: 6),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: -1, label: Text(context.tr('fb_too_thin'))),
              ButtonSegment(value: 0, label: Text(context.tr('fb_just_right'))),
              ButtonSegment(value: 1, label: Text(context.tr('fb_too_thick'))),
            ],
            selected: {_thick},
            onSelectionChanged: (v) => setState(() => _thick = v.first),
          ),
          const SizedBox(height: 14),
          Text(context.tr('fb_cooked_on'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, children: [
            for (final s in ['gas', 'electric', 'induction'])
              ChoiceChip(label: Text(context.tr('stove_$s')), selected: _stove == s, onSelected: (_) => setState(() => _stove = s)),
          ]),
          const SizedBox(height: 14),
          Text(context.tr('fb_swaps_q'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final c in chips)
              FilterChip(
                label: Text(c),
                selected: _swapped.contains(c),
                onSelected: (_) => setState(() => _swapped.contains(c) ? _swapped.remove(c) : _swapped.add(c)),
              ),
          ]),
          const SizedBox(height: 8),
          TextField(controller: _swapText, decoration: InputDecoration(hintText: context.tr('fb_swaps_hint'))),
          const SizedBox(height: 16),
          SizedBox(height: 54, child: FilledButton(onPressed: _save, child: Text(context.tr('fb_save_taste')))),
          TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('skip'))),
        ]),
      ),
    );
  }
}
