import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import '../models/barber_appointment.dart';
import '../models/barber_professional.dart';
import '../models/barber_service.dart';

/// Assinatura para invocação de Cloud Functions (permite injeção em testes).
typedef CallableInvoker = Future<Map<String, dynamic>> Function(
  String functionName,
  Map<String, dynamic> payload,
);

/// Lançada quando se tenta criar um agendamento usando o catálogo ou a equipe
/// de DEMONSTRAÇÃO (dados fictícios exibidos porque o Firestore não respondeu).
class DemoDataBookingException implements Exception {
  const DemoDataBookingException();

  String get message =>
      'Os serviços exibidos são de demonstração porque não foi possível '
      'carregar os dados reais da barbearia. Verifique sua conexão e tente '
      'novamente em instantes.';

  @override
  String toString() => message;
}

/// Lançada quando o backend (Cloud Functions / App Check) falha ao consultar
/// horários reais ou confirmar uma reserva. Nunca permite reservas fictícias.
class BarberBackendException implements Exception {
  const BarberBackendException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Resultado da checagem de status e detalhes de um agendamento.
class BookingStatusResult {
  const BookingStatusResult({
    required this.appointmentId,
    required this.status,
    required this.paymentStatus,
    required this.isConfirmed,
    required this.isExpired,
    required this.isCanceled,
    this.serviceId,
    this.serviceName,
    this.servicePrice,
    this.durationMinutes,
    this.depositAmount,
    this.remainingAmount,
    this.professionalId,
    this.professionalName,
    this.clientName,
    this.date,
    this.timeSlot,
    this.pixCopyPaste,
    this.pixQrCodeBase64,
    this.expiresAt,
  });

  final String appointmentId;
  final String status;
  final String paymentStatus;
  final bool isConfirmed;
  final bool isExpired;
  final bool isCanceled;
  final String? serviceId;
  final String? serviceName;
  final double? servicePrice;
  final int? durationMinutes;
  final double? depositAmount;
  final double? remainingAmount;
  final String? professionalId;
  final String? professionalName;
  final String? clientName;
  final String? date;
  final String? timeSlot;
  final String? pixCopyPaste;
  final String? pixQrCodeBase64;
  final DateTime? expiresAt;

  BarberAppointment toAppointment({String? bookingAccessToken}) {
    final price = servicePrice ?? 0.0;
    final dep = depositAmount ?? (price * 0.30);
    final rem = remainingAmount ?? (price - dep);
    return BarberAppointment(
      id: appointmentId,
      serviceId: serviceId ?? '',
      serviceName: serviceName ?? 'Serviço',
      servicePrice: price,
      durationMinutes: durationMinutes ?? 30,
      depositAmount: dep,
      remainingAmount: rem,
      professionalId: professionalId ?? '',
      professionalName: professionalName ?? 'Barbeiro',
      clientName: clientName ?? 'Cliente',
      clientPhone: '',
      date: date ?? '',
      timeSlot: timeSlot ?? '',
      status: status,
      paymentStatus: paymentStatus,
      pixCopyPaste: pixCopyPaste,
      pixQrCode: pixQrCodeBase64,
      paymentExpiresAt: expiresAt,
      bookingAccessToken: bookingAccessToken,
      paymentProviderConfigured:
          pixCopyPaste != null && pixCopyPaste!.trim().isNotEmpty,
    );
  }
}

/// Serviço responsável pelo fluxo seguro de agendamentos da barbearia.
///
/// Todas as operações críticas (cálculo de sinal, validação de preços/duração,
/// alocação de profissionais, bloqueio de intervalos, cancelamento e
/// reagendamento) são executadas no backend via Cloud Functions com proteção
/// transacional contra agendamentos simultâneos e Firebase App Check.
class BarberBookingService {
  BarberBookingService({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
    CallableInvoker? callableInvoker,
  })  : _firestoreInstance = firestore,
        _functionsInstance = functions,
        _callableInvoker = callableInvoker;

  final FirebaseFirestore? _firestoreInstance;
  final FirebaseFunctions? _functionsInstance;
  final CallableInvoker? _callableInvoker;

