import 'package:flutter_test/flutter_test.dart';

import 'package:vaquinha_bet/models/store_order.dart';

void main() {
  group('StoreOrderStatusPresentation', () {
    test('parse recognizes common status aliases', () {
      expect(
        StoreOrderStatusPresentation.parse('aguardando_pagamento'),
        StoreOrderStatus.waitingPayment,
      );
      expect(StoreOrderStatusPresentation.parse('received'),
          StoreOrderStatus.waitingPayment);
      expect(StoreOrderStatusPresentation.parse('pago'), StoreOrderStatus.paid);
      expect(StoreOrderStatusPresentation.parse('preparing'),
          StoreOrderStatus.paid);
      expect(StoreOrderStatusPresentation.parse('recusado'),
          StoreOrderStatus.refused);
      expect(StoreOrderStatusPresentation.parse('em_transito'),
          StoreOrderStatus.inTransit);
      expect(StoreOrderStatusPresentation.parse('shipped'),
          StoreOrderStatus.inTransit);
      expect(StoreOrderStatusPresentation.parse('entregue'),
          StoreOrderStatus.delivered);
      expect(StoreOrderStatusPresentation.parse('completed'),
          StoreOrderStatus.delivered);
      expect(StoreOrderStatusPresentation.parse('cancelado'),
          StoreOrderStatus.canceled);
      expect(StoreOrderStatusPresentation.parse('devolvido'),
          StoreOrderStatus.returned);
    });

    test('parse returns unknown for unrecognized values', () {
      expect(
        StoreOrderStatusPresentation.parse('invalid_status'),
        StoreOrderStatus.unknown,
      );
    });

    test('nextStatuses defines valid transitions', () {
      expect(
        StoreOrderStatus.waitingPayment.nextStatuses,
        [
          StoreOrderStatus.paid,
          StoreOrderStatus.refused,
          StoreOrderStatus.canceled,
        ],
      );
      expect(
        StoreOrderStatus.paid.nextStatuses,
        [StoreOrderStatus.inTransit, StoreOrderStatus.canceled],
      );
      expect(
        StoreOrderStatus.delivered.nextStatuses,
        [StoreOrderStatus.returned],
      );
      expect(StoreOrderStatus.refused.nextStatuses, isEmpty);
    });

    test('label returns localized strings', () {
      expect(
        StoreOrderStatus.waitingPayment.label,
        'Aguardando Pagamento',
      );
      expect(StoreOrderStatus.delivered.label, 'Entregue');
      expect(StoreOrderStatus.unknown.label, 'Status desconhecido');
    });
  });

  group('StoreOrder.fromMap', () {
    test('parses order map correctly', () {
      final data = <String, dynamic>{
        'id': 'order_123',
        'storeCode': 'ABCDEFGH',
        'storeName': 'Minha Loja',
        'items': [
          {
            'productId': 'prod_1',
            'name': 'Produto Teste',
            'quantity': 2,
            'unitPrice': 19.90,
            'subtotal': 39.80,
          },
        ],
        'total': 39.80,
        'createdAtMillis': 1700000000000,
        'status': 'paid',
      };

      final order = StoreOrder.fromMap(data);

      expect(order.id, 'order_123');
      expect(order.storeCode, 'ABCDEFGH');
      expect(order.storeName, 'Minha Loja');
      expect(order.items.length, 1);
      expect(order.items[0].productId, 'prod_1');
      expect(order.items[0].name, 'Produto Teste');
      expect(order.items[0].quantity, 2);
      expect(order.items[0].unitPrice, 19.90);
      expect(order.items[0].subtotal, 39.80);
      expect(order.total, 39.80);
      expect(order.status, StoreOrderStatus.paid);
    });

    test('handles missing items gracefully', () {
      final data = <String, dynamic>{
        'id': 'order_123',
        'storeCode': 'ABCDEFGH',
        'items': null,
        'total': 0,
        'status': 'waitingPayment',
      };

      final order = StoreOrder.fromMap(data);

      expect(order.items, isEmpty);
      expect(order.total, 0);
    });

    test('handles missing createdAtMillis gracefully', () {
      final data = <String, dynamic>{
        'id': 'order_123',
        'storeCode': 'ABCDEFGH',
        'items': [],
        'total': 0,
        'status': 'waitingPayment',
      };

      final order = StoreOrder.fromMap(data);

      expect(order.createdAt, isNull);
    });
  });

  group('StoreOrderItem.fromMap', () {
    test('parses item map correctly', () {
      final data = <String, dynamic>{
        'productId': 'prod_1',
        'name': 'Produto Teste',
        'quantity': 3,
        'unitPrice': 10.00,
        'subtotal': 30.00,
      };

      final item = StoreOrderItem.fromMap(data);

      expect(item.productId, 'prod_1');
      expect(item.name, 'Produto Teste');
      expect(item.quantity, 3);
      expect(item.unitPrice, 10.00);
      expect(item.subtotal, 30.00);
    });

    test('handles missing fields gracefully', () {
      final data = <String, dynamic>{};

      final item = StoreOrderItem.fromMap(data);

      expect(item.productId, '');
      expect(item.name, isNull);
      expect(item.quantity, isNull);
      expect(item.unitPrice, isNull);
      expect(item.subtotal, isNull);
    });
  });
}
