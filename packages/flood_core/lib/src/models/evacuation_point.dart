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
    this.fromFile = false,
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

  /// Loaded from places/centres.csv, so its name and map pin are changed there
  final bool fromFile;

  bool get isFull => taken >= capacity;
  bool get isAvailable => isOpen && !isFull;

  EvacuationPoint copyWith({int? occupancy, bool? isOpen, int? expected, int? capacity, bool? capacityEstimated, GeoPoint? location, bool? locationChecked}) => EvacuationPoint(
      id: id, name: name, location: location ?? this.location, fromFile: fromFile, capacity: capacity ?? this.capacity,
      resourcePointId: resourcePointId, district: district, phone: phone,
      locationChecked: locationChecked ?? this.locationChecked, capacityEstimated: capacityEstimated ?? this.capacityEstimated,
      occupancy: occupancy ?? this.occupancy, isOpen: isOpen ?? this.isOpen, expected: expected ?? this.expected);
}
