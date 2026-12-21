import '../models/forecast.dart';
import '../models/risk_level.dart';
import '../models/station.dart';
import '../models/station_status.dart';

/// A JPS level with its height, so users never type a height.
class LevelChoice {
  const LevelChoice(this.level, this.metres);
  final RiskLevel level;
  final double metres;

  /// Warning is early enough to prepare and rare enough not to be noise
  bool get recommended => level == RiskLevel.warning;
}

/// Empty for stations without official thresholds.
List<LevelChoice> levelChoicesFor(Thresholds? t) => t == null
    ? const []
    : [
        LevelChoice(RiskLevel.alert, t.alert),
        LevelChoice(RiskLevel.warning, t.warning),
        LevelChoice(RiskLevel.danger, t.danger),
      ];

/// Null for a height that is not one of the station's levels
RiskLevel? levelAtHeight(Thresholds? t, double? metres) {
  if (t == null || metres == null) return null;
  for (final c in levelChoicesFor(t)) {
    if ((c.metres - metres).abs() < 0.005) return c.level;
  }
  return null;
}

/// [myLevel] is a river height the user set on the station page, saved area or not
enum AlertWhy { myLevel, saved, nearest, nearby }

class ActiveAlert {
  ActiveAlert({required this.status, required this.level, required this.why, this.forecast});
  final StationStatus status;

  final RiskLevel level;
  final AlertWhy why;

  final StationForecast? forecast;
}

class ActiveAlerts {
  ActiveAlerts({required this.now, required this.expected});

  final List<ActiveAlert> now;

  /// AI expects Warning or Danger within 3 hours. Not official warnings.
  final List<ActiveAlert> expected;

  bool get isEmpty => now.isEmpty && expected.isEmpty;

  /// Worst current alert at Warning or above
  ActiveAlert? get banner {
    for (final a in now) {
      if (a.level.isAtLeast(RiskLevel.warning)) return a;
    }
    return null;
  }
}

/// Saved areas, the nearest station and stations within [nearbyKm], fresh readings only. Each station once.
ActiveAlerts activeAlerts({
  required List<StationStatus> statuses,
  required Set<String> savedIds,
  String? nearestId,
  Map<String, StationForecast> forecasts = const {},
  RiskLevel minLevel = RiskLevel.alert,
  double nearbyKm = 10,
  Map<String, double> heights = const {},
}) {
  final floor = minLevel == RiskLevel.normal ? RiskLevel.alert : minLevel;
  final now = <ActiveAlert>[];
  final expected = <ActiveAlert>[];
  for (final s in statuses) {
    // Same rule as supabase/alerts.sql: at or above the height, fresh reading, any station
    final mine = heights[s.station.id];
    final river = s.riverLevel;
    if (mine != null && river != null && !s.isStale && river >= mine - 1e-9) {
      now.add(ActiveAlert(status: s, level: s.level ?? RiskLevel.alert, why: AlertWhy.myLevel, forecast: forecasts[s.station.id]));
      continue;
    }
    final AlertWhy why;
    if (savedIds.contains(s.station.id)) {
      why = AlertWhy.saved;
    } else if (s.station.id == nearestId) {
      why = AlertWhy.nearest;
    } else if (s.distanceKm != null && s.distanceKm! <= nearbyKm) {
      why = AlertWhy.nearby;
    } else {
      continue;
    }
    final f = forecasts[s.station.id];
    if (s.isActionable && s.level!.isAtLeast(floor)) {
      now.add(ActiveAlert(status: s, level: s.level!, why: why, forecast: f));
      continue;
    }
    // Expected when the forecast reaches Warning or above and is higher than now
    final p = f?.predictedRisk;
    final current = s.isActionable ? s.level! : RiskLevel.normal;
    if (p != null && p.isAtLeast(RiskLevel.warning) && p.isAtLeast(floor) && p.index > current.index) {
      expected.add(ActiveAlert(status: s, level: p, why: why, forecast: f));
    }
  }
  int order(ActiveAlert a, ActiveAlert b) {
    var c = b.level.index.compareTo(a.level.index);
    if (c != 0) return c;
    c = a.why.index.compareTo(b.why.index);
    if (c != 0) return c;
    c = (a.status.distanceKm ?? double.infinity).compareTo(b.status.distanceKm ?? double.infinity);
    return c != 0 ? c : a.status.station.name.compareTo(b.status.station.name);
  }

  return ActiveAlerts(now: now..sort(order), expected: expected..sort(order));
}

StationStatus? nearestStation(List<StationStatus> statuses, {bool riverOnly = false}) {
  StationStatus? best;
  for (final s in statuses) {
    if (s.distanceKm == null || s.isStale || s.reading == null) continue;
    if (riverOnly && (s.station.thresholds == null || s.riverLevel == null)) continue;
    if (best == null || s.distanceKm! < best.distanceKm!) best = s;
  }
  return best;
}
