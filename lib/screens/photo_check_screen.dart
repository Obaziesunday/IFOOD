import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../models/recipe.dart';
import '../services/photo_check_service.dart';
import '../state/cook_session_provider.dart';
import '../widgets/food_image.dart';

/// Photo Check modal: your photo vs the perfect photo + one actionable fix.
class PhotoCheckScreen extends StatefulWidget {
  const PhotoCheckScreen({super.key, required this.recipe, required this.stepIndex, this.timerRemainingFraction});
  final Recipe recipe;
  final int stepIndex;
  final double? timerRemainingFraction;

  @override
  State<PhotoCheckScreen> createState() => _PhotoCheckScreenState();
}

class _PhotoCheckScreenState extends State<PhotoCheckScreen> {
  Uint8List? _photo;
  PhotoFeedback? _feedback;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _take(ImageSource.camera));
  }

  Future<void> _take(ImageSource src) async {
    try {
      final service = context.read<PhotoCheckService>();
      final x = await ImagePicker().pickImage(source: src, maxWidth: 1280, imageQuality: 85);
      if (x == null || !mounted) return;
      final bytes = await x.readAsBytes();
      if (!mounted) return;
      setState(() {
        _photo = bytes;
        _busy = true;
        _feedback = null;
      });
      final fb = await service.analyze(
            bytes,
            PhotoCheckContext(
              recipe: widget.recipe,
              stepIndex: widget.stepIndex,
              timerRemainingFraction: widget.timerRemainingFraction,
            ),
          );
      if (!mounted) return;
      context.read<CookSessionProvider>().addPhotoCheck(fb.verdict.name);
      setState(() {
        _feedback = fb;
        _busy = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr('camera_unavailable'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final fb = _feedback;
    final (emoji, color) = switch (fb?.verdict) {
      PhotoVerdict.perfect => ('🎉', const Color(0xFF2E7D32)),
      PhotoVerdict.needsMoreTime => ('⏳', const Color(0xFFE09B1A)),
      PhotoVerdict.tooWatery => ('💧', const Color(0xFF1E6FB8)),
      PhotoVerdict.tooDry => ('🔥', const Color(0xFFC0532B)),
      PhotoVerdict.needsMoreColour => ('🎨', const Color(0xFF8E5BB5)),
      null => ('📷', t.colorScheme.primary),
    };
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('photo_check'))),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Row(children: [
          Expanded(child: _Panel(label: context.tr('your_photo'), child: _photo == null
              ? Container(
                  color: t.colorScheme.surfaceContainer,
                  alignment: Alignment.center,
                  child: Icon(Icons.photo_camera_outlined, size: 40, color: t.colorScheme.onSurfaceVariant),
                )
              : Image.memory(_photo!, fit: BoxFit.cover))),
          const SizedBox(width: 12),
          Expanded(
            child: _Panel(
              label: context.tr('perfect_photo'),
              child: FoodImage(recipe: widget.recipe, radius: 0, emojiSize: 48),
            ),
          ),
        ]),
        const SizedBox(height: 20),
        if (_busy) const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator())),
        if (fb != null)
          Card(
            color: color.withValues(alpha: 0.1),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text(emoji, style: const TextStyle(fontSize: 30)),
                  const SizedBox(width: 10),
                  Text(context.tr('verdict_${fb.verdict.name}'), style: t.textTheme.titleLarge?.copyWith(color: color)),
                ]),
                const SizedBox(height: 10),
                Text(context.tr(fb.fixKey, {'dish': widget.recipe.localizedTitle(context.lang)}),
                    style: t.textTheme.bodyLarge),
              ]),
            ),
          ),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(
            child: FilledButton.icon(
              onPressed: _busy ? null : () => _take(ImageSource.camera),
              icon: const Icon(Icons.photo_camera_rounded),
              label: Text(context.tr(_photo == null ? 'take_photo' : 'retake')),
            ),
          ),
          const SizedBox(width: 10),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _take(ImageSource.gallery),
            icon: const Icon(Icons.photo_library_outlined),
            label: Text(context.tr('gallery')),
          ),
        ]),
        const SizedBox(height: 18),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(color: t.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.info_outline_rounded, size: 18),
            const SizedBox(width: 8),
            Expanded(child: Text(context.tr('photo_disclaimer'), style: t.textTheme.bodySmall)),
          ]),
        ),
        const SizedBox(height: 12),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('back_to_cooking'))),
      ]),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.label, required this.child});
  final String label;
  final Widget child;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(kRadius),
          child: AspectRatio(aspectRatio: 1, child: child),
        ),
      ]);
}
