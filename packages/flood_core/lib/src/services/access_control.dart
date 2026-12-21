import '../errors.dart';
import '../models/staff.dart';

/// What each role may do. The database enforces the same rules, so a modified app cannot bypass them.
class AccessControl {
  static const Map<StaffRole, Set<Permission>> _matrix = {
    StaffRole.superAdmin: {
      Permission.viewOperations,
      Permission.updateStock, Permission.updateOccupancy, Permission.managePoints,
      Permission.mapInventory, Permission.manageStaff,
    },
    StaffRole.coordinator: {
      Permission.viewOperations,
      Permission.updateStock, Permission.updateOccupancy, Permission.managePoints,
      Permission.mapInventory,
    },
    StaffRole.fieldOfficer: {
      Permission.viewOperations, Permission.updateStock,
      Permission.updateOccupancy,
    },
  };

  static bool can(StaffRole role, Permission permission) => _matrix[role]!.contains(permission);

  static StaffAccount require(StaffSession? session, Permission permission) {
    if (session == null) throw NotSignedInException();
    final a = session.account;
    if (!a.active || !can(a.role, permission)) throw PermissionDeniedException(permission.name);
    return a;
  }

  static void requireArea(bool inArea) {
    if (!inArea) throw PermissionDeniedException('outside your area');
  }
}
