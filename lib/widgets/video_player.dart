import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';

import '../core/l10n.dart';
import '../core/theme.dart';
import '../models/recipe.dart';
import '../services/analytics_service.dart';

String formatDuration(int sec) {
  final h = sec ~/ 3600, m = (sec % 3600) ~/ 60, s = sec % 60;
  final ss = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$ss' : '$m:$ss';
}

Future<void> openInYouTube(VideoInfo v, {int? atSec}) async {
  final base = Uri.parse(v.watchUrl);
  final uri = atSec == null ? base : base.replace(queryParameters: {...base.queryParameters, 't': '${atSec}s'});
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Reusable YouTube player: thumbnail with red play button + duration → plays inline,
/// supports fullscreen / pause / seek, creator credit, chapters, and a clean fallback
/// when the video is deleted, private or region-blocked. Never shows a broken player.
class RecipeVideoPlayer extends StatefulWidget {
  const RecipeVideoPlayer({
    super.key,
    required this.recipe,
    this.surface = 'recipe_detail',
    this.autoPlay = false,
    this.onPlayed,
    this.showChapters = true,
  });

  final Recipe recipe;
  final String surface;
  final bool autoPlay;
  final VoidCallback? onPlayed;
  final bool showChapters;

  @override
  State<RecipeVideoPlayer> createState() => _RecipeVideoPlayerState();
}

class _RecipeVideoPlayerState extends State<RecipeVideoPlayer> {
  YoutubePlayerController? _controller;
  StreamSubscription<YoutubePlayerValue>? _sub;
  bool _failed = false;
  bool _completedLogged = false;

  VideoInfo get video => widget.recipe.video!;

  @override
  void initState() {
    super.initState();
    if (widget.autoPlay) WidgetsBinding.instance.addPostFrameCallback((_) => _play());
  }

  void _play({int? atSec}) {
    if (_controller != null) {
      if (atSec != null) _controller!.seekTo(seconds: atSec.toDouble(), allowSeekAhead: true);
      return;
    }
    final c = YoutubePlayerController.fromVideoId(
      videoId: video.youtubeVideoId,
      autoPlay: true,
      startSeconds: atSec?.toDouble(),
      params: YoutubePlayerParams(
        showFullscreenButton: true,
        strictRelatedVideos: true,
        interfaceLanguage: context.lang == 'pcm' ? 'en' : context.lang,
        captionLanguage: context.lang == 'pcm' ? 'en' : context.lang,
      ),
    );
    _sub = c.listen((v) {
      if (!mounted) return;
      if (v.error != YoutubeError.none && !_failed) setState(() => _failed = true);
      if (v.playerState == PlayerState.ended && !_completedLogged) {
        _completedLogged = true;
        context.read<AnalyticsService>().videoCompleted(widget.recipe.id);
      }
    });
    context.read<AnalyticsService>().videoPlayed(widget.recipe.id, widget.surface);
    widget.onPlayed?.call();
    setState(() => _controller = c);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _controller?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    Widget player;
    if (_failed) {
      player = _Unavailable(onOpen: () => openInYouTube(video));
    } else if (_controller == null) {
      player = _Thumbnail(video: video, onTap: _play);
    } else {
      player = YoutubePlayer(controller: _controller!, aspectRatio: 16 / 9, backgroundColor: Colors.black);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(kRadius),
        child: AspectRatio(aspectRatio: 16 / 9, child: player),
      ),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (video.videoTitle.isNotEmpty)
              Text(video.videoTitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.textTheme.titleSmall),
            if (video.videoCreator.isNotEmpty)
              InkWell(
                onTap: video.videoChannelUrl.isEmpty
                    ? null
                    : () => launchUrl(Uri.parse(video.videoChannelUrl), mode: LaunchMode.externalApplication),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    context.tr('video_by', {'creator': video.videoCreator}),
                    style: t.textTheme.bodySmall?.copyWith(
                      color: video.videoChannelUrl.isEmpty ? t.colorScheme.onSurfaceVariant : t.colorScheme.primary,
                      decoration: video.videoChannelUrl.isEmpty ? null : TextDecoration.underline,
                    ),
                  ),
                ),
              ),
            if (video.videoLanguage.isNotEmpty)
              Text(context.tr('video_in', {'language': video.videoLanguage}),
                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          ]),
        ),
        TextButton.icon(
          onPressed: () => openInYouTube(video),
          icon: const Icon(Icons.open_in_new_rounded, size: 18),
          label: Text(context.tr('open_in_youtube')),
        ),
      ]),
      if (widget.showChapters && video.chapters.isNotEmpty) ...[
        const SizedBox(height: 6),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final c in video.chapters)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ActionChip(
                    avatar: const Icon(Icons.play_circle_outline_rounded, size: 18),
                    label: Text('${formatDuration(c.sec)} ${c.label}'),
                    onPressed: () => _play(atSec: c.sec),
                  ),
                ),
            ],
          ),
        ),
      ],
    ]);
  }
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.video, required this.onTap});
  final VideoInfo video;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: context.tr('watch_how'),
      child: InkWell(
        onTap: onTap,
        child: Stack(fit: StackFit.expand, children: [
          Image.network(
            video.thumbnailUrl,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Container(
              color: const Color(0xFF231F1C),
              alignment: Alignment.center,
              child: const Icon(Icons.ondemand_video_rounded, color: Colors.white38, size: 56),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Colors.transparent, Colors.black45],
              ),
            ),
          ),
          Center(
            child: Container(
              width: 68,
              height: 48,
              decoration: BoxDecoration(color: kYoutubeRed, borderRadius: BorderRadius.circular(14)),
              child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 40),
            ),
          ),
          if (video.videoDurationSec != null)
            Positioned(
              right: 10,
              bottom: 10,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(6)),
                child: Text(formatDuration(video.videoDurationSec!),
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
              ),
            ),
        ]),
      ),
    );
  }
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.onOpen});
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Container(
      color: t.colorScheme.surfaceContainer,
      padding: const EdgeInsets.all(20),
      alignment: Alignment.center,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.videocam_off_rounded, size: 36, color: t.colorScheme.onSurfaceVariant),
        const SizedBox(height: 8),
        Text(context.tr('video_unavailable'), textAlign: TextAlign.center, style: t.textTheme.titleSmall),
        TextButton(onPressed: onOpen, child: Text(context.tr('try_in_youtube'))),
      ]),
    );
  }
}

/// "Watch how to make it" section. Renders nothing at all when there is no video.
class VideoSection extends StatelessWidget {
  const VideoSection({super.key, required this.recipe});
  final Recipe recipe;

  @override
  Widget build(BuildContext context) {
    if (!recipe.hasVideo) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(context.tr('watch_how'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        RecipeVideoPlayer(recipe: recipe),
      ]),
    );
  }
}

/// Bottom sheet used by Cook Mode — the cook screen (and its timers) stay underneath.
Future<void> showVideoSheet(BuildContext context, Recipe recipe, {VoidCallback? onPlayed}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(ctx.tr('watch_how'), style: Theme.of(ctx).textTheme.titleLarge),
        const SizedBox(height: 12),
        RecipeVideoPlayer(recipe: recipe, surface: 'cook_mode', autoPlay: true, onPlayed: onPlayed),
        const SizedBox(height: 8),
        Text(ctx.tr('video_sheet_hint'), style: Theme.of(ctx).textTheme.bodySmall),
      ]),
    ),
  );
}
