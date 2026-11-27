import 'package:firebase_auth/firebase_auth.dart';

enum StoreRole { customer, owner, employee, unknown }

enum StorePermission {
  viewProducts,
  createProducts,
  editProducts,
  deleteProducts,
  manageStock,
  viewOrders,
  updateOrderStatus,
  editBusinessProfile,
}

/// Access derived only from Firebase Auth custom claims, never Firestore role.
///
/// `seller: true` is accepted as the existing server-issued owner claim until
/// projects migrate to the explicit `owner: true` claim. Employee claims must
/// be issued by a trusted server and include a public store code and an
/// allowlisted `permissions` array.
class StoreAccess {
  const StoreAccess._({
    required this.role,
    required this.permissions,
    this.storeCode,
  });

  static const unknown = StoreAccess._(
    role: StoreRole.unknown,
    permissions: {},
  );

  static const _permissionByClaim = {
    'viewProducts': StorePermission.viewProducts,
    'createProducts': StorePermission.createProducts,
    'editProducts': StorePermission.editProducts,
    'deleteProducts': StorePermission.deleteProducts,
    'manageStock': StorePermission.manageStock,
    'viewOrders': StorePermission.viewOrders,
    'updateOrderStatus': StorePermission.updateOrderStatus,
    'editBusinessProfile': StorePermission.editBusinessProfile,
  };

  final StoreRole role;
  final Set<StorePermission> permissions;
  final String? storeCode;

  bool get isOwner => role == StoreRole.owner;

  bool allows(StorePermission permission) =>
      isOwner || permissions.contains(permission);

  static Future<StoreAccess> forUser(
    User user, {
    bool forceRefresh = false,
  }) async {
    final token = await user.getIdTokenResult(forceRefresh);
    return fromClaims(token.claims ?? const <String, dynamic>{});
  }

  static StoreAccess fromClaims(Map<String, dynamic> claims) {
    final isEmployee = claims['employee'] == true;
    final isOwner =
        !isEmployee && (claims['owner'] == true || claims['seller'] == true);
    if (isOwner) {
      return StoreAccess._(
        role: StoreRole.owner,
        permissions: StorePermission.values.toSet(),
      );
    }

    final rawCode = claims['storeCode'];
    final rawPermissions = claims['permissions'];
    if (!isEmployee ||
        rawCode is! String ||
        !RegExp(r'^[A-Z0-9]{8}$').hasMatch(rawCode) ||
        rawPermissions is! List) {
      return unknown;
    }

    final permissions = rawPermissions
        .whereType<String>()
        .map((name) => _permissionByClaim[name])
        .whereType<StorePermission>()
        .toSet();
    return StoreAccess._(
      role: StoreRole.employee,
      storeCode: rawCode,
      permissions: permissions,
    );
  }
}
