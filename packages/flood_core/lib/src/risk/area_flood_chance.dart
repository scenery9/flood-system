import 'dart:convert';
import 'dart:math' as math;

import '../models/station_status.dart';
import '../services/river_source.dart';
import '../util/geo.dart';

/// Counts from the logged JPS history (ml/flood_ml/history_chance.py, flood_history.json):
/// for each fill band and 3-hour trend, how many hours a river was below Danger and how
/// many of them reached it within 24 hours.
class FloodHistoryTable {
  FloodHistoryTable({
    required this.fillEdges,
    required this.trendM,
    required this.minHours,
    required this.from,
    required this.to,
    required this.all,
    required this.byStation,
  });

  factory FloodHistoryTable.fromJson(String text) {
    final m = jsonDecode(text) as Map<String, dynamic>;
    List<List<int>> rows(Object? v) => [
          for (final r in (v as List? ?? const [])) [for (final x in r as List) (x as num).toInt()]
        ];
    return FloodHistoryTable(
      fillEdges: [for (final e in m['fill_edges'] as List) (e as num).toDouble()],
      trendM: (m['trend_m'] as num).toDouble(),
      minHours: (m['min_hours'] as num).toInt(),
      from: '${m['from']}',
      to: '${m['to']}',
      all: rows((m['levels'] as Map)['danger']),
      byStation: {
        for (final e in ((m['by_station'] as Map?) ?? const {}).entries) '${e.key}': rows((e.value as Map)['danger']),
      },
    );
  }

  final List<double> fillEdges;
  final double trendM;
  final int minHours;
  final String from;
  final String to;

  /// Danger rows over all stations: per fill band [n, k, n_falling, k_falling, n_steady, k_steady, n_rising, k_rising].
  final List<List<int>> all;
  final Map<String, List<List<int>>> byStation;

  /// Chance [s] reaches Danger within 24 hours, from the first cell with at least [minHours]
  /// hours: this station's band and trend, its band, all stations' band and trend, all
  /// stations' band. [change3hM] (level now minus 3 hours ago) is optional. Null when the
  /// station has no JPS levels or reading, or no cell has enough hours.
  RiverDangerChance? dangerChance(StationStatus s, {double? change3hM}) {
    final t = s.station.thresholds;
    final level = s.riverLevel;
    if (t == null || level == null || s.isStale) return null;
    final fill = (level - t.normal) / (t.danger - t.normal);
    if (fill >= 1) return RiverDangerChance(gauge: s, atDanger: true);
    var band = 0;
    while (band < fillEdges.length && fill >= fillEdges[band]) {
      band++;
    }
    band = band.clamp(0, fillEdges.length - 1);
    final trendCol = change3hM == null
        ? null
        : change3hM > trendM
            ? 6
            : change3hM < -trendM
                ? 2
                : 4;
    final own = byStation[s.station.id];
    final tries = <(List<List<int>>?, int?, bool)>[(own, trendCol, true), (own, 0, true), (all, trendCol, false), (all, 0, false)];
    for (final (table, col, ownHistory) in tries) {
      if (table == null || col == null || band >= table.length) continue;
      final n = table[band][col], k = table[band][col + 1];
      if (n >= minHours) {
        return RiverDangerChance(gauge: s, chance: k / n, hours: n, ownHistory: ownHistory);
      }
    }
    return null;
  }
}

class RiverDangerChance {
  RiverDangerChance({required this.gauge, this.atDanger = false, this.chance, this.hours = 0, this.ownHistory = false, this.distanceKm});
  final StationStatus gauge;
  final bool atDanger;

  /// 0-1; null when [atDanger].
  final double? chance;

  /// Past hours the chance is counted from.
  final int hours;

  /// From this river's own history (else from all stations).
  final bool ownHistory;

  /// From the area; null for the area's own gauge.
  final double? distanceKm;

  double get score => atDanger ? 1 : chance ?? 0;

  RiverDangerChance at(double? km) =>
      RiverDangerChance(gauge: gauge, atDanger: atDanger, chance: chance, hours: hours, ownHistory: ownHistory, distanceKm: km);
}

/// "Chance of flooding near you": the river gauges within [maxKm] of the area, each with
/// its chance of reaching JPS Danger in 24 hours, the most likely first. [top] is the one
/// shown. Nearby rivers rise together in one storm, so the top river's chance is shown
/// rather than a combined one (which would assume they are independent).
class AreaFloodChance {
  AreaFloodChance({required this.rivers, required this.heavyRainNow, required this.from, required this.to});
  final List<RiverDangerChance> rivers;
  final bool heavyRainNow;
  final String from;
  final String to;
  RiverDangerChance get top => rivers.first;

  /// The river shown first: the area's own, else the nearest, so it matches the place the user saved.
  RiverDangerChance get nearest => rivers.reduce((a, b) => (b.distanceKm ?? 0) < (a.distanceKm ?? 0) ? b : a);

  /// A riskier river nearby, shown under the nearest; null when the nearest is the riskiest.
  RiverDangerChance? get higher => top.score > nearest.score ? top : null;
}

/// Null when no river gauge with JPS levels is near enough or none has enough history.
AreaFloodChance? areaFloodChance(
  StationStatus area,
  Iterable<StationStatus> all,
  FloodHistoryTable table, {
  double maxKm = 10,
  bool heavyRainNow = false,
  double? Function(String stationId)? change3hM,
}) {
  final here = area.station.location;
  final found = <String, RiverDangerChance>{};
  void add(StationStatus s, double? km) {
    if (!hasUsableRiver(s) || found.containsKey(s.station.id)) return;
    final c = table.dangerChance(s, change3hM: change3hM?.call(s.station.id));
    if (c != null) found[s.station.id] = c.at(km);
  }

  add(area, null);
  if (here != null) {
    for (final s in all) {
      final there = s.station.location;
      if (there == null || s.station.id == area.station.id) continue;
      final d = distanceKm(here, there);
      if (d <= maxKm) add(s, d);
    }
  }
  if (found.isEmpty) return null;
  final rivers = found.values.toList()
    ..sort((a, b) {
      final c = b.score.compareTo(a.score);
      return c != 0 ? c : (a.distanceKm ?? 0).compareTo(b.distanceKm ?? 0);
    });
  return AreaFloodChance(rivers: rivers, heavyRainNow: heavyRainNow, from: table.from, to: table.to);
}

/// A chance as the app writes it: "<1%", "4%", ">99%".
String percentText(double p) => p < 0.01 ? '<1%' : p > 0.99 ? '>99%' : '${math.max(1, (p * 100).round())}%';
