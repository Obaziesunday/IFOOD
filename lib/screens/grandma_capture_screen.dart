import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../core/design.dart';
import '../core/l10n.dart';
import '../models/family_recipe.dart';
import '../services/firebase_bootstrap.dart';
import '../services/grandma_service.dart';
import '../services/tts_service.dart';
import '../state/content_provider.dart';
import '../state/v23_providers.dart';
import '../widgets/ifee_icon.dart';
import 'grandma_review_screen.dart';

enum CaptureMode { live, upload, interview }

/// Screen 15 — Grandma Mode capture: Live Voice (≤30 min, optional video), Upload an old
/// voice note (m4a / mp3 / ogg / wav), or a Guided Interview read aloud one question at a time.
class GrandmaCaptureScreen extends StatefulWidget {
  const GrandmaCaptureScreen({super.key});
  @override
  State<GrandmaCaptureScreen> createState() => _GrandmaCaptureScreenState();
}

class _GrandmaCaptureScreenState extends State<GrandmaCaptureScreen> {
  static const maxDuration = Duration(minutes: 30);
  CaptureMode _mode = CaptureMode.live;

  final SpeechToText _stt = SpeechToText();
  final AudioRecorder _rec = AudioRecorder();
  final TtsService _tts = TtsService();
  bool _sttReady = false;
  bool _recording = false;
  bool _audioOn = false;
  bool _video = false;
  String? _videoPath;
  DateTime? _startedAt;
  Timer? _clock;
  Duration _elapsed = Duration.zero;

  /// Final words so far + the words being heard right now.
  String _committed = '';
  String _partial = '';
  final _typed = TextEditingController();
  bool _showTyping = false;

  // Upload
  PlatformFile? _file;

  // Guided interview
  static const _questions = ['gm_q_dish', 'gm_q_first', 'gm_q_how_much', 'gm_q_then'];
  final List<(String q, String a)> _qa = [];
  int _qIndex = 0;
  bool _awaitingAnswer = false;

  bool _working = false;
  String? _error;

  @override
  void dispose() {
    _clock?.cancel();
    _stt.stop();
    _rec.dispose();
    _tts.stop();
    _typed.dispose();
    super.dispose();
  }

  String get _transcript => [_committed, _partial].where((s) => s.trim().isNotEmpty).join(' ').trim();

  Future<bool> _initStt() async {
    if (_sttReady) return true;
    try {
      _sttReady = await _stt.initialize(
        onStatus: (s) {
          // Speech engines stop after a pause; keep listening for the whole recording.
          if ((s == 'done' || s == 'notListening') && mounted) {
            if (_partial.isNotEmpty) {
              _committed = '$_committed $_partial'.trim();
              _partial = '';
            }
            if (_recording) Future.delayed(const Duration(milliseconds: 250), _listen);
            if (_awaitingAnswer) _finishAnswer();
          }
        },
        onError: (_) {
          if (_recording && mounted) Future.delayed(const Duration(seconds: 1), _listen);
        },
      );
    } catch (_) {
      _sttReady = false;
    }
    return _sttReady;
  }

  void _listen() {
    if (!mounted || _stt.isListening || !(_recording || _awaitingAnswer)) return;
    try {
      _stt.listen(
        onResult: (r) => setState(() {
          if (r.finalResult) {
            _committed = '$_committed ${r.recognizedWords}'.trim();
            _partial = '';
            if (_awaitingAnswer) _finishAnswer();
          } else {
            _partial = r.recognizedWords;
          }
        }),
        listenFor: _awaitingAnswer ? const Duration(seconds: 60) : maxDuration,
        pauseFor: Duration(seconds: _awaitingAnswer ? 4 : 30),
        localeId: _localeId(),
        listenOptions: SpeechListenOptions(partialResults: true, cancelOnError: false, listenMode: ListenMode.dictation),
      );
    } catch (_) {}
  }

  String? _localeId() => switch (context.lang) {
        'fr' => 'fr_FR',
        'es' => 'es_ES',
        'pt' => 'pt_PT',
        'hi' => 'hi_IN',
        'pcm' => 'en_NG',
        _ => null,
      };

  // ------------------------------------------------------------------ live voice

