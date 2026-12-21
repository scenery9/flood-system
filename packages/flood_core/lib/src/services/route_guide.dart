import 'dart:convert';
import 'dart:math' as math;

import '../models/risk_level.dart';
import '../models/route.dart';
import '../models/station_status.dart';
import '../util/geo.dart';
import 'settings_service.dart';

/// Same order as openrouteservice step type numbers 0-13, so the app can word steps in any language.
enum StepKind {
  left,
  right,
  sharpLeft,
  sharpRight,
  slightLeft,
  slightRight,
  straight,
  enterRoundabout,
  exitRoundabout,
  uTurn,
  arrive,
  depart,
  keepLeft,
  keepRight;

  static StepKind? fromOrs(int? type) =>
      (type == null || type < 0 || type >= values.length) ? null : values[type];
}

class SavedRoute {
  SavedRoute({required this.centreId, required this.savedAt, required this.plan});
  final String centreId;
  final DateTime savedAt;
  final RoutePlan plan;

  static const oldAfter = Duration(hours: 1);

  static const sameStartKm = 1.0;

  bool isOld(DateTime now) => now.difference(savedAt) > oldAfter;

  bool startsNear(GeoPoint user) => distanceKm(user, plan.from) <= sameStartKm;

  bool get canTranslate => plan.steps.every((s) => StepKind.fromOrs(s.type) != null);
}

/// Last routes to a few centres, kept for offline use. Damaged data is ignored.
class RouteCache {
  RouteCache(this.store, {this.keep = 3});
  final SettingsStore store;

  final int keep;

  Future<SavedRoute?> load(String centreId) async {
    try {
      final raw = (await store.load())[centreId];
      if (raw == null) return null;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return SavedRoute(
          centreId: centreId,
          savedAt: DateTime.parse(j['savedAt'] as String),
          plan: RoutePlan.fromJson(j['plan'] as Map<String, dynamic>));
    } catch (_) {
      return null;
    }
  }

  /// Failures are ignored, so a full phone cannot stop the live route
  Future<SavedRoute> save(String centreId, RoutePlan plan, DateTime at) async {
    final saved = SavedRoute(centreId: centreId, savedAt: at, plan: plan);
    try {
      final all = await store.load();
      all[centreId] = jsonEncode({'savedAt': at.toUtc().toIso8601String(), 'plan': plan.toJson()});
      DateTime when(String v) {
        try {
          return DateTime.parse((jsonDecode(v) as Map)['savedAt'] as String);
        } catch (_) {
          return DateTime.fromMillisecondsSinceEpoch(0);
        }
      }

      final newest = all.entries.toList()..sort((a, b) => when(b.value).compareTo(when(a.value)));
      await store.save({for (final e in newest.take(keep)) e.key: e.value});
    } catch (_) {}
    return saved;
  }
}

class RouteHazard {
  RouteHazard(this.status, this.distanceKm);
  final StationStatus status;

  final double distanceKm;
}

/// Stations at [minLevel] or above within [withinKm] of the route, worst first. Old readings are left out.
List<RouteHazard> routeHazards(RoutePlan plan, List<StationStatus> statuses,
    {double withinKm = 1.0, RiskLevel minLevel = RiskLevel.warning}) {
  final line = plan.path.length >= 2 ? plan.path : [plan.from, plan.to];
  final out = <RouteHazard>[];
  for (final s in statuses) {
    final at = s.station.location;
    if (at == null || !s.isActionable || !s.level!.isAtLeast(minLevel)) continue;
    final d = distanceToLineKm(at, line);
    if (d <= withinKm) out.add(RouteHazard(s, d));
  }
  out.sort((a, b) {
    final c = b.status.level!.index.compareTo(a.status.level!.index);
    return c != 0 ? c : a.distanceKm.compareTo(b.distanceKm);
  });
  return out;
}

/// Flat-map approximation, accurate to under 1% over a few km.
double distanceToLineKm(GeoPoint p, List<GeoPoint> line) {
  if (line.isEmpty) return double.infinity;
  if (line.length == 1) return distanceKm(p, line.first);
  const kmPerDeg = 111.32;
  final cosLat = math.cos(p.lat * math.pi / 180);
  (double, double) xy(GeoPoint q) => ((q.lon - p.lon) * kmPerDeg * cosLat, (q.lat - p.lat) * kmPerDeg);
  var best = double.infinity;
  for (var i = 0; i < line.length - 1; i++) {
    final (ax, ay) = xy(line[i]);
    final (bx, by) = xy(line[i + 1]);
    final dx = bx - ax, dy = by - ay;
    final len2 = dx * dx + dy * dy;
    final t = len2 == 0 ? 0.0 : ((-ax * dx - ay * dy) / len2).clamp(0.0, 1.0);
    final cx = ax + t * dx, cy = ay + t * dy;
    best = math.min(best, math.sqrt(cx * cx + cy * cy));
  }
  return best;
}

/// 0 when the user is not near the route yet
int currentStepIndex(RoutePlan plan, GeoPoint user, {double onRouteKm = 0.3}) {
  if (plan.steps.isEmpty || plan.path.isEmpty) return 0;
  var nearest = 0;
  var bestKm = double.infinity;
  for (var i = 0; i < plan.path.length; i++) {
    final d = distanceKm(user, plan.path[i]);
    if (d < bestKm) {
      bestKm = d;
      nearest = i;
    }
  }
  if (bestKm > onRouteKm) return 0;
  var step = 0;
  for (var i = 0; i < plan.steps.length; i++) {
    final w = plan.steps[i].wayPoint;
    if (w != null && w <= nearest) step = i;
  }
  return step;
}

/// Null for routes saved before step positions were kept
List<GeoPoint>? stepPath(RoutePlan plan, int i) {
  if (i < 0 || i >= plan.steps.length || plan.path.length < 2) return null;
  final start = plan.steps[i].wayPoint;
  if (start == null || start < 0 || start >= plan.path.length) return null;
  var end = plan.path.length - 1;
  for (var j = i + 1; j < plan.steps.length; j++) {
    final w = plan.steps[j].wayPoint;
    if (w != null) {
      end = w;
      break;
    }
  }
  if (end <= start) end = math.min(start + 1, plan.path.length - 1);
  if (end <= start) return null;
  return plan.path.sublist(start, end + 1);
}

/// Follows the phone until the user picks a step, then keeps their choice.
class StepFocus {
  StepFocus(this.count, {int start = 0}) : index = count == 0 ? 0 : start.clamp(0, count - 1);
  final int count;
  int index;

  bool manual = false;

  bool get atFirst => index <= 0;
  bool get atLast => index >= count - 1;

  bool follow(int gpsIndex) => manual ? false : _set(gpsIndex);

  bool next() => _choose(index + 1);
  bool back() => _choose(index - 1);
  bool select(int i) => _choose(i);

  bool _choose(int i) {
    if (count == 0 || i < 0 || i >= count) return false;
    manual = true;
    return _set(i);
  }

  bool _set(int i) {
    if (count == 0) return false;
    final n = i.clamp(0, count - 1);
    if (n == index) return false;
    index = n;
    return true;
  }
}
