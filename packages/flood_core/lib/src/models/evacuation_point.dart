import '../util/geo.dart';

class EvacuationPoint {
  EvacuationPoint({
    required this.id,
    required this.name,
    required this.location,
    required this.capacity,
    this.occupancy = 0,
    this.isOpen = true,
    this.resourcePointId,
    this.district,
    this.phone,
    this.locationChecked = true,
    this.capacityEstimated = false,
    this.expected = 0,
  });
  final String id;
  final String name;
  final GeoPoint location;
  final int capacity;
  /// Checked in by staff
  final int occupancy;

  /// Families on the way whose places are still held
  final int expected;

  int get taken => occupancy + expected;

  int get spacesLeft => capacity - taken < 0 ? 0 : capacity - taken;
  final bool isOpen;

  final String? resourcePointId;

  final String? district;

  final String? phone;

  /// Unchecked centres get no pin or route and are never suggested
  final bool locationChecked;

  final bool capacityEstimated;

  bool get isFull => taken >= capacity;
  bool get isAvailable => isOpen && !isFull;

  EvacuationPoint copyWith({int? occupancy, bool? isOpen, int? expected}) => EvacuationPoint(
      id: id, name: name, location: location, capacity: capacity,
      resourcePointId: resourcePointId, district: district, phone: phone,
      locationChecked: locationChecked, capacityEstimated: capacityEstimated,
      occupancy: occupancy ?? this.occupancy, isOpen: isOpen ?? this.isOpen, expected: expected ?? this.expected);
}
