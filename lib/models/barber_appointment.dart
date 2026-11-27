/// Modelo completo de Agendamento da Barbearia.
class BarberAppointment {
  const BarberAppointment({
    required this.id,
    required this.serviceId,
    required this.serviceName,
    required this.servicePrice,
    required this.durationMinutes,
    required this.depositAmount,
    required this.remainingAmount,
    required this.professionalId,
    required this.professionalName,
    required this.clientName,
    required this.clientPhone,
    this.clientEmail,
    required this.date, // Formato AAAA-MM-DD
    required this.timeSlot, // Formato HH:mm
    this.status = 'pending_payment',
    this.paymentStatus = 'pending',
    this.remainingPaymentStatus = 'pending',
    this.pixQrCode,
    this.pixCopyPaste,
    this.paymentExpiresAt,
    this.bookingAccessToken,
    this.paymentProviderConfigured = true,
    this.cancelReason,
    this.history = const [],
    this.createdAt,
    this.updatedAt,
    this.notes,
  });

  final String id;
  final String serviceId;
  final String serviceName;
  final double servicePrice;
  final int durationMinutes;
  final double depositAmount;
  final double remainingAmount;

  final String professionalId;
  final String professionalName;

  final String clientName;
  final String clientPhone;
  final String? clientEmail;

  final String date;
  final String timeSlot;

  /// Status do agendamento:
  /// - `pending_payment`: Reserva temporária aguardando o sinal de 30%
  /// - `confirmed`: Sinal confirmado pelo Mercado Pago, vaga garantida
  /// - `completed`: Cliente atendido na barbearia
  /// - `canceled`: Agendamento cancelado
  /// - `expired`: Reserva expirou por falta de pagamento do sinal
  /// - `conflict_refund_needed`: Pagamento tardio após outro cliente ocupar o horário
  final String status;

  /// Status do pagamento do sinal (30%):
  /// - `pending`
  /// - `paid`
  /// - `refunded`
  final String paymentStatus;

  /// Status do pagamento restante (70% presencial):
  /// - `pending`
  /// - `paid`
  /// - `waived`
  final String remainingPaymentStatus;

  final String? pixQrCode;
  final String? pixCopyPaste;
  final DateTime? paymentExpiresAt;

  /// Chave secreta de acesso retornada ao cliente na criação da reserva
  /// para consulta, cancelamento e reagendamento seguros.
  final String? bookingAccessToken;

  /// Indica se as credenciais do provedor PIX estavam configuradas na criação.
  final bool paymentProviderConfigured;

  final String? cancelReason;
  final List<Map<String, dynamic>> history;

  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? notes;

  bool get isPendingPayment => status == 'pending_payment';
  bool get isConfirmed => status == 'confirmed';
  bool get isCompleted => status == 'completed';
  bool get isCanceled => status == 'canceled' || status == 'expired';

  String get statusLabel => switch (status) {
        'confirmed' => 'Confirmado',
        'pending_payment' => 'Aguardando Sinal (30%)',
        'completed' => 'Concluído',
        'canceled' => 'Cancelado',
        'expired' => 'Expirado',
        'conflict_refund_needed' => 'Conflito (Estorno Pendente)',
        _ => status,
      };

  String get paymentStatusLabel => switch (paymentStatus) {
        'paid' => 'Sinal 30% Pago',
        'refunded' => 'Sinal Estornado',
        _ => 'Sinal 30% Pendente',
      };

  String get remainingPaymentStatusLabel => switch (remainingPaymentStatus) {
        'paid' => '70% Presencial Pago',
        'waived' => '70% Dispensado',
        _ => '70% Presencial Pendente',
      };

  String get formattedPrice =>
      'R\$ ${servicePrice.toStringAsFixed(2).replaceAll('.', ',')}';
  String get formattedDeposit =>
      'R\$ ${depositAmount.toStringAsFixed(2).replaceAll('.', ',')}';
  String get formattedRemaining =>
      'R\$ ${remainingAmount.toStringAsFixed(2).replaceAll('.', ',')}';

  String get formattedDateDisplay {
    final parts = date.split('-');
    if (parts.length == 3 &&
        parts[0].length == 4 &&
        parts[1].length == 2 &&
        parts[2].length == 2) {
      return '${parts[2]}/${parts[1]}/${parts[0]}';
    }
    return date;
  }

