import 'dart:convert';
import 'dart:math' as math;

import '../models/station_status.dart';
import '../services/river_source.dart';
import '../util/geo.dart';

/// Counts from logged history (flood_history.json) per fill band and 3-hour trend.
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

  /// Per fill band [n, k, n_falling, k_falling, n_steady, k_steady, n_rising, k_rising]
  final List<List<int>> all;
  final Map<String, List<List<int>>> byStation;

  /// From the first cell with at least [minHours] hours, station first, then all stations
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
  RiverDangerChance(
      {required this.gauge, this.atDanger = false, this.chance, this.hours = 0, this.ownHistory = false, this.distanceKm,
      this.hoursAhead = 24, this.fromModel = false});
  final StationStatus gauge;
  final bool atDanger;

  final double? chance;

  final int hours;

  final bool ownHistory;

  /// Null for the area's own gauge
  final double? distanceKm;

  final int hoursAhead;

  /// From the AI 3-hour Danger chance, not the history table
  final bool fromModel;

  double get score => atDanger ? 1 : chance ?? 0;

  RiverDangerChance at(double? km) => RiverDangerChance(
      gauge: gauge, atDanger: atDanger, chance: chance, hours: hours, ownHistory: ownHistory, distanceKm: km,
      hoursAhead: hoursAhead, fromModel: fromModel);
}

/// Shows the top river's chance, because nearby rivers rise together in one storm.
class AreaFloodChance {
  AreaFloodChance({required this.rivers, required this.heavyRainNow, required this.from, required this.to});
  final List<RiverDangerChance> rivers;
  final bool heavyRainNow;
  final String from;
  final String to;
  RiverDangerChance get top => rivers.first;

  /// The area's own river, else the nearest
  RiverDangerChance get nearest => rivers.reduce((a, b) => (b.distanceKm ?? 0) < (a.distanceKm ?? 0) ? b : a);

  /// Null when the nearest is the riskiest
  RiverDangerChance? get higher => top.score > nearest.score ? top : null;
}

/// Uses AI 3-hour chances when any nearby gauge has one, so one block never mixes 3 and 24 hours.
AreaFloodChance? areaFloodChance(
  StationStatus area,
  Iterable<StationStatus> all,
  FloodHistoryTable? table, {
  double maxKm = 10,
  bool heavyRainNow = false,
  double? Function(String stationId)? change3hM,
  RiverDangerChance? Function(StationStatus s)? modelChance,
}) {
  final here = area.station.location;
  final near = <(StationStatus, double?)>[(area, null)];
  if (here != null) {
    for (final s in all) {
      final there = s.station.location;
      if (there == null || s.station.id == area.station.id) continue;
      final d = distanceKm(here, there);
      if (d <= maxKm) near.add((s, d));
    }
  }
  Map<String, RiverDangerChance> collect(RiverDangerChance? Function(StationStatus s) chanceOf) {
    final found = <String, RiverDangerChance>{};
    for (final (s, km) in near) {
      if (!hasUsableRiver(s) || found.containsKey(s.station.id)) continue;
      final c = chanceOf(s);
      if (c != null) found[s.station.id] = c.at(km);
    }
    return found;
  }

  // Never hide a river already at Danger
  RiverDangerChance? atDangerNow(StationStatus s) {
    final t = s.station.thresholds, lv = s.riverLevel;
    return t != null && lv != null && !s.isStale && lv >= t.danger ? RiverDangerChance(gauge: s, atDanger: true, hoursAhead: 3) : null;
  }

  var found = modelChance == null ? <String, RiverDangerChance>{} : collect(modelChance);
  if (found.isNotEmpty) found = collect((s) => modelChance!(s) ?? atDangerNow(s));
  if (found.isEmpty && table != null) {
    found = collect((s) => table.dangerChance(s, change3hM: change3hM?.call(s.station.id)));
  }
  if (found.isEmpty && modelChance != null) found = collect(atDangerNow);
  if (found.isEmpty) return null;
  final rivers = found.values.toList()
    ..sort((a, b) {
      final c = b.score.compareTo(a.score);
      return c != 0 ? c : (a.distanceKm ?? 0).compareTo(b.distanceKm ?? 0);
    });
  return AreaFloodChance(rivers: rivers, heavyRainNow: heavyRainNow, from: table?.from ?? '', to: table?.to ?? '');
}

String percentText(double p) => p < 0.01 ? '<1%' : p > 0.99 ? '>99%' : '${math.max(1, (p * 100).round())}%';
