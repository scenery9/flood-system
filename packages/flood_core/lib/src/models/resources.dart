import '../util/geo.dart';
import 'relief_supplies.dart';

class ResourcePoint {
  ResourcePoint({required this.id, required this.name, required this.location, this.district});
  final String id;
  final String name;
  final GeoPoint location;

  final String? district;
}

class CatalogueUnit {
  CatalogueUnit({required this.id, required this.name, required this.unit, required this.dailyNeedPerPerson});
  final String id;
  final String name;
  final String unit;
  final double dailyNeedPerPerson;
}

/// Unmapped until linked to a catalogue unit.
class InventoryItem {
  InventoryItem({
    required this.id,
    required this.resourcePointId,
    required this.name,
    required this.quantity,
    this.catalogueUnitId,
    this.expiryDate,
    this.supplyId,
  });
  final String id;
  final String resourcePointId;
  final String name;
  final double quantity;
  final String? catalogueUnitId;
  final DateTime? expiryDate;

  /// ReliefSupplies id, null for other stock
  final String? supplyId;

  bool isExpiredAt(DateTime now) => expiryDate != null && expiryDate!.isBefore(now);

  InventoryItem copyWith({double? quantity, String? catalogueUnitId, bool clearMapping = false}) =>
      InventoryItem(
          id: id, resourcePointId: resourcePointId, name: name, expiryDate: expiryDate, supplyId: supplyId,
          quantity: quantity ?? this.quantity,
          catalogueUnitId: clearMapping ? null : (catalogueUnitId ?? this.catalogueUnitId));
}

class SupplyAlert {
  SupplyAlert({required this.point, required this.unit, required this.quantity, required this.people, required this.daysLeft});
  final ResourcePoint point;
  final CatalogueUnit unit;
  final double quantity;
  final int people;
  final double daysLeft;
}

class SupplyLine {
  SupplyLine(this.supply, this.needed, this.inStock);
  final ReliefSupply supply;

  /// Null means stock only, no target
  final double? needed;
  final double inStock;

  double get short => needed == null || inStock >= needed! ? 0 : needed! - inStock;
}