  BarberAppointment copyWith({
    String? id,
    String? serviceId,
    String? serviceName,
    double? servicePrice,
    int? durationMinutes,
    double? depositAmount,
    double? remainingAmount,
    String? professionalId,
    String? professionalName,
    String? clientName,
    String? clientPhone,
    String? clientEmail,
    String? date,
    String? timeSlot,
    String? status,
    String? paymentStatus,
    String? remainingPaymentStatus,
    String? pixQrCode,
    String? pixCopyPaste,
    DateTime? paymentExpiresAt,
    String? bookingAccessToken,
    bool? paymentProviderConfigured,
    String? cancelReason,
    List<Map<String, dynamic>>? history,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? notes,
  }) {
    return BarberAppointment(
      id: id ?? this.id,
      serviceId: serviceId ?? this.serviceId,
      serviceName: serviceName ?? this.serviceName,
      servicePrice: servicePrice ?? this.servicePrice,
      durationMinutes: durationMinutes ?? this.durationMinutes,
      depositAmount: depositAmount ?? this.depositAmount,
      remainingAmount: remainingAmount ?? this.remainingAmount,
      professionalId: professionalId ?? this.professionalId,
      professionalName: professionalName ?? this.professionalName,
      clientName: clientName ?? this.clientName,
      clientPhone: clientPhone ?? this.clientPhone,
      clientEmail: clientEmail ?? this.clientEmail,
      date: date ?? this.date,
      timeSlot: timeSlot ?? this.timeSlot,
      status: status ?? this.status,
      paymentStatus: paymentStatus ?? this.paymentStatus,
      remainingPaymentStatus:
          remainingPaymentStatus ?? this.remainingPaymentStatus,
      pixQrCode: pixQrCode ?? this.pixQrCode,
      pixCopyPaste: pixCopyPaste ?? this.pixCopyPaste,
      paymentExpiresAt: paymentExpiresAt ?? this.paymentExpiresAt,
      bookingAccessToken: bookingAccessToken ?? this.bookingAccessToken,
      paymentProviderConfigured:
          paymentProviderConfigured ?? this.paymentProviderConfigured,
      cancelReason: cancelReason ?? this.cancelReason,
      history: history ?? this.history,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      notes: notes ?? this.notes,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'serviceId': serviceId,
      'serviceName': serviceName,
      'servicePrice': servicePrice,
      'durationMinutes': durationMinutes,
      'depositAmount': depositAmount,
      'remainingAmount': remainingAmount,
      'professionalId': professionalId,
      'professionalName': professionalName,
      'clientName': clientName,
      'clientPhone': clientPhone,
      'clientEmail': clientEmail,
      'date': date,
      'timeSlot': timeSlot,
      'status': status,
      'paymentStatus': paymentStatus,
      'remainingPaymentStatus': remainingPaymentStatus,
      'pixQrCode': pixQrCode,
      'pixCopyPaste': pixCopyPaste,
      'paymentExpiresAt': paymentExpiresAt?.toIso8601String(),
      if (bookingAccessToken != null) 'bookingAccessToken': bookingAccessToken,
      'paymentProviderConfigured': paymentProviderConfigured,
      if (cancelReason != null) 'cancelReason': cancelReason,
      'history': history,
      'createdAt': createdAt?.toIso8601String(),
      'updatedAt': updatedAt?.toIso8601String(),
      'notes': notes,
    };
  }

  factory BarberAppointment.fromMap(Map<String, dynamic> map, [String? docId]) {
    double parseDouble(dynamic value, [double fallback = 0.0]) {
      if (value == null) return fallback;
      if (value is num) return value.toDouble();
      final cleaned = value
          .toString()
          .replaceAll(RegExp(r'[^0-9,.\-]'), '')
          .replaceAll(',', '.');
      return double.tryParse(cleaned) ?? fallback;
    }

    final price = parseDouble(map['servicePrice'] ?? map['price']);
    final deposit = parseDouble(map['depositAmount'], price * 0.30);
    final remaining = parseDouble(map['remainingAmount'], price - deposit);

    DateTime? parseDate(dynamic value) {
      if (value == null) return null;
      if (value is DateTime) return value;
      if (value is String) return DateTime.tryParse(value);
      return null;
    }

    final rawHistory = map['history'];
    final parsedHistory = <Map<String, dynamic>>[];
    if (rawHistory is List) {
      for (final item in rawHistory) {
        if (item is Map) {
          parsedHistory.add(Map<String, dynamic>.from(item));
        }
      }
    }

    return BarberAppointment(
      id: docId ?? (map['id'] as String? ?? ''),
      serviceId: map['serviceId'] as String? ?? '',
      serviceName: map['serviceName'] as String? ?? 'Serviço',
      servicePrice: price,
      durationMinutes: (map['durationMinutes'] as num?)?.toInt() ?? 30,
      depositAmount: deposit,
      remainingAmount: remaining,
      professionalId: map['professionalId'] as String? ?? '',
      professionalName:
          map['professionalName'] as String? ?? 'Qualquer Barbeiro',
      clientName: map['clientName'] as String? ?? '',
      clientPhone: map['clientPhone'] as String? ?? '',
      clientEmail: map['clientEmail'] as String?,
      date: map['date'] as String? ?? '',
      timeSlot: map['timeSlot'] as String? ?? '',
      status: map['status'] as String? ?? 'pending_payment',
      paymentStatus: map['paymentStatus'] as String? ?? 'pending',
      remainingPaymentStatus:
          map['remainingPaymentStatus'] as String? ?? 'pending',
      pixQrCode:
          (map['pixQrCode'] ?? map['pixQrCodeBase64']) as String?,
      pixCopyPaste: map['pixCopyPaste'] as String?,
      paymentExpiresAt: parseDate(map['paymentExpiresAt']),
      bookingAccessToken: map['bookingAccessToken'] as String?,
      paymentProviderConfigured:
          map['paymentProviderConfigured'] as bool? ?? true,
      cancelReason: map['cancelReason'] as String?,
      history: parsedHistory,
      createdAt: parseDate(map['createdAt']),
      updatedAt: parseDate(map['updatedAt']),
      notes: map['notes'] as String?,
    );
  }
}