  FirebaseFirestore get _firestore =>
      _firestoreInstance ?? FirebaseFirestore.instance;

  FirebaseFunctions get _functions =>
      _functionsInstance ??
      FirebaseFunctions.instanceFor(region: 'southamerica-east1');

  Future<Map<String, dynamic>> _invokeCallable(
    String name,
    Map<String, dynamic> payload,
  ) async {
    if (_callableInvoker != null) {
      return _callableInvoker(name, payload).timeout(functionsTimeout);
    }
    final callable = _functions.httpsCallable(name);
    final response = await callable
        .call<Map<String, dynamic>>(payload)
        .timeout(functionsTimeout);
    return Map<String, dynamic>.from(response.data);
  }

  BarberBackendException _mapBackendError(
    Object error, {
    required String fallbackMessage,
  }) {
    if (error is BarberBackendException) {
      return error;
    }
    if (error is TimeoutException) {
      return const BarberBackendException(
        'Tempo limite esgotado ao comunicar com o servidor da barbearia. '
        'Verifique sua conexão e tente novamente.',
        code: 'deadline-exceeded',
      );
    }
    if (error is FirebaseFunctionsException) {
      final serverMsg = (error.message ?? '').trim();
      switch (error.code) {
        case 'unauthenticated':
          return const BarberBackendException(
            'Validação de segurança (Firebase App Check) recusada pelo servidor. '
            'Não foi possível verificar ou registrar o agendamento.',
            code: 'unauthenticated',
          );
        case 'permission-denied':
          return BarberBackendException(
            serverMsg.isNotEmpty
                ? serverMsg
                : 'Acesso negado. Informe o código da reserva e a chave de acesso válida.',
            code: 'permission-denied',
          );
        case 'already-exists':
          return BarberBackendException(
            serverMsg.isNotEmpty
                ? serverMsg
                : 'Este horário acabou de ser ocupado. Escolha outro horário.',
            code: error.code,
          );
        case 'resource-exhausted':
          return BarberBackendException(
            serverMsg.isNotEmpty
                ? serverMsg
                : 'Limite de reservas pendentes atingido. Aguarde a expiração ou conclua o pagamento.',
            code: error.code,
          );
        case 'failed-precondition':
        case 'not-found':
        case 'invalid-argument':
          return BarberBackendException(
            serverMsg.isNotEmpty ? serverMsg : fallbackMessage,
            code: error.code,
          );
        default:
          return BarberBackendException(
            serverMsg.isNotEmpty ? serverMsg : fallbackMessage,
            code: error.code,
          );
      }
    }
    return BarberBackendException(fallbackMessage);
  }

  CollectionReference<Map<String, dynamic>> get _servicesCollection =>
      _firestore.collection('barber_services');

  CollectionReference<Map<String, dynamic>> get _professionalsCollection =>
      _firestore.collection('barber_professionals');

  /// Tempo máximo de espera por consultas ao Firestore na inicialização.
  static const Duration firestoreTimeout = Duration(seconds: 4);

  /// Tempo máximo de espera por chamadas às Cloud Functions.
  static const Duration functionsTimeout = Duration(seconds: 8);

  /// Indica se a última carga de serviços usou o catálogo de DEMONSTRAÇÃO
  /// (dados fictícios embutidos no app), e não dados reais do Firestore.
  bool servicesFromDemoFallback = false;

  /// Indica se a última carga de profissionais usou a equipe de DEMONSTRAÇÃO.
  bool professionalsFromDemoFallback = false;

  /// `true` quando qualquer dado exibido é fictício (fallback de demonstração).
  /// Nesse estado, a criação de agendamentos é bloqueada.
  bool get isUsingDemoData =>
      servicesFromDemoFallback || professionalsFromDemoFallback;

