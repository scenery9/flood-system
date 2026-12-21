import '../util/geo.dart';
import 'settings_service.dart';

enum LocationStart {
  useGps,

  /// A place the user picked on the map, so GPS is not used
  useChosen,

  /// Agreed before but the phone no longer allows it, so show only the phone's pop-up
  askPhone,

  /// Never decided, so explain first
  explainFirst,

  /// Saved areas still work
  dontUse,
}

class LocationChoice {
  const LocationChoice({this.automatic, this.dontAsk = false, this.blocked = false, this.chosen, this.useChosen = false});

  /// Null means not decided yet
  final bool? automatic;

  final bool dontAsk;

  /// Android cannot tell this apart from "not asked", so it is remembered here
  final bool blocked;

  /// Kept after switching back to GPS, so it is one tap to use it again
  final GeoPoint? chosen;
  final bool useChosen;

  bool get usesChosen => useChosen && chosen != null;
}

/// Explain once, ask the phone only after the user agrees, never nag after "Don't ask again".
class LocationConsentService {
  LocationConsentService(this.store);

  /// Shared with other flags, so every save keeps the other keys
  final SettingsStore store;

  static const _auto = 'locAuto', _dontAsk = 'locDontAsk', _blocked = 'locBlocked';
  static const _chosen = 'locChosen', _useChosen = 'locUseChosen';

  Future<LocationChoice> load() async {
    final m = await store.load();
    final a = m[_auto];
    return LocationChoice(
        automatic: a == 'true' ? true : (a == 'false' ? false : null),
        dontAsk: m[_dontAsk] == 'true',
        blocked: m[_blocked] == 'true',
        chosen: _point(m[_chosen]),
        useChosen: m[_useChosen] == 'true');
  }

  /// Null for a missing or damaged value
  static GeoPoint? _point(String? v) {
    final parts = v?.split(',');
    if (parts == null || parts.length != 2) return null;
    try {
      return GeoPoint(double.parse(parts[0]), double.parse(parts[1]));
    } catch (_) {
      return null;
    }
  }

  Future<void> _put(Map<String, String?> changes) async {
    final m = await store.load();
    for (final e in changes.entries) {
      if (e.value == null) {
        m.remove(e.key);
      } else {
        m[e.key] = e.value!;
      }
    }
    await store.save(m);
  }

  /// [allowed] is checked without showing a pop-up
  static LocationStart atLaunch(LocationChoice c, {required bool allowed}) {
    if (c.usesChosen) return LocationStart.useChosen;
    if (c.automatic == false) return LocationStart.dontUse;
    if (allowed) return LocationStart.useGps;
    if (c.automatic == true) return LocationStart.askPhone;
    if (c.blocked || c.dontAsk) return LocationStart.dontUse;
    return LocationStart.explainFirst;
  }

  /// "Only this time" counts as wanting location from now on
  Future<void> phoneAnswered({required bool allowed, required bool blocked}) async {
    if (allowed) {
      await _put({_auto: 'true', _dontAsk: null, _blocked: null});
    } else if (blocked) {
      await _put({_blocked: 'true'});
    }
  }

  Future<void> notNow({required bool dontAskAgain}) async {
    if (dontAskAgain) await _put({_dontAsk: 'true'});
  }

  /// Turning GPS on or off also stops using the chosen place
  Future<void> setAutomatic(bool on) =>
      _put(on ? {_auto: 'true', _dontAsk: null, _useChosen: null} : {_auto: 'false', _useChosen: null});

  Future<void> choosePlace(GeoPoint p) => _put({_chosen: '${p.lat},${p.lon}', _useChosen: 'true'});
}