  Future<void> _startLive() async {
    setState(() {
      _error = null;
      _committed = '';
      _partial = '';
    });
    if (_video) {
      // The phone's camera records video + sound (up to 30 min); transcribed in the cloud.
      try {
        final v = await ImagePicker().pickVideo(source: ImageSource.camera, maxDuration: maxDuration);
        if (v == null || !mounted) return;
        setState(() {
          _videoPath = v.path;
          _showTyping = true;
        });
      } catch (_) {
        if (mounted) setState(() => _error = context.tr('camera_unavailable'));
      }
      return;
    }
    final stt = await _initStt();
    try {
      if (await _rec.hasPermission()) {
        final name = 'grandma_${DateTime.now().millisecondsSinceEpoch}.m4a';
        final path = kIsWeb ? name : '${(await getTemporaryDirectory()).path}/$name';
        await _rec.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: path);
        _audioOn = true;
      }
    } catch (_) {
      _audioOn = false; // Some phones allow one microphone user at a time: transcript still works.
    }
    if (!stt && !_audioOn) {
      setState(() {
        _error = context.tr('gm_mic_unavailable');
        _showTyping = true;
      });
      return;
    }
    if (!stt) _showTyping = true;
    setState(() {
      _recording = true;
      _startedAt = DateTime.now();
      _elapsed = Duration.zero;
    });
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsed = DateTime.now().difference(_startedAt!));
      if (_elapsed >= maxDuration) _stopLive();
    });
    _listen();
  }

  Future<String?> _stopLive() async {
    _clock?.cancel();
    setState(() => _recording = false);
    await _stt.stop();
    String? audio;
    if (_audioOn) {
      try {
        audio = await _rec.stop();
      } catch (_) {}
      _audioOn = false;
    }
    if (_partial.isNotEmpty) {
      _committed = '$_committed $_partial'.trim();
      _partial = '';
    }
    if (mounted) setState(() {});
    return audio;
  }

  // ------------------------------------------------------------------ guided interview

  Future<void> _ask() async {
    final key = _qIndex < 3 ? _questions[_qIndex] : (_qIndex.isEven ? 'gm_q_how_much' : 'gm_q_then');
    final q = context.tr(key);
    setState(() {
      _awaitingAnswer = true;
      _partial = '';
      _committed = '';
    });
    await _tts.speak(q, context.lang);
    // Give the voice a moment to finish before listening.
    await Future.delayed(Duration(milliseconds: 900 + q.length * 45));
    if (!mounted || !_awaitingAnswer) return;
    if (await _initStt()) {
      _listen();
    } else {
      setState(() => _showTyping = true);
    }
  }

  void _finishAnswer() {
    if (!_awaitingAnswer) return;
    final a = _transcript;
    if (a.isEmpty) return;
    final key = _qIndex < 3 ? _questions[_qIndex] : (_qIndex.isEven ? 'gm_q_how_much' : 'gm_q_then');
    setState(() {
      _qa.add((context.tr(key), a));
      _awaitingAnswer = false;
      _committed = '';
      _partial = '';
      _qIndex++;
    });
    _stt.stop();
    Future.delayed(const Duration(milliseconds: 600), () {
      if (mounted && !_working) _ask();
    });
  }

  void _typedAnswer() {
    final a = _typed.text.trim();
    if (a.isEmpty) return;
    _committed = a;
    _awaitingAnswer = true;
    _typed.clear();
    _finishAnswer();
  }

  String _interviewTranscript() {
    final b = StringBuffer();
    for (final (i, (_, a)) in _qa.indexed) {
      if (i == 0) {
        b.write('This is $a. ');
      } else {
        b.write(a.endsWith('.') ? '$a ' : '$a. ');
      }
    }
    return b.toString().trim();
  }

  // ------------------------------------------------------------------ make recipe

  Future<void> _make() async {
    String? audio;
    if (_recording) audio = await _stopLive();
    _awaitingAnswer = false;
    await _stt.stop();
    await _tts.stop();
    if (!mounted) return;
    final typed = _typed.text.trim();
    final transcript = switch (_mode) {
      CaptureMode.interview => _interviewTranscript(),
      _ => [_transcript, typed].where((s) => s.isNotEmpty).join(' '),
    };
    final titleHint = _mode == CaptureMode.interview && _qa.isNotEmpty ? _qa.first.$2 : null;
    String? storagePath;
    final uid = context.read<FamilyProvider>().uid ?? 'local';
    final id = 'vc${DateTime.now().millisecondsSinceEpoch}';
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      // Upload the original recording so the family keeps Mum's voice (and the cloud can transcribe it).
      final bytes = _mode == CaptureMode.upload ? await _file?.readAsBytes() : null;
      if (FirebaseBootstrap.ready && bytes != null) {
        storagePath = 'voice_captures/$uid/$id.${_file!.extension ?? 'm4a'}';
        await FirebaseStorage.instance.ref(storagePath).putData(bytes);
      } else if (FirebaseBootstrap.ready && (audio != null || _videoPath != null)) {
        final x = XFile(audio ?? _videoPath!);
        storagePath = 'voice_captures/$uid/$id.${audio != null ? 'm4a' : 'mp4'}';
        await FirebaseStorage.instance.ref(storagePath).putData(await x.readAsBytes());
      }
    } catch (_) {
      storagePath = null;
    }
    if (!mounted) return;
    if (transcript.trim().isEmpty && storagePath == null) {
      setState(() {
        _working = false;
        // Silent audio / nothing typed: a friendly message, never a crash.
        _error = context.tr(_mode == CaptureMode.upload ? 'gm_upload_needs_text' : 'gm_heard_nothing');
        _showTyping = true;
      });
      return;
    }
    final content = context.read<ContentProvider>();
    final fam = context.read<FamilyProvider>();
    final service = context.read<GrandmaService>();
    final lang = context.lang;
    final dishes = [
      for (final r in await content.everything()) KnownDish(r.title, r.countryId, r.aliases),
    ];
    final s = await service.processVoiceToRecipe(
      transcript: transcript,
      language: lang,
      audioStoragePath: storagePath,
      titleHint: titleHint,
      dishes: dishes,
    );
    if (!mounted) return;
    if (s.isEmpty) {
      setState(() {
        _working = false;
        _error = context.tr('gm_heard_nothing');
        _showTyping = true;
      });
      return;
    }
    await fam.repo.saveCapture(VoiceCapture(
      id: id,
      ownerId: uid,
      mode: _mode.name,
      durationSec: _elapsed.inSeconds,
      transcript: transcript,
      language: lang,
      createdAt: DateTime.now(),
      audioPath: storagePath ?? '',
      videoPath: _videoPath ?? '',
    ));
    final r = await fam.create(s, captureId: id);
    if (!mounted) return;
    await Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => GrandmaReviewScreen(recipeId: r.id)));
  }

  Future<void> _pickFile() async {
    try {
      final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: const ['m4a', 'mp3', 'ogg', 'wav', 'opus', 'aac']);
      if (f != null && mounted) {
        setState(() {
          _file = f;
          _showTyping = !FirebaseBootstrap.ready;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = context.tr('gm_file_failed'));
    }
  }

  String _mmss(Duration d) => '${d.inMinutes.toString().padLeft(2, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    if (_working) {
      return Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const IfeeLoading(size: IfeeSize.medium),
            const SizedBox(height: 16),
            Text(context.tr('gm_writing'), style: Ds.serif(22), textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(context.tr('gm_writing_sub'), textAlign: TextAlign.center),
          ]),
        ),
      );
    }
    final canMake = switch (_mode) {
      CaptureMode.live => _transcript.isNotEmpty || _typed.text.trim().isNotEmpty || _videoPath != null || _recording,
      CaptureMode.upload => _file != null,
      CaptureMode.interview => _qa.isNotEmpty,
    };
    return Scaffold(
      backgroundColor: Ds.cream,
      appBar: AppBar(title: Text(context.tr('gm_title'))),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 4, 20, 120), children: [
        Text(context.tr('gm_save_family_recipe'), style: Ds.serif(30)),
        const SizedBox(height: 6),
        Text(context.tr('gm_intro'), style: t.textTheme.bodyLarge),
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in CaptureMode.values)
            ChoiceChip(
              selected: _mode == m,
              avatar: Icon(switch (m) { CaptureMode.live => Icons.mic_rounded, CaptureMode.upload => Icons.upload_file_rounded, CaptureMode.interview => Icons.record_voice_over_rounded }, size: 18, color: _mode == m ? Colors.white : Ds.ink),
              label: Text(context.tr('gm_mode_${m.name}')),
              labelStyle: TextStyle(color: _mode == m ? Colors.white : Ds.ink, fontWeight: FontWeight.w600),
              onSelected: _recording || _awaitingAnswer ? null : (_) => setState(() {
                _mode = m;
                _error = null;
              }),
            ),
        ]),
        const SizedBox(height: 18),
        ...switch (_mode) {
          CaptureMode.live => _live(t),
          CaptureMode.upload => _upload(t),
          CaptureMode.interview => _interview(t),
        },
        if (_error != null) ...[
          const SizedBox(height: 12),
          SoftCard(color: Ds.blush, child: Text(_error!, style: const TextStyle(fontSize: 15))),
        ],
        if (_showTyping || _mode == CaptureMode.live) ...[
          const SizedBox(height: 14),
          if (!_showTyping)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(onPressed: () => setState(() => _showTyping = true), icon: const Icon(Icons.keyboard_rounded), label: Text(context.tr('gm_type_instead'))),
            )
          else if (_mode != CaptureMode.interview)
            TextField(
              controller: _typed,
              minLines: 3,
              maxLines: 10,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(hintText: context.tr('gm_type_hint')),
            ),
        ],
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: SizedBox(
            height: 56,
            child: FilledButton.icon(
              onPressed: canMake ? _make : null,
              icon: const Icon(Icons.auto_awesome_rounded),
              label: Text(context.tr(_mode == CaptureMode.interview ? 'gm_done_interview' : 'gm_make_recipe')),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _live(ThemeData t) => [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _video,
          onChanged: _recording ? null : (v) => setState(() => _video = v),
          title: Text(context.tr('gm_also_video')),
          subtitle: Text(context.tr('gm_also_video_sub')),
        ),
        const SizedBox(height: 8),
        Center(
          child: Semantics(
            button: true,
            label: context.tr(_recording ? 'gm_stop' : 'gm_start_recording'),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _recording ? _stopLive : _startLive,
              child: Container(
                width: 112,
                height: 112,
                decoration: BoxDecoration(shape: BoxShape.circle, color: _recording ? Ds.red : Ds.ink),
                child: Icon(_recording ? Icons.stop_rounded : (_video ? Icons.videocam_rounded : Icons.mic_rounded), color: Colors.white, size: 48),
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Center(
          child: Text(
            _recording ? '${_mmss(_elapsed)} / 30:00' : context.tr(_videoPath != null ? 'gm_video_saved' : 'gm_tap_to_record'),
            style: t.textTheme.titleMedium,
          ),
        ),
        const SizedBox(height: 14),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final k in ['gm_hint_dish', 'gm_hint_amounts', 'gm_hint_time', 'gm_hint_secret', 'gm_hint_who'])
            Chip(label: Text(context.tr(k)), backgroundColor: Ds.sage, side: BorderSide.none),
        ]),
        if (_transcript.isNotEmpty || _recording) ...[
          const SizedBox(height: 14),
          CapsLabel(context.tr('gm_live_transcript')),
          const SizedBox(height: 6),
          Container(
            constraints: const BoxConstraints(minHeight: 90),
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(Ds.rCard)),
            child: Text(_transcript.isEmpty ? context.tr('gm_listening') : _transcript, style: TextStyle(color: _transcript.isEmpty ? Ds.grey : Ds.ink, height: 1.4)),
          ),
        ],
      ];

  List<Widget> _upload(ThemeData t) => [
        SoftCard(
          color: Colors.white,
          onTap: _pickFile,
          child: Row(children: [
            const Icon(Icons.audio_file_rounded, size: 36),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(_file?.name ?? context.tr('gm_choose_voice_note'), style: t.textTheme.titleMedium),
                Text(context.tr('gm_formats'), style: t.textTheme.bodySmall),
              ]),
            ),
          ]),
        ),
        if (_file != null && !FirebaseBootstrap.ready) ...[
          const SizedBox(height: 10),
          Text(context.tr('gm_upload_offline'), style: t.textTheme.bodyMedium),
        ],
      ];

  List<Widget> _interview(ThemeData t) => [
        Text(context.tr('gm_interview_intro'), style: t.textTheme.bodyLarge),
        const SizedBox(height: 12),
        for (final (q, a) in _qa) ...[
          Align(alignment: Alignment.centerLeft, child: _Bubble(text: q, mine: false)),
          Align(alignment: Alignment.centerRight, child: _Bubble(text: a, mine: true)),
        ],
        if (_awaitingAnswer) ...[
          Align(
            alignment: Alignment.centerLeft,
            child: _Bubble(text: context.tr(_qIndex < 3 ? _questions[_qIndex] : (_qIndex.isEven ? 'gm_q_how_much' : 'gm_q_then')), mine: false),
          ),
          if (_transcript.isNotEmpty) Align(alignment: Alignment.centerRight, child: _Bubble(text: _transcript, mine: true, faded: true)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _typed,
                onSubmitted: (_) => _typedAnswer(),
                decoration: InputDecoration(hintText: context.tr('gm_answer_hint')),
              ),
            ),
            IconButton(tooltip: context.tr('send'), onPressed: _typedAnswer, icon: const Icon(Icons.send_rounded)),
          ]),
          TextButton(
            onPressed: () {
              if (_transcript.isNotEmpty) {
                _finishAnswer();
              } else {
                _ask();
              }
            },
            child: Text(context.tr(_transcript.isNotEmpty ? 'gm_next_question' : 'gm_repeat_question')),
          ),
        ] else
          Center(
            child: FilledButton.icon(
              onPressed: _ask,
              icon: const Icon(Icons.record_voice_over_rounded),
              label: Text(context.tr(_qa.isEmpty ? 'gm_start_interview' : 'gm_next_question')),
            ),
          ),
      ];
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.text, required this.mine, this.faded = false});
  final String text;
  final bool mine;
  final bool faded;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: const BoxConstraints(maxWidth: 300),
        decoration: BoxDecoration(
          color: mine ? Ds.ink.withValues(alpha: faded ? 0.5 : 1) : Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(text, style: TextStyle(color: mine ? Colors.white : Ds.ink, fontSize: 15)),
      );
}