  /// Carrega a lista de serviços ativos da barbearia.
  Future<List<BarberService>> getActiveServices() async {
    try {
      final snapshot = await _servicesCollection
          .where('isActive', isEqualTo: true)
          .get()
          .timeout(firestoreTimeout);

      if (snapshot.docs.isNotEmpty) {
        servicesFromDemoFallback = false;
        return snapshot.docs
            .map((doc) => BarberService.fromMap(doc.data(), doc.id))
            .toList();
      }
      debugPrint(
        '[BarberBookingService] barber_services sem documentos com '
        'isActive == true. Usando catálogo de DEMONSTRAÇÃO (dados fictícios).',
      );
    } on TimeoutException {
      debugPrint(
        '[BarberBookingService] Timeout (${firestoreTimeout.inSeconds}s) ao '
        'consultar barber_services. O Firestore/Emulator (porta 8080) está '
        'ativo? Usando catálogo de DEMONSTRAÇÃO (dados fictícios).',
      );
    } on FirebaseException catch (e) {
      debugPrint(
        '[BarberBookingService] Erro Firestore em barber_services '
        '(${e.code}): ${e.message}. Usando catálogo de DEMONSTRAÇÃO.',
      );
    } catch (e) {
      debugPrint(
        '[BarberBookingService] Erro inesperado em barber_services: $e. '
        'Usando catálogo de DEMONSTRAÇÃO.',
      );
    }
    servicesFromDemoFallback = true;
    return BarberService.defaultServices();
  }

  /// Carrega a lista de profissionais ativos da barbearia.
  Future<List<BarberProfessional>> getActiveProfessionals() async {
    try {
      final snapshot = await _professionalsCollection
          .where('isActive', isEqualTo: true)
          .get()
          .timeout(firestoreTimeout);

      if (snapshot.docs.isNotEmpty) {
        professionalsFromDemoFallback = false;
        return snapshot.docs
            .map((doc) => BarberProfessional.fromMap(doc.data(), doc.id))
            .toList();
      }
      debugPrint(
        '[BarberBookingService] barber_professionals sem documentos com '
        'isActive == true. Usando equipe de DEMONSTRAÇÃO (dados fictícios).',
      );
    } on TimeoutException {
      debugPrint(
        '[BarberBookingService] Timeout (${firestoreTimeout.inSeconds}s) ao '
        'consultar barber_professionals. O Firestore/Emulator (porta 8080) '
        'está ativo? Usando equipe de DEMONSTRAÇÃO (dados fictícios).',
      );
    } on FirebaseException catch (e) {
      debugPrint(
        '[BarberBookingService] Erro Firestore em barber_professionals '
        '(${e.code}): ${e.message}. Usando equipe de DEMONSTRAÇÃO.',
      );
    } catch (e) {
      debugPrint(
        '[BarberBookingService] Erro inesperado em barber_professionals: $e. '
        'Usando equipe de DEMONSTRAÇÃO.',
      );
    }
    professionalsFromDemoFallback = true;
    return BarberProfessional.defaultProfessionals();
  }

  /// Retorna os horários disponíveis para uma data, profissional e serviço.
  /// Consulta exclusivamente a Cloud Function oficial para validar intervalos
  /// por duração, dias de trabalho (`workDays`) e bloqueios.
  Future<List<String>> getAvailableTimeSlots({
    required DateTime date,
    required BarberService service,
    BarberProfessional? professional,
  }) async {
    if (isUsingDemoData) {
      throw const DemoDataBookingException();
    }

    final dateString =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

    try {
      final data = await _invokeCallable('getBarbershopAvailableSlots', {
        'date': dateString,
        'serviceId': service.id,
        'durationMinutes': service.durationMinutes,
        'professionalId': professional?.id ?? 'any',
      });

      if (data['availableSlots'] is List) {
        return (data['availableSlots'] as List)
            .map((e) => e.toString())
            .toList();
      }
      throw const BarberBackendException(
        'Resposta inválida ao consultar a agenda no servidor.',
      );
    } catch (e) {
      debugPrint(
        '[BarberBookingService] getBarbershopAvailableSlots falhou ($e).',
      );
      throw _mapBackendError(
        e,
        fallbackMessage:
            'Não foi possível consultar a agenda real da barbearia no momento. '
            'Verifique sua conexão e tente novamente.',
      );
    }
  }

