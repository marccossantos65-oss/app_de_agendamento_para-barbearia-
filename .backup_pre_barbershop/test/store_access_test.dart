import 'package:flutter_test/flutter_test.dart';

import 'package:vaquinha_bet/models/store_access.dart';

void main() {
  group('StoreAccess.fromClaims', () {
    test('owner claim grants owner role with all permissions', () {
      final claims = <String, dynamic>{
        'owner': true,
      };
      final access = StoreAccess.fromClaims(claims);

      expect(access.role, StoreRole.owner);
      expect(access.isOwner, isTrue);
      expect(access.allows(StorePermission.viewProducts), isTrue);
      expect(access.allows(StorePermission.createProducts), isTrue);
      expect(access.allows(StorePermission.editProducts), isTrue);
      expect(access.allows(StorePermission.deleteProducts), isTrue);
      expect(access.allows(StorePermission.manageStock), isTrue);
      expect(access.allows(StorePermission.viewOrders), isTrue);
      expect(access.allows(StorePermission.updateOrderStatus), isTrue);
      expect(access.allows(StorePermission.editBusinessProfile), isTrue);
      expect(access.storeCode, isNull);
    });

    test('legacy seller claim grants owner role with all permissions', () {
      final claims = <String, dynamic>{
        'seller': true,
      };
      final access = StoreAccess.fromClaims(claims);

      expect(access.role, StoreRole.owner);
      expect(access.isOwner, isTrue);
      expect(access.allows(StorePermission.editProducts), isTrue);
    });

    test('employee claim without valid storeCode and permissions returns unknown', () {
      final claims = <String, dynamic>{
        'employee': true,
      };
      final access = StoreAccess.fromClaims(claims);

      expect(access.role, StoreRole.unknown);
      expect(access.isOwner, isFalse);
      expect(access.allows(StorePermission.viewProducts), isFalse);
    });

    test('employee claim with valid storeCode and permissions grants scoped access', () {
      final claims = <String, dynamic>{
        'employee': true,
        'storeCode': 'ABCDEFGH',
        'permissions': ['viewProducts', 'viewOrders'],
      };
      final access = StoreAccess.fromClaims(claims);

      expect(access.role, StoreRole.employee);
      expect(access.isOwner, isFalse);
      expect(access.storeCode, 'ABCDEFGH');
      expect(access.allows(StorePermission.viewProducts), isTrue);
      expect(access.allows(StorePermission.viewOrders), isTrue);
      expect(access.allows(StorePermission.editProducts), isFalse);
      expect(access.allows(StorePermission.deleteProducts), isFalse);
    });

    test('employee claim cannot be owner even if owner claim is present', () {
      final claims = <String, dynamic>{
        'employee': true,
        'owner': true,
        'storeCode': 'ABCDEFGH',
        'permissions': ['viewProducts'],
      };
      final access = StoreAccess.fromClaims(claims);

      expect(access.role, StoreRole.employee);
      expect(access.isOwner, isFalse);
    });

    test('empty claims returns unknown', () {
      final access = StoreAccess.fromClaims(<String, dynamic>{});

      expect(access.role, StoreRole.unknown);
      expect(access.isOwner, isFalse);
      expect(access.permissions, isEmpty);
    });

    test('storeCode must match 8-char uppercase alphanumeric pattern', () {
      final claims = <String, dynamic>{
        'employee': true,
        'storeCode': 'abcdefgh', // lowercase - invalid
        'permissions': ['viewProducts'],
      };
      final access = StoreAccess.fromClaims(claims);

      expect(access.role, StoreRole.unknown);
    });

    test('permissions list with unknown values filters them out', () {
      final claims = <String, dynamic>{
        'employee': true,
        'storeCode': 'ABCDEFGH',
        'permissions': ['viewProducts', 'invalid_permission', 'viewOrders'],
      };
      final access = StoreAccess.fromClaims(claims);

      expect(access.allows(StorePermission.viewProducts), isTrue);
      expect(access.allows(StorePermission.viewOrders), isTrue);
      expect(access.permissions.length, 2);
    });
  });
}
