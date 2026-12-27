import '../data/table.dart';
import '../errors.dart';
import '../models/evacuation_point.dart';
import '../models/risk_level.dart';
import '../models/station_status.dart';
import '../models/staff.dart';
import '../util/geo.dart';
import 'access_control.dart';
import 'resource_service.dart';

class NearbyEvacuation {
  NearbyEvacuation(this.point, this.distanceKm);
  final EvacuationPoint point;
  final double distanceKm;
}

/// [filler] is the nearest of any status, shown when too few fit the group.
enum CentrePick { nearestSafest, nearest, safer, other, filler }

class EvacuationService {
  EvacuationService({required this.points, required this.newId});
  final Table<EvacuationPoint> points;
  final IdGenerator newId;

  /// Open centres with room for [space], nearest first by straight-line distance
  Future<List<NearbyEvacuation>> nearest(GeoPoint user,
      {int limit = 3, bool includeUnavailable = false, int space = 1}) async {
    final list = [
      for (final p in await points.all())
        if (includeUnavailable || (p.isOpen && p.capacity - p.taken >= space))
          NearbyEvacuation(p, distanceKm(user, p.location)),
    ]..sort((a, b) {
        final c = a.distanceKm.compareTo(b.distanceKm);
        return c != 0 ? c : a.point.name.compareTo(b.point.name);
      });
    return list.take(limit < 0 ? 0 : limit).toList();
  }

  /// Nearest and less-crowded-safer picks for a group that is never split. Same score as assign_family_centre.
  static ({NearbyEvacuation? best, NearbyEvacuation? safer, List<NearbyEvacuation> others}) recommend(
      List<NearbyEvacuation> list,
      {required int people, int others = 2, double maxKm = 150, double Function(EvacuationPoint)? hazard}) {
    final n = people < 1 ? 1 : people;
    bool crowded(NearbyEvacuation c) => (c.point.taken + n) / c.point.capacity > 0.9;
    int crowdFirst(NearbyEvacuation a, NearbyEvacuation b) => (crowded(a) ? 1 : 0) - (crowded(b) ? 1 : 0);
    double cost(NearbyEvacuation c) =>
        0.5 * (c.distanceKm / 50).clamp(0, 1) + 0.3 * (c.point.taken + n) / c.point.capacity + 0.2 * (hazard?.call(c.point) ?? 0);
    final fits = [
      for (final c in list)
        if (c.point.isOpen && c.point.locationChecked && c.point.capacity > 0 &&
            c.point.taken + n <= c.point.capacity && c.distanceKm <= maxKm)
          c,
    ]..sort((a, b) {
        final f = crowdFirst(a, b);
        return f != 0 ? f : a.distanceKm.compareTo(b.distanceKm);
      });
    if (fits.isEmpty) return (best: null, safer: null, others: const []);
    final best = fits.first;
    final scored = [...fits]..sort((a, b) {
        final f = crowdFirst(a, b);
        if (f != 0) return f;
        final c = cost(a).compareTo(cost(b));
        return c != 0 ? c : a.distanceKm.compareTo(b.distanceKm);
      });
    final safer = identical(scored.first, best) ? null : scored.first;
    return (
      best: best,
      safer: safer,
      others: [for (final c in fits) if (!identical(c, best) && !identical(c, safer)) c].take(others < 0 ? 0 : others).toList(),
    );
  }

  static const nearKm = 30.0;
  static const farKm = 150.0;

  /// Gaps are filled with the nearest centres of any status. [list] must be nearest first.
  static List<(NearbyEvacuation, CentrePick)> shortlist(List<NearbyEvacuation> list,
      {required int people, int count = 3, double Function(EvacuationPoint)? hazard}) {
    var r = recommend(list, people: people, others: count, maxKm: nearKm, hazard: hazard);
    if (r.best == null) r = recommend(list, people: people, others: count, maxKm: farKm, hazard: hazard);
    final picks = <(NearbyEvacuation, CentrePick)>[
      if (r.best != null) (r.best!, r.safer == null ? CentrePick.nearestSafest : CentrePick.nearest),
      if (r.safer != null) (r.safer!, CentrePick.safer),
      for (final o in r.others) (o, CentrePick.other),
    ];
    final reach = list.any((c) => c.distanceKm <= nearKm) ? nearKm : farKm;
    for (final c in list) {
      if (picks.length >= count) break;
      if (c.distanceKm <= reach && !picks.any((p) => identical(p.$1, c))) picks.add((c, CentrePick.filler));
    }
    return picks.take(count).toList();
  }

