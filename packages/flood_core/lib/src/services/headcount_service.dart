import '../data/table.dart';
import '../errors.dart';
import '../models/evacuation_point.dart';
import '../models/headcount.dart';
import '../models/staff.dart';
import 'access_control.dart';

class HeadcountService {
  HeadcountService({
    required this.entries,
    required this.evacuationPoints,
    required this.newId,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;
  final Table<HeadcountEntry> entries;
  final Table<EvacuationPoint> evacuationPoints;
  final IdGenerator newId;
  final DateTime Function() _clock;

  static const int maxHousehold = 30;

  /// Submitting again replaces the earlier count
  Future<HeadcountEntry> submit({
    required String householdId,
    required int total,
    int babies = 0,
    int elderly = 0,
    int reducedMobility = 0,
    String? evacuationPointId,
  }) async {
    if (householdId.trim().isEmpty) throw ValidationException('Missing household id');
    if (total < 1 || total > maxHousehold) {
      throw ValidationException('Total people must be between 1 and $maxHousehold');
    }
    if (babies < 0 || elderly < 0 || reducedMobility < 0) {
      throw ValidationException('Numbers cannot be negative');
    }
    if (babies + elderly > total) {
      throw ValidationException('Babies and elderly cannot be more than the total');
    }
    if (reducedMobility > total) {
      throw ValidationException('People with reduced mobility cannot be more than the total');
    }
    if (evacuationPointId != null && await evacuationPoints.byId(evacuationPointId) == null) {
      throw NotFoundException('evacuation point', evacuationPointId);
    }
    final old = await mine(householdId);
    final entry = HeadcountEntry(
        id: old?.id ?? newId(), householdId: householdId, total: total, babies: babies,
        elderly: elderly, reducedMobility: reducedMobility,
        evacuationPointId: evacuationPointId, submittedAt: _clock(),
        // Only staff change a checked-in status
        status: old?.status == HeadcountStatus.arrived ? HeadcountStatus.arrived : HeadcountStatus.onTheWay,
        arrivedPeople: old?.status == HeadcountStatus.arrived ? old!.arrivedPeople : 0);
    await entries.put(entry.id, entry);
    return entry;
  }

  Future<HeadcountEntry?> mine(String householdId) async {
    for (final e in await entries.all()) {
      if (e.householdId == householdId) return e;
    }
    return null;
  }

  /// Only held places. Checked-in people are already in occupancy.
  Future<Map<String, int>> expectedByCentre() async {
    final now = _clock(), out = <String, int>{};
    for (final e in await entries.all()) {
      final c = e.evacuationPointId;
      if (c != null && e.isHeld(now)) out[c] = (out[c] ?? 0) + e.total;
    }
    return out;
  }

  Future<List<HeadcountEntry>> forCentre(StaffSession? session, String centreId) async {
    final centre = await _centreFor(session, Permission.viewOperations, centreId);
    final list = [
      for (final e in await entries.all())
        if (e.evacuationPointId == centre.id && e.status != HeadcountStatus.left) e,
    ]..sort((a, b) {
        final s = a.status.index.compareTo(b.status.index);
        return s != 0 ? s : b.submittedAt.compareTo(a.submittedAt);
      });
    return list;
  }

  /// [people] defaults to everyone registered. Calling again corrects the number.
  Future<HeadcountEntry> confirmArrived(StaffSession? session, String entryId, {int? people}) async {
    final e = await _entry(entryId);
    if (e.status == HeadcountStatus.left) throw ConflictException('This family has already left');
    final centre = await _centreFor(session, Permission.updateOccupancy, e.evacuationPointId);
    final n = people ?? e.total;
    if (n < 1 || n > maxHousehold) throw ValidationException('People who came must be between 1 and $maxHousehold');
    final here = e.status == HeadcountStatus.arrived ? e.arrivedPeople : 0;
    final occupancy = centre.occupancy - here + n;
    if (occupancy > centre.capacity) {
      throw ConflictException('Only ${centre.capacity - centre.occupancy + here} places left at ${centre.name}');
    }
    final updated = e.copyWith(status: HeadcountStatus.arrived, arrivedPeople: n);
    await entries.put(e.id, updated);
    await evacuationPoints.put(centre.id, centre.copyWith(occupancy: occupancy));
    return updated;
  }

  /// For a family still on the way, this means they are not coming
  Future<HeadcountEntry> confirmLeft(StaffSession? session, String entryId, {int? people}) async {
    final e = await _entry(entryId);
    final centre = await _centreFor(session, Permission.updateOccupancy, e.evacuationPointId);
    switch (e.status) {
      case HeadcountStatus.left:
        throw ConflictException('This family has already left');
      case HeadcountStatus.onTheWay:
        final updated = e.copyWith(status: HeadcountStatus.left);
        await entries.put(e.id, updated);
        return updated;
      case HeadcountStatus.arrived:
        final n = people ?? e.arrivedPeople;
        if (n < 1 || n > e.arrivedPeople) {
          throw ValidationException('People who left must be between 1 and ${e.arrivedPeople}');
        }
        final rest = e.arrivedPeople - n;
        final updated = e.copyWith(status: rest == 0 ? HeadcountStatus.left : HeadcountStatus.arrived, arrivedPeople: rest);
        await entries.put(e.id, updated);
        final occupancy = centre.occupancy - n;
        await evacuationPoints.put(centre.id, centre.copyWith(occupancy: occupancy < 0 ? 0 : occupancy));
        return updated;
    }
  }

  /// Undoes a check-in or check-out: the family goes back to [before], and the centre count moves by the same people
  Future<void> undoConfirm(StaffSession? session, HeadcountEntry before) async {
    final now = await _entry(before.id);
    final centre = await _centreFor(session, Permission.updateOccupancy, before.evacuationPointId);
    int here(HeadcountEntry e) => e.status == HeadcountStatus.arrived ? e.arrivedPeople : 0;
    final occupancy = centre.occupancy - here(now) + here(before);
    await entries.put(before.id, before);
    await evacuationPoints.put(centre.id, centre.copyWith(occupancy: occupancy < 0 ? 0 : occupancy));
  }

  Future<HeadcountEntry> _entry(String id) async => await entries.byId(id) ?? (throw NotFoundException('headcount', id));

  Future<EvacuationPoint> _centreFor(StaffSession? session, Permission p, String? centreId) async {
    AccessControl.require(session, p);
    final centre = centreId == null ? null : await evacuationPoints.byId(centreId);
    if (centre == null) throw NotFoundException('evacuation point', centreId ?? 'none');
    AccessControl.requireArea(session!.coversCentre(centre));
    return centre;
  }

  Future<void> withdraw(String householdId) async {
    final e = await mine(householdId);
    if (e != null) await entries.remove(e.id);
  }

  /// Plans for every family not marked as left. Households without a centre count for Super Admins only.
  Future<HeadcountSummary> summary(StaffSession? session) async {
    AccessControl.require(session, Permission.viewOperations);
    final centres = {for (final p in await evacuationPoints.all()) p.id: p};
    final names = {for (final p in centres.values) p.id: p.name};
    final admin = session!.account.role == StaffRole.superAdmin;
    final rows = <String?, HeadcountRow>{};
    final grand = HeadcountRow(null, 'Total');
    final now = _clock();
    for (final e in await entries.all()) {
      if (!e.countsForSupplies(now)) continue;
      final centre = centres[e.evacuationPointId];
      if (!admin && (centre == null || !session.coversCentre(centre))) continue;
      final key = e.evacuationPointId;
      final row = rows.putIfAbsent(
          key,
          () => HeadcountRow(
              key, key == null ? 'Not at a centre' : (names[key] ?? 'Removed centre')));
      for (final r in [row, grand]) {
        r.households += 1;
        r.total += e.planFor;
        r.checkedIn += e.checkedIn;
        r.babies += e.babies;
        r.elderly += e.elderly;
        r.reducedMobility += e.reducedMobility;
        r.padUsers += e.padUsers;
        if (e.paracetamol) r.paracetamol += 1;
      }
    }
    final list = rows.values.toList()..sort((a, b) => b.total.compareTo(a.total));
    return HeadcountSummary(list, grand);
  }
}
