import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/allergy.dart';
import '../services/allergy_checker.dart';
import '../services/cloud.dart';

/// The user's saved allergies (Profile > My Allergies). Guests may run one check
/// without saving anything.
class AllergyProvider extends ChangeNotifier {
  AllergyProvider(this._prefs) {
    _set = (_prefs.getStringList('allergy_set') ?? const []).map(Allergen.parse).whereType<Allergen>().toSet();
    _custom = _prefs.getStringList('allergy_custom') ?? const [];
    _severity = AllergySeverity.values.asNameMap()[_prefs.getString('allergy_severity')] ?? AllergySeverity.severe;
    _setup = _prefs.getBool('allergy_setup') ?? false;
  }

  final SharedPreferences _prefs;
  late Set<Allergen> _set;
  late List<String> _custom;
  late AllergySeverity _severity;
  late bool _setup;
  String? uid;

  bool get setupDone => _setup;
  AllergyProfile get profile => AllergyProfile(allergens: _set, custom: _custom, severity: _severity);
  bool get hasAllergies => _set.isNotEmpty || _custom.isNotEmpty;
  int get guestChecksUsed => _prefs.getInt('allergy_guest_used') ?? 0;

  void save(AllergyProfile p) {
    _set = {...p.allergens};
    _custom = [...p.custom];
    _severity = p.severity;
    _setup = true;
    _prefs.setStringList('allergy_set', _set.map((a) => a.name).toList());
    _prefs.setStringList('allergy_custom', _custom);
    _prefs.setString('allergy_severity', _severity.name);
    _prefs.setBool('allergy_setup', true);
    if (Cloud.uid case final id?) {
      Cloud.set('users', id, {
        'allergies': {'allergens': _set.map((a) => a.name).toList(), 'custom': _custom, 'severity': _severity.name},
      }, merge: true).catchError((_) {});
      Cloud.client
          .from('user_allergies')
          .upsert({'user_id': id, 'allergens': _set.map((a) => a.name).toList(), 'custom': _custom, 'severity': _severity.name, 'updated_at': Cloud.now()})
          .then((_) {}, onError: (_) {});
    }
    notifyListeners();
  }

  void markGuestCheck() {
    _prefs.setInt('allergy_guest_used', guestChecksUsed + 1);
    notifyListeners();
  }
}
