enum StoreOrderStatus {
  waitingPayment,
  paid,
  refused,
  inTransit,
  delivered,
  canceled,
  returned,
  unknown,
}

extension StoreOrderStatusPresentation on StoreOrderStatus {
  String get value => switch (this) {
        StoreOrderStatus.waitingPayment => 'waitingPayment',
        StoreOrderStatus.paid => 'paid',
        StoreOrderStatus.refused => 'refused',
        StoreOrderStatus.inTransit => 'inTransit',
        StoreOrderStatus.delivered => 'delivered',
        StoreOrderStatus.canceled => 'canceled',
        StoreOrderStatus.returned => 'returned',
        StoreOrderStatus.unknown => 'unknown',
      };

  String get label => switch (this) {
        StoreOrderStatus.waitingPayment => 'Aguardando Pagamento',
        StoreOrderStatus.paid => 'Pago',
        StoreOrderStatus.refused => 'Recusado',
        StoreOrderStatus.inTransit => 'Em Trânsito',
        StoreOrderStatus.delivered => 'Entregue',
        StoreOrderStatus.canceled => 'Cancelado',
        StoreOrderStatus.returned => 'Devolvido',
        StoreOrderStatus.unknown => 'Status desconhecido',
      };

  List<StoreOrderStatus> get nextStatuses => switch (this) {
        StoreOrderStatus.waitingPayment => const [
            StoreOrderStatus.paid,
            StoreOrderStatus.refused,
            StoreOrderStatus.canceled,
          ],
        StoreOrderStatus.paid => const [
            StoreOrderStatus.inTransit,
            StoreOrderStatus.canceled,
          ],
        StoreOrderStatus.inTransit => const [
            StoreOrderStatus.delivered,
            StoreOrderStatus.returned,
            StoreOrderStatus.canceled,
          ],
        StoreOrderStatus.delivered => const [
            StoreOrderStatus.returned,
          ],
        StoreOrderStatus.refused ||
        StoreOrderStatus.canceled ||
        StoreOrderStatus.returned ||
        StoreOrderStatus.unknown =>
          const [],
      };

  static StoreOrderStatus parse(Object? value) => switch (value) {
        'waitingPayment' || 'received' || 'aguardando_pagamento' =>
          StoreOrderStatus.waitingPayment,
        'paid' || 'preparing' || 'pago' => StoreOrderStatus.paid,
        'refused' || 'recusado' => StoreOrderStatus.refused,
        'inTransit' || 'shipped' || 'em_transito' => StoreOrderStatus.inTransit,
        'delivered' || 'completed' || 'entregue' => StoreOrderStatus.delivered,
        'canceled' || 'cancelado' => StoreOrderStatus.canceled,
        'returned' || 'devolvido' => StoreOrderStatus.returned,
        _ => StoreOrderStatus.unknown,
      };
}

class StoreOrderItem {
  const StoreOrderItem({
    required this.productId,
    required this.name,
    required this.quantity,
    required this.unitPrice,
    required this.subtotal,
  });

  final String productId;
  final String? name;
  final int? quantity;
  final num? unitPrice;
  final num? subtotal;

  factory StoreOrderItem.fromMap(Map<String, dynamic> data) {
    return StoreOrderItem(
      productId: data['productId'] is String ? data['productId'] as String : '',
      name: data['name'] is String ? data['name'] as String : null,
      quantity:
          data['quantity'] is num ? (data['quantity'] as num).toInt() : null,
      unitPrice: data['unitPrice'] is num ? data['unitPrice'] as num : null,
      subtotal: data['subtotal'] is num ? data['subtotal'] as num : null,
    );
  }
}

class StoreOrder {
  const StoreOrder({
    required this.id,
    required this.storeCode,
    this.storeName,
    required this.items,
    required this.total,
    required this.createdAt,
    required this.status,
  });

  final String id;
  final String storeCode;
  final String? storeName;
  final List<StoreOrderItem> items;
  final num? total;
  final DateTime? createdAt;
  final StoreOrderStatus status;

  factory StoreOrder.fromMap(Map<String, dynamic> data) {
    final rawItems = data['items'];
    final millis = data['createdAtMillis'];
    return StoreOrder(
      id: data['id'] is String ? data['id'] as String : '',
      storeCode: data['storeCode'] is String ? data['storeCode'] as String : '',
      storeName:
          data['storeName'] is String ? data['storeName'] as String : null,
      items: rawItems is List
          ? rawItems
              .whereType<Map>()
              .map((item) => StoreOrderItem.fromMap(
                    Map<String, dynamic>.from(item),
                  ))
              .toList(growable: false)
          : const [],
      total: data['total'] is num ? data['total'] as num : null,
      createdAt: millis is num
          ? DateTime.fromMillisecondsSinceEpoch(millis.toInt())
          : null,
      status: StoreOrderStatusPresentation.parse(data['status']),
    );
  }
}
