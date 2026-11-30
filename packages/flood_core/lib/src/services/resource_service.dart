import '../data/table.dart';
import '../errors.dart';
import '../models/district.dart';
import '../models/evacuation_point.dart';
import '../models/relief_supplies.dart';
import '../models/resources.dart';
import '../models/staff.dart';
import '../util/geo.dart';
import 'access_control.dart';

/// Staff: resource points, stock, catalogue mapping, expiry and supply alerts.
/// Every list only contains what is inside the staff member's area
/// (see [StaffSession.coversResourcePoint]); changes outside it are refused.
class ResourceService {
  ResourceService({
    required this.points,
    required this.items,
    required this.catalogue,
    required this.evacuationPoints,
    required this.newId,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;
  final Table<ResourcePoint> points;
  final Table<InventoryItem> items;
  final Table<CatalogueUnit> catalogue;
  final Table<EvacuationPoint> evacuationPoints;
  final IdGenerator newId;
  final DateTime Function() _clock;

  // ---------- resource points ----------

  Future<List<ResourcePoint>> listPoints(StaffSession? session) async {
    AccessControl.require(session, Permission.viewOperations);
    return (await points.all()).where(session!.coversResourcePoint).toList();
  }

  /// [district] may be left out by a Coordinator (their own district is used).
  Future<ResourcePoint> addPoint(StaffSession? session,
      {required String name, required GeoPoint location, String? district}) async {
    AccessControl.require(session, Permission.managePoints);
    final n = name.trim();
    if (n.isEmpty) throw ValidationException('Name is required');
    final d = pickDistrict(session!, district);
    if ((await points.all()).any((p) => p.name.toLowerCase() == n.toLowerCase())) {
      throw ConflictException('A resource point with this name already exists');
    }
    final p = ResourcePoint(id: newId(), name: n, location: location, district: d);
    await points.put(p.id, p);
    return p;
  }

  /// Deletes a resource point. Refused while it holds stock or supplies a centre.
  Future<void> removePoint(StaffSession? session, String id) async {
    AccessControl.require(session, Permission.managePoints);
    AccessControl.requireArea(session!.coversResourcePoint(await _point(id)));
    if ((await items.all()).any((i) => i.resourcePointId == id)) {
      throw ConflictException('Resource point still has stock items');
    }
    if ((await evacuationPoints.all()).any((e) => e.resourcePointId == id)) {
      throw ConflictException('Resource point still supplies an evacuation point');
    }
    await points.remove(id);
  }

  // ---------- stock ----------

  Future<List<InventoryItem>> listItems(StaffSession? session, {String? resourcePointId}) async {
    AccessControl.require(session, Permission.viewOperations);
    final mine = {for (final p in await listPoints(session)) p.id};
    return (await items.all())
        .where((i) => mine.contains(i.resourcePointId))
        .where((i) => resourcePointId == null || i.resourcePointId == resourcePointId)
        .toList();
  }

  Future<InventoryItem> addItem(
    StaffSession? session, {
    required String resourcePointId,
    required String name,
    required double quantity,
    DateTime? expiryDate,
    String? supplyId,
  }) async {
    AccessControl.require(session, Permission.updateStock);
    AccessControl.requireArea(session!.coversResourcePoint(await _point(resourcePointId)));
    if (name.trim().isEmpty) throw ValidationException('Item name is required');
    if (supplyId != null && ReliefSupplies.byId(supplyId) == null) throw ValidationException('Unknown supply: $supplyId');
    _checkQuantity(quantity);
    final i = InventoryItem(
        id: newId(), resourcePointId: resourcePointId, name: name.trim(),
        quantity: quantity, expiryDate: expiryDate, supplyId: supplyId);
    await items.put(i.id, i);
    return i;
  }

  /// Stock received (+) or given out (-). Refuses to go below zero.
  Future<InventoryItem> changeQuantity(StaffSession? session, String itemId, double delta) async {
    AccessControl.require(session, Permission.updateStock);
    final item = await _item(itemId);
    await _requireItemArea(session!, item);
    if (delta.isNaN || delta.isInfinite) throw ValidationException('Amount is not a number');
    if (item.quantity + delta < 0) throw ValidationException('Only ${_fmt(item.quantity)} left');
    final updated = item.copyWith(quantity: item.quantity + delta);
    await items.put(itemId, updated);
    return updated;
  }

  /// Moves [quantity] of a stock line to another resource point in the
  /// caller's area. Joins a matching line there (same name, supply and
  /// expiry date), otherwise starts a new one. Returns the line it landed in.
  Future<InventoryItem> transfer(StaffSession? session, String itemId, String toPointId, double quantity) async {
    AccessControl.require(session, Permission.updateStock);
    final item = await _item(itemId);
    await _requireItemArea(session!, item);
    AccessControl.requireArea(session.coversResourcePoint(await _point(toPointId)));
    if (toPointId == item.resourcePointId) throw ValidationException('Choose another resource point');
    if (quantity.isNaN || quantity <= 0) throw ValidationException('Amount must be more than 0');
    if (quantity > item.quantity) throw ValidationException('Only ${_fmt(item.quantity)} left');
    await items.put(itemId, item.copyWith(quantity: item.quantity - quantity));
    InventoryItem? match;
    for (final i in await items.all()) {
      if (i.resourcePointId == toPointId && i.name.toLowerCase() == item.name.toLowerCase() &&
          i.supplyId == item.supplyId && i.expiryDate == item.expiryDate) {
        match = i;
        break;
      }
    }
    final landed = match == null
        ? InventoryItem(
            id: newId(), resourcePointId: toPointId, name: item.name, quantity: quantity,
            catalogueUnitId: item.catalogueUnitId, expiryDate: item.expiryDate, supplyId: item.supplyId)
        : match.copyWith(quantity: match.quantity + quantity);
    await items.put(landed.id, landed);
    return landed;
  }

  /// Standard supplies at one resource point: needed for the people at the
  /// open centres it supplies over [days] days vs usable stock (not expired).
  /// [babies], [elderly], [reducedMobility], [padUsers] and [registered]
  /// (people in those head counts) come from the families who registered.
  /// Food for the other [plan] has no target (stock only).
  Future<List<SupplyLine>> supplyCheck(StaffSession? session, String resourcePointId,
      {int days = 3,
      int babies = 0,
      int elderly = 0,
      int reducedMobility = 0,
      int padUsers = 0,
      int registered = 0,
      int paracetamolFamilies = 0,
      FoodPlan plan = FoodPlan.cook}) async {
    AccessControl.require(session, Permission.viewOperations);
    AccessControl.requireArea(session!.coversResourcePoint(await _point(resourcePointId)));
    final now = _clock();
    final people = (await evacuationPoints.all())
        .where((e) => e.resourcePointId == resourcePointId && e.isOpen)
        .fold<int>(0, (sum, e) => sum + e.occupancy);
    // People who did not register count as half needing pads.
    final unregistered = (people - registered).clamp(0, people);
    final stock = (await items.all()).where((i) => i.resourcePointId == resourcePointId && !i.isExpiredAt(now));
    double? need(ReliefSupply s) {
      if (s.amount == null || (s.plan != null && s.plan != plan)) return null;
      final n = switch (s.per!) {
        SupplyPer.personDay => people * days,
        SupplyPer.person => people,
        SupplyPer.padUser => padUsers + unregistered / 2,
        SupplyPer.elderlyDay => elderly * days,
        SupplyPer.babyDay => babies * days,
        SupplyPer.family => paracetamolFamilies,
        SupplyPer.mobility => reducedMobility,
      };
      return (s.amount! * n).ceilToDouble();
    }

    return [
      for (final s in ReliefSupplies.all)
        SupplyLine(s, need(s), stock.where((i) => i.supplyId == s.id).fold<double>(0, (sum, i) => sum + i.quantity)),
    ];
  }

  static String _fmt(double q) => q == q.roundToDouble() ? q.toStringAsFixed(0) : q.toStringAsFixed(1);

  Future<InventoryItem> setQuantity(StaffSession? session, String itemId, double quantity) async {
    AccessControl.require(session, Permission.updateStock);
    _checkQuantity(quantity);
    final item = await _item(itemId);
    await _requireItemArea(session!, item);
    final updated = item.copyWith(quantity: quantity);
    await items.put(itemId, updated);
    return updated;
  }

  void _checkQuantity(double q) {
    if (q.isNaN || q.isInfinite || q < 0) throw ValidationException('Quantity cannot be negative');
  }

  // ---------- catalogue mapping ("Map Inventory") ----------

  Future<CatalogueUnit> addCatalogueUnit(
    StaffSession? session, {
    required String name,
    required String unit,
    required double dailyNeedPerPerson,
  }) async {
    AccessControl.require(session, Permission.mapInventory);
    if (name.trim().isEmpty || unit.trim().isEmpty) throw ValidationException('Name and unit are required');
    if (dailyNeedPerPerson.isNaN || dailyNeedPerPerson <= 0) {
      throw ValidationException('Daily need per person must be more than 0');
    }
    final c = CatalogueUnit(
        id: newId(), name: name.trim(), unit: unit.trim(), dailyNeedPerPerson: dailyNeedPerPerson);
    await catalogue.put(c.id, c);
    return c;
  }

  /// Links a stock item to a catalogue unit. Pass null to remove the link.
  Future<InventoryItem> mapItem(StaffSession? session, String itemId, String? catalogueUnitId) async {
    AccessControl.require(session, Permission.mapInventory);
    final item = await _item(itemId);
    await _requireItemArea(session!, item);
    if (catalogueUnitId != null && await catalogue.byId(catalogueUnitId) == null) {
      throw NotFoundException('catalogue unit', catalogueUnitId);
    }
    final updated = catalogueUnitId == null
        ? item.copyWith(clearMapping: true)
        : item.copyWith(catalogueUnitId: catalogueUnitId);
    await items.put(itemId, updated);
    return updated;
  }

  Future<List<InventoryItem>> unmappedItems(StaffSession? session) async =>
      (await listItems(session)).where((i) => i.catalogueUnitId == null).toList();

  // ---------- alerts ----------

  /// Stock that has expired or expires within [withinDays], soonest first.
  Future<List<InventoryItem>> expiringItems(StaffSession? session, {int withinDays = 30}) async {
    AccessControl.require(session, Permission.viewOperations);
    final limit = _clock().add(Duration(days: withinDays));
    return (await listItems(session))
        .where((i) => i.quantity > 0 && i.expiryDate != null && !i.expiryDate!.isAfter(limit))
        .toList()
      ..sort((a, b) => a.expiryDate!.compareTo(b.expiryDate!));
  }

  /// Supplies that will last fewer than [minDays] days, worst first.
  /// People served = occupancy of the open centres a resource point supplies.
  /// Expired and unmapped stock is not counted.
  Future<List<SupplyAlert>> supplyAlerts(StaffSession? session, {double minDays = 3}) async {
    AccessControl.require(session, Permission.viewOperations);
    final now = _clock();
    final allItems = await items.all();
    final units = await catalogue.all();
    final centres = await evacuationPoints.all();
    final alerts = <SupplyAlert>[];
    for (final p in await listPoints(session)) {
      final people = centres
          .where((e) => e.resourcePointId == p.id && e.isOpen)
          .fold<int>(0, (sum, e) => sum + e.occupancy);
      if (people == 0) continue;
      for (final u in units) {
        final qty = allItems
            .where((i) => i.resourcePointId == p.id && i.catalogueUnitId == u.id && !i.isExpiredAt(now))
            .fold<double>(0, (sum, i) => sum + i.quantity);
        final days = qty / (u.dailyNeedPerPerson * people);
        if (days < minDays) {
          alerts.add(SupplyAlert(point: p, unit: u, quantity: qty, people: people, daysLeft: days));
        }
      }
    }
    return alerts..sort((a, b) => a.daysLeft.compareTo(b.daysLeft));
  }

  /// The district for a new point or centre: a Coordinator's own district
  /// (they may not choose another one); a Super Admin must choose one.
  static String pickDistrict(StaffSession session, String? district) {
    final chosen = normaliseDistrict(district);
    if (district != null && district.trim().isNotEmpty && chosen == null) {
      throw ValidationException('Unknown district: $district');
    }
    if (session.account.role == StaffRole.superAdmin) {
      if (chosen == null) throw ValidationException('Choose a district');
      return chosen;
    }
    final own = session.district;
    if (own == null) throw PermissionDeniedException('outside your area');
    AccessControl.requireArea(chosen == null || chosen == own);
    return own;
  }

  Future<void> _requireItemArea(StaffSession session, InventoryItem item) async {
    final p = await points.byId(item.resourcePointId);
    AccessControl.requireArea(p != null && session.coversResourcePoint(p));
  }

  Future<ResourcePoint> _point(String id) async =>
      await points.byId(id) ?? (throw NotFoundException('resource point', id));
  Future<InventoryItem> _item(String id) async =>
      await items.byId(id) ?? (throw NotFoundException('stock item', id));
}
