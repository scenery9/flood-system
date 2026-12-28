import '../data/supabase_api.dart';
import '../models/risk_level.dart';
import '../util/geo.dart';

/// Settled when JKR marks it Completed, removes the notice, or 8 days after nearby rivers fall to Alert (Campo et al. 2026, doi:10.1029/2025RG000885).
class FloodEvent {
  FloodEvent({
    required this.id,
    required this.occurredAt,
    this.location,
    this.state,
    this.district,
    this.road,
    this.depthM,
    this.reports = 1,
    this.situation,
    this.roadStatus,
    this.lastListedAt,
    this.riversFellAt,
    this.settledAt,
    this.settledReason,
    this.rivers = const [],
  });

  /// Lowest JKR incident id of the spot
  final int id;
  final DateTime occurredAt;
  final GeoPoint? location;
  final String? state;
  final String? district;
  final String? road;

  final double? depthM;
  final int reports;

  final String? situation;

  final String? roadStatus;
  final DateTime? lastListedAt;

  /// Start of the 8-day wait
  final DateTime? riversFellAt;
  final DateTime? settledAt;
  final SettledReason? settledReason;

  final List<FloodEventRiver> rivers;

  static const settleAfter = Duration(days: 8);

  bool get ongoing => settledAt == null;

  DateTime? get settlesBy => riversFellAt?.add(settleAfter);

  RiskLevel? get peakLevel {
    RiskLevel? best;
    for (final r in rivers) {
      final l = r.peakLevel;
      if (l != null && (best == null || l.index > best.index)) best = l;
    }
    return best;
  }

  factory FloodEvent.fromRow(Map<String, dynamic> r) {
    double? n(Object? v) => v is num ? v.toDouble() : null;
    DateTime? t(Object? v) => v == null ? null : DateTime.tryParse('$v')?.toUtc();
    final lat = n(r['lat']), lon = n(r['lon']);
    final rivers = r['rivers'];
    return FloodEvent(
      id: (r['spot_id'] as num).toInt(),
      occurredAt: t(r['occurred_at']) ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      location: lat != null && lon != null ? GeoPoint(lat, lon) : null,
      state: r['state'] as String?,
      district: r['district'] as String?,
      road: r['route_name'] as String?,
      depthM: n(r['max_depth_m']),
      reports: (r['reports'] as num?)?.toInt() ?? 1,
      situation: r['situation'] as String?,
      roadStatus: r['road_status'] as String?,
      lastListedAt: t(r['last_listed_at']),
      riversFellAt: t(r['rivers_fell_at']),
      settledAt: t(r['settled_at']),
      settledReason: SettledReason.fromCode(r['settled_reason'] as String?),
      rivers: [
        if (rivers is List)
          for (final x in rivers)
            if (x is Map<String, dynamic>) FloodEventRiver.fromJson(x),
      ],
    );
  }
}

enum SettledReason {
  jkrCompleted('jkr_completed'),
  jkrRemoved('jkr_removed'),
  riversNormal('rivers_normal_8_days');

  const SettledReason(this.code);
  final String code;

  static SettledReason? fromCode(String? c) {
    for (final r in values) {
      if (r.code == c) return r;
    }
    return null;
  }
}

class FloodEventRiver {
  FloodEventRiver({
    required this.code,
    this.name,
    this.distanceKm,
    this.alertM,
    this.warningM,
    this.dangerM,
    this.peakM,
    this.latestM,
    this.latestAt,
  });

  final String code;
  final String? name;
  final double? distanceKm;
  final double? alertM;
  final double? warningM;
  final double? dangerM;

  final double? peakM;
  final double? latestM;
  final DateTime? latestAt;

  RiskLevel? get peakLevel => levelOf(peakM);
  RiskLevel? get latestLevel => levelOf(latestM);

  RiskLevel? levelOf(double? m) {
    if (m == null || alertM == null || warningM == null || dangerM == null) return null;
    if (m >= dangerM!) return RiskLevel.danger;
    if (m >= warningM!) return RiskLevel.warning;
    if (m >= alertM!) return RiskLevel.alert;
    return RiskLevel.normal;
  }

  factory FloodEventRiver.fromJson(Map<String, dynamic> j) {
    double? n(Object? v) => v is num ? v.toDouble() : null;
    return FloodEventRiver(
      code: '${j['station_code']}',
      name: j['station_name'] as String?,
      distanceKm: n(j['distance_km']),
      alertM: n(j['alert_m']),
      warningM: n(j['warning_m']),
      dangerM: n(j['danger_m']),
      peakM: n(j['peak_m']),
      latestM: n(j['latest_m']),
      latestAt: j['latest_at'] == null ? null : DateTime.tryParse('${j['latest_at']}')?.toUtc(),
    );
  }
}

abstract class FloodEventSource {
  Future<List<FloodEvent>> events();

  /// When the JKR list was last read in full, null when never
  Future<DateTime?> lastChecked();
}

class LiveFloodEventSource implements FloodEventSource {
  LiveFloodEventSource(this.api, {this.limit = 100});
  final SupabaseApi api;
  final int limit;

  @override
  Future<List<FloodEvent>> events() async {
    final rows = await api.select('jkr_flood_event', {'select': '*', 'order': 'occurred_at.desc', 'limit': '$limit'});
    return [for (final r in rows) FloodEvent.fromRow(r)];
  }

  @override
  Future<DateTime?> lastChecked() async {
    final rows = await api.select('jkr_run', {'select': 'ran_at', 'order': 'ran_at.desc', 'limit': '1'});
    return rows.isEmpty ? null : DateTime.tryParse('${rows.first['ran_at']}')?.toUtc();
  }
}

class SampleFloodEventSource implements FloodEventSource {
  SampleFloodEventSource({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;
  final DateTime Function() _clock;

  @override
  Future<DateTime?> lastChecked() async => _clock().toUtc();

  @override
  Future<List<FloodEvent>> events() async {
    final now = _clock().toUtc();
    FloodEventRiver river(String code, String name, double km, double peak, double latest) => FloodEventRiver(
        code: code, name: name, distanceKm: km, alertM: 3.3, warningM: 3.8, dangerM: 4.2, peakM: peak, latestM: latest, latestAt: now);
    return [
      FloodEvent(
        id: 1,
        occurredAt: now.subtract(const Duration(days: 2)),
        location: GeoPoint(2.8143, 101.6533),
        state: 'Selangor',
        district: 'Kuala Langat',
        road: 'JALAN 2 RTB',
        depthM: 0.3,
        situation: 'Water Receding',
        roadStatus: 'The road is open to heavy vehicles only',
        riversFellAt: now.subtract(const Duration(days: 1)),
        rivers: [river('SAMPLE1', 'Sungai Langat (sample)', 1.3, 4.4, 3.5)],
      ),
      FloodEvent(
        id: 2,
        occurredAt: now.subtract(const Duration(days: 12)),
        location: GeoPoint(3.0449, 101.4456),
        state: 'Selangor',
        district: 'Klang',
        road: 'JALAN KAPAR',
        depthM: 0.5,
        situation: 'Water Receding',
        riversFellAt: now.subtract(const Duration(days: 10)),
        settledAt: now.subtract(const Duration(days: 2)),
        settledReason: SettledReason.riversNormal,
        rivers: [river('SAMPLE2', 'Sungai Klang (sample)', 2.0, 3.9, 2.9)],
      ),
    ];
  }
}
