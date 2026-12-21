import 'evacuation_point.dart';
import 'resources.dart';

enum StaffRole { superAdmin, coordinator, fieldOfficer }

enum Permission {
  viewOperations,
  updateStock,
  updateOccupancy, // head count and open/close
  managePoints,
  mapInventory,
  manageStaff,
}

/// Password lives in Supabase Auth, not here. Area limits match supabase/staff_districts.sql.
class StaffAccount {
  StaffAccount({
    required this.id,
    required this.fullName,
    required this.username,
    required this.role,
    this.phone,
    this.assignedResourcePointId,
    this.assignedDistrict,
    this.active = true,
  });
  final String id;
  final String fullName;
  final String username;
  final StaffRole role;
  final String? phone;
  final String? assignedResourcePointId;
  final String? assignedDistrict;
  final bool active;

  StaffAccount copyWith({
    StaffRole? role,
    bool? active,
    String? assignedDistrict,
    String? assignedResourcePointId,
    bool clearDistrict = false,
    bool clearResourcePoint = false,
  }) =>
      StaffAccount(
          id: id, fullName: fullName, username: username, phone: phone,
          assignedResourcePointId:
              clearResourcePoint ? null : (assignedResourcePointId ?? this.assignedResourcePointId),
          assignedDistrict: clearDistrict ? null : (assignedDistrict ?? this.assignedDistrict),
          role: role ?? this.role, active: active ?? this.active);
}

class StaffSession {
  StaffSession(this.account, {this.resourcePointDistrict});
  final StaffAccount account;

  final String? resourcePointDistrict;

  bool get _admin => account.role == StaffRole.superAdmin;

  /// Null for a Super Admin or when no area is assigned
  String? get district => switch (account.role) {
        StaffRole.superAdmin => null,
        StaffRole.coordinator => account.assignedDistrict,
        StaffRole.fieldOfficer => resourcePointDistrict,
      };

  /// Records with no district are for Super Admins only
  bool coversDistrict(String? district) =>
      _admin || (district != null && district == this.district);

  bool coversResourcePoint(ResourcePoint p) => switch (account.role) {
        StaffRole.superAdmin => true,
        StaffRole.coordinator => p.district != null && p.district == account.assignedDistrict,
        StaffRole.fieldOfficer =>
          account.assignedResourcePointId != null && p.id == account.assignedResourcePointId,
      };

  bool coversCentre(EvacuationPoint c) => switch (account.role) {
        StaffRole.superAdmin => true,
        StaffRole.coordinator => c.district != null && c.district == account.assignedDistrict,
        StaffRole.fieldOfficer =>
          account.assignedResourcePointId != null && c.resourcePointId == account.assignedResourcePointId,
      };
}
