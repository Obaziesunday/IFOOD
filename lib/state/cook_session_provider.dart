import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/plan.dart';
import '../models/recipe.dart';
import '../services/firebase_bootstrap.dart';
import 'v23_providers.dart' show CookTelemetry;

enum TimerStatus { idle, running, paused, done }

/// Timer anchored to the wall clock (end time), so screen lock / backgrounding /
/// app restarts never reset it.
class StepTimer {
  StepTimer(this.durationSec);

  int durationSec;
  DateTime? endAt;
  int pausedRemainingMs = 0;
  TimerStatus status = TimerStatus.idle;
  final Set<int> firedAlerts = {};

  int remainingMs(DateTime now) => switch (status) {
        TimerStatus.running => endAt!.difference(now).inMilliseconds.clamp(0, durationSec * 1000),
        TimerStatus.paused => pausedRemainingMs,
        TimerStatus.idle => durationSec * 1000,
        TimerStatus.done => 0,
      };

  int elapsedSec(DateTime now) => ((durationSec * 1000 - remainingMs(now)) / 1000).floor();
  double progress(DateTime now) => durationSec == 0 ? 1 : 1 - remainingMs(now) / (durationSec * 1000);

  Map<String, dynamic> toJson() => {
        'd': durationSec,
        'e': endAt?.millisecondsSinceEpoch,
        'p': pausedRemainingMs,
        's': status.name,
        'f': firedAlerts.toList(),
      };

  factory StepTimer.fromJson(Map j) => StepTimer((j['d'] as num).toInt())
    ..endAt = j['e'] == null ? null : DateTime.fromMillisecondsSinceEpoch((j['e'] as num).toInt())
    ..pausedRemainingMs = (j['p'] as num?)?.toInt() ?? 0
    ..status = TimerStatus.values.byName('${j['s']}')
    ..firedAlerts.addAll((j['f'] as List? ?? const []).map((e) => (e as num).toInt()));
}

sealed class CookEvent {
  const CookEvent(this.stepIndex);
  final int stepIndex;
}

class AlertEvent extends CookEvent {
  const AlertEvent(super.stepIndex, this.alertIndex);
  final int alertIndex;
}

class TimerDoneEvent extends CookEvent {
  const TimerDoneEvent(super.stepIndex);
}

