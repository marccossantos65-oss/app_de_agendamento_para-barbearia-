import 'package:flutter_test/flutter_test.dart';
import 'package:vaquinha_bet/models/store_access.dart';

void main() {
  group('StoreAccess.fromClaims — Permissões da Barbearia', () {
    test('owner claim grants owner role with all 7 barbershop permissions', () {
      final access = StoreAccess.fromClaims(<String, dynamic>{
        'owner': true,
      });

      expect(access.role, StoreRole.owner);
      expect(access.isOwner, isTrue);
      expect(access.canAccessAdminPanel, isTrue);
      expect(access.allows(StorePermission.viewAppointments), isTrue);
      expect(access.allows(StorePermission.manageAppointments), isTrue);
      expect(access.allows(StorePermission.manageServices), isTrue);
      expect(access.allows(StorePermission.manageProfessionals), isTrue);
      expect(access.allows(StorePermission.manageBlockedSlots), isTrue);
      expect(access.allows(StorePermission.viewPayments), isTrue);
      expect(access.allows(StorePermission.manageEmployees), isTrue);
    });

    test('admin, barber and seller claims grant owner role when not employee', () {
      final adminAccess =
          StoreAccess.fromClaims(<String, dynamic>{'admin': true});
      expect(adminAccess.isOwner, isTrue);

      final barberAccess =
          StoreAccess.fromClaims(<String, dynamic>{'barber': true});
      expect(barberAccess.isOwner, isTrue);

      final sellerAccess =
          StoreAccess.fromClaims(<String, dynamic>{'seller': true});
      expect(sellerAccess.isOwner, isTrue);
    });

    test('customer role without admin claims is blocked from admin access', () {
      final customerAccess = StoreAccess.fromClaims(<String, dynamic>{
        'role': 'customer',
      });
      expect(customerAccess.role, StoreRole.unknown);
      expect(customerAccess.isOwner, isFalse);
      expect(customerAccess.canAccessAdminPanel, isFalse);
      expect(customerAccess.permissions, isEmpty);
    });

    test('employee claim without valid permissions returns unknown', () {
      final access = StoreAccess.fromClaims(<String, dynamic>{
        'employee': true,
      });

      expect(access.role, StoreRole.unknown);
      expect(access.isOwner, isFalse);
      expect(access.canAccessAdminPanel, isFalse);
    });

    test('employee claim with barbershop permissions grants scoped access', () {
      final access = StoreAccess.fromClaims(<String, dynamic>{
        'employee': true,
        'permissions': ['viewAppointments', 'manageAppointments'],
      });

      expect(access.role, StoreRole.employee);
      expect(access.isOwner, isFalse);
      expect(access.isEmployee, isTrue);
      expect(access.canAccessAdminPanel, isTrue);
      expect(access.allows(StorePermission.viewAppointments), isTrue);
      expect(access.allows(StorePermission.manageAppointments), isTrue);
      expect(access.allows(StorePermission.manageServices), isFalse);
      expect(access.allows(StorePermission.manageEmployees), isFalse);
    });

    test('employee claim cannot be owner even if owner claim is present', () {
      final access = StoreAccess.fromClaims(<String, dynamic>{
        'employee': true,
        'owner': true,
        'permissions': ['viewAppointments'],
      });

      expect(access.role, StoreRole.employee);
      expect(access.isOwner, isFalse);
      expect(access.allows(StorePermission.manageEmployees), isFalse);
    });

    test('intersectWithEmployeeDoc revokes access when employee doc is revoked or missing', () {
      final claimAccess = StoreAccess.fromClaims(<String, dynamic>{
        'employee': true,
        'permissions': ['viewAppointments', 'manageServices'],
      });

      final revoked = claimAccess.intersectWithEmployeeDoc(<String, dynamic>{
        'status': 'revoked',
        'permissions': ['viewAppointments', 'manageServices'],
      });
      expect(revoked.canAccessAdminPanel, isFalse);

      final narrowed = claimAccess.intersectWithEmployeeDoc(<String, dynamic>{
        'status': 'active',
        'permissions': ['viewAppointments'],
      });
      expect(narrowed.canAccessAdminPanel, isTrue);
      expect(narrowed.allows(StorePermission.viewAppointments), isTrue);
      expect(narrowed.allows(StorePermission.manageServices), isFalse);
    });
  });
}