  /// Same as private.centre_hazard, 0 / 0.33 / 0.67 / 1 at the nearest gauge within 5 km
  static double riverHazard(GeoPoint at, Iterable<StationStatus> stations) {
    StationStatus? near;
    double nearKm = 5;
    for (final s in stations) {
      final loc = s.station.location;
      if (s.level == null || s.isStale || loc == null) continue;
      final d = distanceKm(at, loc);
      if (d <= nearKm) {
        near = s;
        nearKm = d;
      }
    }
    return switch (near?.level) {
      RiskLevel.danger => 1.0,
      RiskLevel.warning => 0.67,
      RiskLevel.alert => 0.33,
      _ => 0.0,
    };
  }

  Future<List<EvacuationPoint>> listAll() => points.all();

  String directionsUrl(GeoPoint to, {GeoPoint? from}) {
    final origin = from == null ? '' : '&origin=${from.lat},${from.lon}';
    return 'https://www.google.com/maps/dir/?api=1$origin&destination=${to.lat},${to.lon}&travelmode=driving';
  }

  Future<List<EvacuationPoint>> listForStaff(StaffSession? session) async {
    AccessControl.require(session, Permission.viewOperations);
    return (await points.all()).where(session!.coversCentre).toList();
  }

  /// A Coordinator's own district is used when [district] is left out
  Future<EvacuationPoint> add(
    StaffSession? session, {
    required String name,
    required GeoPoint location,
    required int capacity,
    String? resourcePointId,
    String? district,
  }) async {
    AccessControl.require(session, Permission.managePoints);
    final n = name.trim();
    if (n.isEmpty) throw ValidationException('Name is required');
    if (capacity <= 0) throw ValidationException('Capacity must be more than 0');
    final d = ResourceService.pickDistrict(session!, district);
    if ((await points.all()).any((p) => p.name.toLowerCase() == n.toLowerCase())) {
      throw ConflictException('An evacuation point with this name already exists');
    }
    final p = EvacuationPoint(
        id: newId(), name: n, location: location, capacity: capacity,
        resourcePointId: resourcePointId, district: d);
    await points.put(p.id, p);
    return p;
  }

  /// Refused while people are still recorded there
  Future<void> remove(StaffSession? session, String id) async {
    AccessControl.require(session, Permission.managePoints);
    final p = await _get(id);
    AccessControl.requireArea(session!.coversCentre(p));
    if (p.occupancy > 0) throw ConflictException('Centre still has ${p.occupancy} people recorded');
    await points.remove(id);
  }

  Future<EvacuationPoint> setOccupancy(StaffSession? session, String id, int occupancy) async {
    AccessControl.require(session, Permission.updateOccupancy);
    final p = await _get(id);
    AccessControl.requireArea(session!.coversCentre(p));
    if (occupancy < 0 || occupancy > p.capacity) {
      throw ValidationException('Occupancy must be between 0 and ${p.capacity}');
    }
    final updated = p.copyWith(occupancy: occupancy);
    await points.put(id, updated);
    return updated;
  }

  /// Adds or takes away people, so two staff counting at once both count
  Future<EvacuationPoint> changeOccupancy(StaffSession? session, String id, int delta) =>
      retryOnConflict(() async => setOccupancy(session, id, (await _get(id)).occupancy + delta));

  /// [estimated] is only for undoing back to a guessed number
  Future<EvacuationPoint> setCapacity(StaffSession? session, String id, int capacity, {bool estimated = false}) async {
    AccessControl.require(session, Permission.managePoints);
    final p = await _get(id);
    AccessControl.requireArea(session!.coversCentre(p));
    if (capacity <= 0) throw ValidationException('Capacity must be more than 0');
    if (capacity < p.occupancy) throw ValidationException('${p.occupancy} people are here now, so capacity cannot be lower than that');
    final updated = p.copyWith(capacity: capacity, capacityEstimated: estimated);
    await points.put(id, updated);
    return updated;
  }

  /// Staff looked at the map and placed the pin. [checked] is false only when undoing.
  Future<EvacuationPoint> setLocation(StaffSession? session, String id, GeoPoint location, {bool checked = true}) async {
    AccessControl.require(session, Permission.managePoints);
    final p = await _get(id);
    AccessControl.requireArea(session!.coversCentre(p));
    if (p.fromFile) throw ValidationException('The map pin of this centre is set in places/centres.csv');
    if (!validCoordinates(location.lat, location.lon)) throw ValidationException('This place is not on the map');
    final updated = p.copyWith(location: location, locationChecked: checked);
    await points.put(id, updated);
    return updated;
  }

  Future<EvacuationPoint> setOpen(StaffSession? session, String id, bool isOpen) async {
    AccessControl.require(session, Permission.updateOccupancy);
    final p = await _get(id);
    AccessControl.requireArea(session!.coversCentre(p));
    final updated = p.copyWith(isOpen: isOpen);
    await points.put(id, updated);
    return updated;
  }

  Future<EvacuationPoint> _get(String id) async =>
      await points.byId(id) ?? (throw NotFoundException('evacuation point', id));
}
