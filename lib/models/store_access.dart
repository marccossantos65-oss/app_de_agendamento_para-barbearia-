import 'package:firebase_auth/firebase_auth.dart';

enum StoreRole { customer, owner, employee, unknown }

/// Permissões administrativas e operacionais exclusivas da Barbearia MVP-v.
enum StorePermission {
  viewAppointments,
  manageAppointments,
  manageServices,
  manageProfessionals,
  manageBlockedSlots,
  viewPayments,
  manageEmployees,
}

/// Controle de acesso derivado de Custom Claims do Firebase Auth e validado
/// em conjunto com `barber_employees/{uid}` no Firestore e Cloud Functions.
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

  static final owner = StoreAccess._(
    role: StoreRole.owner,
    permissions: StorePermission.values.toSet(),
  );

  static const _permissionByClaim = <String, StorePermission>{
    'viewAppointments': StorePermission.viewAppointments,
    'manageAppointments': StorePermission.manageAppointments,
    'manageServices': StorePermission.manageServices,
    'manageProfessionals': StorePermission.manageProfessionals,
    'manageBlockedSlots': StorePermission.manageBlockedSlots,
    'viewPayments': StorePermission.viewPayments,
    'manageEmployees': StorePermission.manageEmployees,
  };

  static String claimNameOf(StorePermission permission) => switch (permission) {
        StorePermission.viewAppointments => 'viewAppointments',
        StorePermission.manageAppointments => 'manageAppointments',
        StorePermission.manageServices => 'manageServices',
        StorePermission.manageProfessionals => 'manageProfessionals',
        StorePermission.manageBlockedSlots => 'manageBlockedSlots',
        StorePermission.viewPayments => 'viewPayments',
        StorePermission.manageEmployees => 'manageEmployees',
      };

  static String labelOf(StorePermission permission) => switch (permission) {
        StorePermission.viewAppointments => 'Visualizar agenda e reservas',
        StorePermission.manageAppointments =>
          'Confirmar, remarcar, concluir e cancelar reservas',
        StorePermission.manageServices =>
          'Cadastrar, editar e desativar serviços',
        StorePermission.manageProfessionals =>
          'Cadastrar, editar horários e desativar profissionais',
        StorePermission.manageBlockedSlots =>
          'Bloquear e desbloquear horários na agenda',
        StorePermission.viewPayments =>
          'Visualizar e atualizar status de pagamentos (PIX/presencial)',
        StorePermission.manageEmployees =>
          'Gerenciar funcionários e permissões da barbearia',
      };

  final StoreRole role;
  final Set<StorePermission> permissions;
  final String? storeCode;

  bool get isOwner => role == StoreRole.owner;
  bool get isEmployee => role == StoreRole.employee;
  bool get canAccessAdminPanel =>
      isOwner || (isEmployee && permissions.isNotEmpty);

  bool allows(StorePermission permission) =>
      isOwner || permissions.contains(permission);

  /// Filtra as permissões do funcionário com base no documento vivo `barber_employees/{uid}`.
  StoreAccess intersectWithEmployeeDoc(Map<String, dynamic>? employeeDoc) {
    if (isOwner) return this;
    if (!isEmployee || employeeDoc == null) return unknown;
    if (employeeDoc['status'] != 'active') return unknown;

    final rawDocPerms = employeeDoc['permissions'];
    if (rawDocPerms is! List) return unknown;

    final docPerms = rawDocPerms
        .whereType<String>()
        .map((name) => _permissionByClaim[name])
        .whereType<StorePermission>()
        .toSet();

    final effective = permissions.intersection(docPerms);
    if (effective.isEmpty) return unknown;

    return StoreAccess._(
      role: StoreRole.employee,
      permissions: effective,
      storeCode: storeCode,
    );
  }

  static Future<StoreAccess> forUser(
    User user, {
    bool forceRefresh = false,
  }) async {
    final token = await user.getIdTokenResult(forceRefresh);
    return fromClaims(token.claims ?? const <String, dynamic>{});
  }

  static StoreAccess fromClaims(Map<String, dynamic> claims) {
    final isEmployee = claims['employee'] == true;
    final isOwner = !isEmployee &&
        (claims['owner'] == true ||
            claims['seller'] == true ||
            claims['admin'] == true ||
            claims['barber'] == true);
    if (isOwner) {
      return StoreAccess._(
        role: StoreRole.owner,
        permissions: StorePermission.values.toSet(),
      );
    }

    final rawPermissions = claims['permissions'];
    if (!isEmployee || rawPermissions is! List) {
      return unknown;
    }

    final permissions = rawPermissions
        .whereType<String>()
        .map((name) => _permissionByClaim[name])
        .whereType<StorePermission>()
        .toSet();

    if (permissions.isEmpty) {
      return unknown;
    }

    final rawCode = claims['storeCode'];
    return StoreAccess._(
      role: StoreRole.employee,
      storeCode: rawCode is String ? rawCode : null,
      permissions: permissions,
    );
  }
}