  /// Cria um agendamento com validação transacional no servidor.
  /// Chama a Cloud Function `createBarbershopBooking` que consulta o preço real,
  /// calcula o sinal de 30% no backend, gera o `bookingAccessToken` e aloca o horário.
  Future<BarberAppointment> createAppointment({
    required BarberService service,
    required BarberProfessional? professional,
    required DateTime date,
    required String timeSlot,
    required String clientName,
    required String clientPhone,
    String? clientEmail,
    String? notes,
  }) async {
    final dateString =
        '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

    if (isUsingDemoData) {
      debugPrint(
        '[BarberBookingService] Agendamento bloqueado: serviços/profissionais '
        'exibidos são dados de DEMONSTRAÇÃO, não carregados do Firestore.',
      );
      throw const DemoDataBookingException();
    }

    try {
      final data = await _invokeCallable('createBarbershopBooking', {
        'serviceId': service.id,
        'professionalId': professional?.id ?? 'any',
        'date': dateString,
        'timeSlot': timeSlot,
        'clientName': clientName.trim(),
        'clientPhone': clientPhone.trim(),
        'clientEmail': clientEmail?.trim(),
        'notes': notes,
      });

      final appointmentId = (data['appointmentId'] as String? ?? '').trim();
      if (appointmentId.isEmpty || appointmentId.startsWith('dev_app_')) {
        throw const BarberBackendException(
          'O servidor não retornou uma confirmação válida para o agendamento.',
        );
      }

      final pixCopyPaste = data['pixCopyPaste'] as String?;
      final pixQrCode = data['pixQrCodeBase64'] as String?;
      final providerConfigured = data['paymentProviderConfigured'] as bool? ??
          (pixCopyPaste != null && pixCopyPaste.trim().isNotEmpty);

      return BarberAppointment(
        id: appointmentId,
        serviceId: service.id,
        serviceName: data['serviceName'] as String? ?? service.name,
        servicePrice:
            (data['servicePrice'] as num?)?.toDouble() ?? service.price,
        durationMinutes: (data['durationMinutes'] as num?)?.toInt() ??
            service.durationMinutes,
        depositAmount: (data['depositAmount'] as num?)?.toDouble() ??
            service.depositAmount,
        remainingAmount: (data['remainingAmount'] as num?)?.toDouble() ??
            service.remainingAmount,
        professionalId:
            data['professionalId'] as String? ?? (professional?.id ?? ''),
        professionalName: data['professionalName'] as String? ??
            (professional?.name ?? 'Qualquer Barbeiro'),
        clientName: clientName.trim(),
        clientPhone: clientPhone.trim(),
        clientEmail: clientEmail?.trim(),
        date: data['date'] as String? ?? dateString,
        timeSlot: data['timeSlot'] as String? ?? timeSlot,
        status: data['status'] as String? ?? 'pending_payment',
        paymentStatus: 'pending',
        pixCopyPaste: pixCopyPaste,
        pixQrCode: pixQrCode,
        bookingAccessToken: data['bookingAccessToken'] as String?,
        paymentProviderConfigured: providerConfigured,
        paymentExpiresAt: data['expiresAt'] != null
            ? DateTime.tryParse(data['expiresAt'] as String)
            : DateTime.now().add(const Duration(minutes: 15)),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        notes: notes,
      );
    } catch (e) {
      debugPrint('[BarberBookingService] createBarbershopBooking falhou: $e');
      throw _mapBackendError(
        e,
        fallbackMessage:
            'Não foi possível registrar seu agendamento no servidor. '
            'Nenhum horário ou cobrança foi gerado. Tente novamente.',
      );
    }
  }

