import '../models/station_status.dart';
import '../util/geo.dart';

/// The area's own river gauge, or the nearest usable one when it has none.
class RiverSource {
  RiverSource({required this.gauge, this.distanceKm});

  final StationStatus gauge;

  /// Null for the area's own gauge
  final double? distanceKm;

  bool get isOwnGauge => distanceKm == null;
}

bool hasUsableRiver(StationStatus s) =>
    s.station.thresholds != null && s.riverLevel != null && s.level != null && !s.isStale;

RiverSource? riverSourceFor(StationStatus station, Iterable<StationStatus> all, {double maxKm = 10}) {
  if (hasUsableRiver(station)) return RiverSource(gauge: station);
  final here = station.station.location;
  if (here == null) return null;
  RiverSource? best;
  for (final s in all) {
    if (s.station.id == station.station.id || !hasUsableRiver(s)) continue;
    final there = s.station.location;
    if (there == null) continue;
    final d = distanceKm(here, there);
    if (d > maxKm) continue;
    if (best == null || d < best.distanceKm!) best = RiverSource(gauge: s, distanceKm: d);
  }
  return best;
}
