import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Offline queue for dish requests / video suggestions. Sent to the online inbox when
/// the backend is reachable (see HybridContentRepository).
class RequestStore {
  static const _kReq = 'pending_requested_dishes';
  static const _kVid = 'pending_suggested_videos';
  static const _kSub = 'pending_submitted_recipes';

  Future<List<Map<String, dynamic>>> _get(String k) async {
    final p = await SharedPreferences.getInstance();
    return (jsonDecode(p.getString(k) ?? '[]') as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<void> _set(String k, List<Map<String, dynamic>> v) async =>
      (await SharedPreferences.getInstance()).setString(k, jsonEncode(v));

  Future<void> addRequest({required String dishName, required String countryId, required String type}) async {
    final l = await _get(_kReq);
    l.add({'dishName': dishName, 'countryId': countryId, 'type': type, 'at': DateTime.now().toIso8601String()});
    await _set(_kReq, l);
  }

  Future<void> addVideoSuggestion({required String recipeId, required String youtubeUrl}) async {
    final l = await _get(_kVid);
    l.add({'recipeId': recipeId, 'youtubeUrl': youtubeUrl, 'at': DateTime.now().toIso8601String()});
    await _set(_kVid, l);
  }

  Future<void> addSubmission(Map<String, dynamic> m) async {
    final l = await _get(_kSub);
    l.add({...m, 'at': DateTime.now().toIso8601String()});
    await _set(_kSub, l);
  }

  Future<List<Map<String, dynamic>>> pendingSubmissions() => _get(_kSub);
  Future<List<Map<String, dynamic>>> pendingRequests() => _get(_kReq);
  Future<List<Map<String, dynamic>>> pendingVideos() => _get(_kVid);
  Future<void> clear() async {
    await _set(_kReq, []);
    await _set(_kVid, []);
    await _set(_kSub, []);
  }
}
