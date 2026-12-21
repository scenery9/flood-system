import '../models/station.dart';
import '../models/station_reading.dart';
import '../util/geo.dart';
import 'station_repository.dart';
import 'supabase_api.dart';

/// Latest JPS readings from jps_latest_snapshot, else jps_latest. One download serves stations and readings for [maxAge].
class LiveStationRepository implements StationRepository {
  LiveStationRepository(this.api, {DateTime Function()? clock, this.maxAge = const Duration(seconds: 60)})
      : _clock = clock ?? DateTime.now;
  final SupabaseApi api;
  final Duration maxAge;
  final DateTime Function() _clock;

  ({DateTime at, List<Station> stations, Map<String, StationReading> readings})? _cache;
  Future<void>? _loading;

  @override
  Future<List<Station>> getStations() async => (await _load()).stations;

  @override
  Future<Map<String, StationReading>> getLatestReadings() async => (await _load()).readings;

  void clearCache() => _cache = null;

  Future<({DateTime at, List<Station> stations, Map<String, StationReading> readings})> _load() async {
    final c = _cache;
    if (c != null && _clock().difference(c.at) < maxAge) return c;
    await (_loading ??= _download().whenComplete(() => _loading = null));
    return _cache!;
  }

  Future<void> _download() async {
    // '*' works before and after places.sql adds "state"
    const q = {'select': '*', 'order': 'name'};
    List<Map<String, dynamic>> rows;
    try {
      // Saved copy from latest_snapshot.sql, always fast
      rows = await api.select('jps_latest_snapshot', q);
    } on SupabaseException catch (e) {
      if (e.status != 404) rethrow;
      try {
        rows = await api.select('jps_latest', q);
      } on SupabaseException catch (e) {
        // A cold database can pass the 3-second limit once, then answers fast
        if (e.status != 500) rethrow;
        rows = await api.select('jps_latest', q);
      }
    }
    final stations = <Station>[];
    final readings = <String, StationReading>{};
    for (final r in rows) {
      final s = stationFromRow(r);
      if (s == null) continue;
      stations.add(s);
      final reading = readingFromRow(r);
      if (reading != null) readings[s.id] = reading;
    }
    _cache = (at: _clock(), stations: stations, readings: readings);
  }

  static Station? stationFromRow(Map<String, dynamic> r) {
    final code = '${r['station_code'] ?? ''}'.trim();
    if (code.isEmpty) return null;
    final lat = _num(r['lat']), lon = _num(r['lon']);
    return Station(
      id: code,
      name: '${r['name'] ?? code}',
      district: '${r['district'] ?? ''}',
      state: _state(r['state']),
      location: (lat != null && lon != null && validCoordinates(lat, lon) && !(lat == 0 && lon == 0))
          ? GeoPoint(lat, lon)
          : null,
      thresholds: _thresholds(r),
    );
  }

  /// A problem seen after the last good river reading comes with it, an older one is ignored
  static StationReading? readingFromRow(Map<String, dynamic> r) {
    final code = '${r['station_code'] ?? ''}'.trim();
    final levelAt = DateTime.tryParse('${r['level_at'] ?? ''}');
    final rainAt = DateTime.tryParse('${r['rain_at'] ?? ''}');
    final level = _num(r['level_m']), rain = _num(r['hourly_mm']);
    final hasLevel = levelAt != null && level != null;
    final hasRain = rainAt != null && rain != null;
    var problem = ReadingProblem.parse(r['wl_problem']);
    final problemAt = DateTime.tryParse('${r['wl_problem_at'] ?? ''}')?.toUtc();
    if (problem != null && (problemAt == null || (hasLevel && !problemAt.isAfter(levelAt.toUtc())))) {
      problem = null; // a good reading came after it
    }
    if (code.isEmpty || (!hasLevel && !hasRain && problem == null)) return null;
    return StationReading.fromRaw(
      stationId: code,
      time: (hasLevel ? levelAt : (hasRain ? rainAt : problemAt))!.toUtc(),
      riverLevel: hasLevel ? level : null,
      rainfall: hasRain ? rain : null,
      rainfallTime: hasRain ? rainAt.toUtc() : null,
      problem: problem,
      problemAt: problem == null ? null : problemAt,
      levelSpell: _spell(r['level_since'], r['level_since_at_least']),
      rainSpell: _spell(r['rain_since'], r['rain_since_at_least'], mm: _num(r['rain_spell_mm'])),
      lastRainAt: DateTime.tryParse('${r['last_rain_at'] ?? ''}')?.toUtc(),
    );
  }

  /// Null before durations.sql is run, so older databases still load
  static Spell? _spell(Object? since, Object? atLeast, {double? mm}) {
    final t = DateTime.tryParse('${since ?? ''}')?.toUtc();
    return t == null ? null : Spell(since: t, atLeast: atLeast == true, mm: mm);
  }

  /// Levels that do not rise mean no thresholds, rather than a guess
  static Thresholds? _thresholds(Map<String, dynamic> r) {
    final n = _num(r['wl_normal']), a = _num(r['wl_alert']), w = _num(r['wl_warning']), d = _num(r['wl_danger']);
    if (n == null || a == null || w == null || d == null) return null;
    if (!(n < a && a < w && w < d)) return null;
    return Thresholds(normal: n, alert: a, warning: w, danger: d);
  }

  /// Rows logged before Melaka was added have no state
  static String _state(Object? v) {
    final s = '${v ?? ''}'.trim();
    return s.isEmpty ? 'Selangor' : s;
  }

  static double? _num(Object? v) {
    final d = v is num ? v.toDouble() : double.tryParse('${v ?? ''}');
    return (d == null || !d.isFinite) ? null : d;
  }
}