  /// Consulta o status oficial do agendamento via Cloud Function `checkBarbershopBookingStatus`
  /// exigindo `bookingAccessToken` (para clientes) ou autenticação de equipe da barbearia.
  Future<BookingStatusResult> checkBookingStatus(
    String appointmentId, {
    String? bookingAccessToken,
  }) async {
    try {
      final data = await _invokeCallable('checkBarbershopBookingStatus', {
        'appointmentId': appointmentId.trim(),
        if (bookingAccessToken != null && bookingAccessToken.trim().isNotEmpty)
          'bookingAccessToken': bookingAccessToken.trim(),
      });
      return BookingStatusResult(
        appointmentId: appointmentId.trim(),
        status: data['status'] as String? ?? 'pending_payment',
        paymentStatus: data['paymentStatus'] as String? ?? 'pending',
        isConfirmed: data['isConfirmed'] as bool? ?? false,
        isExpired: data['isExpired'] as bool? ?? false,
        isCanceled: data['isCanceled'] as bool? ?? false,
        serviceId: data['serviceId'] as String?,
        serviceName: data['serviceName'] as String?,
        servicePrice: (data['servicePrice'] as num?)?.toDouble(),
        durationMinutes: (data['durationMinutes'] as num?)?.toInt(),
        depositAmount: (data['depositAmount'] as num?)?.toDouble(),
        remainingAmount: (data['remainingAmount'] as num?)?.toDouble(),
        professionalId: data['professionalId'] as String?,
        professionalName: data['professionalName'] as String?,
        clientName: data['clientName'] as String?,
        date: data['date'] as String?,
        timeSlot: data['timeSlot'] as String?,
        pixCopyPaste: data['pixCopyPaste'] as String?,
        pixQrCodeBase64: data['pixQrCodeBase64'] as String?,
        expiresAt: data['expiresAt'] != null
            ? DateTime.tryParse(data['expiresAt'] as String)
            : null,
      );
    } catch (e) {
      debugPrint(
        '[BarberBookingService] checkBarbershopBookingStatus falhou ($e).',
      );
      throw _mapBackendError(
        e,
        fallbackMessage:
            'Não foi possível consultar o status da reserva. Verifique o código e a chave de acesso.',
      );
    }
  }

  /// Cancela um agendamento de forma transacional via Cloud Function `cancelBarbershopBooking`.
  /// Exige `bookingAccessToken` válido do cliente ou autenticação de equipe com `manageAppointments`.
  Future<void> cancelAppointment(
    String appointmentId, {
    String? bookingAccessToken,
    String? reason,
  }) async {
    try {
      await _invokeCallable('cancelBarbershopBooking', {
        'appointmentId': appointmentId.trim(),
        if (bookingAccessToken != null && bookingAccessToken.trim().isNotEmpty)
          'bookingAccessToken': bookingAccessToken.trim(),
        if (reason != null && reason.trim().isNotEmpty)
          'reason': reason.trim(),
      });
    } catch (e) {
      debugPrint('[BarberBookingService] cancelBarbershopBooking falhou: $e');
      throw _mapBackendError(
        e,
        fallbackMessage:
            'Não foi possível cancelar o agendamento no servidor. Tente novamente.',
      );
    }
  }

  /// Remarca um agendamento para nova data e horário via Cloud Function `rescheduleBarbershopBooking`.
  /// Valida autorização, disponibilidade do profissional, `workDays` e fuso `America/Belem`.
  Future<Map<String, dynamic>> rescheduleAppointment({
    required String appointmentId,
    required DateTime newDate,
    required String newTimeSlot,
    String? newProfessionalId,
    String? bookingAccessToken,
    String? reason,
  }) async {
    final dateString =
        '${newDate.year.toString().padLeft(4, '0')}-${newDate.month.toString().padLeft(2, '0')}-${newDate.day.toString().padLeft(2, '0')}';

    try {
      final result = await _invokeCallable('rescheduleBarbershopBooking', {
        'appointmentId': appointmentId.trim(),
        'newDate': dateString,
        'newTimeSlot': newTimeSlot.trim(),
        if (newProfessionalId != null && newProfessionalId.trim().isNotEmpty)
          'newProfessionalId': newProfessionalId.trim(),
        if (bookingAccessToken != null && bookingAccessToken.trim().isNotEmpty)
          'bookingAccessToken': bookingAccessToken.trim(),
        if (reason != null && reason.trim().isNotEmpty)
          'reason': reason.trim(),
      });
      return result;
    } catch (e) {
      debugPrint(
        '[BarberBookingService] rescheduleBarbershopBooking falhou: $e',
      );
      throw _mapBackendError(
        e,
        fallbackMessage:
            'Não foi possível remarcar o agendamento para o horário selecionado.',
      );
    }
  }
}