/// Live Cook Mode state. Lives above the Cook screen so opening the video sheet,
/// photo check or leaving the app never loses the current step or timers.
class CookSessionProvider extends ChangeNotifier {
  CookSessionProvider(this._prefs, {DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  final SharedPreferences _prefs;
  final DateTime Function() _clock;
  final _events = StreamController<CookEvent>.broadcast();
  Timer? _ticker;

  Recipe? recipe;

  /// A dish sent to the Chef tab (from Ask AI "Open in Chef") that hasn't been started yet.
  Recipe? queued;
  void queue(Recipe r) {
    queued = r;
    notifyListeners();
  }

  /// 0..1 progress through the live recipe.
  double get progress => recipe == null || recipe!.steps.isEmpty ? 0 : (stepIndex + 1) / recipe!.steps.length;

  int stepIndex = 0;
  bool chefMode = false;
  bool finished = false;
  final Map<int, StepTimer> timers = {};
  CookSessionRecord? record;
  String? uid;

  /// Silent telemetry for Adaptive Cook (F15). Never shown; used to learn confusing steps.
  final List<CookTelemetry> telemetry = [];
  final Map<int, DateTime> _pausedAt = {};

  void _log(String type, int step, {int? value, String? detail}) =>
      telemetry.add(CookTelemetry(type, step, now, value: value, detail: detail));

  /// The cook used something else instead of an ingredient.
  void logSwap(String detail) => _log('ingredient_swapped', stepIndex, detail: detail);

  Stream<CookEvent> get events => _events.stream;
  bool get active => recipe != null && !finished;
  DateTime get now => _clock();
  RecipeStep? get step => recipe == null || recipe!.steps.isEmpty ? null : recipe!.steps[stepIndex];
  RecipeStep? get nextStep =>
      recipe == null || stepIndex + 1 >= recipe!.steps.length ? null : recipe!.steps[stepIndex + 1];
  bool get isLastStep => recipe != null && stepIndex >= recipe!.steps.length - 1;
  StepTimer? get currentTimer => timers[stepIndex];

  /// Timers still running on other steps (shown as chips).
  List<MapEntry<int, StepTimer>> get otherRunning => timers.entries
      .where((e) => e.key != stepIndex && (e.value.status == TimerStatus.running || e.value.status == TimerStatus.paused))
      .toList();

  void start(Recipe r, {required bool chef}) {
    if (queued?.id == r.id) queued = null;
    recipe = r;
    stepIndex = 0;
    chefMode = chef;
    finished = false;
    timers.clear();
    telemetry.clear();
    _pausedAt.clear();
    record = CookSessionRecord(
      id: '${r.id}-${now.millisecondsSinceEpoch}',
      recipeId: r.id,
      recipeTitle: r.title,
      countryId: r.countryId,
      startTime: now,
    );
    _enterStep();
  }

  /// Restores an in-progress session after the app was killed.
  Future<bool> restore(Future<Recipe?> Function(String id) load) async {
    final raw = _prefs.getString('cook_session');
    if (raw == null) return false;
    try {
      final j = jsonDecode(raw) as Map;
      final r = await load('${j['recipeId']}');
      if (r == null) return false;
      recipe = r;
      stepIndex = (j['step'] as num).toInt().clamp(0, r.steps.length - 1);
      chefMode = j['chef'] == true;
      record = CookSessionRecord.fromJson(j['record'] as Map);
      (j['timers'] as Map).forEach((k, v) => timers[int.parse('$k')] = StepTimer.fromJson(v as Map));
      _ensureTicker();
      notifyListeners();
      return true;
    } catch (_) {
      return false;
    }
  }

  void setChefMode(bool v) {
    chefMode = v;
    _save();
  }

  void goTo(int i) {
    if (recipe == null) return;
    final target = i.clamp(0, recipe!.steps.length - 1);
    if (target > stepIndex) {
      final t = timers[stepIndex];
      if (t != null && t.status != TimerStatus.done && t.progress(now) < 0.5) _log('step_skipped', stepIndex);
    }
    stepIndex = target;
    _enterStep();
  }

  void next() => goTo(stepIndex + 1);
  void back() => goTo(stepIndex - 1);

  void _enterStep() {
    final s = step;
    _log('step_started', stepIndex);
    // Smart timer: auto-start when the step has a time.
    if (s != null && s.timerSec > 0 && !timers.containsKey(stepIndex)) {
      timers[stepIndex] = StepTimer(s.timerSec);
      startTimer(stepIndex);
      return;
    }
    _save();
  }

  void startTimer(int i) {
    final t = timers[i] ??= StepTimer(recipe!.steps[i].timerSec);
    if (t.status == TimerStatus.paused) {
      final since = _pausedAt.remove(i);
      if (since != null) _log('step_paused', i, value: now.difference(since).inSeconds);
      t.endAt = now.add(Duration(milliseconds: t.pausedRemainingMs));
    } else if (t.status != TimerStatus.running) {
      t.endAt = now.add(Duration(seconds: t.durationSec));
      t.firedAlerts.clear();
    }
    t.status = TimerStatus.running;
    _ensureTicker();
    _save();
  }

  void pauseTimer(int i) {
    final t = timers[i];
    if (t == null || t.status != TimerStatus.running) return;
    t.pausedRemainingMs = t.remainingMs(now);
    t.status = TimerStatus.paused;
    _pausedAt[i] = now;
    _save();
  }

  void addTime(int i, int sec) {
    _log('timer_extended', i, value: sec);
    final t = timers[i] ??= StepTimer(0);
    if (t.status == TimerStatus.done || t.status == TimerStatus.idle) {
      t.durationSec = sec;
      t.status = TimerStatus.idle;
      startTimer(i);
      return;
    }
    t.durationSec += sec;
    if (t.status == TimerStatus.running) t.endAt = t.endAt!.add(Duration(seconds: sec));
    if (t.status == TimerStatus.paused) t.pausedRemainingMs += sec * 1000;
    _save();
  }

  void resetTimer(int i) {
    timers[i] = StepTimer(recipe!.steps[i].timerSec);
    _save();
  }

  void _ensureTicker() {
    _ticker ??= Timer.periodic(const Duration(milliseconds: 400), (_) => tick());
  }

  /// Checks alerts and completion. Public for tests.
  void tick() {
    final r = recipe;
    if (r == null) return;
    final n = now;
    var anyRunning = false;
    timers.forEach((i, t) {
      if (t.status != TimerStatus.running) return;
      final step = r.steps[i];
      final elapsed = t.elapsedSec(n);
      for (var a = 0; a < step.alerts.length; a++) {
        if (!t.firedAlerts.contains(a) && elapsed >= step.alerts[a].atSec) {
          t.firedAlerts.add(a);
          _events.add(AlertEvent(i, a));
          _save(notify: false);
        }
      }
      if (t.remainingMs(n) <= 0) {
        t.status = TimerStatus.done;
        _events.add(TimerDoneEvent(i));
        _save(notify: false);
      } else {
        anyRunning = true;
      }
    });
    if (!anyRunning) {
      _ticker?.cancel();
      _ticker = null;
    }
    notifyListeners();
  }

  void markVideoWatched() {
    record?.videoWatched = true;
    _save();
  }

  void addPhotoCheck(String verdict) {
    record?.photoChecks = [...?record?.photoChecks, verdict];
    _save();
  }

  /// Ends cooking; returns the record to rate.
  CookSessionRecord? finish() {
    finished = true;
    record?.endTime = now;
    // A pause still open when cooking ends counts too.
    _pausedAt.forEach((i, since) => _log('step_paused', i, value: now.difference(since).inSeconds));
    _pausedAt.clear();
    _ticker?.cancel();
    _ticker = null;
    _prefs.remove('cook_session');
    notifyListeners();
    return record;
  }

  void saveRemote(CookSessionRecord r, {Map<String, dynamic>? feedback}) {
    if (!FirebaseBootstrap.ready || uid == null) return;
    FirebaseFirestore.instance
        .collection('cook_sessions')
        .doc(r.id)
        .set({...r.toJson(), 'userId': uid, 'events': telemetry.map((e) => e.toJson()).toList(), 'feedback': ?feedback}).catchError((_) {});
  }

  void close() {
    recipe = null;
    finished = false;
    timers.clear();
    _ticker?.cancel();
    _ticker = null;
    _prefs.remove('cook_session');
    notifyListeners();
  }

  void _save({bool notify = true}) {
    if (recipe != null && !finished) {
      _prefs.setString(
          'cook_session',
          jsonEncode({
            'recipeId': recipe!.id,
            'step': stepIndex,
            'chef': chefMode,
            'record': record?.toJson(),
            'timers': timers.map((k, v) => MapEntry('$k', v.toJson())),
          }));
    }
    if (notify) notifyListeners();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _events.close();
    super.dispose();
  }
}
